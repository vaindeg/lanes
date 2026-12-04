import Foundation

/// A server of another protocol than VLESS, from a share link: hysteria2:// (hy2://), hysteria://, tuic://, anytls://,
/// trojan://, ss://, vmess://, wireguard:// (wg://).
/// Like VLESSLink, everything sing-box would reject is rejected while parsing, and `validate()` runs again as root.
struct ServerLink: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case hysteria2, trojan, shadowsocks, vmess, tuic, anytls, hysteria, wireguard

        var title: String {
            switch self {
            case .hysteria2: return "Hysteria2"
            case .trojan: return "Trojan"
            case .shadowsocks: return "Shadowsocks"
            case .vmess: return "VMess"
            case .tuic: return "TUIC"
            case .anytls: return "AnyTLS"
            case .hysteria: return "Hysteria"
            case .wireguard: return "WireGuard"
            }
        }

        /// Runs over UDP only: a TCP ping says nothing about it.
        var isUDP: Bool { [.hysteria2, .hysteria, .tuic, .wireguard].contains(self) }
    }

    var kind: Kind
    var host: String
    var port: Int
    var name: String
    /// Hysteria2/Hysteria auth, Trojan, Shadowsocks, TUIC and AnyTLS password, WireGuard private key.
    var password: String = ""
    /// VMess and TUIC user id; VMess alter id.
    var uuid: String = ""
    var alterID: Int = 0
    /// Shadowsocks method, VMess security ("auto"...).
    var method: String = ""
    /// Trojan/VMess: none, tls or reality. Hysteria2 is always TLS.
    var security: VLESSLink.Security = .none
    var sni: String?
    var alpn: [String] = []
    var fingerprint: String?
    var allowInsecure = false
    var publicKey: String?
    var shortID: String?
    var transport: VLESSLink.Transport = .tcp
    /// Hysteria2 port hopping, sing-box form "20000:30000".
    var serverPorts: [String] = []
    /// Hysteria2 salamander obfuscation, Hysteria (v1) obfs.
    var obfsPassword: String?
    /// Hysteria (v1) speeds the client declares, Mbit/s.
    var upMbps: Int = 0
    var downMbps: Int = 0
    /// TUIC: congestion control (cubic, new_reno, bbr) and UDP relay mode (native, quic); nil is sing-box's default.
    var congestion: String?
    var udpRelayMode: String?
    /// Shadowsocks plugin (obfs-local, v2ray-plugin) and its options "obfs=http;obfs-host=…".
    var plugin: String?
    var pluginOpts: String?
    /// WireGuard: the interface's own addresses ("10.0.0.2/32"), the peer's key is `publicKey`, the private key `password`.
    var localAddresses: [String] = []
    var preSharedKey: String?
    var reserved: [Int] = []
    var mtu: Int?

    enum ParseError: Error, LocalizedError, Equatable {
        case notSupported(String)
        case bad(String)
        var errorDescription: String? {
            switch self {
            case .notSupported(let s): return s
            case .bad(let s): return s
            }
        }
    }

    /// AEAD and 2022 methods sing-box 1.14 runs (old stream ciphers are insecure and dropped).
    static let ssMethods: Set<String> = [
        "2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305",
        "aes-128-gcm", "aes-192-gcm", "aes-256-gcm", "chacha20-ietf-poly1305", "xchacha20-ietf-poly1305",
    ]
    /// What sing-box 1.14 runs. It refuses "aes-128-ctr" ("unsupported security type"); links with it are read as
    /// "auto": the VMess client picks the cipher and the server follows, so the server works the same.
    static let vmessSecurities: Set<String> = ["auto", "none", "zero", "aes-128-gcm", "chacha20-poly1305"]
    static let schemes: [String: Kind] = [
        "hysteria2": .hysteria2, "hy2": .hysteria2, "trojan": .trojan, "ss": .shadowsocks, "vmess": .vmess,
        "tuic": .tuic, "anytls": .anytls, "hysteria": .hysteria, "wireguard": .wireguard, "wg": .wireguard,
    ]
    static let tuicCongestion: Set<String> = ["cubic", "new_reno", "bbr"]
    static let tuicRelayModes: Set<String> = ["native", "quic"]
    static let ssPlugins: Set<String> = ["obfs-local", "v2ray-plugin"]

    var hostForDisplay: String { host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)" }

    /// "Hysteria2 · UDP", "Trojan · TLS · WS", "Shadowsocks", "VMess · WS · TLS".
    var protocolLine: String {
        var parts = [kind.title]
        switch kind {
        case .hysteria2, .hysteria, .tuic, .wireguard: parts.append("UDP")
        case .shadowsocks: if let plugin { parts.append(plugin == "obfs-local" ? "obfs" : plugin) }
        case .trojan, .vmess, .anytls:
            if security != .none { parts.append(security == .reality ? "Reality" : "TLS") }
            if let t = VLESSLink.transportTitle(transport) { parts.append(t) }
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Parsing

    static func parse(_ raw: String) throws -> ServerLink {
        let (text, fragment) = VLESSLink.clean(raw)
        guard let sep = text.range(of: "://") else { throw ParseError.bad("Это не ссылка на сервер") }
        let scheme = text[..<sep.lowerBound].lowercased()
        let body = String(text[sep.upperBound...])
        guard let kind = schemes[scheme] else { throw ParseError.notSupported(unsupportedText(scheme)) }
        var s: ServerLink
        switch kind {
        case .hysteria2: s = try parseHysteria2(body)
        case .trojan: s = try parseTrojan(body)
        case .shadowsocks: s = try parseShadowsocks(body)
        case .vmess: s = try parseVMess(body)
        case .tuic: s = try parseTUIC(body)
        case .anytls: s = try parseAnyTLS(body)
        case .hysteria: s = try parseHysteria(body)
        case .wireguard: s = try parseWireGuard(body)
        }
        if let fragment { s.name = fragment }
        if s.name.isEmpty { s.name = s.host }
        try s.validate()
        return s
    }

    static func unsupportedText(_ scheme: String) -> String {
        switch scheme {
        case "ssr": return "ShadowsocksR не поддерживается: он устарел и небезопасен"
        default: return "Протокол \(scheme) пока не поддерживается"
        }
    }

    /// The parts of "userinfo@host:port/path?query".
    struct Authority {
        var user: String?
        var host: String
        var ports: String
        var query: [String: String]
    }

    static func splitAuthority(_ body: String) throws -> Authority {
        var rest = Substring(body)
        var queryText = ""
        if let q = rest.firstIndex(of: "?") { queryText = String(rest[rest.index(after: q)...]); rest = rest[..<q] }
        if let slash = rest.firstIndex(of: "/") { rest = rest[..<slash] }
        var user: String?
        if let at = rest.lastIndex(of: "@") {
            let u = String(rest[..<at])
            user = u.removingPercentEncoding ?? u
            rest = rest[rest.index(after: at)...]
        }
        var host: String, ports: String
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            host = String(rest[rest.index(after: rest.startIndex)..<close])
            let after = rest[rest.index(after: close)...]
            guard after.hasPrefix(":") else { throw ParseError.bad("В ссылке нет порта") }
            ports = String(after.dropFirst())
        } else {
            guard let c = rest.lastIndex(of: ":") else { throw ParseError.bad("В ссылке нет порта") }
            host = String(rest[..<c])
            ports = String(rest[rest.index(after: c)...])
        }
        host = VLESSLink.asciiHost(host.removingPercentEncoding ?? host)
        guard !host.isEmpty else { throw ParseError.bad("В ссылке нет адреса сервера") }
        return Authority(user: user, host: host, ports: ports, query: parseQuery(queryText))
    }

    /// Lowercased keys, first value wins, percent-decoded, trimmed; empty values dropped.
    static func parseQuery(_ text: String) -> [String: String] {
        var q: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let k = String(kv[0]).lowercased()
            let raw = kv.count > 1 ? String(kv[1]) : ""
            let v = (raw.removingPercentEncoding ?? raw).trimmingCharacters(in: .whitespaces)
            if q[k] == nil, !v.isEmpty { q[k] = v }
        }
        return q
    }

    static func port(_ s: String) throws -> Int {
        guard let p = Int(s.trimmingCharacters(in: .whitespaces)), (1...65535).contains(p) else { throw ParseError.bad("В ссылке неверный порт") }
        return p
    }

    static func truthy(_ v: String?) -> Bool { ["1", "true", "yes"].contains((v ?? "").lowercased()) }

    /// "443" → (443, []); "443,20000-30000" → (443, ["20000:30000"]); "20000-30000" → (20000, ["20000:30000"]).
    static func parsePorts(_ spec: String) throws -> (Int, [String]) {
        var first: Int?
        var ranges: [String] = []
        for part in spec.split(whereSeparator: { $0 == "," || $0 == ";" }) {
            let bounds = part.split(whereSeparator: { $0 == "-" || $0 == ":" }).map(String.init)
            switch bounds.count {
            case 1:
                let p = try port(bounds[0])
                if first == nil { first = p } else { ranges.append("\(p):\(p)") }
            case 2:
                let a = try port(bounds[0]), b = try port(bounds[1])
                guard a <= b else { throw ParseError.bad("Неверный диапазон портов \(a)-\(b)") }
                if first == nil { first = a }
                ranges.append("\(a):\(b)")
            default: throw ParseError.bad("В ссылке неверный порт")
            }
        }
        guard let first else { throw ParseError.bad("В ссылке нет порта") }
        return (first, ranges)
    }

    static func parseHysteria2(_ body: String) throws -> ServerLink {
        let a = try splitAuthority(body)
        let q = a.query
        var (port, ranges) = try parsePorts(a.ports)
        if let m = q["mport"] {
            let (p0, r) = try parsePorts(m)
            ranges += r.isEmpty ? ["\(p0):\(p0)"] : r
        }
        var s = ServerLink(kind: .hysteria2, host: a.host, port: port, name: "")
        s.password = a.user ?? q["auth"] ?? q["password"] ?? ""
        guard !s.password.isEmpty else { throw ParseError.bad("В ссылке Hysteria2 нет пароля") }
        s.security = .tls
        s.sni = (q["sni"] ?? q["peer"]).map(VLESSLink.asciiHost)
        s.allowInsecure = truthy(q["insecure"]) || truthy(q["allowinsecure"])
        s.alpn = list(q["alpn"])
        if let obfs = q["obfs"], obfs.lowercased() != "none" {
            guard obfs.lowercased() == "salamander" else { throw ParseError.notSupported("Обфускация Hysteria2 «\(obfs)» не поддерживается (есть только salamander)") }
            guard let pw = q["obfs-password"] ?? q["obfs_password"] ?? q["obfspassword"] else { throw ParseError.bad("Для обфускации salamander нужен obfs-password") }
            s.obfsPassword = pw
        }
        var seen = Set<String>()
        s.serverPorts = ranges.filter { seen.insert($0).inserted }
        return s
    }

    static func list(_ v: String?) -> [String] {
        (v ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func parseTrojan(_ body: String) throws -> ServerLink {
        let a = try splitAuthority(body)
        var s = ServerLink(kind: .trojan, host: a.host, port: try port(a.ports), name: "")
        s.password = a.user ?? ""
        guard !s.password.isEmpty else { throw ParseError.bad("В ссылке Trojan нет пароля") }
        try applyStream(&s, a.query, defaultSecurity: "tls")
        return s
    }

    /// security, sni, fp, alpn, reality and transport from share-link parameters (Trojan, VMess).
    static func applyStream(_ s: inout ServerLink, _ q: [String: String], defaultSecurity: String) throws {
        switch (q["security"] ?? defaultSecurity).lowercased() {
        case "none", "": s.security = .none
        case "tls", "xtls": s.security = .tls
        case "reality": s.security = .reality
        case let other: throw VLESSLink.ParseError.unsupportedSecurity(other)
        }
        switch (q["type"] ?? q["net"] ?? "tcp").lowercased() {
        case "tcp", "raw", "none":
            if let h = q["headertype"], h.lowercased() != "none" { throw VLESSLink.ParseError.unsupportedTransport("tcp+\(h)") }
            s.transport = .tcp
        case "ws":
            let (path, early) = VLESSLink.splitEarlyData(q["path"] ?? "/")
            s.transport = .ws(path: path, host: q["host"], earlyData: early)
        case "grpc":
            s.transport = .grpc(service: q["servicename"] ?? q["path"] ?? "")
        case "http", "h2":
            s.transport = .http(path: q["path"] ?? "/", hosts: list(q["host"]))
        case "httpupgrade":
            s.transport = .httpUpgrade(path: q["path"] ?? "/", host: q["host"])
        case let other:
            throw VLESSLink.ParseError.unsupportedTransport(other)
        }
        s.transport = s.transport.normalized
        var fp = q["fp"]?.lowercased()
        if fp == "randomizednoalpn" { fp = "randomized" }
        if let f = fp, !VLESSLink.fingerprints.contains(f) { fp = nil }
        if s.security == .reality, let f = fp, ["android", "360", "qq"].contains(f) { fp = "chrome" }
        s.fingerprint = s.security == .none ? nil : fp
        var sni = q["sni"] ?? q["peer"]
        if sni == nil, s.security == .tls {
            switch s.transport {
            case .ws(_, let h?, _), .httpUpgrade(_, let h?): sni = h
            case .http(_, let hs) where !hs.isEmpty: sni = hs[0]
            default: break
            }
        }
        s.sni = s.security == .none ? nil : sni.map(VLESSLink.asciiHost)
        s.alpn = s.security == .none ? [] : list(q["alpn"])
        s.allowInsecure = s.security == .tls && (truthy(q["allowinsecure"]) || truthy(q["insecure"]))
        if s.security == .reality {
            guard let pbk = q["pbk"].flatMap(VLESSLink.realityKey) else { throw VLESSLink.ParseError.missingRealityKey }
            s.publicKey = pbk
            if let sid = q["sid"] {
                guard VLESSLink.isShortID(sid) else { throw VLESSLink.ParseError.badShortID }
                s.shortID = sid.lowercased()
            }
            guard s.sni != nil else { throw VLESSLink.ParseError.realityNeedsSNI }
            switch s.transport {
            case .ws, .httpUpgrade: throw VLESSLink.ParseError.incompatible("Reality не работает с транспортом WebSocket/HTTPUpgrade")
            default: break
            }
        }
    }

    static func base64(_ s: String) -> String? {
        var b = s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// SIP002 "ss://base64(method:password)@host:port" or "ss://method:password@host:port" (2022 keys),
    /// or the legacy "ss://base64(method:password@host:port)".
    ///
    /// Passwords may hold "/", "?", "+", "=" and even "@" (2022 keys are base64), so the credentials end at the last
    /// "@" that is followed by a real host:port, not at the first "/" or "?".
    static func parseShadowsocks(_ body: String) throws -> ServerLink {
        let q = body.firstIndex(of: "?") ?? body.endIndex
        var head = String(body[..<q])
        while head.hasSuffix("/") { head.removeLast() }
        var user: String
        let a: Authority
        if !head.contains("@"), let decoded = base64(head), let at = decoded.lastIndex(of: "@") {
            // Legacy: the whole thing is base64 (it has no "@", "?" or "#"); any query stays outside it.
            // Decoded text is raw: no percent-decoding, a "%" in the password is a "%".
            user = String(decoded[..<at])
            a = try splitAuthority(String(decoded[decoded.index(after: at)...]) + body[q...])
        } else {
            guard let found = splitAtLastUser(body) else { throw ParseError.bad("Не понял ссылку Shadowsocks") }
            (user, a) = found
        }
        user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { throw ParseError.bad("В ссылке Shadowsocks нет метода и пароля") }
        // Plain "method:password" (allowed for 2022 methods) or base64 of it.
        let cred: String
        if let c = user.firstIndex(of: ":"), ssMethods.contains(user[..<c].lowercased()) { cred = user } else if let d = base64(user) { cred = d } else { cred = user }
        guard let colon = cred.firstIndex(of: ":") else { throw ParseError.bad("В ссылке Shadowsocks нет пароля") }
        var s = ServerLink(kind: .shadowsocks, host: a.host, port: try port(a.ports), name: "")
        s.method = cred[..<colon].lowercased()
        s.password = String(cred[cred.index(after: colon)...])
        guard ssMethods.contains(s.method) else { throw ParseError.notSupported("Шифрование Shadowsocks «\(s.method.prefix(40))» не поддерживается") }
        guard !s.password.isEmpty else { throw ParseError.bad("В ссылке Shadowsocks нет пароля") }
        if let raw = a.query["plugin"] {
            // "obfs-local;obfs=http;obfs-host=…" or "v2ray-plugin;tls;host=…;path=…". sing-box runs both itself.
            // omittingEmptySubsequences: false, so ";" alone still has a first part.
            let parts = raw.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }
            var name = parts[0].lowercased()
            if name == "simple-obfs" || name == "obfs" { name = "obfs-local" }
            if !name.isEmpty, name != "none" {
                guard ssPlugins.contains(name) else { throw ParseError.notSupported("Shadowsocks с плагином «\(parts[0].prefix(40))» не поддерживается") }
                s.plugin = name
                s.pluginOpts = try pluginOptions(name, parts.count > 1 ? parts[1] : "")
            }
        }
        if s.method.hasPrefix("2022-"), !s.method.contains("aes"), s.password.contains(":") {
            throw ParseError.notSupported("Shadowsocks 2022 с несколькими ключами работает только с AES")
        }
        s.password = s.canonical2022Password
        return s
    }

    /// Plugin options without file paths: v2ray-plugin's "cert=<path>" would make root (sing-box) read any file,
    /// or hang on a FIFO while the helper checks the config. "certRaw=<PEM>" carries the certificate inline instead.
    static func safePluginOpts(_ opts: String) -> String {
        opts.split(separator: ";", omittingEmptySubsequences: true)
            .filter { !$0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("cert=") }
            .joined(separator: ";")
    }

    /// 2022 keys rewritten as standard padded base64 (Go refuses "abc===" or URL-safe ones); a part that is not a key
    /// of the right size is kept for `validate()` to report.
    var canonical2022Password: String {
        guard kind == .shadowsocks, method.hasPrefix("2022-") else { return password }
        let size = method == "2022-blake3-aes-128-gcm" ? 16 : 32
        return password.split(separator: ":", omittingEmptySubsequences: false)
            .map { Self.canonicalKey(String($0), bytes: size) ?? String($0) }.joined(separator: ":")
    }

    /// SIP003 options: "key=value" or a bare "flag", split at ";", "\" escapes the next character. Empty pieces
    /// (";;", "=x") are skipped: the options are written out again clean. Nil for a trailing "\".
    static func sip003Args(_ text: String) -> [(key: String, value: String?)]? {
        var out: [(key: String, value: String?)] = []
        var key = "", value: String?, escaped = false
        func flush() {
            if !key.isEmpty { out.append((key, value)) }
            key = ""; value = nil
        }
        for ch in text {
            if escaped {
                if value != nil { value!.append(ch) } else { key.append(ch) }
                escaped = false
                continue
            }
            switch ch {
            case "\\": escaped = true
            case ";": flush()
            case "=" where value == nil: value = ""
            default: if value != nil { value!.append(ch) } else { key.append(ch) }
            }
        }
        guard !escaped else { return nil }
        flush()
        return out
    }

    static func sip003Escape(_ s: String) -> String {
        var o = ""
        for ch in s {
            if ch == "\\" || ch == ";" || ch == "=" { o.append("\\") }
            o.append(ch)
        }
        return o
    }

    /// Plugin options rebuilt from the keys sing-box reads, so whatever passes here also starts there ("unknown obfs
    /// mode", "parse mux value" and the like are caught now). Unknown keys are dropped. Nil when nothing is set.
    static func pluginOptions(_ plugin: String, _ text: String) throws -> String? {
        guard text.count <= 512, let args = sip003Args(text), args.count <= 16 else {
            throw ParseError.bad("Неверные настройки плагина Shadowsocks")
        }
        func value(_ k: String) -> String? { args.first { $0.key.lowercased() == k }.map { $0.value ?? "" } }
        var out: [String] = []
        switch plugin {
        case "obfs-local":
            let mode = (value("obfs") ?? "http").lowercased()
            guard mode == "http" || mode == "tls" else {
                throw ParseError.notSupported("Режим obfs «\(mode.prefix(20))» не поддерживается (есть http и tls)")
            }
            out.append("obfs=" + mode)
            if let h = value("obfs-host"), !h.isEmpty { out.append("obfs-host=" + sip003Escape(h)) }
        case "v2ray-plugin":
            let mode = (value("mode") ?? "websocket").lowercased()
            if mode == "quic" { throw ParseError.notSupported("v2ray-plugin в режиме QUIC не поддерживается (только WebSocket)") }
            guard mode == "websocket" else {
                throw ParseError.notSupported("v2ray-plugin в режиме «\(mode.prefix(20))» не поддерживается (только WebSocket)")
            }
            // A certificate file path on the server's side, or a PEM sing-box may fail to read: neither fits a link.
            if value("cert") != nil || value("certraw") != nil {
                throw ParseError.notSupported("v2ray-plugin со своим сертификатом не поддерживается")
            }
            if value("tls") != nil { out.append("tls") }
            if let h = value("host"), !h.isEmpty { out.append("host=" + sip003Escape(h)) }
            if let p = value("path"), !p.isEmpty { out.append("path=" + sip003Escape(VLESSLink.Transport.cleanPath(p))) }
            if let m = value("mux") {
                guard let n = Int(m), (0...1024).contains(n) else { throw ParseError.bad("Неверные настройки плагина Shadowsocks") }
                out.append("mux=\(n)")
            }
        default:
            throw ParseError.notSupported("Shadowsocks с плагином «\(plugin.prefix(40))» не поддерживается")
        }
        return out.isEmpty ? nil : out.joined(separator: ";")
    }

    /// "userinfo@host:port…" where userinfo may itself hold "/", "?" and "@": the last "@" followed by a real
    /// host:port wins. The user part is percent-decoded.
    static func splitAtLastUser(_ body: String) -> (String, Authority)? {
        var i = body.endIndex
        while let at = body[..<i].lastIndex(of: "@") {
            if let auth = try? splitAuthority(String(body[body.index(after: at)...])), (try? port(auth.ports)) != nil {
                let u = String(body[..<at])
                return (u.removingPercentEncoding ?? u, auth)
            }
            i = at
        }
        return nil
    }

    /// tuic://uuid:password@host:port?congestion_control=bbr&udp_relay_mode=native&alpn=h3&sni=…&allow_insecure=1
    static func parseTUIC(_ body: String) throws -> ServerLink {
        let found = splitAtLastUser(body)
        let userinfo = found?.0
        let a = try found?.1 ?? splitAuthority(body)
        let q = a.query
        var s = ServerLink(kind: .tuic, host: a.host, port: try port(a.ports), name: "")
        let user = userinfo ?? q["uuid"] ?? ""
        if let c = user.firstIndex(of: ":") {
            s.uuid = String(user[..<c]); s.password = String(user[user.index(after: c)...])
        } else {
            s.uuid = user; s.password = q["password"] ?? ""
        }
        s.uuid = s.uuid.trimmingCharacters(in: .whitespaces).lowercased()
        guard UUID(uuidString: s.uuid) != nil else { throw ParseError.bad("В ссылке TUIC нет UUID пользователя") }
        guard !s.password.isEmpty else { throw ParseError.bad("В ссылке TUIC нет пароля") }
        if let cc = (q["congestion_control"] ?? q["congestion-control"] ?? q["congestioncontrol"] ?? q["congestion"])?.lowercased() {
            let c = cc == "newreno" || cc == "new-reno" ? "new_reno" : cc
            guard tuicCongestion.contains(c) else { throw ParseError.notSupported("Управление перегрузкой TUIC «\(cc.prefix(20))» не поддерживается") }
            s.congestion = c
        }
        if let m = (q["udp_relay_mode"] ?? q["udp-relay-mode"] ?? q["udprelaymode"])?.lowercased() {
            guard tuicRelayModes.contains(m) else { throw ParseError.notSupported("Режим UDP TUIC «\(m.prefix(20))» не поддерживается") }
            s.udpRelayMode = m
        }
        s.security = .tls
        s.sni = (q["sni"] ?? q["peer"]).map(VLESSLink.asciiHost)
        s.alpn = list(q["alpn"])
        s.allowInsecure = truthy(q["allow_insecure"]) || truthy(q["allowinsecure"]) || truthy(q["insecure"])
        return s
    }

    /// anytls://password@host:port?sni=…&insecure=1&fp=chrome (TLS or Reality, no transports).
    static func parseAnyTLS(_ body: String) throws -> ServerLink {
        guard let found = splitAtLastUser(body) else { throw ParseError.bad("В ссылке AnyTLS нет пароля") }
        let (user, a) = found
        var s = ServerLink(kind: .anytls, host: a.host, port: try port(a.ports), name: "")
        s.password = user
        guard !s.password.isEmpty else { throw ParseError.bad("В ссылке AnyTLS нет пароля") }
        var q = a.query
        q["type"] = nil; q["net"] = nil
        try applyStream(&s, q, defaultSecurity: "tls")
        guard s.security != .none else { throw ParseError.notSupported("AnyTLS работает только с TLS") }
        return s
    }

    /// Hysteria v1: hysteria://host:port?protocol=udp&auth=…&peer=…&insecure=1&upmbps=50&downmbps=100&alpn=…&obfsParam=…
    static func parseHysteria(_ body: String) throws -> ServerLink {
        let a = try splitAuthority(body)
        let q = a.query
        if let proto = q["protocol"]?.lowercased(), proto != "udp" {
            throw ParseError.notSupported("Hysteria в режиме «\(proto.prefix(20))» не поддерживается (только UDP)")
        }
        var (port, ranges) = try parsePorts(a.ports)
        if let m = q["mport"] {
            let (p0, r) = try parsePorts(m)
            ranges += r.isEmpty ? ["\(p0):\(p0)"] : r
        }
        var s = ServerLink(kind: .hysteria, host: a.host, port: port, name: "")
        s.password = a.user ?? q["auth"] ?? q["auth_str"] ?? q["authstr"] ?? ""
        s.security = .tls
        s.sni = (q["peer"] ?? q["sni"]).map(VLESSLink.asciiHost)
        s.allowInsecure = truthy(q["insecure"]) || truthy(q["allowinsecure"])
        s.alpn = list(q["alpn"])
        // "upmbps=100", "up=100 Mbps": the leading number.
        func mbps(_ v: String?) -> Int? { v.flatMap { Int($0.prefix { $0.isNumber }) }.flatMap { $0 > 0 ? $0 : nil } }
        s.upMbps = min(mbps(q["upmbps"] ?? q["up"]) ?? 50, 100_000)
        s.downMbps = min(mbps(q["downmbps"] ?? q["down"]) ?? 100, 100_000)
        // obfs=xplus&obfsParam=key (v2rayN), or obfs=key.
        if let o = q["obfsparam"] ?? q["obfs-password"] ?? q["obfs_password"] { s.obfsPassword = o }
        else if let o = q["obfs"], !["xplus", "none"].contains(o.lowercased()) { s.obfsPassword = o }
        var seen = Set<String>()
        s.serverPorts = ranges.filter { seen.insert($0).inserted }
        return s
    }

    /// wireguard://privateKey@host:port?publickey=…&address=10.0.0.2/32,fd00::2/128&presharedkey=…&reserved=1,2,3&mtu=1420
    static func parseWireGuard(_ body: String) throws -> ServerLink {
        let found = splitAtLastUser(body)
        let userinfo = found?.0
        let a = try found?.1 ?? splitAuthority(body)
        let q = a.query
        var s = ServerLink(kind: .wireguard, host: a.host, port: try port(a.ports), name: "")
        guard let priv = canonicalKey(userinfo ?? q["privatekey"] ?? q["private_key"] ?? q["secretkey"] ?? "", bytes: 32) else {
            throw ParseError.bad("В ссылке WireGuard нет закрытого ключа (base64 из 32 байт)")
        }
        s.password = priv
        guard let pk = (q["publickey"] ?? q["public_key"] ?? q["peer_public_key"] ?? q["pbk"]).flatMap({ canonicalKey($0, bytes: 32) }) else {
            throw ParseError.bad("В ссылке WireGuard нет открытого ключа сервера (publickey)")
        }
        s.publicKey = pk
        if let raw = q["presharedkey"] ?? q["pre_shared_key"] ?? q["psk"] {
            guard let psk = canonicalKey(raw, bytes: 32) else { throw ParseError.bad("Неверный presharedkey WireGuard") }
            s.preSharedKey = psk
        }
        let addresses = list((q["address"] ?? q["ip"] ?? q["local_address"] ?? q["localaddress"])?.replacingOccurrences(of: ";", with: ","))
        guard !addresses.isEmpty else { throw ParseError.bad("В ссылке WireGuard нет адреса интерфейса (address)") }
        s.localAddresses = try addresses.map(cidr)
        if let r = q["reserved"] {
            let parts = r.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 3, parts.allSatisfy({ $0.map { (0...255).contains($0) } ?? false }) { s.reserved = parts.compactMap { $0 } }
            else if let d = Data(base64Encoded: r), d.count == 3 { s.reserved = d.map(Int.init) }
            else { throw ParseError.bad("Неверный reserved WireGuard") }
        }
        if let m = q["mtu"] {
            guard let v = Int(m), (576...9200).contains(v) else { throw ParseError.bad("Неверный MTU WireGuard") }
            s.mtu = v
        }
        return s
    }

    /// A canonical 32-byte key, the only form sing-box (Go's strict StdEncoding) decodes.
    static func decoded32(_ key: String) -> Bool { canonicalKey(key, bytes: 32) == key }

    /// A key of `bytes` bytes as standard padded base64, the form Go decodes. Accepts the URL-safe alphabet, missing
    /// or extra padding and surrounding spaces, which Foundation or other clients let through. Nil for anything else.
    static func canonicalKey(_ raw: String, bytes: Int) -> String? {
        var b = raw.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.hasSuffix("=") { b.removeLast() }
        guard b.count <= 64, b.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "/") }) else { return nil }
        while b.count % 4 != 0 { b += "=" }
        guard let d = Data(base64Encoded: b), d.count == bytes else { return nil }
        return d.base64EncodedString()
    }

    /// "10.0.0.2" → "10.0.0.2/32", "fd00::2" → "fd00::2/128"; a given prefix is kept and checked. The address is
    /// rewritten in canonical form ("FD00:0::2" → "fd00::2"): Go refuses "01.2.3.4" and the like.
    static func cidr(_ a: String) throws -> String {
        let bad = ParseError.bad("Неверный адрес WireGuard «\(a.prefix(50))»")
        let parts = a.trimmingCharacters(in: .whitespaces)
            .split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard let ip = parts.first.flatMap(canonicalIP) else { throw bad }
        let maxPrefix = ip.contains(":") ? 128 : 32
        if parts.count == 2 {
            guard (1...3).contains(parts[1].count), parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
                  let p = Int(parts[1]), (0...maxPrefix).contains(p) else { throw bad }
            return "\(ip)/\(p)"
        }
        return "\(ip)/\(maxPrefix)"
    }

    /// An IPv4 or IPv6 address as inet_ntop (and Go) writes it; nil when it is not one.
    static func canonicalIP(_ s: String) -> String? {
        guard !s.isEmpty, s.count <= 45, s.allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == ":" || $0 == ".") }) else { return nil }
        let family = s.contains(":") ? AF_INET6 : AF_INET
        var buf = [UInt8](repeating: 0, count: 16)
        guard inet_pton(family, s, &buf) == 1 else { return nil }
        var out = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN) + 1)
        guard inet_ntop(family, buf, &out, socklen_t(out.count)) != nil else { return nil }
        return String(cString: out).lowercased()
    }

    /// v2rayN form: "vmess://" + base64 of a JSON object.
    static func parseVMess(_ body: String) throws -> ServerLink {
        let b64 = body.split(separator: "?").first.map(String.init) ?? body
        guard let json = base64(b64), let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.bad("Не понял ссылку VMess: ожидается формат v2rayN (base64 JSON)")
        }
        func str(_ k: String) -> String? {
            if let v = o[k] as? String { let t = v.trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : t }
            if let v = o[k] as? NSNumber { return v.stringValue }
            return nil
        }
        guard let host = str("add") else { throw ParseError.bad("В ссылке VMess нет адреса сервера") }
        var s = ServerLink(kind: .vmess, host: VLESSLink.asciiHost(host), port: try port(str("port") ?? ""), name: str("ps") ?? "")
        guard let id = str("id") else { throw ParseError.bad("В ссылке VMess нет идентификатора пользователя") }
        s.uuid = UUID(uuidString: id) != nil ? id.lowercased() : id
        s.alterID = Int(str("aid") ?? "0") ?? 0
        s.method = (str("scy") ?? "auto").lowercased()
        if s.method == "aes-128-ctr" { s.method = "auto" }
        guard vmessSecurities.contains(s.method) else { throw ParseError.notSupported("Шифрование VMess «\(s.method.prefix(30))» не поддерживается") }
        var q: [String: String] = [:]
        q["type"] = str("net") ?? "tcp"
        if (str("net") ?? "tcp").lowercased() == "tcp", let t = str("type") { q["headertype"] = t }
        if let v = str("host") { q["host"] = v }
        if let v = str("path") {
            q["path"] = v
            if (str("net") ?? "").lowercased() == "grpc" { q["servicename"] = v }
        }
        if let v = str("sni") { q["sni"] = v }
        if let v = str("alpn") { q["alpn"] = v }
        if let v = str("fp") { q["fp"] = v }
        if let v = str("pbk") { q["pbk"] = v }
        if let v = str("sid") { q["sid"] = v }
        if let v = str("allowInsecure") ?? str("insecure") ?? str("skip-cert-verify") { q["allowinsecure"] = v }
        q["security"] = str("tls") ?? "none"
        try applyStream(&s, q, defaultSecurity: "none")
        return s
    }

    // MARK: Validation (app and root)

    /// Root runs this on every plan: lengths, no control characters, sane ports, whitelisted methods and transports.
    func validate() throws {
        func text(_ v: String?, _ what: String, max: Int = 512, allowEmpty: Bool = true) throws {
            guard let v else { return }
            if !allowEmpty && v.isEmpty { throw ParseError.bad("Пустое поле: \(what)") }
            guard v.count <= max, v.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
                throw ParseError.bad("Недопустимое значение: \(what)")
            }
        }
        try text(host, "адрес", max: 253, allowEmpty: false)
        guard !host.contains(" "), !host.contains("/") else { throw ParseError.bad("Недопустимое значение: адрес") }
        guard (1...65535).contains(port) else { throw ParseError.bad("Неверный порт") }
        try text(name, "название", max: 200)
        try text(sni, "SNI", max: 253)
        try text(fingerprint, "отпечаток", max: 32)
        try text(publicKey, "ключ Reality", max: 128)
        try text(shortID, "short id", max: 16)
        try text(obfsPassword, "пароль обфускации", max: 256)
        try text(plugin, "плагин", max: 32)
        try text(pluginOpts, "настройки плагина", max: 512)
        try text(congestion, "congestion control", max: 16)
        try text(udpRelayMode, "UDP relay mode", max: 16)
        try text(preSharedKey, "presharedkey", max: 64)
        guard alpn.count <= 8 else { throw ParseError.bad("Слишком много ALPN") }
        for a in alpn { try text(a, "ALPN", max: 32) }
        if let f = fingerprint, !VLESSLink.fingerprints.contains(f) { throw ParseError.bad("Неизвестный отпечаток TLS") }
        switch transport {
        case .tcp: break
        case .ws(let p, let h, let e):
            try text(p, "путь"); try text(h, "host", max: 253)
            if let e, !(0...65536).contains(e) { throw ParseError.bad("Неверный early data") }
        case .grpc(let svc): try text(svc, "serviceName", max: 256)
        case .http(let p, let hs): try text(p, "путь"); guard hs.count <= 16 else { throw ParseError.bad("Слишком много host") }; for h in hs { try text(h, "host", max: 253) }
        case .httpUpgrade(let p, let h): try text(p, "путь"); try text(h, "host", max: 253)
        }
        guard transport.isNormalized else { throw ParseError.bad("Недопустимое значение: путь") }
        if security == .reality {
            guard let pbk = publicKey, VLESSLink.isRealityKey(pbk), sni != nil else { throw ParseError.bad("Неполные настройки Reality") }
            if let s = shortID, !VLESSLink.isShortID(s) { throw ParseError.bad("Неверный short id") }
        }
        switch kind {
        case .hysteria2:
            try text(password, "пароль", max: 256, allowEmpty: false)
            guard security == .tls, case .tcp = transport else { throw ParseError.bad("Hysteria2 работает только с TLS") }
            guard serverPorts.count <= 16, serverPorts.allSatisfy(Self.validRange) else { throw ParseError.bad("Неверные порты Hysteria2") }
        case .trojan:
            try text(password, "пароль", max: 256, allowEmpty: false)
        case .shadowsocks:
            try text(password, "пароль", max: 256, allowEmpty: false)
            guard Self.ssMethods.contains(method) else { throw ParseError.bad("Шифрование Shadowsocks не поддерживается") }
            if method.hasPrefix("2022-") {
                // 2022 keys are base64 of 16 (aes-128) or 32 bytes; "iPSK:uPSK" chains several. sing-box refuses others at start.
                let size = method == "2022-blake3-aes-128-gcm" ? 16 : 32
                let parts = password.split(separator: ":", omittingEmptySubsequences: false)
                guard parts.count <= 8, parts.allSatisfy({ Self.canonicalKey(String($0), bytes: size) == String($0) }) else {
                    throw ParseError.bad("Ключ Shadowsocks 2022 должен быть base64 из \(size) байт")
                }
                // sing-box: "Shadowsocks 2022 EIH support only available in AES ciphers".
                guard parts.count == 1 || method.contains("aes") else { throw ParseError.bad("Shadowsocks 2022 с несколькими ключами работает только с AES") }
            }
            guard security == .none, case .tcp = transport else { throw ParseError.bad("Shadowsocks без TLS и транспортов") }
            // Only options in the form the parser writes: sing-box refuses an unknown obfs mode, a bad mux and so on.
            if let plugin, (try? Self.pluginOptions(plugin, pluginOpts ?? "")) != pluginOpts {
                throw ParseError.bad("Неверные настройки плагина Shadowsocks")
            }
        case .vmess:
            try text(uuid, "идентификатор", max: 128, allowEmpty: false)
            guard Self.vmessSecurities.contains(method) else { throw ParseError.bad("Шифрование VMess не поддерживается") }
            guard (0...65535).contains(alterID) else { throw ParseError.bad("Неверный alterId") }
        case .tuic:
            guard UUID(uuidString: uuid) != nil else { throw ParseError.bad("Неверный UUID TUIC") }
            try text(password, "пароль", max: 256, allowEmpty: false)
            guard security == .tls, case .tcp = transport else { throw ParseError.bad("TUIC работает только с TLS") }
            if let c = congestion, !Self.tuicCongestion.contains(c) { throw ParseError.bad("Неверный congestion control TUIC") }
            if let m = udpRelayMode, !Self.tuicRelayModes.contains(m) { throw ParseError.bad("Неверный режим UDP TUIC") }
        case .anytls:
            try text(password, "пароль", max: 256, allowEmpty: false)
            guard security != .none, case .tcp = transport else { throw ParseError.bad("AnyTLS работает только с TLS и без транспортов") }
        case .hysteria:
            try text(password, "пароль", max: 256)
            guard security == .tls, case .tcp = transport else { throw ParseError.bad("Hysteria работает только с TLS") }
            guard serverPorts.count <= 16, serverPorts.allSatisfy(Self.validRange) else { throw ParseError.bad("Неверные порты Hysteria") }
            guard (1...100_000).contains(upMbps), (1...100_000).contains(downMbps) else { throw ParseError.bad("Неверная скорость Hysteria") }
        case .wireguard:
            guard Self.decoded32(password), let pk = publicKey, Self.decoded32(pk) else { throw ParseError.bad("Неверные ключи WireGuard") }
            if let psk = preSharedKey, !Self.decoded32(psk) { throw ParseError.bad("Неверный presharedkey WireGuard") }
            guard (1...8).contains(localAddresses.count), localAddresses.allSatisfy({ (try? Self.cidr($0)) == $0 }) else {
                throw ParseError.bad("Неверные адреса WireGuard")
            }
            guard reserved.isEmpty || (reserved.count == 3 && reserved.allSatisfy { (0...255).contains($0) }) else { throw ParseError.bad("Неверный reserved WireGuard") }
            if let mtu, !(576...9200).contains(mtu) { throw ParseError.bad("Неверный MTU WireGuard") }
            guard security == .none, case .tcp = transport else { throw ParseError.bad("WireGuard без TLS и транспортов") }
        }
        let hy = kind == .hysteria2 || kind == .hysteria
        if !hy && (!serverPorts.isEmpty || obfsPassword != nil) { throw ParseError.bad("Лишние поля у сервера") }
        if kind != .hysteria && (upMbps != 0 || downMbps != 0) { throw ParseError.bad("Лишние поля у сервера") }
        if kind != .tuic && (congestion != nil || udpRelayMode != nil) { throw ParseError.bad("Лишние поля у сервера") }
        if kind != .shadowsocks && (plugin != nil || pluginOpts != nil) { throw ParseError.bad("Лишние поля у сервера") }
        if let plugin, !Self.ssPlugins.contains(plugin) { throw ParseError.bad("Плагин Shadowsocks не поддерживается") }
        if kind != .wireguard && (!localAddresses.isEmpty || preSharedKey != nil || !reserved.isEmpty || mtu != nil) {
            throw ParseError.bad("Лишние поля у сервера")
        }
    }

    static func validRange(_ r: String) -> Bool {
        let p = r.split(separator: ":", omittingEmptySubsequences: false)
        guard p.count == 2, let a = Int(p[0]), let b = Int(p[1]) else { return false }
        return (1...65535).contains(a) && (1...65535).contains(b) && a <= b
    }

    /// Exact key: same protocol, address, credentials and transport (the panel may rename it). Stored hashes are
    /// hashes of it, so it must not change; see `identityKey` for the part that survives rotation.
    var key: String {
        [kind.rawValue, host, String(port), password, uuid, method, sni ?? "", publicKey ?? "", shortID ?? "",
         Subscription.transportKey(transport), serverPorts.joined(separator: ","), obfsPassword ?? "",
         plugin ?? "", pluginOpts ?? "", localAddresses.joined(separator: ",")].joined(separator: "|")
    }

    /// Protocol, credentials, port and transport kind/path: not the address, SNI, short id, Reality key or port
    /// ranges, which panels may change between fetches. Never used alone (see `Subscription.matchIndex`).
    var identityKey: String {
        let credentials: [String]
        switch kind {
        case .shadowsocks: credentials = [method, password, plugin ?? ""]
        case .vmess: credentials = [uuid]
        case .tuic: credentials = [uuid, password]
        default: credentials = [password]   // WireGuard: the private key
        }
        return ([kind.rawValue] + credentials + [String(port), Subscription.transportKey(transport)]).joined(separator: "|")
    }
}

