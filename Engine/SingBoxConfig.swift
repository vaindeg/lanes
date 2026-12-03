import Foundation

/// Builds the sing-box 1.14 config for a routing plan.
///
/// - One TUN inbound catches every app. LAN ranges stay outside it, but 172.19.0.0/16 (the TUN's own
///   subnet and the DNS address the helper points macOS at) goes inside.
/// - One loopback SOCKS inbound per exit, usable only by the Lanes app, to check each exit's IP.
/// - Fake IP DNS: apps get placeholder addresses and the real lookup happens on the VPS (or on the RU
///   resolver for direct traffic), so routed apps never resolve on the home IP.
/// - Rule order: DNS → LAN → probes → sites (optionally per app) → apps → default.
enum SingBoxConfig {
    enum BuildError: Error, LocalizedError, Equatable {
        case unknownExit(String)
        case emptySite(String)
        case duplicateExit(String)
        case portClash
        case tooManyExits
        case emptyExit(String)
        case badChain(String)
        case badGroup(String)

        var errorDescription: String? {
            switch self {
            case .unknownExit(let w): return "Правило «\(w)» ссылается на удалённый выход"
            case .emptySite(let w): return "В группе сайтов «\(w)» нет ни одного корректного домена или IP"
            case .duplicateExit(let w): return "Выход «\(w)» добавлен дважды"
            case .portClash: return "Порт управления пересекается с портами проверки выходов"
            case .tooManyExits: return "Не больше \(RoutingPlan.maxExits) выходов"
            case .emptyExit(let w): return "У выхода «\(w)» нет ни ссылки, ни прокси"
            case .badChain(let w): return "Прокси «\(w)» можно пустить только через существующий VLESS-выход или авто-группу"
            case .badGroup(let w): return "В авто-группе «\(w)» должны быть только существующие VLESS-выходы"
            }
        }
    }

    /// The TUN's own subnet and the DNS address macOS is pointed at.
    static let tunAddress = "172.19.0.1/30"
    static let tunDNS = "172.19.0.2"

    /// Private ranges kept off the TUN. 172.16.0.0/12 is split around 172.19.0.0/16.
    static let lanRanges = [
        "10.0.0.0/8", "172.16.0.0/15", "172.18.0.0/16", "172.20.0.0/14", "172.24.0.0/13",
        "192.168.0.0/16", "169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32",
        "fc00::/7", "fe80::/10", "ff00::/8",
    ]

    /// Names that only the local network can answer.
    static let lanSuffixes = ["lan", "home.arpa", "internal", "localdomain", "fritz.box", "router", "captive.apple.com"]
    /// Names only the home router can answer. captive.apple.com is not here: a router that ignores
    /// DHCP-INFORM left it unresolved, and macOS then decided the Wi‑Fi had no internet.
    static let routerDNSSuffixes = ["lan", "home.arpa", "internal", "localdomain", "fritz.box", "router"]
    /// Reverse lookups of private addresses (Bonjour asks them constantly); no public resolver can answer them.
    static let privateReverseSuffixes = ["10.in-addr.arpa", "168.192.in-addr.arpa", "254.169.in-addr.arpa"]
        + (16...31).map { "\($0).172.in-addr.arpa" } + ["d.f.ip6.arpa", "8.e.f.ip6.arpa", "9.e.f.ip6.arpa", "a.e.f.ip6.arpa", "b.e.f.ip6.arpa"]

