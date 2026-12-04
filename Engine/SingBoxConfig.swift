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

        // Outbounds
        var outbounds: [[String: Any]] = [["type": "direct", "tag": "direct"]]
        // WireGuard is an endpoint in sing-box 1.11+, not an outbound; rules and groups use its tag the same way.
        var endpoints: [[String: Any]] = []
        for e in plan.exits {
            if let p = e.proxy { outbounds.append(proxyOutbound(e, p, via: e.via.flatMap(plan.exit))) }
            else if let members = e.group, !members.isEmpty { outbounds.append(groupOutbound(e, members: members.compactMap(plan.exit))) }
            else if let srv = e.server, srv.kind == .wireguard { endpoints.append(wireGuardEndpoint(e, srv)) }
            else if let srv = e.server { outbounds.append(serverOutbound(e, srv)) }
            else { outbounds.append(vlessOutbound(e)) }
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
                "clash_api": ["external_controller": "127.0.0.1:\(plan.controllerPort)", "secret": plan.controllerSecret],
            ],
        ]
        if !endpoints.isEmpty { config["endpoints"] = endpoints }
        return config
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
