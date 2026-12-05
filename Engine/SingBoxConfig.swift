import Foundation

/// Builds the sing-box 1.14 config for a routing plan.
///
/// - One TUN inbound catches every app. LAN ranges and Tailscale stay outside it, but 172.31.255.0/24 (the TUN's
///   own subnet and the DNS address the helper points macOS at) goes inside.
/// - One loopback SOCKS inbound per exit, usable only by the Lanes app, to check each exit's IP.
/// - Fake IP DNS: apps get placeholder addresses and the real lookup happens on the VPS (or on the RU
///   resolver for direct traffic), so routed apps never resolve on the home IP.
/// - Exit server names and the captive check ask the network's own resolver first, the configured one second.
/// - Rule order: DNS → probes → LAN → DoH block → sites (optionally per app) → apps → default.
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
            case .unknownExit(let w): return "Правило «\(w)» ссылается на удалённый сервер"
            case .emptySite(let w): return "В группе сайтов «\(w)» нет ни одного корректного домена или IP"
            case .duplicateExit(let w): return "Сервер «\(w)» добавлен дважды"
            case .portClash: return "Порт управления пересекается с портами проверки серверов"
            case .tooManyExits: return "Не больше \(RoutingPlan.maxExits) серверов"
            case .emptyExit(let w): return "У сервера «\(w)» нет ни ссылки, ни прокси"
            case .badChain(let w): return "Прокси «\(w)» можно пустить только через существующий сервер (не прокси) или авто-группу"
            case .badGroup(let w): return "В авто-группе «\(w)» должны быть только существующие серверы (не прокси и не группы)"
            }
        }
    }

    /// The TUN's own subnet and the DNS address macOS is pointed at. The top /30 of 172.16.0.0/12: Wi‑Fi networks
    /// live in 192.168/16, 10/8 and the low 172.16–172.20 range (172.19 broke on some), while 10/8 and
    /// 100.64/10 (Tailscale) must stay off the TUN as a whole.
    static let tunAddress = "172.31.255.1/30"
    static let tunDNS = "172.31.255.2"
    /// DNS addresses earlier versions pointed macOS at: still ours when DNS is restored after an upgrade.
    static let legacyTunDNS = ["172.19.0.2"]
    /// Fake IP pool. /16, not /15: OrbStack and others use 198.19.0.0/16.
    static let fakeIPRange = "198.18.0.0/16"

    /// Ranges kept off the TUN (and open in pf). 172.16.0.0/12 is split around 172.31.255.0/24, the TUN's own.
    static let lanRanges = [
        "10.0.0.0/8",
        "172.16.0.0/13", "172.24.0.0/14", "172.28.0.0/15", "172.30.0.0/16", "172.31.0.0/17", "172.31.128.0/18",
        "172.31.192.0/19", "172.31.224.0/20", "172.31.240.0/21", "172.31.248.0/22", "172.31.252.0/23", "172.31.254.0/24",
        "192.168.0.0/16", "169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32",
        // Tailscale and other overlay VPNs (shared address space): they bring their own tunnel.
        "100.64.0.0/10",
        "fc00::/7", "fe80::/10", "ff00::/8",
    ]
    /// Tailscale MagicDNS: the only DNS server outside the TUN apps may ask.
    static let tailscaleDNS = "100.100.100.100"

    /// Names that only the local network can answer.
    static let lanSuffixes = ["lan", "home.arpa", "internal", "localdomain", "fritz.box", "router", "captive.apple.com"]
    /// Names only the home router can answer.
    static let routerDNSSuffixes = ["lan", "home.arpa", "internal", "localdomain", "fritz.box", "router"]
    /// macOS's captive-portal check. Asked of the network's resolver first (a portal network may allow no other),
    /// then of the configured one: a router that ignores the engine's DHCP query once left it unresolved,
    /// and macOS then decided the Wi‑Fi had no internet.
    static let captiveHosts = ["captive.apple.com"]

    /// Browsers' own DNS-over-HTTPS gets real IPs and ECH keys past fake IP, so a routed site matches no rule.
    /// Firefox turns its DoH off when this canary does not resolve.
    static let dohCanary = "use-application-dns.net"
    /// Well-known DoH/DoT hosts (and their subdomains): unresolvable and unreachable for apps.
    static let dohDomains = [
        "dns.google", "dns.google.com", "cloudflare-dns.com", "mozilla.cloudflare-dns.com", "chrome.cloudflare-dns.com",
        "one.one.one.one", "dns.quad9.net", "dns11.quad9.net", "doh.opendns.com", "dns.nextdns.io",
        "doh.cleanbrowsing.org", "dns.adguard-dns.com", "doh.dns.sb", "dns.twnic.tw", "doh.mullvad.net",
    ]
    /// Public resolvers browsers reach by IP. Only TUN traffic on 443/853 is refused: the engine's own
    /// DNS (`remoteDNS`, often 1.1.1.1) is dialled by the engine and never passes route rules.
    static let dohIPs = [
        "1.1.1.1/32", "1.0.0.1/32", "8.8.8.8/32", "8.8.4.4/32", "9.9.9.9/32", "149.112.112.112/32",
        "2606:4700:4700::1111/128", "2606:4700:4700::1001/128", "2001:4860:4860::8888/128", "2001:4860:4860::8844/128",
    ]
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
            guard e.isServer || e.proxy != nil || e.isGroup else { throw BuildError.emptyExit(e.name) }
            // One kind per exit.
            guard [e.link != nil, e.server != nil, e.proxy != nil, e.isGroup].filter({ $0 }).count == 1 else { throw BuildError.emptyExit(e.name) }
            if let members = e.group, !members.isEmpty {
                // Servers only: no groups in groups, no proxies (their IP would change on a switch).
                guard e.via == nil, Set(members).count == members.count,
                      members.allSatisfy({ m in m != e.id && plan.exit(m)?.isServer == true }) else { throw BuildError.badGroup(e.name) }
            }
            if let via = e.via {
                // One hop only, through a server exit or an auto group of them: no loops, no proxy-through-proxy.
                guard e.proxy != nil, via != e.id, let hop = plan.exit(via), hop.isServer || hop.isGroup else { throw BuildError.badChain(e.name) }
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
        // An outbound's domain_resolver names one server and skips DNS rules. Exit names go to this loopback
        // DNS inbound instead, so the rules below can try the network's resolver and fall back to the configured one.
        // UDP on the controller's port: the clash API only holds TCP there, and the port is already checked against probes.
        let hosts = exitHosts(plan)
        if !hosts.isEmpty {
            inbounds.append(["type": "direct", "tag": selfDNSInbound, "listen": "127.0.0.1", "listen_port": plan.controllerPort, "network": "udp"])
        }

        // Outbounds
        var outbounds: [[String: Any]] = [["type": "direct", "tag": "direct"]]
        // WireGuard is an endpoint in sing-box 1.11+, not an outbound; rules and groups use its tag the same way.
        var endpoints: [[String: Any]] = []
        for e in plan.exits {
            var o: [String: Any]
            if let p = e.proxy { o = proxyOutbound(e, p, via: e.via.flatMap(plan.exit)) }
            else if let members = e.group, !members.isEmpty { outbounds.append(groupOutbound(e, members: members.compactMap(plan.exit))); continue }
            else if let srv = e.server, srv.kind == .wireguard { o = wireGuardEndpoint(e, srv) }
            else if let srv = e.server { o = serverOutbound(e, srv) }
            else { o = vlessOutbound(e) }
            if let host = dialHost(e), !host.isEmpty, !isIPLiteral(host) { o["domain_resolver"] = exitResolver }
            if o["type"] as? String == "wireguard" { endpoints.append(o) } else { outbounds.append(o) }
        }

        // Route rules
        var rules: [[String: Any]] = [
            ["action": "sniff"],
            ["protocol": "dns", "action": "hijack-dns"],
        ]
        if !hosts.isEmpty { rules.append(["inbound": [selfDNSInbound], "action": "hijack-dns"]) }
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
            // Browsers' own DoH/DoT, by name (sniffed SNI or fake IP) and by the resolvers' IPs (TCP and QUIC).
            ["inbound": ["tun-in"], "domain_suffix": dohDomains, "action": "reject"],
            ["inbound": ["tun-in"], "ip_cidr": dohIPs, "port": [443, 853], "action": "reject"],
        ]
        var exitSiteDNS: [(domains: [String], exit: ExitProfile)] = []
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
            if case .exit(let id) = site.target, !domains.isEmpty, let e = plan.exit(id) { exitSiteDNS.append((domains, e)) }
        }
        for app in plan.apps {
            var rule: [String: Any] = ["process_path_regex": processRegexes(app.bundlePath)]
            rule.merge(try outbound(app.target, app.displayName)) { $1 }
            rules.append(rule)
        }

        var route: [String: Any] = [
            "auto_detect_interface": true,
            // IPv4 only: with prefer_ipv4 the engine also waits for the AAAA answer, and mobile networks (an iPhone
            // hotspot in Russia, December 2026) drop AAAA queries for many domains: every first visit to a direct site
            // then hung for the 10 s DNS timeout. Direct traffic always has IPv4; prefer_ipv4 used it anyway.
            "default_domain_resolver": ["server": "dns-direct", "strategy": "ipv4_only"],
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
            // The network's own resolver, learnt over DHCP. Not `local`: that follows the system DNS, which points into the TUN.
            ["type": "dhcp", "tag": "dns-lan"],
            ["type": "fakeip", "tag": "dns-fake", "inet4_range": fakeIPRange, "inet6_range": "2001:2::/48"],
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
        // Sites sent to an exit: their MX/TXT/SRV… lookups go through that exit too, never in plain text from the home IP.
        var siteDNSRules: [[String: Any]] = []
        for (domains, e) in exitSiteDNS {
            let tag = e.id == remoteExit?.id ? "dns-remote" : "dns-via-" + e.tag
            if !servers.contains(where: { $0["tag"] as? String == tag }) {
                servers.append(["type": "https", "tag": tag, "server": plan.remoteDNS, "detour": e.tag])
            }
            siteDNSRules.append(["domain_suffix": domains, "action": "route", "server": tag])
        }
        if !hosts.isEmpty {
            servers.append(["type": "udp", "tag": selfDNSServer, "server": "127.0.0.1", "server_port": plan.controllerPort])
        }
        let networkFirst = captiveHosts + hosts
        var dnsRules: [[String: Any]] = [
            // Apple's documented opt-out: Private Relay would tunnel past every rule here.
            ["domain": ["mask.icloud.com", "mask-h2.icloud.com"], "action": "predefined", "rcode": "NXDOMAIN"],
            ["domain": [dohCanary], "action": "predefined", "rcode": "NXDOMAIN"],
            ["domain_suffix": dohDomains, "action": "predefined", "rcode": "NXDOMAIN"],
            ["domain_suffix": privateReverseSuffixes, "action": "predefined", "rcode": "NXDOMAIN"],
            ["domain_suffix": routerDNSSuffixes, "action": "route", "server": "dns-lan"],
            // Captive check and exit servers: the network's resolver first (some networks allow no other),
            // its answer is used whenever it gives one; otherwise the configured resolver, IPv4 only
            // (some mobile networks drop AAAA queries to outside resolvers, a 10 s wait each).
            ["domain": networkFirst, "action": "evaluate", "server": "dns-lan"],
            ["domain": networkFirst, "match_response": true, "response_rcode": "NOERROR", "action": "respond"],
            ["domain": networkFirst, "query_type": ["AAAA"], "action": "predefined", "rcode": "NOERROR"],
            ["domain": networkFirst, "action": "route", "server": "dns-direct"],
            // HTTPS/SVCB records carry real IP hints and ECH keys that bypass fake IP and SNI rules.
            ["query_type": ["HTTPS", "SVCB"], "action": "predefined", "rcode": "NOERROR"],
            ["query_type": ["A", "AAAA"], "action": "route", "server": "dns-fake"],
        ]
        dnsRules += siteDNSRules

        var config: [String: Any] = [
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
                // CORS limited to the API's own origin: no web page may read it (the default is "*").
                "clash_api": ["external_controller": "127.0.0.1:\(plan.controllerPort)", "secret": plan.controllerSecret,
                              "access_control_allow_origin": ["http://127.0.0.1:\(plan.controllerPort)"],
                              "access_control_allow_private_network": false],
            ],
        ]
        if !endpoints.isEmpty { config["endpoints"] = endpoints }
        return config
    }

    static let selfDNSInbound = "dns-self-in"
    static let selfDNSServer = "dns-self"
    /// Exit server names: through the DNS rules (network resolver first), IPv4 preferred, IPv6 if that is all there is.
    /// Direct sites keep `ipv4_only` on the route's default resolver.
    static let exitResolver: [String: Any] = ["server": selfDNSServer, "strategy": "prefer_ipv4"]

    /// The host the engine itself dials for this exit; nil for groups and for proxies reached through another exit
    /// (that exit's server resolves the name).
    static func dialHost(_ e: ExitProfile) -> String? {
        if let p = e.proxy { return e.via == nil ? p.host : nil }
        if let s = e.server { return s.host }
        return e.link?.host
    }

    /// Exit server names the engine resolves itself, as written and lowercased (DNS rules match the name as asked).
    static func exitHosts(_ plan: RoutingPlan) -> [String] {
        var out: [String] = []
        for e in plan.exits {
            guard let h = dialHost(e), !h.isEmpty, !isIPLiteral(h) else { continue }
            for v in [h, h.lowercased()] where !out.contains(v) { out.append(v) }
        }
        return out
    }

    static func isIPLiteral(_ s: String) -> Bool {
        var a4 = in_addr(), a6 = in6_addr()
        return inet_pton(AF_INET, s, &a4) == 1 || inet_pton(AF_INET6, s, &a6) == 1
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

    /// Matches the app binary and every helper inside its bundle (Chrome does its networking in a helper), or
    /// everything in a folder. A rule for a single program file (a command-line tool, an interpreter) matches it exactly.
    static func processRegex(_ bundlePath: String) -> String {
        var p = bundlePath
        while p.hasSuffix("/") { p.removeLast() }
        // Go RE2 syntax: escape only its metacharacters.
        let escaped = p.map { #"\.+*?()|[]{}^$"#.contains($0) ? "\\\($0)" : String($0) }.joined()
        var dir: ObjCBool = false
        if FileManager.default.fileExists(atPath: p, isDirectory: &dir), !dir.boolValue { return "^" + escaped + "$" }
        return "^" + escaped + "/"
    }

    /// Auto group: sing-box tests every member each minute, keeps the current one while it works,
    /// and moves to the fastest working one when it fails (or is 300 ms slower).
    static func groupOutbound(_ e: ExitProfile, members: [ExitProfile]) -> [String: Any] {
        ["type": "urltest", "tag": e.tag, "outbounds": members.map(\.tag),
         "url": "https://www.gstatic.com/generate_204", "interval": "3m", "tolerance": 300,
         "idle_timeout": "30m", "interrupt_exist_connections": false]
    }

    /// SOCKS5 or HTTP proxy. With `via`, sing-box dials the proxy through that VLESS exit.
    static func proxyOutbound(_ e: ExitProfile, _ p: ProxyServer, via: ExitProfile?) -> [String: Any] {
        var o: [String: Any] = ["type": p.kind == .http ? "http" : "socks", "tag": e.tag, "server": p.host, "server_port": p.port]
        if p.kind == .socks5 { o["version"] = "5" }
        if let u = p.username { o["username"] = u }
        if let pw = p.password { o["password"] = pw }
        if p.usesTLS, let name = p.tlsServerName {
            var tls: [String: Any] = ["enabled": true, "server_name": name]
            if let pin = p.tlsPin { tls["certificate_public_key_sha256"] = [pin] }
            o["tls"] = tls
        }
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
            o["tls"] = tlsOptions(security: l.security, sni: l.sni, alpn: l.alpn, insecure: l.allowInsecure,
                                  fingerprint: l.fingerprint, publicKey: l.publicKey, shortID: l.shortID)
        }
        if let t = transportOptions(l.transport) { o["transport"] = t }
        return o
    }

    static func tlsOptions(security: VLESSLink.Security, sni: String?, alpn: [String], insecure: Bool,
                           fingerprint: String?, publicKey: String?, shortID: String?) -> [String: Any] {
        var tls: [String: Any] = ["enabled": true]
        if let sni { tls["server_name"] = sni }
        if !alpn.isEmpty { tls["alpn"] = alpn }
        if insecure && security == .tls { tls["insecure"] = true }
        if security == .reality || fingerprint != nil {
            tls["utls"] = ["enabled": true, "fingerprint": fingerprint ?? "chrome"]
        }
        if security == .reality {
            var reality: [String: Any] = ["enabled": true, "public_key": publicKey ?? ""]
            if let shortID { reality["short_id"] = shortID }
            tls["reality"] = reality
        }
        return tls
    }

    static func transportOptions(_ transport: VLESSLink.Transport) -> [String: Any]? {
        switch transport {
        case .tcp: return nil
        case let .ws(path, host, early):
            var t: [String: Any] = ["type": "ws", "path": path]
            if let host { t["headers"] = ["Host": host] }
            if let early { t["max_early_data"] = early; t["early_data_header_name"] = "Sec-WebSocket-Protocol" }
            return t
        case let .grpc(service):
            return ["type": "grpc", "service_name": service]
        case let .http(path, hosts):
            var t: [String: Any] = ["type": "http", "path": path]
            if !hosts.isEmpty { t["host"] = hosts }
            return t
        case let .httpUpgrade(path, host):
            var t: [String: Any] = ["type": "httpupgrade", "path": path]
            if let host { t["host"] = host }
            return t
        }
    }

    /// WireGuard endpoint: one peer that takes all traffic (the server).
    static func wireGuardEndpoint(_ e: ExitProfile, _ s: ServerLink) -> [String: Any] {
        var peer: [String: Any] = [
            "address": s.host, "port": s.port, "public_key": s.publicKey ?? "",
            "allowed_ips": ["0.0.0.0/0", "::/0"], "persistent_keepalive_interval": 25,
        ]
        if let psk = s.preSharedKey { peer["pre_shared_key"] = psk }
        if !s.reserved.isEmpty { peer["reserved"] = s.reserved }
        var o: [String: Any] = [
            "type": "wireguard", "tag": e.tag, "system": false,
            "address": s.localAddresses, "private_key": s.password, "peers": [peer],
        ]
        if let mtu = s.mtu { o["mtu"] = mtu }
        return o
    }

    /// Hysteria2, Hysteria, TUIC, AnyTLS, Trojan, Shadowsocks and VMess outbounds.
    static func serverOutbound(_ e: ExitProfile, _ s: ServerLink) -> [String: Any] {
        var o: [String: Any] = ["tag": e.tag, "server": s.host, "server_port": s.port]
        switch s.kind {
        case .hysteria2:
            o["type"] = "hysteria2"
            o["password"] = s.password
            if !s.serverPorts.isEmpty { o["server_ports"] = s.serverPorts; o["hop_interval"] = "30s" }
            if let obfs = s.obfsPassword { o["obfs"] = ["type": "salamander", "password": obfs] }
            var tls: [String: Any] = ["enabled": true, "alpn": s.alpn.isEmpty ? ["h3"] : s.alpn]
            if let sni = s.sni { tls["server_name"] = sni }
            if s.allowInsecure { tls["insecure"] = true }
            o["tls"] = tls
            return o
        case .hysteria:
            o["type"] = "hysteria"
            if !s.password.isEmpty { o["auth_str"] = s.password }
            o["up_mbps"] = s.upMbps
            o["down_mbps"] = s.downMbps
            if !s.serverPorts.isEmpty { o["server_ports"] = s.serverPorts; o["hop_interval"] = "30s" }
            if let obfs = s.obfsPassword { o["obfs"] = obfs }
            var tls: [String: Any] = ["enabled": true, "alpn": s.alpn.isEmpty ? ["hysteria"] : s.alpn]
            if let sni = s.sni { tls["server_name"] = sni }
            if s.allowInsecure { tls["insecure"] = true }
            o["tls"] = tls
            return o
        case .tuic:
            o["type"] = "tuic"
            o["uuid"] = s.uuid
            o["password"] = s.password
            if let c = s.congestion { o["congestion_control"] = c }
            if let m = s.udpRelayMode { o["udp_relay_mode"] = m }
            var tls: [String: Any] = ["enabled": true, "alpn": s.alpn.isEmpty ? ["h3"] : s.alpn]
            if let sni = s.sni { tls["server_name"] = sni }
            if s.allowInsecure { tls["insecure"] = true }
            o["tls"] = tls
            return o
        case .wireguard:
            // Built as an endpoint (wireGuardEndpoint); never reached for a valid plan.
            return ["type": "block", "tag": e.tag]
        case .anytls:
            o["type"] = "anytls"
            o["password"] = s.password
        case .shadowsocks:
            o["type"] = "shadowsocks"
            o["method"] = s.method
            o["password"] = s.password
            if let plugin = s.plugin {
                o["plugin"] = plugin
                // Filtered again here: plans saved before 0.7 may still carry a file path.
                if let opts = s.pluginOpts.map(ServerLink.safePluginOpts), !opts.isEmpty { o["plugin_opts"] = opts }
            }
            return o
        case .trojan:
            o["type"] = "trojan"
            o["password"] = s.password
        case .vmess:
            o["type"] = "vmess"
            o["uuid"] = s.uuid
            o["security"] = s.method
            o["alter_id"] = s.alterID
            o["packet_encoding"] = "xudp"
        }
        if s.security != .none {
            o["tls"] = tlsOptions(security: s.security, sni: s.sni, alpn: s.alpn, insecure: s.allowInsecure,
                                  fingerprint: s.fingerprint, publicKey: s.publicKey, shortID: s.shortID)
        }
        if let t = transportOptions(s.transport) { o["transport"] = t }
        return o
    }
}