    static func json(_ plan: RoutingPlan) throws -> Data {
        try JSONSerialization.data(withJSONObject: build(plan), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    static func build(_ plan: RoutingPlan) throws -> [String: Any] {
        guard plan.exits.count <= RoutingPlan.maxExits else { throw BuildError.tooManyExits }
        var seen = Set<UUID>()
        for e in plan.exits where !seen.insert(e.id).inserted { throw BuildError.duplicateExit(e.name) }
        let probeRange = plan.probeBasePort..<(plan.probeBasePort + max(plan.exits.count, 1))
        if probeRange.contains(plan.controllerPort) { throw BuildError.portClash }
        for e in plan.exits {
            guard e.link != nil || e.proxy != nil || e.isGroup else { throw BuildError.emptyExit(e.name) }
            if let members = e.group, !members.isEmpty {
                // VLESS servers only: no groups in groups, no proxies (their IP would change on a switch).
                guard e.link == nil, e.proxy == nil, e.via == nil, Set(members).count == members.count,
                      members.allSatisfy({ m in m != e.id && plan.exit(m)?.link != nil }) else { throw BuildError.badGroup(e.name) }
            }
            if let via = e.via {
                // One hop only, through a VLESS exit or an auto group of them: no loops, no proxy-through-proxy.
                guard e.proxy != nil, via != e.id, let hop = plan.exit(via), hop.link != nil || hop.isGroup else { throw BuildError.badChain(e.name) }
            }
        }

        func outbound(_ target: RouteTarget, _ owner: String) throws -> [String: Any] {
            switch target {
            case .direct: return ["action": "route", "outbound": "direct"]
            case .block: return ["action": "reject"]
            case .exit(let id):
                guard let e = plan.exit(id) else { throw BuildError.unknownExit(owner) }
                return ["action": "route", "outbound": e.tag]
            }
        }

        // Inbounds
        var inbounds: [[String: Any]] = [[
            "type": "tun", "tag": "tun-in",
            "interface_name": plan.tunName,
            "address": [tunAddress, "fdfe:dcba:9876::1/126"],
            "mtu": 9000,
            "auto_route": true,
            "strict_route": true,
            // gvisor for TCP too: in the "mixed" stack TCP goes through the macOS kernel ("system"),
            // and live tests saw TCP stall for the first minute while UDP through gvisor worked at once.
            "stack": "gvisor",
            "route_exclude_address": lanRanges,
        ]]
        for e in plan.exits {
            inbounds.append(["type": "socks", "tag": e.probeTag, "listen": "127.0.0.1", "listen_port": plan.probePort(for: e)!])
        }

        // Outbounds
        var outbounds: [[String: Any]] = [["type": "direct", "tag": "direct"]]
        outbounds += plan.exits.map { e in
            if let p = e.proxy { return proxyOutbound(e, p, via: e.via.flatMap(plan.exit)) }
            if let members = e.group, !members.isEmpty { return groupOutbound(e, members: members.compactMap(plan.exit)) }
            return vlessOutbound(e)
        }

        // Route rules
        var rules: [[String: Any]] = [
            ["action": "sniff"],
            ["protocol": "dns", "action": "hijack-dns"],
        ]
        // Probe ports come before the LAN rules: otherwise any local process could use them to reach the LAN as root.
        if !plan.exits.isEmpty {
            let probes = plan.exits.map(\.probeTag)
            if let client = plan.probeClientPath, !client.isEmpty {
                for e in plan.exits {
                    rules.append(["inbound": [e.probeTag], "process_path_regex": processRegexes(client), "action": "route", "outbound": e.tag])
                }
            }
            // Anything else on a probe port (another app, another user) is refused.
            rules.append(["inbound": probes, "action": "reject"])
        }
        rules += [
            ["ip_is_private": true, "action": "route", "outbound": "direct"],
            ["domain_suffix": lanSuffixes, "action": "route", "outbound": "direct"],
            // Hotel/café Wi-Fi login window: the portal is only reachable directly and through the network's own DNS.
            ["process_path_regex": [captivePortalRegex], "action": "resolve", "server": "dns-lan"],
            ["process_path_regex": [captivePortalRegex], "action": "route", "outbound": "direct"],
        ]
        for site in plan.sites {
            let entries = site.domains.compactMap(SiteEntry.parse)
            var domains: [String] = [], cidrs: [String] = []
            for entry in entries {
                switch entry {
                case .domain(let d): if !domains.contains(d) { domains.append(d) }
                case .cidr(let c): if !cidrs.contains(c) { cidrs.append(c) }
                }
            }
            guard !domains.isEmpty || !cidrs.isEmpty else { throw BuildError.emptySite(site.name) }
            var rule: [String: Any] = [:]
            if !domains.isEmpty { rule["domain_suffix"] = domains }
            if !cidrs.isEmpty { rule["ip_cidr"] = cidrs }
            if !site.onlyApps.isEmpty { rule["process_path_regex"] = site.onlyApps.flatMap(processRegexes) }
            rule.merge(try outbound(site.target, site.name)) { $1 }
            rules.append(rule)
        }
        for app in plan.apps {
            var rule: [String: Any] = ["process_path_regex": processRegexes(app.bundlePath)]
            rule.merge(try outbound(app.target, app.displayName)) { $1 }
            rules.append(rule)
        }

        var route: [String: Any] = [
            "auto_detect_interface": true,
            "default_domain_resolver": ["server": "dns-direct", "strategy": "prefer_ipv4"],
        ]
        switch plan.defaultTarget {
        case .direct: route["final"] = "direct"
        case .exit(let id):
            guard let e = plan.exit(id) else { throw BuildError.unknownExit("Остальные приложения") }
            if e.proxy != nil {
                // Plain proxies rarely carry UDP (HTTP never, many SOCKS refuse it). Sending that UDP direct would
                // show the home IP (a STUN/WebRTC test saw it), so it is refused: browsers and calls fall back to TCP
                // through the proxy. Only the system clock (timed/sntp, port 123) goes direct: a web page can't use that hole.
                // LAN, DNS and apps with their own rule are matched earlier and are not affected.
                rules.append(["network": ["udp"], "port": [123], "process_path": ntpClients, "action": "route", "outbound": "direct"])
                rules.append(["network": ["udp"], "action": "reject"])
            }
            route["final"] = e.tag
        case .block:
            rules.append(["action": "reject"])
            route["final"] = "direct"
        }
        route["rules"] = rules

        // DNS
        var servers: [[String: Any]] = [
            ["type": "udp", "tag": "dns-direct", "server": plan.directDNS],
            ["type": "dhcp", "tag": "dns-lan"],
            ["type": "fakeip", "tag": "dns-fake", "inet4_range": "198.18.0.0/15", "inet6_range": "2001:2::/48"],
        ]
        // Other lookups (A/AAAA get fake IPs below) go through the exit only when everything else does;
        // otherwise one broken exit would break DNS for the whole Mac.
        let remoteExit: ExitProfile? = {
            if case .exit(let id) = plan.defaultTarget, let e = plan.exit(id) { return e }
            return nil
        }()
        if let e = remoteExit {
            servers.append(["type": "https", "tag": "dns-remote", "server": plan.remoteDNS, "detour": e.tag])
        }
        let dnsRules: [[String: Any]] = [
            // Apple's documented opt-out: Private Relay would tunnel past every rule here.
            ["domain": ["mask.icloud.com", "mask-h2.icloud.com"], "action": "predefined", "rcode": "NXDOMAIN"],
            ["domain_suffix": privateReverseSuffixes, "action": "predefined", "rcode": "NXDOMAIN"],
            ["domain_suffix": routerDNSSuffixes, "action": "route", "server": "dns-lan"],
            ["domain": ["captive.apple.com"], "action": "route", "server": "dns-direct"],
            // HTTPS/SVCB records carry real IP hints and ECH keys that bypass fake IP and SNI rules.
            ["query_type": ["HTTPS", "SVCB"], "action": "predefined", "rcode": "NOERROR"],
            ["query_type": ["A", "AAAA"], "action": "route", "server": "dns-fake"],
        ]

        return [
            "log": ["level": "info", "timestamp": true],
            "dns": [
                "servers": servers,
                "rules": dnsRules,
                "final": remoteExit == nil ? "dns-direct" : "dns-remote",
            ],
            "inbounds": inbounds,
            "outbounds": outbounds,
            "route": route,
            "experimental": [
                "cache_file": ["enabled": true, "path": plan.cachePath, "store_fakeip": true],
                "clash_api": ["external_controller": "127.0.0.1:\(plan.controllerPort)", "secret": plan.controllerSecret],
            ],
        ]
    }

    /// Processes allowed to sync the clock directly when the default exit can't carry UDP.
    static let ntpClients = ["/usr/libexec/timed", "/usr/bin/sntp"]
    static let captivePortalRegex = "^/System/Library/CoreServices/Captive Network Assistant\\.app/"

    /// The bundle path as given and, if it is a symlink (Safari, Setapp, Homebrew installs), the real path sing-box sees.
    static func processRegexes(_ bundlePath: String) -> [String] {
        var out = [processRegex(bundlePath)]
        let real = URL(fileURLWithPath: bundlePath).resolvingSymlinksInPath().path
        if real != bundlePath, !real.isEmpty { out.append(processRegex(real)) }
        return out
    }

    /// Matches the app binary and every helper inside its bundle (Chrome does its networking in a helper).
    static func processRegex(_ bundlePath: String) -> String {
        var p = bundlePath
        while p.hasSuffix("/") { p.removeLast() }
        // Go RE2 syntax: escape only its metacharacters.
        let escaped = p.map { #"\.+*?()|[]{}^$"#.contains($0) ? "\\\($0)" : String($0) }.joined()
        return "^" + escaped + "/"
    }

    /// Auto group: sing-box tests every member each minute, keeps the current one while it works,
    /// and moves to the fastest working one when it fails (or is 300 ms slower).
    static func groupOutbound(_ e: ExitProfile, members: [ExitProfile]) -> [String: Any] {
        ["type": "urltest", "tag": e.tag, "outbounds": members.map(\.tag),
         "url": "https://www.gstatic.com/generate_204", "interval": "1m", "tolerance": 300,
         "idle_timeout": "30m", "interrupt_exist_connections": false]
    }

    /// SOCKS5 or HTTP proxy. With `via`, sing-box dials the proxy through that VLESS exit.
    static func proxyOutbound(_ e: ExitProfile, _ p: ProxyServer, via: ExitProfile?) -> [String: Any] {
        var o: [String: Any] = ["type": p.kind == .http ? "http" : "socks", "tag": e.tag, "server": p.host, "server_port": p.port]
        if p.kind == .socks5 { o["version"] = "5" }
        if let u = p.username { o["username"] = u }
        if let pw = p.password { o["password"] = pw }
        if let via { o["detour"] = via.tag }
        return o
    }

    static func vlessOutbound(_ e: ExitProfile) -> [String: Any] {
        guard let l = e.link else { return ["type": "block", "tag": e.tag] }
        var o: [String: Any] = [
            "type": "vless", "tag": e.tag,
            "server": l.host, "server_port": l.port,
            "uuid": l.uuid,
            "packet_encoding": "xudp",
        ]
        if let flow = l.flow, case .tcp = l.transport { o["flow"] = flow }

        if l.security != .none {
            var tls: [String: Any] = ["enabled": true]
            if let sni = l.sni { tls["server_name"] = sni }
            if !l.alpn.isEmpty { tls["alpn"] = l.alpn }
            if l.allowInsecure && l.security == .tls { tls["insecure"] = true }
            if l.security == .reality || l.fingerprint != nil {
                tls["utls"] = ["enabled": true, "fingerprint": l.fingerprint ?? "chrome"]
            }
            if l.security == .reality {
                var reality: [String: Any] = ["enabled": true, "public_key": l.publicKey ?? ""]
                if let sid = l.shortID { reality["short_id"] = sid }
                tls["reality"] = reality
            }
            o["tls"] = tls
        }

        switch l.transport {
        case .tcp: break
        case let .ws(path, host, early):
            var t: [String: Any] = ["type": "ws", "path": path]
            if let host { t["headers"] = ["Host": host] }
            if let early { t["max_early_data"] = early; t["early_data_header_name"] = "Sec-WebSocket-Protocol" }
            o["transport"] = t
        case let .grpc(service):
            o["transport"] = ["type": "grpc", "service_name": service]
        case let .http(path, hosts):
            var t: [String: Any] = ["type": "http", "path": path]
            if !hosts.isEmpty { t["host"] = hosts }
            o["transport"] = t
        case let .httpUpgrade(path, host):
            var t: [String: Any] = ["type": "httpupgrade", "path": path]
            if let host { t["host"] = host }
            o["transport"] = t
        }
        return o
    }
}
