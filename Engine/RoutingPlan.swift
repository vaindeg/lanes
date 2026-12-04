import Foundation

/// Where a flow goes.
enum RouteTarget: Codable, Hashable {
    case exit(UUID)
    case direct
    case block
}

/// Collects what a lenient decode had to repair (pass in `decoder.userInfo[DecodeIssues.key]`).
final class DecodeIssues: @unchecked Sendable {
    static let key = CodingUserInfoKey(rawValue: "lanes.decodeIssues")!
    private let lock = NSLock()
    private var list: [String] = []
    var items: [String] { lock.lock(); defer { lock.unlock() }; return list }
    func add(_ s: String) { lock.lock(); list.append(s); lock.unlock() }
    static func note(_ decoder: Decoder, _ s: String) { (decoder.userInfo[key] as? DecodeIssues)?.add(s) }
}

extension KeyedDecodingContainer {
    /// A target this build does not know (written by a newer app) blocks that one rule instead of failing the whole plan.
    func decodeTarget(_ key: Key, default fallback: RouteTarget = .block, decoder: Decoder, what: String) -> RouteTarget {
        do { return try decodeIfPresent(RouteTarget.self, forKey: key) ?? fallback } catch {
            DecodeIssues.note(decoder, "\(what): неизвестное направление, правило переведено в «Блокировать»")
            return .block
        }
    }
}

/// One exit: a VPS from a vless:// link, or a plain SOCKS5/HTTP proxy (optionally reached through a VLESS exit).
struct ExitProfile: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var code: String
    /// Set for VLESS exits. Optional so plans with only VLESS exits still decode in older helpers.
    var link: VLESSLink?
    /// Set for Hysteria2 / Trojan / Shadowsocks / VMess exits.
    var server: ServerLink?
    /// Set for plain proxy exits.
    var proxy: ProxyServer?
    /// Proxy exits only: reach the proxy through this server exit (or auto group), so the network sees only that protocol.
    var via: UUID?
    /// Auto group: server exits (any protocol, not proxies) to choose from. The engine keeps a working one and switches when it fails.
    var group: [UUID]?

    init(id: UUID = UUID(), name: String, code: String, link: VLESSLink) {
        self.id = id; self.name = name; self.code = code; self.link = link
    }

    init(id: UUID = UUID(), name: String, code: String, server: ServerLink) {
        self.id = id; self.name = name; self.code = code; self.server = server
    }

    init(id: UUID = UUID(), name: String, code: String, share: ShareLink) {
        self.id = id; self.name = name; self.code = code
        setShare(share)
    }

    /// The server behind a VLESS or other-protocol exit.
    var share: ShareLink? { link.map(ShareLink.vless) ?? server.map(ShareLink.server) }
    /// A server (not a proxy, not a group): can be an auto-group member or the `via` hop of a proxy.
    var isServer: Bool { link != nil || server != nil }

    /// Makes this a server exit of the given link (drops proxy settings).
    mutating func setShare(_ s: ShareLink) {
        switch s {
        case .vless(let l): link = l; server = nil
        case .server(let x): server = x; link = nil
        }
        proxy = nil; via = nil
    }

    /// "VLESS · Reality", "Hysteria2 · UDP", "SOCKS5", "Авто".
    var protocolLine: String {
        if let s = share { return s.protocolLine }
        if let p = proxy { return p.kindTitle + "-прокси" }
        return isGroup ? "Авто-группа" : "—"
    }

    init(id: UUID = UUID(), name: String, code: String, proxy: ProxyServer, via: UUID? = nil) {
        self.id = id; self.name = name; self.code = code; self.proxy = proxy; self.via = via
    }

    init(id: UUID = UUID(), name: String, code: String, group: [UUID]) {
        self.id = id; self.name = name; self.code = code; self.group = group
    }

    var isGroup: Bool { !(group ?? []).isEmpty }

    /// For the chip: a saved code without a leading letter (e.g. "365" from an address) counts as unknown.
    var displayCode: String { code.first?.isLetter == true ? code : Subscription.guessCode(name) }

    /// Outbound tag in sing-box and in the Clash API. Full UUID, so tags never collide.
    var tag: String { "exit-" + id.uuidString.lowercased() }
    var probeTag: String { "probe-" + id.uuidString.lowercased() }

    var serverForDisplay: String { share?.hostForDisplay ?? proxy?.hostForDisplay ?? (isGroup ? "авто из \(group!.count) серверов" : "—") }
    /// Changes when the exit would connect somewhere else (name and code do not count).
    var connectionKey: String { "\(link.map { "\($0)" } ?? "")|\(server.map { "\($0)" } ?? "")|\(proxy.map { "\($0)" } ?? "")|\(via?.uuidString ?? "")|\((group ?? []).map(\.uuidString).joined(separator: ","))" }
}

