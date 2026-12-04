import Foundation
import CryptoKit

/// Reads what a subscription URL returns: a list of share links (plain or base64), or Xray JSON configs
/// (what panels send to Happ). Servers sing-box can run are kept (VLESS, Hysteria2, Hysteria, TUIC, AnyTLS, Trojan,
/// Shadowsocks, VMess, WireGuard);
/// every other one is skipped with a reason, never failing the whole subscription.
enum Subscription {
    struct Skip: Equatable {
        var name: String
        var reason: String
    }

    struct Result {
        var entries: [ShareLink] = []
        /// The VLESS servers among `entries`.
        var links: [VLESSLink] { entries.compactMap { if case .vless(let l) = $0 { return l }; return nil } }
        /// Entries that looked like servers but could not be used, with the reason.
        var skips: [Skip] = []
        var skipped: [String] { skips.map { "\($0.name): \($0.reason)" } }
        /// Text the panel sends as fake servers (0.0.0.0:1), e.g. "Включите отправку HWID".
        var notices: [String] = []
        /// The body is something else entirely (a web page, a Clash config): what to tell the user.
        var problem: String?
        /// Seconds between refreshes the panel asks for (`profile-update-interval`, see `parseUpdateInterval`).
        /// Set by `parse(_:headers:)` only; nil when the panel says nothing.
        var updateInterval: TimeInterval?

        /// Skips grouped by reason, most frequent first: "транспорт xhttp есть только в Xray (3), протокол tuic пока не поддерживается (1)".
        var skipSummary: String {
            var counts: [String: Int] = [:], order: [String] = []
            for s in skips {
                if counts[s.reason] == nil { order.append(s.reason) }
                counts[s.reason, default: 0] += 1
            }
            return order.enumerated().sorted { a, b in
                let ca = counts[a.element]!, cb = counts[b.element]!
                return ca != cb ? ca > cb : a.offset < b.offset
            }.map { "\($0.element) (\(counts[$0.element]!))" }.joined(separator: "; ")
        }
    }

    static let htmlProblem = "Вместо подписки пришла веб-страница. Скопируйте саму ссылку на подписку (её дают в боте или в личном кабинете кнопкой «Скопировать ссылку»), а не адрес страницы."
    static let clashProblem = "Подписка пришла в формате Clash (YAML), его Lanes не читает. Возьмите ссылку для Happ или v2rayN: она даёт обычный список ссылок на серверы."

    /// Panels put messages to the user in fake servers pointing nowhere.
    static func isPlaceholder(_ l: VLESSLink) -> Bool { isPlaceholder(host: l.host, port: l.port) }
    static func isPlaceholder(host: String, port: Int) -> Bool {
        ["0.0.0.0", "127.0.0.1", "::", "localhost"].contains(host) || port <= 1
    }

    private static func keep(_ l: ShareLink, in r: inout Result) {
        if isPlaceholder(host: l.host, port: l.port) { r.notices.append(l.name) } else { r.entries.append(l) }
    }

    /// Short reason for the summary.
    static func reason(_ error: Error) -> String {
        if case VLESSLink.ParseError.unsupportedTransport(let t) = error {
            return ["xhttp", "splithttp"].contains(t) ? "транспорт \(t) есть только в Xray" : "транспорт \(t) не поддерживается"
        }
        return (error as? LocalizedError)?.errorDescription ?? "ошибка в ссылке"
    }

    static func parse(_ data: Data) -> Result {
        let text = stripBOM(String(decoding: data, as: UTF8.self)).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") || text.hasPrefix("["), let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) {
            return parseXray(json)
        }
        var r: Result
        if let decoded = decodeBase64(text), decoded.contains("://") { r = parseLines(stripBOM(decoded)) } else { r = parseLines(text) }
        if r.entries.isEmpty && r.skips.isEmpty { r.problem = bodyProblem(text) }
        return r
    }