extension ServerLink {
    /// Lenient: fields added later default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        host = try c.decode(String.self, forKey: .host)
        port = try c.decode(Int.self, forKey: .port)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? host
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        uuid = try c.decodeIfPresent(String.self, forKey: .uuid) ?? ""
        alterID = try c.decodeIfPresent(Int.self, forKey: .alterID) ?? 0
        method = try c.decodeIfPresent(String.self, forKey: .method) ?? ""
        security = try c.decodeIfPresent(VLESSLink.Security.self, forKey: .security) ?? .none
        sni = try c.decodeIfPresent(String.self, forKey: .sni)
        alpn = try c.decodeIfPresent([String].self, forKey: .alpn) ?? []
        fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint)
        allowInsecure = try c.decodeIfPresent(Bool.self, forKey: .allowInsecure) ?? false
        publicKey = try c.decodeIfPresent(String.self, forKey: .publicKey)
        shortID = try c.decodeIfPresent(String.self, forKey: .shortID)
        transport = try c.decodeIfPresent(VLESSLink.Transport.self, forKey: .transport) ?? .tcp
        serverPorts = try c.decodeIfPresent([String].self, forKey: .serverPorts) ?? []
        obfsPassword = try c.decodeIfPresent(String.self, forKey: .obfsPassword)
        upMbps = try c.decodeIfPresent(Int.self, forKey: .upMbps) ?? 0
        downMbps = try c.decodeIfPresent(Int.self, forKey: .downMbps) ?? 0
        congestion = try c.decodeIfPresent(String.self, forKey: .congestion)
        udpRelayMode = try c.decodeIfPresent(String.self, forKey: .udpRelayMode)
        plugin = try c.decodeIfPresent(String.self, forKey: .plugin)
        pluginOpts = try c.decodeIfPresent(String.self, forKey: .pluginOpts)
        localAddresses = try c.decodeIfPresent([String].self, forKey: .localAddresses) ?? []
        preSharedKey = try c.decodeIfPresent(String.self, forKey: .preSharedKey)
        reserved = try c.decodeIfPresent([Int].self, forKey: .reserved) ?? []
        mtu = try c.decodeIfPresent(Int.self, forKey: .mtu)
        normalizeStored()
    }

    /// Values older builds saved in forms sing-box refuses are rewritten the way the parser now writes them, so a
    /// saved plan applies again. What cannot be fixed is left for `validate()` to report.
    mutating func normalizeStored() {
        if security == .reality, let k = publicKey, let fixed = VLESSLink.realityKey(k) { publicKey = fixed }
        shortID = shortID?.lowercased()
        if kind == .vmess && method == "aes-128-ctr" { method = "auto" }
        if kind == .wireguard {
            if let fixed = try? localAddresses.map(Self.cidr) { localAddresses = fixed }
            if let k = Self.canonicalKey(password, bytes: 32) { password = k }
            if let k = publicKey.flatMap({ Self.canonicalKey($0, bytes: 32) }) { publicKey = k }
            if let k = preSharedKey.flatMap({ Self.canonicalKey($0, bytes: 32) }) { preSharedKey = k }
        }
        password = canonical2022Password
        if kind == .shadowsocks, let p = plugin, let opts = try? Self.pluginOptions(p, pluginOpts ?? "") { pluginOpts = opts }
        transport = transport.normalized
    }
}