extension ExitProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Сервер"
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        link = try c.decodeIfPresent(VLESSLink.self, forKey: .link)
        server = try c.decodeIfPresent(ServerLink.self, forKey: .server)
        proxy = try c.decodeIfPresent(ProxyServer.self, forKey: .proxy)
        via = try c.decodeIfPresent(UUID.self, forKey: .via)
        group = try c.decodeIfPresent([UUID].self, forKey: .group)
    }
}

/// A plain proxy as sellers hand it out: address, port, login, password.
struct ProxyServer: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable { case socks5, http }

    var kind: Kind
    var host: String
    var port: Int
    var username: String?
    var password: String?
    /// HTTP only: the proxy is reached over TLS (an HTTPS proxy) with this server name. Nil: plain HTTP.
    /// Set by the import from the first Lanes; older helpers ignore it, so the app requires helper v10 for it.
    var tlsServerName: String?
    /// With TLS: base64 SHA-256 of the proxy certificate's public key. A matching self-signed certificate is accepted.
    var tlsPin: String?

    var usesTLS: Bool { kind == .http && tlsServerName != nil }
    var kindTitle: String { kind == .socks5 ? "SOCKS5" : (usesTLS ? "HTTPS" : "HTTP") }

    static func validServerName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 253 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._:".contains($0)) }
    }

    static func validPin(_ s: String) -> Bool {
        s.count == 44 && Data(base64Encoded: s)?.count == 32
    }

    enum ParseError: Error, LocalizedError, Equatable {
        case empty, noHost, badPort, badScheme(String), tlsProxy
        var errorDescription: String? {
            switch self {
            case .empty: return "Введите адрес прокси"
            case .tlsProxy: return "Прокси с TLS (https://) не поддерживается: Lanes умеет обычный HTTP и SOCKS5. Если продавец дал обычный HTTP-прокси, напишите http:// вместо https://."
            case .noHost: return "Не понял адрес прокси"
            case .badPort: return "Неверный порт прокси (1–65535)"
            case .badScheme(let s): return "Тип прокси «\(s)» не поддерживается: нужен SOCKS5 или HTTP"
            }
        }
    }

    var hostForDisplay: String { host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)" }

    /// Accepts what proxy shops give out:
    /// "1.2.3.4:8000", "1.2.3.4:8000:login:pass", "login:pass@1.2.3.4:8000", "socks5://login:pass@host:8000", "http://host:8000".
    static func parse(_ raw: String, kind defaultKind: Kind = .socks5) throws -> ProxyServer {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { throw ParseError.empty }
        var kind = defaultKind
        var hadScheme = false
        if let r = s.range(of: "://") {
            switch s[..<r.lowerBound].trimmingCharacters(in: .whitespaces).lowercased() {
            case "socks5", "socks5h", "socks": kind = .socks5
            case "http": kind = .http
            case "https": throw ParseError.tlsProxy
            case let other: throw ParseError.badScheme(other)
            }
            s = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            hadScheme = true
        }
        // URL forms may percent-encode credentials; the shop form is taken literally.
        func clean(_ v: String?, decode: Bool) -> String? {
            guard let t = v?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
            return String((decode ? t.removingPercentEncoding ?? t : t).prefix(256))
        }
        func finish(_ hostText: String, _ portText: String, _ user: String?, _ pass: String?, decode: Bool = true) throws -> ProxyServer {
            let host = VLESSLink.asciiHost(hostText.trimmingCharacters(in: .whitespaces))
            guard !host.isEmpty, host.count <= 253, !host.contains(" ") else { throw ParseError.noHost }
            guard let port = Int(portText.trimmingCharacters(in: .whitespaces)), (1...65535).contains(port) else { throw ParseError.badPort }
            return ProxyServer(kind: kind, host: host, port: port, username: clean(user, decode: decode), password: clean(pass, decode: decode))
        }
        // host:port:login:password — the password may itself contain ':' or '@'.
        if !hadScheme, let f = shopFormat(s) { return try finish(f.host, f.port, f.user, f.pass, decode: false) }
        if let slash = s.firstIndex(where: { "/?#".contains($0) }) { s = String(s[..<slash]) }

        var user: String?, pass: String?, hostPort: String
        if let at = s.lastIndex(of: "@") {
            let cred = String(s[..<at])
            hostPort = String(s[s.index(after: at)...])
            if let c = cred.firstIndex(of: ":") { user = String(cred[..<c]); pass = String(cred[cred.index(after: c)...]) } else { user = cred }
        } else {
            hostPort = s
        }

        var host: String, portText: String
        if hostPort.hasPrefix("["), let close = hostPort.firstIndex(of: "]") {
            host = String(hostPort[hostPort.index(after: hostPort.startIndex)..<close])
            let rest = hostPort[hostPort.index(after: close)...]
            guard rest.hasPrefix(":") else { throw ParseError.badPort }
            portText = String(rest.dropFirst())
        } else {
            let parts = hostPort.split(separator: ":", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            switch parts.count {
            case 2: host = parts[0]; portText = parts[1]
            case 4 where user == nil:  // host:port:login:password
                host = parts[0]; portText = parts[1]; user = parts[2]; pass = parts[3]
            case 3 where user == nil:  // host:port:login
                host = parts[0]; portText = parts[1]; user = parts[2]
            default: throw parts.count < 2 ? ParseError.badPort : ParseError.noHost
            }
        }
        return try finish(host, portText, user, pass)
    }

    /// "host:port:login:rest" (rest = password, taken whole). Nil when the text is not in this form.
    static func shopFormat(_ s: String) -> (host: String, port: String, user: String, pass: String)? {
        let host: Substring, rest: Substring
        if s.hasPrefix("["), let close = s.firstIndex(of: "]") {
            host = s[s.index(after: s.startIndex)..<close]
            let after = s[s.index(after: close)...]
            guard after.hasPrefix(":") else { return nil }
            rest = after.dropFirst()
        } else {
            guard let c = s.firstIndex(of: ":") else { return nil }
            host = s[..<c]
            rest = s[s.index(after: c)...]
        }
        let parts = rest.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let h = host.trimmingCharacters(in: .whitespaces)
        let port = parts[0].trimmingCharacters(in: .whitespaces)
        // A host, not the login of "login:pass@host:port".
        guard !port.isEmpty, port.allSatisfy(\.isNumber), !h.contains("@"),
              h.contains(".") || h.contains(":") || h.lowercased() == "localhost" else { return nil }
        return (h, port, String(parts[1]), String(parts[2]))
    }
}

