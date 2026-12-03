import Foundation
import CryptoKit

/// Reads what a subscription URL returns: a list of share links (plain or base64), or Xray JSON configs
/// (what panels send to Happ). Only VLESS servers sing-box can run are kept.
enum Subscription {
    struct Result {
        var links: [VLESSLink] = []
        /// Entries that looked like servers but could not be used, with the reason.
        var skipped: [String] = []
        /// Text the panel sends as fake servers (0.0.0.0:1), e.g. "Включите отправку HWID".
        var notices: [String] = []
        /// The body is something else entirely (a web page, a Clash config): what to tell the user.
        var problem: String?
    }

    static let htmlProblem = "Вместо подписки пришла веб-страница. Скопируйте саму ссылку на подписку (её дают в боте или в личном кабинете кнопкой «Скопировать ссылку»), а не адрес страницы."
    static let clashProblem = "Подписка пришла в формате Clash (YAML), его Lanes не читает. Возьмите ссылку для Happ или v2rayN: она даёт обычный список vless:// ссылок."

    /// Panels put messages to the user in fake servers pointing nowhere.
    static func isPlaceholder(_ l: VLESSLink) -> Bool {
        ["0.0.0.0", "127.0.0.1", "::", "localhost"].contains(l.host) || l.port <= 1
    }

    private static func keep(_ l: VLESSLink, in r: inout Result) {
        if isPlaceholder(l) { r.notices.append(l.name) } else { r.links.append(l) }
    }

    static func parse(_ data: Data) -> Result {
        let text = stripBOM(String(decoding: data, as: UTF8.self)).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") || text.hasPrefix("["), let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) {
            return parseXray(json)
        }
        var r: Result
        if let decoded = decodeBase64(text), decoded.contains("://") { r = parseLines(stripBOM(decoded)) } else { r = parseLines(text) }
        if r.links.isEmpty { r.problem = bodyProblem(text) }
        return r
    }

    static func stripBOM(_ s: String) -> String {
        s.unicodeScalars.first == "\u{FEFF}" ? String(s.unicodeScalars.dropFirst()) : s
    }

    /// Recognises bodies that are not a subscription at all.
    static func bodyProblem(_ text: String) -> String? {
        let head = text.prefix(1024).lowercased()
        if head.hasPrefix("<!doctype html") || head.hasPrefix("<html") || (head.hasPrefix("<") && (head.contains("<head") || head.contains("<body"))) {
            return htmlProblem
        }
        let keys = text.prefix(200_000).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if keys.contains(where: { $0.hasPrefix("proxies:") || $0.hasPrefix("proxy-groups:") || $0.hasPrefix("mixed-port:") }) {
            return clashProblem
        }
        return nil
    }

