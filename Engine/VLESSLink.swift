import Foundation

/// A parsed `vless://` share link (the format Happ, v2rayN, Hiddify, 3x-ui and Marzban export).
/// Everything sing-box would reject is rejected here, so one bad link can never stop the engine.
struct VLESSLink: Codable, Hashable {
    enum Security: String, Codable { case none, tls, reality }

    enum Transport: Codable, Hashable {
        case tcp
        case ws(path: String, host: String?, earlyData: Int?)
        case grpc(service: String)
        case http(path: String, hosts: [String])
        case httpUpgrade(path: String, host: String?)
    }

    var uuid: String
    var host: String
    var port: Int
    var name: String
    var security: Security
    var sni: String?
    var fingerprint: String?
    var publicKey: String?
    var shortID: String?
    var flow: String?
    var transport: Transport
    var alpn: [String] = []
    var allowInsecure = false

    enum ParseError: Error, LocalizedError, Equatable {
        case notVLESS, badUUID, noHost, badPort
        case missingRealityKey, badShortID, realityNeedsSNI
        case unsupportedSecurity(String)
        case unsupportedTransport(String)
        case unsupportedFlow(String)
        case unsupportedEncryption(String)
        case incompatible(String)

        var errorDescription: String? {
            switch self {
            case .notVLESS: return "Это не vless:// ссылка"
            case .badUUID: return "В ссылке нет идентификатора пользователя (UUID)"
            case .noHost: return "В ссылке нет адреса сервера"
            case .badPort: return "В ссылке неверный порт"
            case .missingRealityKey: return "Для Reality нужен корректный публичный ключ (pbk)"
            case .badShortID: return "Неверный short id (sid): нужно до 16 шестнадцатеричных символов"
            case .realityNeedsSNI: return "Для Reality нужен sni"
            case .unsupportedSecurity(let s): return "Шифрование «\(s)» не поддерживается"
            case .unsupportedTransport(let t):
                return ["xhttp", "splithttp"].contains(t)
                    ? "Транспорт «\(t)» есть только в Xray, движок sing-box его не умеет. Переключите inbound на TCP/Reality."
                    : "Транспорт «\(t)» не поддерживается"
            case .unsupportedFlow(let f): return "Flow «\(f)» не поддерживается движком"
            case .unsupportedEncryption(let e): return "VLESS-шифрование «\(e.prefix(24))» не поддерживается движком"
            case .incompatible(let s): return s
            }
        }
    }

    /// uTLS fingerprints sing-box 1.14 knows.
    static let fingerprints: Set<String> = ["chrome", "firefox", "edge", "safari", "360", "qq", "ios", "android", "random", "randomized"]