/// An app and the exit its traffic takes.
struct AppRoute: Codable, Hashable, Identifiable {
    var id = UUID()
    var bundlePath: String
    var bundleID: String
    var displayName: String
    var target: RouteTarget
}

extension AppRoute {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        bundlePath = try c.decode(String.self, forKey: .bundlePath)
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID) ?? ""
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
            ?? URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
        target = c.decodeTarget(.target, decoder: decoder, what: "Приложение «\(displayName)»")
    }
}

/// A group of sites and the exit they take, in all apps or only in the listed ones.
struct SiteRoute: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// Domains (subdomains included) and IP addresses / CIDR ranges.
    var domains: [String]
    var target: RouteTarget
    /// Bundle paths. Empty means every app.
    var onlyApps: [String] = []

    init(id: UUID = UUID(), name: String, domains: [String], target: RouteTarget, onlyApps: [String] = []) {
        self.id = id; self.name = name; self.domains = domains; self.target = target; self.onlyApps = onlyApps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Сайты"
        domains = try c.decodeIfPresent([String].self, forKey: .domains) ?? []
        target = c.decodeTarget(.target, decoder: decoder, what: "Группа сайтов «\(name)»")
        onlyApps = try c.decodeIfPresent([String].self, forKey: .onlyApps) ?? []
    }
}

struct RoutingPlan: Codable, Hashable {
    static let maxExits = 32

    var exits: [ExitProfile] = []
    var apps: [AppRoute] = []
    var sites: [SiteRoute] = []
    /// Apps that are not listed.
    var defaultTarget: RouteTarget = .direct
    /// Resolver for direct traffic and for the VPS addresses themselves.
    var directDNS = "77.88.8.8"
    /// Resolver for record types fake IP does not cover (TXT, SRV...), asked through the default exit.
    var remoteDNS = "1.1.1.1"
    /// Random per install, so another Clash-style client on 9090 is never mistaken for ours.
    var controllerPort = Int.random(in: 20000...29999)
    var controllerSecret = RoutingPlan.randomSecret()
    var probeBasePort = Int.random(in: 30000...39000)
    /// The Lanes app bundle. Only it may use the per-exit probe ports.
    var probeClientPath: String?
    var tunName = "utun199"
    var cachePath = "/Library/Application Support/Lanes/run/cache.db"