    static func parseLines(_ text: String) -> Result {
        var r = Result()
        for line in text.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            guard let scheme = l.range(of: "://").map({ l[..<$0.lowerBound].lowercased() }) else { continue }
            if scheme == "vless" {
                do { keep(try VLESSLink.parse(l), in: &r) }
                catch { r.skipped.append(nameFromFragment(l) + ": " + ((error as? LocalizedError)?.errorDescription ?? "ошибка")) }
            } else if ["vmess", "trojan", "ss", "hysteria2", "hy2", "tuic"].contains(scheme) {
                r.skipped.append(nameFromFragment(l) + ": протокол \(scheme) пока не поддерживается")
            }
        }
        return r
    }

    private static func nameFromFragment(_ l: String) -> String {
        guard let h = l.firstIndex(of: "#") else { return "сервер" }
        let f = String(l[l.index(after: h)...])
        return f.removingPercentEncoding ?? f
    }

    static func decodeBase64(_ text: String) -> String? {
        var b = text.components(separatedBy: .whitespacesAndNewlines).joined()
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard !b.isEmpty, b.allSatisfy({ $0.isLetter || $0.isNumber || "+/=".contains($0) }) else { return nil }
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b).map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: Xray JSON

    static func parseXray(_ json: Any) -> Result {
        var r = Result()
        let configs: [[String: Any]] = (json as? [[String: Any]]) ?? ((json as? [String: Any]).map { [$0] } ?? [])
        for config in configs {
            let name = (config["remarks"] as? String) ?? "сервер"
            let outbounds = config["outbounds"] as? [[String: Any]] ?? []
            // The first VLESS outbound is the server; chains (dialerProxy) are not supported.
            guard let ob = outbounds.first(where: { ($0["protocol"] as? String)?.lowercased() == "vless" }) else {
                if let p = outbounds.first?["protocol"] as? String, !["freedom", "blackhole", "dns"].contains(p) {
                    r.skipped.append("\(name): протокол \(p) пока не поддерживается")
                }
                continue
            }
            // A chain (this server reached through another outbound) would run as a plain direct exit: skip it.
            let sockopt = (ob["streamSettings"] as? [String: Any])?["sockopt"] as? [String: Any]
            if (sockopt?["dialerProxy"] as? String).map({ !$0.isEmpty }) == true || ob["proxySettings"] != nil {
                r.skipped.append("\(name): цепочка через другой сервер (dialerProxy) не поддерживается")
                continue
            }
            do { keep(try VLESSLink.parse(shareLink(from: ob, name: name)), in: &r) }
            catch { r.skipped.append("\(name): " + ((error as? LocalizedError)?.errorDescription ?? "ошибка")) }
        }
        return r
    }

    /// Rebuilds the vless:// link an Xray outbound stands for, so it goes through the same checks as a pasted link.
    static func shareLink(from ob: [String: Any], name: String) throws -> String {
        let settings = ob["settings"] as? [String: Any] ?? [:]
        var server = settings
        var user: [String: Any] = settings
        if let vnext = (settings["vnext"] as? [[String: Any]])?.first {
            server = vnext
            user = (vnext["users"] as? [[String: Any]])?.first ?? [:]
        }
        guard let address = server["address"] as? String, !address.isEmpty else { throw VLESSLink.ParseError.noHost }
        guard let port = (server["port"] as? Int) ?? (server["port"] as? String).flatMap(Int.init) else { throw VLESSLink.ParseError.badPort }
        guard let id = user["id"] as? String, !id.isEmpty else { throw VLESSLink.ParseError.badUUID }

        let stream = ob["streamSettings"] as? [String: Any] ?? [:]
        let network = (stream["network"] as? String ?? "tcp").lowercased()
        let security = (stream["security"] as? String ?? "none").lowercased()
        var q: [(String, String)] = [("type", network == "raw" ? "tcp" : network), ("security", security)]
        if let enc = user["encryption"] as? String { q.append(("encryption", enc)) }
        if let flow = user["flow"] as? String, !flow.isEmpty { q.append(("flow", flow)) }

        if security == "reality", let rs = stream["realitySettings"] as? [String: Any] {
            if let v = rs["serverName"] as? String { q.append(("sni", v)) }
            if let v = rs["publicKey"] as? String ?? rs["password"] as? String { q.append(("pbk", v)) }
            if let v = rs["shortId"] as? String, !v.isEmpty { q.append(("sid", v)) }
            if let v = rs["fingerprint"] as? String { q.append(("fp", v)) }
        } else if security == "tls", let ts = stream["tlsSettings"] as? [String: Any] {
            if let v = ts["serverName"] as? String { q.append(("sni", v)) }
            if let v = ts["fingerprint"] as? String { q.append(("fp", v)) }
            if let v = ts["alpn"] as? [String], !v.isEmpty { q.append(("alpn", v.joined(separator: ","))) }
            if ts["allowInsecure"] as? Bool == true { q.append(("allowInsecure", "1")) }
        }
        switch network {
        case "ws":
            let ws = stream["wsSettings"] as? [String: Any] ?? [:]
            if let v = ws["path"] as? String { q.append(("path", v)) }
            if let v = (ws["host"] as? String) ?? ((ws["headers"] as? [String: Any])?["Host"] as? String) { q.append(("host", v)) }
        case "grpc":
            if let v = (stream["grpcSettings"] as? [String: Any])?["serviceName"] as? String { q.append(("serviceName", v)) }
        case "httpupgrade":
            let hu = stream["httpupgradeSettings"] as? [String: Any] ?? [:]
            if let v = hu["path"] as? String { q.append(("path", v)) }
            if let v = hu["host"] as? String { q.append(("host", v)) }
        case "tcp", "raw":
            if let t = ((stream["tcpSettings"] as? [String: Any])?["header"] as? [String: Any])?["type"] as? String { q.append(("headerType", t)) }
        default: break
        }

        var c = URLComponents()
        c.scheme = "vless"
        c.percentEncodedUser = id.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed)
        c.host = address.contains(":") ? "[\(address)]" : address
        c.port = port
        c.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
        c.fragment = name
        guard let s = c.string else { throw VLESSLink.ParseError.notVLESS }
        return s
    }

    /// Russian stems: a word starting with one matches ("Нидерланды", "Германии").
    static let countryStems: [(String, String)] = [
        ("нидерланд", "nl"), ("голланд", "nl"), ("герман", "de"), ("америк", "us"), ("финлянд", "fi"), ("франц", "fr"),
        ("великобритан", "gb"), ("британ", "gb"), ("англи", "gb"), ("польш", "pl"), ("швец", "se"), ("турц", "tr"),
        ("казахстан", "kz"), ("латви", "lv"), ("эстони", "ee"), ("литв", "lt"), ("япони", "jp"), ("сингапур", "sg"),
        ("росси", "ru"), ("украин", "ua"), ("австри", "at"), ("австрали", "au"), ("швейцар", "ch"), ("канад", "ca"),
        ("итали", "it"), ("испани", "es"), ("португал", "pt"), ("чехи", "cz"), ("чешск", "cz"), ("румын", "ro"),
        ("болгар", "bg"), ("венгр", "hu"), ("серби", "rs"), ("грузи", "ge"), ("армени", "am"), ("израил", "il"),
        ("гонконг", "hk"), ("кипр", "cy"), ("молдав", "md"), ("молдов", "md"), ("норвеги", "no"), ("дани", "dk"),
        ("бельги", "be"), ("ирланд", "ie"), ("исланд", "is"), ("индонези", "id"), ("бразили", "br"),
        ("эмират", "ae"), ("коре", "kr"), ("вьетнам", "vn"), ("таиланд", "th"), ("тайван", "tw"), ("азербайджан", "az"),
        ("узбекистан", "uz"), ("кыргыз", "kg"), ("киргиз", "kg"), ("беларус", "by"), ("белорус", "by"), ("аргентин", "ar"),
        ("мексик", "mx"), ("малайзи", "my"), ("греци", "gr"), ("словаки", "sk"), ("словени", "si"), ("хорвати", "hr"),
    ]
    /// Whole words only, so "Ukraine" is not "uk" and "Austria" is not "au".
    static let countryWords: [String: String] = [
        "netherlands": "nl", "holland": "nl", "dutch": "nl", "nl": "nl", "germany": "de", "german": "de", "de": "de",
        "сша": "us", "usa": "us", "us": "us", "america": "us", "american": "us", "finland": "fi", "fi": "fi",
        "france": "fr", "french": "fr", "fr": "fr", "uk": "gb", "gb": "gb", "britain": "gb", "british": "gb", "england": "gb",
        "poland": "pl", "pl": "pl", "sweden": "se", "se": "se", "turkey": "tr", "türkiye": "tr", "turkiye": "tr", "tr": "tr",
        "kazakhstan": "kz", "kz": "kz", "latvia": "lv", "lv": "lv", "estonia": "ee", "ee": "ee", "lithuania": "lt", "lt": "lt",
        "japan": "jp", "jp": "jp", "singapore": "sg", "sg": "sg", "russia": "ru", "ru": "ru", "рф": "ru",
        "ukraine": "ua", "ua": "ua", "austria": "at", "australia": "au", "switzerland": "ch", "ch": "ch",
        "canada": "ca", "ca": "ca", "italy": "it", "spain": "es", "es": "es", "portugal": "pt", "pt": "pt",
        "czech": "cz", "czechia": "cz", "cz": "cz", "romania": "ro", "ro": "ro", "bulgaria": "bg", "bg": "bg",
        "hungary": "hu", "hu": "hu", "serbia": "rs", "rs": "rs", "georgia": "ge", "armenia": "am", "israel": "il", "il": "il",
        "hongkong": "hk", "hk": "hk", "cyprus": "cy", "cy": "cy", "moldova": "md", "md": "md", "norway": "no", "denmark": "dk", "dk": "dk",
        "индия": "in", "индии": "in", "belgium": "be", "ireland": "ie", "ie": "ie", "iceland": "is", "indonesia": "id", "india": "in", "brazil": "br", "br": "br",
        "uae": "ae", "оаэ": "ae", "ae": "ae", "korea": "kr", "kr": "kr", "vietnam": "vn", "vn": "vn", "thailand": "th", "th": "th",
        "taiwan": "tw", "tw": "tw", "azerbaijan": "az", "az": "az", "uzbekistan": "uz", "uz": "uz", "kyrgyzstan": "kg", "kg": "kg",
        "belarus": "by", "argentina": "ar", "mexico": "mx", "mx": "mx", "malaysia": "my", "greece": "gr", "gr": "gr",
        "slovakia": "sk", "sk": "sk", "slovenia": "si", "croatia": "hr", "hr": "hr", "whitelist": "wl",
    ]
    static let countryPhrases: [(String, String)] = [
        ("united states", "us"), ("united kingdom", "gb"), ("great britain", "gb"), ("hong kong", "hk"),
        ("south korea", "kr"), ("united arab emirates", "ae"), ("czech republic", "cz"), ("белый список", "wl"),
    ]

    /// Two-letter code for the chip: flag emoji first, then a known country name, then the first letters.
    static func guessCode(_ name: String) -> String {
        if let f = flagCode(name) { return f }
        let low = name.lowercased()
        let words = low.split(whereSeparator: { !$0.isLetter }).map(String.init)
        let joined = " " + words.joined(separator: " ") + " "
        let hit = countryPhrases.first(where: { joined.contains(" \($0.0) ") })?.1
            ?? words.lazy.compactMap { w in countryWords[w] ?? countryStems.first(where: { w.hasPrefix($0.0) })?.1 }.first
        if let hit {
            // "Нидерланды 2" → "nl2"
            if let digit = low.last(where: \.isNumber) { return hit + String(digit) }
            return hit
        }
        // Letters only: an IP or port in the name must never become the code ("365").
        let letters = name.filter(\.isLetter)
        return letters.isEmpty ? "px" : String(letters.prefix(2)).lowercased()
    }

    /// A code the user typed, or the guess when it has no letters (digits only would show as "365").
    static func validCode(_ code: String, name: String) -> String {
        let c = String(code.trimmingCharacters(in: .whitespaces).prefix(3)).lowercased()
        return c.first?.isLetter == true ? c : guessCode(name)
    }

    /// "🇳🇱 Нидерланды" → "nl". Nil when the name has no flag.
    static func flagCode(_ name: String) -> String? {
        let scalars = name.unicodeScalars.filter { (0x1F1E6...0x1F1FF).contains($0.value) }
        guard scalars.count >= 2 else { return nil }
        return String(scalars.prefix(2).map { Character(UnicodeScalar($0.value - 0x1F1E6 + 97)!) })
    }
}