extension VLESSLink {
    static func transportTitle(_ t: Transport) -> String? {
        switch t {
        case .tcp: return nil
        case .ws: return "WS"
        case .grpc: return "gRPC"
        case .http: return "HTTP/2"
        case .httpUpgrade: return "HTTPUpgrade"
        }
    }

    /// "VLESS · Reality", "VLESS · TLS · WS".
    var protocolLine: String {
        var parts = ["VLESS"]
        if security != .none { parts.append(security == .reality ? "Reality" : "TLS") }
        if let t = VLESSLink.transportTitle(transport) { parts.append(t) }
        return parts.joined(separator: " · ")
    }

    /// Root-side checks for strings that go into the config.
    func validate() throws {
        func ok(_ v: String?, max: Int = 512) -> Bool {
            guard let v else { return true }
            return v.count <= max && v.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
        }
        var fields: [String?] = [uuid, sni, fingerprint, publicKey, shortID, flow]
        switch transport {
        case .tcp: break
        case .ws(let p, let h, _): fields += [p, h]
        case .grpc(let s): fields.append(s)
        case .http(let p, let hs): fields.append(p); fields += hs.map(Optional.some)
        case .httpUpgrade(let p, let h): fields += [p, h]
        }
        fields += alpn.map(Optional.some)
        guard ok(host, max: 253), !host.isEmpty, !host.contains(" "), (1...65535).contains(port), alpn.count <= 8,
              fields.allSatisfy({ ok($0) }) else { throw ParseError.incompatible("Недопустимые данные в ссылке VLESS") }
        // What sing-box itself refuses at start (one such exit would stop the whole plan).
        var engineOK = !uuid.isEmpty
        if let f = fingerprint, !Self.fingerprints.contains(f) { engineOK = false }
        if let f = flow, f != "xtls-rprx-vision" || security == .none { engineOK = false }
        if !transport.isNormalized { engineOK = false }
        if security == .reality {
            if !(publicKey.map(Self.isRealityKey) ?? false) || sni == nil { engineOK = false }
            if let s = shortID, !Self.isShortID(s) { engineOK = false }
        }
        guard engineOK else { throw ParseError.incompatible("Недопустимые данные в ссылке VLESS") }
    }
}