    init() {}

    init(exits: [ExitProfile]) { self.exits = exits }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RoutingPlan()
        exits = try c.decodeIfPresent([ExitProfile].self, forKey: .exits) ?? []
        apps = try c.decodeIfPresent([AppRoute].self, forKey: .apps) ?? []
        sites = try c.decodeIfPresent([SiteRoute].self, forKey: .sites) ?? []
        defaultTarget = c.decodeTarget(.defaultTarget, default: .direct, decoder: decoder, what: "Остальные приложения")
        directDNS = try c.decodeIfPresent(String.self, forKey: .directDNS) ?? d.directDNS
        remoteDNS = try c.decodeIfPresent(String.self, forKey: .remoteDNS) ?? d.remoteDNS
        controllerPort = try c.decodeIfPresent(Int.self, forKey: .controllerPort) ?? d.controllerPort
        controllerSecret = try c.decodeIfPresent(String.self, forKey: .controllerSecret) ?? d.controllerSecret
        probeBasePort = try c.decodeIfPresent(Int.self, forKey: .probeBasePort) ?? d.probeBasePort
        probeClientPath = try c.decodeIfPresent(String.self, forKey: .probeClientPath)
        tunName = try c.decodeIfPresent(String.self, forKey: .tunName) ?? d.tunName
        cachePath = try c.decodeIfPresent(String.self, forKey: .cachePath) ?? d.cachePath
    }

    static func randomSecret() -> String {
        (0..<2).map { _ in UUID().uuidString.replacingOccurrences(of: "-", with: "") }.joined().lowercased()
    }

    func exit(_ id: UUID) -> ExitProfile? { exits.first { $0.id == id } }

    func probePort(for exit: ExitProfile) -> Int? {
        exits.firstIndex(of: exit).map { probeBasePort + $0 }
    }
}

/// Sizes the helper accepts. Past them it truncates the plan, and a request over its 1 MB cap is not read at all,
/// so the app refuses such an edit instead of sending it.
enum HelperLimits {
    static let apps = 500
    static let sites = 200
    static let domainsPerSite = 2000
    static let onlyApps = 100
    static let requestBytes = 900_000

    /// What is over a limit (the plan as sent, companions included), nil when it fits.
    /// Counts follow a colon, so the words never need a plural form ("адресов: 2001", not "2001 адресов").
    static func violation(_ p: RoutingPlan) -> String? {
        if p.apps.count > apps { return "Слишком много правил для приложений: \(p.apps.count), можно не больше \(apps)" }
        if p.sites.count > sites { return "Слишком много групп сайтов: \(p.sites.count), можно не больше \(sites)" }
        if let s = p.sites.first(where: { $0.domains.count > domainsPerSite }) {
            return "Слишком много адресов в группе сайтов «\(s.name)»: \(s.domains.count), можно не больше \(domainsPerSite)"
        }
        if let s = p.sites.first(where: { $0.onlyApps.count > onlyApps }) {
            return "Слишком много приложений выбрано в группе сайтов «\(s.name)»: \(s.onlyApps.count), можно не больше \(onlyApps)"
        }
        return nil
    }

    static func violation(requestBytes n: Int) -> String? {
        n > requestBytes ? "Настройки слишком большие для службы (\(n / 1000) КБ, можно до \(requestBytes / 1000) КБ). Уберите часть сайтов или приложений." : nil
    }
}

/// One entry of a site group after normalisation.
enum SiteEntry: Equatable {
    case domain(String)
    case cidr(String)

    static func parse(_ input: String) -> SiteEntry? { try? check(input).get() }

    struct Problem: Error, LocalizedError, Equatable {
        var message: String
        var errorDescription: String? { message }
    }

    /// The entry, or why it cannot be one (not an address, or so broad it would catch a whole zone or the internet).
    static func check(_ input: String) -> Result<SiteEntry, Problem> {
        let shown = input.trimmingCharacters(in: .whitespacesAndNewlines)
        switch IPRange.check(input) {
        case .success(let c): return .success(.cidr(c))
        case .failure(.tooBroad):
            return .failure(Problem(message: "«\(shown)» охватывает слишком много адресов. Укажите диапазон не шире /8."))
        case .failure(.notIP): break
        }
        guard let d = DomainName.normalize(input) else {
            return .failure(Problem(message: "«\(shown)» не похоже на домен или IP-адрес"))
        }
        if DomainName.isPublicSuffix(d) {
            return .failure(Problem(message: "«\(shown)» — это целая доменная зона, а не сайт. Укажите конкретный домен, например example.\(d)."))
        }
        return .success(.domain(d))
    }
}