// MARK: - Server identity and device id

extension Subscription {
    /// Same server = same address, user, keys and transport (the panel may rename it).
    static func serverKey(_ l: VLESSLink) -> String {
        let transport: String
        switch l.transport {
        case .tcp: transport = "tcp"
        case .ws(let path, _, _): transport = "ws:" + path
        case .grpc(let service): transport = "grpc:" + service
        case .http(let path, _): transport = "http:" + path
        case .httpUpgrade(let path, _): transport = "httpupgrade:" + path
        }
        return [l.host, String(l.port), l.uuid, l.sni ?? "", l.publicKey ?? "", l.shortID ?? "", transport].joined(separator: "|")
    }

    /// The key before transport was part of it: hashes stored back then (deleted servers, listings) still match.
    static func legacyServerKey(_ l: VLESSLink) -> String {
        [l.host, String(l.port), l.uuid, l.sni ?? "", l.publicKey ?? "", l.shortID ?? ""].joined(separator: "|")
    }

    static func sha256Hex(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static let deviceSalt = "lanes-hwid-v1"

    /// Device id sent to panels: a salted hash of the hardware UUID, stable per Mac, shaped like a UUID.
    /// The raw hardware UUID never leaves the Mac.
    static func deviceID(platformUUID: String) -> String {
        let d = Array(SHA256.hash(data: Data((deviceSalt + ":" + platformUUID).utf8)))
        let u = UUID(uuid: (d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7], d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15]))
        return u.uuidString
    }
}