    /// The body plus what the response headers add (`HTTPURLResponse.allHeaderFields`; names in any case).
    static func parse(_ data: Data, headers: [AnyHashable: Any]) -> Result {
        var r = parse(data)
        let interval = headers.first { ($0.key as? String)?.lowercased() == "profile-update-interval" }?.value
        r.updateInterval = parseUpdateInterval((interval as? String) ?? (interval as? NSNumber)?.stringValue)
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

    /// Schemes that look like servers but sing-box (or Lanes) cannot run.
    static let unsupportedSchemes: Set<String> = ["ssr", "juicity", "snell", "naive+https"]

    static func parseLines(_ text: String) -> Result {
        var r = Result()
        for line in text.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            guard let scheme = l.range(of: "://").map({ l[..<$0.lowerBound].lowercased() }) else { continue }
            if scheme == "vless" || ServerLink.schemes[scheme] != nil {
                do { keep(try ShareLink.parse(l), in: &r) }
                catch { r.skips.append(Skip(name: nameFromFragment(l), reason: reason(error))) }
            } else if unsupportedSchemes.contains(scheme) {
                r.skips.append(Skip(name: nameFromFragment(l), reason: ServerLink.unsupportedText(scheme)))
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

    static let xrayServerProtocols: Set<String> = ["vless", "trojan", "shadowsocks", "vmess", "hysteria2", "hysteria", "wireguard"]

    static func parseXray(_ json: Any) -> Result {
        var r = Result()
        let configs: [[String: Any]] = (json as? [[String: Any]]) ?? ((json as? [String: Any]).map { [$0] } ?? [])
        for config in configs {
            let name = (config["remarks"] as? String) ?? "сервер"
            let outbounds = config["outbounds"] as? [[String: Any]] ?? []
            // The first server outbound is the server; chains (dialerProxy) are not supported.
            guard let ob = outbounds.first(where: { xrayServerProtocols.contains(($0["protocol"] as? String ?? "").lowercased()) }) else {
                if let p = outbounds.first?["protocol"] as? String, !["freedom", "blackhole", "dns"].contains(p) {
                    r.skips.append(Skip(name: name, reason: ServerLink.unsupportedText(p.lowercased())))
                }
                continue
            }
            // A chain (this server reached through another outbound) would run as a plain direct exit: skip it.
            let sockopt = (ob["streamSettings"] as? [String: Any])?["sockopt"] as? [String: Any]
            if (sockopt?["dialerProxy"] as? String).map({ !$0.isEmpty }) == true || ob["proxySettings"] != nil {
                r.skips.append(Skip(name: name, reason: "цепочка через другой сервер (dialerProxy) не поддерживается"))
                continue
            }
            do { keep(try xrayServer(ob, name: name), in: &r) }
            catch { r.skips.append(Skip(name: name, reason: reason(error))) }
        }
        return r
    }

    /// The server an Xray outbound stands for, rebuilt as a share link so it goes through the same checks as a pasted one.
    static func xrayServer(_ ob: [String: Any], name: String) throws -> ShareLink {
        let proto = (ob["protocol"] as? String ?? "").lowercased()
        let settings = ob["settings"] as? [String: Any] ?? [:]
        let stream = ob["streamSettings"] as? [String: Any] ?? [:]
        func portOf(_ d: [String: Any]) -> Int? { (d["port"] as? Int) ?? (d["port"] as? String).flatMap(Int.init) }
        func hostPart(_ a: String) -> String { a.contains(":") ? "[\(a)]" : a }
        func named(_ l: ShareLink) -> ShareLink {
            guard case .server(var s) = l else { return l }
            s.name = name
            return .server(s)
        }
        let server = (settings["servers"] as? [[String: Any]])?.first ?? settings
        switch proto {
        case "vless":
            return .vless(try VLESSLink.parse(shareLink(from: ob, name: name)))
        case "trojan":
            guard let address = server["address"] as? String, let port = portOf(server),
                  let pw = server["password"] as? String, !pw.isEmpty else { throw ServerLink.ParseError.bad("Неполные настройки Trojan") }
            var c = URLComponents()
            c.scheme = "trojan"
            c.percentEncodedUser = pw.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
            c.host = hostPart(address); c.port = port
            var q = streamQuery(stream)
            if !q.contains(where: { $0.0 == "security" && $0.1 != "none" }) { q.removeAll { $0.0 == "security" }; q.append(("security", "none")) }
            c.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
            guard let s = c.string else { throw ServerLink.ParseError.bad("Неполные настройки Trojan") }
            return named(try ShareLink.parse(s))
        case "shadowsocks":
            guard let address = server["address"] as? String, let port = portOf(server),
                  let method = server["method"] as? String, let pw = server["password"] as? String else {
                throw ServerLink.ParseError.bad("Неполные настройки Shadowsocks")
            }
            let cred = Data("\(method):\(pw)".utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return named(try ShareLink.parse("ss://\(cred)@\(hostPart(address)):\(port)"))
        case "vmess":
            guard let vnext = (settings["vnext"] as? [[String: Any]])?.first, let address = vnext["address"] as? String,
                  let port = portOf(vnext), let user = (vnext["users"] as? [[String: Any]])?.first,
                  let id = user["id"] as? String else { throw ServerLink.ParseError.bad("Неполные настройки VMess") }
            var o: [String: Any] = ["v": "2", "ps": name, "add": address, "port": port, "id": id,
                                    "aid": (user["alterId"] as? Int) ?? 0, "scy": (user["security"] as? String) ?? "auto"]
            for (k, v) in streamQuery(stream) {
                switch k {
                case "type": o["net"] = v
                case "security": o["tls"] = v == "none" ? "" : v
                case "headerType": o["type"] = v
                case "serviceName": o["path"] = v
                case "allowInsecure": o["allowInsecure"] = v
                default: o[k] = v
                }
            }
            let data = try JSONSerialization.data(withJSONObject: o)
            return named(try ShareLink.parse("vmess://" + data.base64EncodedString()))
        case "wireguard":
            // Xray: secretKey, address [...], peers [{publicKey, endpoint "host:port", preSharedKey}], reserved, mtu.
            guard let key = settings["secretKey"] as? String, let peer = (settings["peers"] as? [[String: Any]])?.first,
                  let pub = peer["publicKey"] as? String, let endpoint = peer["endpoint"] as? String,
                  let colon = endpoint.lastIndex(of: ":") else { throw ServerLink.ParseError.bad("Неполные настройки WireGuard") }
            let address = (settings["address"] as? [String]) ?? ((settings["address"] as? String).map { [$0] } ?? [])
            func enc(_ v: String) -> String { v.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? v }
            var link = "wireguard://\(enc(key))@\(endpoint[..<colon]):\(endpoint[endpoint.index(after: colon)...])"
            link += "?publickey=\(enc(pub))&address=\(enc(address.joined(separator: ",")))"
            if let psk = peer["preSharedKey"] as? String, !psk.isEmpty { link += "&presharedkey=\(enc(psk))" }
            if let r = settings["reserved"] as? [Int], r.count == 3 { link += "&reserved=\(r.map(String.init).joined(separator: ","))" }
            if let m = settings["mtu"] as? Int { link += "&mtu=\(m)" }
            return named(try ShareLink.parse(link))
        default: // hysteria2, or Xray's "hysteria" with version 2
            if proto == "hysteria", (settings["version"] as? Int ?? 2) != 2 { throw ServerLink.ParseError.notSupported(ServerLink.unsupportedText("hysteria")) }
            let hy = (settings["servers"] as? [[String: Any]])?.first ?? settings
            guard let address = hy["address"] as? String, let port = portOf(hy) else { throw ServerLink.ParseError.bad("Неполные настройки Hysteria2") }
            let pw = (hy["password"] as? String) ?? (hy["auth"] as? String)
                ?? ((stream["hysteriaSettings"] as? [String: Any])?["auth"] as? String) ?? ""
            var c = URLComponents()
            c.scheme = "hysteria2"
            c.percentEncodedUser = pw.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
            c.host = hostPart(address); c.port = port
            c.queryItems = streamQuery(stream).filter { ["sni", "alpn", "allowInsecure"].contains($0.0) }.map { URLQueryItem(name: $0.0, value: $0.1) }
            guard let s = c.string else { throw ServerLink.ParseError.bad("Неполные настройки Hysteria2") }
            return named(try ShareLink.parse(s))
        }
    }

    /// Share-link parameters (type, security, sni, fp, alpn, reality, transport) from Xray streamSettings.
    static func streamQuery(_ stream: [String: Any]) -> [(String, String)] {
        let network = (stream["network"] as? String ?? "tcp").lowercased()
        let security = (stream["security"] as? String ?? "none").lowercased()
        var q: [(String, String)] = [("type", network == "raw" ? "tcp" : network), ("security", security)]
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
        return q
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
        var q = streamQuery(stream)
        if let enc = user["encryption"] as? String { q.append(("encryption", enc)) }
        if let flow = user["flow"] as? String, !flow.isEmpty { q.append(("flow", flow)) }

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

// Two layers:
// - The exact key (`serverKey`, `ServerLink.key`, `ShareLink.key`): every connection detail but the name. Two entries
//   of one listing with the same exact key are duplicates, and the hashes stored so far (a subscription's listing,
//   deleted servers) are hashes of it, so it never changes.
// - The identity (`identityKey`): protocol, credentials, port and transport kind/path, but not the address, SNI,
//   short id or Reality key, which some panels rotate on every fetch (CDN addresses, random sid/SNI). Panels such as
//   Marzban give one user the same id on every node, so the identity alone does not tell nodes apart: it is always
//   paired with the name. See `ShareLink.isSameServer(as:)` and `Subscription.matchIndex(_:in:)`.
extension Subscription {
    /// Exact key: same server = same address, user, keys and transport (the panel may rename it).
    static func serverKey(_ l: VLESSLink) -> String {
        [l.host, String(l.port), l.uuid, l.sni ?? "", l.publicKey ?? "", l.shortID ?? "", transportKey(l.transport)].joined(separator: "|")
    }

    static func transportKey(_ t: VLESSLink.Transport) -> String {
        switch t {
        case .tcp: return "tcp"
        case .ws(let path, _, _): return "ws:" + path
        case .grpc(let service): return "grpc:" + service
        case .http(let path, _): return "http:" + path
        case .httpUpgrade(let path, _): return "httpupgrade:" + path
        }
    }

    /// The key before transport was part of it: hashes stored back then (deleted servers, listings) still match.
    static func legacyServerKey(_ l: VLESSLink) -> String {
        [l.host, String(l.port), l.uuid, l.sni ?? "", l.publicKey ?? "", l.shortID ?? ""].joined(separator: "|")
    }

    /// Identity of a VLESS server: user id, port and transport. Address, SNI, short id and Reality key are left out.
    static func identityKey(_ l: VLESSLink) -> String {
        ["vless", l.uuid, String(l.port), transportKey(l.transport)].joined(separator: "|")
    }

    /// Which of `candidates` (the exits a subscription listed before) `l` from a new listing updates in place, nil when
    /// none: it is a new server. Tried in order: same identity, name and address; same identity and name (new
    /// address, SNI or short id); same name and address (new credentials, e.g. a reissued user id).
    /// Candidates already taken should be removed by the caller.
    static func matchIndex(_ l: ShareLink, in candidates: [ShareLink?]) -> Int? {
        let id = l.identityKey
        let tiers: [(ShareLink) -> Bool] = [
            { $0.identityKey == id && $0.name == l.name && $0.host == l.host },
            { $0.identityKey == id && $0.name == l.name },
            { $0.name == l.name && $0.host == l.host },
        ]
        for tier in tiers {
            if let i = candidates.firstIndex(where: { $0.map(tier) ?? false }) { return i }
        }
        return nil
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

    /// "upload=1; download=2; total=3; expire=1700000000". Values out of sane ranges are dropped. Some panels send
    /// floats ("upload=1.5e9", rounded) and expire in milliseconds (taken as such past 10^11, i.e. after year 5138).
    static func parseUserInfo(_ header: String) -> Usage {
        var u = Usage()
        for part in header.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard kv.count == 2, var v = number(kv[1]) else { continue }
            let bytes = (0...maxBytes).contains(v) ? v : nil
            switch kv[0] {
            case "upload": u.upload = bytes
            case "download": u.download = bytes
            case "total": u.total = bytes
            // Up to year 2200; 0 means no expiry.
            case "expire":
                if v > 100_000_000_000 { v /= 1000 }
                u.expire = (1...7_258_118_400).contains(v) ? Date(timeIntervalSince1970: TimeInterval(v)) : nil
            default: break
            }
        }
        return u
    }

    /// An integer, or a finite float rounded; nil past Int64 or for anything else.
    static func number(_ s: String) -> Int64? {
        if let v = Int64(s) { return v }
        guard s.count <= 64, let d = Double(s), d.isFinite else { return nil }
        let r = d.rounded()
        // Double(Int64.max) rounds up to 2^63, which no longer fits.
        guard r >= -9.2e18 && r <= 9.2e18 else { return nil }
        return Int64(r)
    }

    /// The `profile-update-interval` header: hours between refreshes the panel asks for ("24", "12", "0.5").
    /// In seconds, at least 15 minutes and at most 30 days; nil when missing or not a positive number.
    static func parseUpdateInterval(_ header: String?) -> TimeInterval? {
        guard let t = header?.trimmingCharacters(in: .whitespaces), t.count <= 32,
              let hours = Double(t), hours.isFinite, hours > 0 else { return nil }
        return min(max(hours * 3600, 15 * 60), 30 * 86400)
    }

    /// Upload + download without trapping on overflow.
    static func usedBytes(upload: Int64?, download: Int64?) -> Int64 {
        let (sum, overflow) = max(0, upload ?? 0).addingReportingOverflow(max(0, download ?? 0))
        return overflow ? .max : sum
    }
}