    static func parse(_ raw: String) throws -> VLESSLink {
        let (text, fragment) = clean(raw)
        guard text.lowercased().hasPrefix("vless://"), let c = URLComponents(string: text) else { throw ParseError.notVLESS }
        guard let user = c.percentEncodedUser?.removingPercentEncoding, !user.isEmpty, user.count <= 128 else { throw ParseError.badUUID }
        guard var host = c.encodedHost ?? c.host, !host.isEmpty else { throw ParseError.noHost }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        host = host.lowercased()
        guard let port = c.port, (1...65535).contains(port) else { throw ParseError.badPort }

        var q: [String: String] = [:]
        for item in c.queryItems ?? [] where q[item.name.lowercased()] == nil { q[item.name.lowercased()] = item.value ?? "" }
        func value(_ k: String) -> String? {
            q[k].map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        }

        if let enc = value("encryption"), enc.lowercased() != "none" { throw ParseError.unsupportedEncryption(enc) }

        let security: Security
        switch (value("security") ?? "none").lowercased() {
        case "none": security = .none
        case "tls": security = .tls
        case "reality": security = .reality
        case let other: throw ParseError.unsupportedSecurity(other)
        }

        let transport: Transport
        switch (value("type") ?? "tcp").lowercased() {
        case "tcp", "raw":
            if let header = value("headertype"), header.lowercased() != "none" { throw ParseError.unsupportedTransport("tcp+\(header)") }
            transport = .tcp
        case "ws":
            let (path, early) = splitEarlyData(value("path") ?? "/")
            transport = .ws(path: path, host: value("host"), earlyData: early)
        case "grpc":
            transport = .grpc(service: value("servicename") ?? "")
        case "http", "h2":
            let hosts = (value("host") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            transport = .http(path: value("path") ?? "/", hosts: hosts)
        case "httpupgrade":
            transport = .httpUpgrade(path: value("path") ?? "/", host: value("host"))
        case let other:
            throw ParseError.unsupportedTransport(other)
        }

        var fp = value("fp")?.lowercased()
        if fp == "randomizednoalpn" { fp = "randomized" }
        if let f = fp, !fingerprints.contains(f) { fp = nil }
        // These uTLS hellos fail against Reality ("nil ecdheKey").
        if security == .reality, let f = fp, ["android", "360", "qq"].contains(f) { fp = "chrome" }

        var flow = value("flow")?.lowercased()
        if flow == "none" { flow = nil }
        if flow == "xtls-rprx-vision-udp443" { flow = "xtls-rprx-vision" }
        if let f = flow, f != "xtls-rprx-vision" { throw ParseError.unsupportedFlow(f) }
        if flow != nil, case .tcp = transport {} else if flow != nil { flow = nil }
        if flow != nil && security == .none { throw ParseError.incompatible("Flow xtls-rprx-vision работает только поверх TLS или Reality") }

        var sni = value("sni") ?? value("peer")
        if sni == nil, security == .tls {
            switch transport {
            case .ws(_, let h?, _), .httpUpgrade(_, let h?): sni = h
            case .http(_, let hs) where !hs.isEmpty: sni = hs[0]
            default: break
            }
        }
        sni = sni.map(asciiHost)

        var publicKey: String?
        var shortID: String?
        if security == .reality {
            guard let pbk = value("pbk").flatMap(realityKey) else { throw ParseError.missingRealityKey }
            publicKey = pbk
            if let s = value("sid") {
                guard isShortID(s) else { throw ParseError.badShortID }
                shortID = s.lowercased()
            }
            guard sni != nil else { throw ParseError.realityNeedsSNI }
            switch transport {
            case .ws, .httpUpgrade: throw ParseError.incompatible("Reality не работает с транспортом WebSocket/HTTPUpgrade")
            default: break
            }
        }

        let isUUID = UUID(uuidString: user) != nil
        let link = VLESSLink(
            uuid: isUUID ? user.lowercased() : user, host: host, port: port,
            name: fragment ?? host,
            security: security, sni: sni,
            fingerprint: security == .none ? nil : fp, publicKey: publicKey, shortID: shortID,
            flow: flow, transport: transport.normalized,
            alpn: (value("alpn") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            allowInsecure: security == .tls && ["1", "true"].contains((value("allowinsecure") ?? value("insecure") ?? "").lowercased())
        )
        // The checks root runs: a link that would be refused there (control characters, sizes) is refused here.
        try link.validate()
        return link
    }

    /// Links pasted from HTML or wrapped by messengers. Line breaks are dropped everywhere; spaces are dropped
    /// before the query (wrapping) but kept inside it (a path may have them) and in the #name (only its ends are trimmed).
    static func clean(_ raw: String) -> (link: String, name: String?) {
        var text = raw.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
        var name: String?
        if let h = text.firstIndex(of: "#") {
            let f = String(text[text.index(after: h)...])
            let decoded = (f.removingPercentEncoding ?? f).components(separatedBy: .newlines).joined()
                .trimmingCharacters(in: .whitespaces)
            name = decoded.isEmpty ? nil : decoded
            text = String(text[..<h])
        }
        text = text.components(separatedBy: .newlines).joined()
        if let q = text.firstIndex(of: "?") {
            let head = text[..<q].filter { !$0.isWhitespace }
            let query = text[q...].filter { $0 != "\t" }.replacingOccurrences(of: " ", with: "%20")
            text = head + query
        } else {
            text = text.filter { !$0.isWhitespace }
        }
        return (text, name)
    }

    /// Early data sizes accepted from links (sing-box takes a uint32; Xray panels send 2048 or so).
    static let earlyDataRange = 0...65536

    /// "/ws?ed=2048&x=1" → ("/ws?x=1", 2048). An "ed" out of range is dropped (no early data).
    static func splitEarlyData(_ path: String) -> (String, Int?) {
        guard let qi = path.firstIndex(of: "?") else { return (path, nil) }
        let base = String(path[..<qi])
        var early: Int?
        var rest: [Substring] = []
        for pair in path[path.index(after: qi)...].split(separator: "&") {
            if pair.hasPrefix("ed=") {
                if let n = Int(pair.dropFirst(3)), earlyDataRange.contains(n) { early = n }
            } else { rest.append(pair) }
        }
        return (rest.isEmpty ? base : base + "?" + rest.joined(separator: "&"), early)
    }

    /// Bytes a base64 key decodes to (either alphabet, padding optional).
    static func decodedKeyLength(_ key: String) -> Int {
        var b = key.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)?.count ?? 0
    }

    /// A Reality key in the form sing-box reads (RawURL base64, 43 characters): "+", "/" and "=" padding from
    /// other clients are rewritten. Nil unless it is 32 bytes.
    static func realityKey(_ raw: String) -> String? {
        var k = raw.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        while k.hasSuffix("=") { k.removeLast() }
        guard k.count == 43, k.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              decodedKeyLength(k) == 32 else { return nil }
        return k
    }

    static func isRealityKey(_ k: String) -> Bool { realityKey(k) == k }

    /// Reality short id: up to 8 bytes of hex, an even number of digits (sing-box decodes it as hex).
    static func isShortID(_ s: String) -> Bool { s.count <= 16 && s.count % 2 == 0 && s.allSatisfy { $0.isASCII && $0.isHexDigit } }

    /// IDN hosts as Go needs them ("пример.рф" → "xn--e1afmkfd.xn--p1ai").
    static func asciiHost(_ s: String) -> String {
        if s.unicodeScalars.allSatisfy(\.isASCII) { return s.lowercased() }
        return URLComponents(string: "https://" + s)?.encodedHost ?? s
    }

    /// Server address with the IPv6 brackets a URL needs.
    var hostForDisplay: String { host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)" }
}

extension VLESSLink {
    /// Lenient: fields added later (alpn, allowInsecure...) default when missing, so an older plan.json still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try c.decode(String.self, forKey: .uuid)
        host = try c.decode(String.self, forKey: .host)
        port = try c.decode(Int.self, forKey: .port)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? host
        security = try c.decode(Security.self, forKey: .security)
        sni = try c.decodeIfPresent(String.self, forKey: .sni)
        fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint)
        publicKey = try c.decodeIfPresent(String.self, forKey: .publicKey)
        shortID = try c.decodeIfPresent(String.self, forKey: .shortID)
        flow = try c.decodeIfPresent(String.self, forKey: .flow)
        transport = try c.decodeIfPresent(Transport.self, forKey: .transport) ?? .tcp
        alpn = try c.decodeIfPresent([String].self, forKey: .alpn) ?? []
        allowInsecure = try c.decodeIfPresent(Bool.self, forKey: .allowInsecure) ?? false
        // Saved by older builds in forms sing-box refuses: rewritten so the plan applies again.
        if security == .reality, let k = publicKey, let fixed = Self.realityKey(k) { publicKey = fixed }
        shortID = shortID?.lowercased()
        transport = transport.normalized
    }
}