// MARK: - Usage header

extension Subscription {
    struct Usage: Equatable {
        var upload: Int64?
        var download: Int64?
        var total: Int64?
        var expire: Date?
    }

    /// Byte counts beyond 1 EiB are not real; ignored so later sums can never overflow.
    static let maxBytes: Int64 = 1 << 60

    /// "upload=1; download=2; total=3; expire=1700000000". Values out of sane ranges are dropped.
    static func parseUserInfo(_ header: String) -> Usage {
        var u = Usage()
        for part in header.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard kv.count == 2, let v = Int64(kv[1]) else { continue }
            let bytes = (0...maxBytes).contains(v) ? v : nil
            switch kv[0] {
            case "upload": u.upload = bytes
            case "download": u.download = bytes
            case "total": u.total = bytes
            // Up to year 2200; 0 means no expiry.
            case "expire": u.expire = (1...7_258_118_400).contains(v) ? Date(timeIntervalSince1970: TimeInterval(v)) : nil
            default: break
            }
        }
        return u
    }

    /// Upload + download without trapping on overflow.
    static func usedBytes(upload: Int64?, download: Int64?) -> Int64 {
        let (sum, overflow) = max(0, upload ?? 0).addingReportingOverflow(max(0, download ?? 0))
        return overflow ? .max : sum
    }
}