enum IPRange {
    enum Problem: Error, Equatable { case notIP, tooBroad }
    /// Ranges wider than this would send most of the internet one way.
    static let minPrefix = 8

    /// "1.2.3.4" → "1.2.3.4/32", "10.0.0.0/8" stays, "2001:db8::1" → "2001:db8::1/128". Nil when not an IP or too broad.
    static func normalize(_ input: String) -> String? { try? check(input).get() }

    /// The address is rewritten in canonical form ("01.2.3.4" → "1.2.3.4"), as sing-box would reject the original.
    static func check(_ input: String) -> Result<String, Problem> {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = s.split(separator: "/", maxSplits: 1).map(String.init)
        guard let addr = parts.first, !addr.isEmpty else { return .failure(.notIP) }
        let isV6 = addr.contains(":")
        let family = isV6 ? AF_INET6 : AF_INET
        var buf = [UInt8](repeating: 0, count: 16)
        guard inet_pton(family, addr, &buf) == 1 else { return .failure(.notIP) }
        var out = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN) + 1)
        guard inet_ntop(family, buf, &out, socklen_t(out.count)) != nil else { return .failure(.notIP) }
        let canonical = String(cString: out).lowercased()
        let maxBits = isV6 ? 128 : 32
        var bits = maxBits
        if parts.count == 2 {
            guard let b = Int(parts[1].trimmingCharacters(in: .whitespaces)), (0...maxBits).contains(b) else { return .failure(.notIP) }
            bits = b
        }
        guard bits >= minPrefix else { return .failure(.tooBroad) }
        return .success("\(canonical)/\(bits)")
    }
}

enum DomainName {
    /// Common second-level public suffixes ("co.uk", "com.ru", "msk.ru").
    static let secondLevelSuffixes: Set<String> = ["co", "com", "net", "org", "gov", "edu", "ac", "or", "ne", "msk", "spb", "nov", "pp"]

    /// "co.uk", "com.ru", "msk.ru": a whole zone, not a site. (Single labels like "com" never normalise.)
    static func isPublicSuffix(_ domain: String) -> Bool {
        // Run by one owner each, and real sites themselves: gov.ru (the Russian state's sites, kremlin.ru aside)
        // and edu.ru (the federal education portal and the state's school sites).
        if ["gov.ru", "edu.ru"].contains(domain) { return false }
        let labels = domain.split(separator: ".").map(String.init)
        return labels.count == 2 && secondLevelSuffixes.contains(labels[0]) && labels[1].count == 2
    }

    /// "https://www.Gosuslugi.ru/path" → "gosuslugi.ru"; "госуслуги.рф" → "xn--c1aapkosapc.xn--p1ai". Nil when it is not a domain.
    static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let i = s.firstIndex(where: { "/?#".contains($0) }) { s = String(s[..<i]) }
        if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        if let colon = s.lastIndex(of: ":"), s[s.index(after: colon)...].allSatisfy(\.isNumber) { s = String(s[..<colon]) }
        // Full-width and ideographic dots.
        s = s.replacingOccurrences(of: "。", with: ".").replacingOccurrences(of: "．", with: ".").replacingOccurrences(of: "｡", with: ".")
        if s.hasPrefix("*.") { s.removeFirst(2) }
        if s.hasPrefix(".") { s.removeFirst() }
        if s.hasSuffix(".") { s.removeLast() }
        guard !s.isEmpty, !s.contains("*") else { return nil }

        // IDN: let Foundation apply UTS #46 mapping + Punycode.
        if !s.unicodeScalars.allSatisfy(\.isASCII) {
            guard let encoded = URLComponents(string: "https://" + s)?.encodedHost, encoded.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
            s = encoded
        }
        s = s.lowercased()

        var labels = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        // "www.gosuslugi.ru" → "gosuslugi.ru", but never "www.co.uk" → "co.uk" (that would catch a whole country zone).
        if labels.first == "www" && labels.count >= 3 {
            let rest = labels.dropFirst()
            if !(rest.count == 2 && secondLevelSuffixes.contains(rest.first!)) { labels.removeFirst() }
        }
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 }) else { return nil }
        for label in labels {
            guard label.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }),
                  !label.hasPrefix("-"), !label.hasSuffix("-") else { return nil }
        }
        guard let tld = labels.last, !tld.allSatisfy(\.isNumber) else { return nil }
        let result = labels.joined(separator: ".")
        return result.count <= 253 ? result : nil
    }
}