extension VLESSLink.Transport {
    /// As sing-box can read it: early data out of range dropped, a "%" that starts no escape in a path written as
    /// "%25" (sing-box parses WS, HTTP and HTTPUpgrade paths as URLs: "invalid URL escape").
    var normalized: VLESSLink.Transport {
        switch self {
        case let .ws(path, host, early):
            return .ws(path: Self.cleanPath(path), host: host, earlyData: early.flatMap { VLESSLink.earlyDataRange.contains($0) ? $0 : nil })
        case let .http(path, hosts): return .http(path: Self.cleanPath(path), hosts: hosts)
        case let .httpUpgrade(path, host): return .httpUpgrade(path: Self.cleanPath(path), host: host)
        case .tcp, .grpc: return self
        }
    }

    /// "/a%zz%41" → "/a%25zz%41".
    static func cleanPath(_ p: String) -> String {
        guard p.contains("%") else { return p }
        let c = Array(p.unicodeScalars)
        var out = String.UnicodeScalarView()
        for (i, u) in c.enumerated() {
            out.append(u)
            if u == "%" && !(i + 2 < c.count && isHex(c[i + 1]) && isHex(c[i + 2])) { out.append(contentsOf: "25".unicodeScalars) }
        }
        return String(out)
    }

    static func isHex(_ u: Unicode.Scalar) -> Bool { u.isASCII && Character(u).isHexDigit }

    /// Every path is in the form `normalized` writes.
    var isNormalized: Bool { self == normalized }
}