/// Any server an exit can use: VLESS or one of the other protocols.
enum ShareLink: Hashable {
    case vless(VLESSLink)
    case server(ServerLink)

    /// Picks the parser by scheme.
    static func parse(_ raw: String) throws -> ShareLink {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.hasPrefix("vless://") { return .vless(try VLESSLink.parse(raw)) }
        if let r = t.range(of: "://") {
            let scheme = String(t[..<r.lowerBound])
            if ServerLink.schemes[scheme] != nil { return .server(try ServerLink.parse(raw)) }
            if scheme == "http" || scheme == "https" {
                throw ServerLink.ParseError.bad("Это ссылка на подписку или сайт, а не на сервер")
            }
            throw ServerLink.ParseError.notSupported(ServerLink.unsupportedText(scheme))
        }
        throw ServerLink.ParseError.bad("Это не ссылка на сервер: нужна vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess:// или wireguard://")
    }

    var name: String {
        switch self { case .vless(let l): return l.name; case .server(let s): return s.name }
    }
    var host: String {
        switch self { case .vless(let l): return l.host; case .server(let s): return s.host }
    }
    var port: Int {
        switch self { case .vless(let l): return l.port; case .server(let s): return s.port }
    }
    var hostForDisplay: String {
        switch self { case .vless(let l): return l.hostForDisplay; case .server(let s): return s.hostForDisplay }
    }
    var protocolLine: String {
        switch self { case .vless(let l): return l.protocolLine; case .server(let s): return s.protocolLine }
    }
    /// UDP only (Hysteria, TUIC, WireGuard): a TCP ping says nothing about it.
    var isUDP: Bool { if case .server(let s) = self { return s.kind.isUDP }; return false }
    var key: String {
        switch self { case .vless(let l): return Subscription.serverKey(l); case .server(let s): return s.key }
    }
    /// The VLESS key from before transport was part of it (stored hashes); other protocols never had one.
    var legacyKey: String {
        switch self { case .vless(let l): return Subscription.legacyServerKey(l); case .server(let s): return s.key }
    }

    /// Protocol, credentials, port and transport kind/path; see the note above `Subscription.serverKey`.
    var identityKey: String {
        switch self { case .vless(let l): return Subscription.identityKey(l); case .server(let s): return s.identityKey }
    }

    /// The same server from a newer listing, though its address, SNI, short id or Reality key may have changed:
    /// same identity and name, or (as before) same name and address.
    func isSameServer(as other: ShareLink) -> Bool {
        (identityKey == other.identityKey && name == other.name) || (name == other.name && host == other.host)
    }

    /// Exact keys this server may have been stored under: the current one, the pre-transport VLESS one, and the
    /// forms older builds saved before Reality keys and VMess ciphers were normalised ("=" padding, "+/",
    /// "aes-128-ctr"). For lookups of stored listings (`SubscriptionInfo.servers`, `retired`).
    var keyHashes: [String] {
        var keys = [key, legacyKey]
        switch self {
        case .vless(var l):
            if let k = l.publicKey {
                for old in Self.oldRealityForms(k) { l.publicKey = old; keys.append(Subscription.serverKey(l)) }
            }
        case .server(var s):
            if let k = s.publicKey, s.security == .reality {
                for old in Self.oldRealityForms(k) { s.publicKey = old; keys.append(s.key) }
                s.publicKey = k
            }
            if s.kind == .vmess && s.method == "auto" { s.method = "aes-128-ctr"; keys.append(s.key) }
        }
        var seen = Set<String>()
        return keys.map(Subscription.sha256Hex).filter { seen.insert($0).inserted }
    }

    /// Hashes that mark this server as deleted by the user. Store all of them on delete and test any of them on
    /// refresh (and remove all of them when the user adds it back): the identity-and-name one keeps it deleted when
    /// the panel rotates its address, SNI or short id; the exact ones match what older builds stored.
    var ignoreHashes: [String] {
        keyHashes + [Subscription.sha256Hex("identity|" + identityKey + "|name|" + name)]
    }

    /// "AAEC…Hh8" as other clients write it: padded, standard alphabet with and without padding.
    static func oldRealityForms(_ k: String) -> [String] {
        let std = k.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return [k + "=", std, std + "="].filter { $0 != k }
    }
    func validate() throws {
        switch self { case .vless(let l): try l.validate(); case .server(let s): try s.validate() }
    }
}
