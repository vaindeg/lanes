import Foundation

var failures = 0
func check(_ cond: Bool, _ name: String) { if cond { print("ok  ", name) } else { print("FAIL", name); failures += 1 } }

let uuid = "a1b2c3d4-0000-4000-8000-00000000abcd"
let pbk = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
let realityURI = "vless://\(uuid)@203.0.113.10:443?type=tcp&security=reality&pbk=\(pbk)&sid=0123abcd&sni=www.microsoft.com&fp=chrome&flow=xtls-rprx-vision&spx=%2F#NL%20%D0%90%D0%BC%D1%81%D1%82%D0%B5%D1%80%D0%B4%D0%B0%D0%BC"
let base = "vless://\(uuid)@1.2.3.4:443"

// MARK: Parsing
do {
    let l = try VLESSLink.parse(realityURI)
    check(l.host == "203.0.113.10" && l.port == 443, "host/port")
    check(l.security == .reality && l.publicKey == pbk && l.shortID == "0123abcd", "reality fields")
    check(l.sni == "www.microsoft.com" && l.fingerprint == "chrome" && l.flow == "xtls-rprx-vision", "sni/fp/flow")
    check(l.name == "NL Амстердам", "name from fragment")
} catch { check(false, "parse reality: \(error)") }
do {
    let l = try VLESSLink.parse("vless://A1B2C3D4-0000-4000-8000-00000000ABCD@[2001:db8::5]:8443?type=ws&security=tls&path=%2Fws%3Fed%3D2048&host=cdn.example.com")
    check(l.host == "2001:db8::5" && l.uuid == uuid, "ipv6 host, uuid lowercased")
    check(l.transport == .ws(path: "/ws", host: "cdn.example.com", earlyData: 2048), "ws early data split from path")
    check(l.sni == "cdn.example.com", "tls sni falls back to ws host")
} catch { check(false, "parse ws: \(error)") }
func parses(_ s: String, _ name: String, _ test: (VLESSLink) -> Bool) {
    do { check(test(try VLESSLink.parse(s)), name) } catch { check(false, "\(name): \(error)") }
}
func fails(_ s: String, _ name: String, _ match: ((VLESSLink.ParseError) -> Bool)? = nil) {
    do { _ = try VLESSLink.parse(s); check(false, name) }
    catch let err as VLESSLink.ParseError { check(match?(err) ?? true, "\(name) (\(err))") }
    catch { check(false, name) }
}
parses(realityURI.replacingOccurrences(of: "&", with: "&amp;"), "&amp; from copied HTML") { $0.shortID == "0123abcd" && $0.flow == "xtls-rprx-vision" }
parses(" \n" + realityURI + "\n ", "surrounding whitespace") { $0.port == 443 }
parses(realityURI.replacingOccurrences(of: "fp=chrome", with: "fp=bogus"), "unknown fp dropped") { $0.fingerprint == nil }
parses(realityURI.replacingOccurrences(of: "fp=chrome", with: "fp=randomizednoalpn"), "randomizednoalpn → randomized") { $0.fingerprint == "randomized" }
parses(realityURI.replacingOccurrences(of: "xtls-rprx-vision", with: "xtls-rprx-vision-udp443"), "vision-udp443 → vision") { $0.flow == "xtls-rprx-vision" }
parses("\(base)?type=ws&security=tls&sni=a.com&flow=xtls-rprx-vision", "flow dropped on ws") { $0.flow == nil }
parses("\(base)?type=grpc&security=tls&sni=a.com&serviceName=svc", "grpc") { $0.transport == .grpc(service: "svc") }
parses("\(base)?type=httpupgrade&security=tls&host=h.com&path=%2Fup", "httpupgrade") { $0.transport == .httpUpgrade(path: "/up", host: "h.com") }
parses("\(base)?type=h2&security=tls&host=a.com,b.com", "h2 hosts") { if case .http(_, let h) = $0.transport { return h == ["a.com", "b.com"] } else { return false } }
parses("vless://\(uuid)@xn--c1aapkosapc.xn--p1ai:443?security=tls", "punycode host stays encoded") { $0.host == "xn--c1aapkosapc.xn--p1ai" }
parses("vless://some-user-id@1.2.3.4:443?security=tls&sni=a.com", "non-uuid user id accepted") { $0.uuid == "some-user-id" }
fails("vmess://abc", "rejects vmess") { $0 == .notVLESS }
fails("vless://\(String(repeating: "a", count: 200))@1.2.3.4:443", "rejects huge user id") { $0 == .badUUID }
fails("\(base)?security=reality&sni=a.com", "reality needs pbk") { $0 == .missingRealityKey }
fails("\(base)?security=reality&sni=a.com&pbk=abc", "reality pbk must be 32 bytes") { $0 == .missingRealityKey }
fails("\(base)?security=reality&pbk=\(pbk)", "reality needs sni") { $0 == .realityNeedsSNI }
fails("\(base)?security=reality&sni=a.com&pbk=\(pbk)&sid=abc", "odd sid rejected") { $0 == .badShortID }
fails("\(base)?security=reality&sni=a.com&pbk=\(pbk)&sid=zz", "non-hex sid rejected") { $0 == .badShortID }
fails("\(base)?security=reality&sni=a.com&pbk=\(pbk)&sid=0123456789abcdef00", "long sid rejected") { $0 == .badShortID }
fails("\(base)?security=reality&sni=a.com&pbk=\(pbk)&type=ws", "reality+ws rejected")
fails("\(base)?type=kcp", "rejects kcp") { $0 == .unsupportedTransport("kcp") }
fails("\(base)?type=xhttp&security=tls&sni=a.com", "rejects xhttp")
fails("\(base)?security=tls&sni=a.com&encryption=mlkem768x25519plus", "rejects vless encryption") { if case .unsupportedEncryption = $0 { return true }; return false }
fails("\(base)?security=tls&sni=a.com&flow=xtls-rprx-direct", "rejects old flow") { if case .unsupportedFlow = $0 { return true }; return false }
fails("\(base)?security=none&flow=xtls-rprx-vision", "flow without tls rejected")

// MARK: Domains and IPs
check(DomainName.normalize("https://www.Gosuslugi.ru/path?x=1") == "gosuslugi.ru", "normalize url, strip www")
check(DomainName.normalize("www.co.uk") == "www.co.uk", "www not stripped down to a public suffix")
check(DomainName.normalize("*.youtube.com") == "youtube.com", "normalize wildcard")
check(DomainName.normalize("user:pw@example.com:8443") == "example.com", "strip userinfo and port")
check(DomainName.normalize("example。com") == "example.com", "ideographic dot")
check(DomainName.normalize("госуслуги.рф") == "xn--c1aapkosapc.xn--p1ai", "punycode gosuslugi.rf")
check(DomainName.normalize("пример.испытание") == "xn--e1afmkfd.xn--80akhbyknj4f", "punycode rfc sample")
check(DomainName.normalize("ГОСУСЛУГИ.РФ") == "xn--c1aapkosapc.xn--p1ai", "uts46 case mapping")
check(DomainName.normalize("localhost") == nil && DomainName.normalize("bad_domain.com") == nil, "rejects non-domains")
check(DomainName.normalize("1.2.3.4") == nil, "ip is not a domain")
check(DomainName.normalize(String(repeating: "a.", count: 140) + "com") == nil, "rejects > 253 chars")
check(SiteEntry.parse("1.2.3.4") == .cidr("1.2.3.4/32"), "ip → /32")
check(SiteEntry.parse("10.0.0.0/8") == .cidr("10.0.0.0/8"), "cidr kept")
check(SiteEntry.parse("2001:DB8::1") == .cidr("2001:db8::1/128"), "ipv6 → /128")
check(SiteEntry.parse("10.0.0.0/33") == nil, "bad prefix rejected")
check(SiteEntry.parse("youtube.com") == .domain("youtube.com"), "domain entry")

// «Белые списки»: every entry is a plain domain the editor accepts, none is a whole zone, none repeats, none is
// already covered by a shorter entry, and the group fits the helper's limit.
do {
    let all = RussianWhitelist.domains
    let bad = all.filter { d in
        guard case .success(.domain(let n)) = SiteEntry.check(d), DomainName.normalize(d) == n else { return true }
        return DomainName.isPublicSuffix(n)
    }
    check(bad.isEmpty, "whitelist domains normalise and are not public suffixes \(bad)")
    let norm = all.compactMap(DomainName.normalize)
    check(Set(norm).count == norm.count, "whitelist has no duplicates after normalisation")
    let covered = norm.filter { d in norm.contains { $0 != d && d.hasSuffix("." + $0) } }
    check(covered.isEmpty, "whitelist has no entry covered by another \(covered)")
    check(norm.contains("xn--c1aapkosapc.xn--p1ai"), "whitelist keeps госуслуги.рф as punycode")
    check(all.count >= 100 && all.count <= HelperLimits.domainsPerSite, "whitelist size \(all.count) within the helper limit")
}
check(SingBoxConfig.processRegex("/Applications/Google Chrome.app") == "^/Applications/Google Chrome\\.app/", "process regex")
check(SingBoxConfig.processRegex("/Applications/A (1)+[x].app/") == "^/Applications/A \\(1\\)\\+\\[x\\]\\.app/", "process regex escapes RE2 metas")

// The TUN DNS address must not be in an excluded range.
func v4(_ s: String) -> UInt32 { var a = in_addr(); inet_pton(AF_INET, s, &a); return UInt32(bigEndian: a.s_addr) }
let tunDNS = v4(SingBoxConfig.tunDNS)
let excluded = SingBoxConfig.lanRanges.filter { !$0.contains(":") }.contains { r in
    let p = r.split(separator: "/"); let bits = Int(p[1])!
    let mask: UInt32 = bits == 0 ? 0 : ~UInt32(0) << (32 - bits)
    return (v4(String(p[0])) & mask) == (tunDNS & mask)
}
check(!excluded, "tun DNS \(SingBoxConfig.tunDNS) stays inside the TUN")
check(SingBoxConfig.lanRanges.contains("192.168.0.0/16") && SingBoxConfig.lanRanges.contains("172.30.0.0/16") && SingBoxConfig.lanRanges.contains("100.64.0.0/10"), "LAN ranges excluded")

// MARK: Config
do {
    let link = try VLESSLink.parse(realityURI)
    var nl = ExitProfile(name: "Нидерланды", code: "nl", link: link)
    nl.id = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    var de = ExitProfile(name: "Германия", code: "de", link: link)
    de.id = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!
    let nlTag = "exit-aaaaaaaa-0000-0000-0000-000000000001", deTag = "exit-bbbbbbbb-0000-0000-0000-000000000002"
    var plan = RoutingPlan(exits: [nl, de])
    plan.probeClientPath = "/Applications/Lanes.app"
    plan.apps = [
        AppRoute(bundlePath: "/Applications/Telegram.app", bundleID: "ru.keepcoder.Telegram", displayName: "Telegram", target: .exit(nl.id)),
        AppRoute(bundlePath: "/Applications/Google Chrome.app", bundleID: "com.google.Chrome", displayName: "Chrome", target: .exit(de.id)),
    ]
    plan.sites = [
        SiteRoute(name: "YouTube", domains: ["youtube.com", "googlevideo.com", "ytimg.com", "youtu.be"], target: .exit(nl.id), onlyApps: ["/Applications/Google Chrome.app"]),
        SiteRoute(name: "Госуслуги", domains: ["gosuslugi.ru", "esia.gosuslugi.ru", "госуслуги.рф", "95.167.0.0/16"], target: .direct),
    ]
    let c = try SingBoxConfig.build(plan)
    let route = c["route"] as! [String: Any]
    let rules = route["rules"] as! [[String: Any]]
    check(rules[0]["action"] as? String == "sniff" && rules[1]["action"] as? String == "hijack-dns", "sniff then dns hijack first")
    // Probe-port rules (if any) sit between DNS hijack and the private-IP rule.
    let priv = rules.firstIndex { $0["ip_is_private"] as? Bool == true }
    check(priv != nil && rules[priv!]["outbound"] as? String == "direct" && !rules[2..<priv!].contains { $0["inbound"] == nil }, "private IPs direct")
    let yt = rules.firstIndex { ($0["domain_suffix"] as? [String])?.contains("youtube.com") == true }!
    let chrome = rules.firstIndex { ($0["process_path_regex"] as? [String]) == ["^/Applications/Google Chrome\\.app/"] && $0["domain_suffix"] == nil }!
    check(yt < chrome, "site rule before app rule")
    check(rules[yt]["outbound"] as? String == nlTag && rules[chrome]["outbound"] as? String == deTag, "full-uuid outbound tags")
    let gos = rules.first { ($0["domain_suffix"] as? [String])?.contains("gosuslugi.ru") == true }!
    check(gos["outbound"] as? String == "direct" && gos["process_path_regex"] == nil, "gosuslugi direct for all apps")
    check((gos["domain_suffix"] as! [String]).contains("xn--c1aapkosapc.xn--p1ai"), "cyrillic domain in rule")
    check(gos["ip_cidr"] as? [String] == ["95.167.0.0/16"], "IP range in site rule")
    let probeRules = rules.filter { ($0["inbound"] as? [String])?.first?.hasPrefix("probe-") == true }
    check(probeRules.count == 3 && probeRules.last?["action"] as? String == "reject"
          && probeRules[0]["process_path_regex"] as? [String] == ["^/Applications/Lanes\\.app/"], "probe ports only for the Lanes app")
    check(route["final"] as? String == "direct", "default direct")
    let dns = c["dns"] as! [String: Any]
    let dnsRules = dns["rules"] as! [[String: Any]]
    check(dnsRules.first?["rcode"] as? String == "NXDOMAIN" && (dnsRules.first?["domain"] as? [String])?.contains("mask.icloud.com") == true, "Private Relay disabled")
    check(dnsRules.contains { ($0["query_type"] as? [String]) == ["HTTPS", "SVCB"] && $0["rcode"] as? String == "NOERROR" }, "HTTPS/SVCB answered empty")
    check(dnsRules.contains { ($0["query_type"] as? [String]) == ["A", "AAAA"] && $0["server"] as? String == "dns-fake" }, "A/AAAA get fake IPs")
    check(dns["final"] as? String == "dns-direct", "default direct: other lookups do not depend on any exit")
    check(!(dns["servers"] as! [[String: Any]]).contains { $0["tag"] as? String == "dns-remote" }, "no remote DNS when default is direct")
    check(dnsRules.contains { ($0["domain_suffix"] as? [String])?.contains("168.192.in-addr.arpa") == true && $0["rcode"] as? String == "NXDOMAIN" }, "private reverse lookups answered locally")
    check(dnsRules.contains { ($0["domain"] as? [String]) == ["captive.apple.com"] && $0["action"] as? String == "evaluate" && $0["server"] as? String == "dns-lan" }
          && dnsRules.contains { ($0["domain"] as? [String]) == ["captive.apple.com"] && $0["server"] as? String == "dns-direct" }, "captive check: network resolver first, public DNS second")
    var viaExit = plan; viaExit.defaultTarget = .exit(viaExit.exits[0].id)
    let dns2 = (try! JSONSerialization.jsonObject(with: SingBoxConfig.json(viaExit)) as! [String: Any])["dns"] as! [String: Any]
    let remote = (dns2["servers"] as! [[String: Any]]).first { $0["tag"] as? String == "dns-remote" }
    check(dns2["final"] as? String == "dns-remote" && remote?["detour"] as? String == viaExit.exits[0].tag, "default exit: other lookups via that exit")
    let out = (c["outbounds"] as! [[String: Any]]).first { $0["tag"] as? String == nlTag }!
    let tls = out["tls"] as! [String: Any]
    check((tls["reality"] as? [String: Any])?["short_id"] as? String == "0123abcd", "reality in outbound")
    check((tls["utls"] as? [String: Any])?["fingerprint"] as? String == "chrome", "utls fingerprint")
    check(out["packet_encoding"] as? String == "xudp" && out["flow"] as? String == "xtls-rprx-vision", "xudp for calls, vision flow")
    let inbounds = c["inbounds"] as! [[String: Any]]
    check(inbounds.count == 3 && inbounds[1]["listen"] as? String == "127.0.0.1", "loopback probe per exit")
    let tun = inbounds[0]
    check((tun["route_exclude_address"] as? [String]) == SingBoxConfig.lanRanges && tun["interface_name"] as? String == "utun199", "tun excludes LAN")
    let exp = c["experimental"] as! [String: Any]
    check(((exp["clash_api"] as? [String: Any])?["secret"] as? String)?.count == 64, "64-hex controller secret")
    if CommandLine.arguments.count > 1 {
        try HelperRequestEncoder.write(plan, to: CommandLine.arguments[1])
    }

    var blocked = plan; blocked.defaultTarget = .block
    let br = (try SingBoxConfig.build(blocked)["route"] as! [String: Any])["rules"] as! [[String: Any]]
    check(br.last?["action"] as? String == "reject" && br.last?.count == 1, "default block appends catch-all reject")

    var bad = plan; bad.apps[0].target = .exit(UUID())
    do { _ = try SingBoxConfig.build(bad); check(false, "unknown exit rejected") } catch { check(error as? SingBoxConfig.BuildError == .unknownExit("Telegram"), "unknown exit rejected") }
    var dup = plan; dup.exits.append(nl)
    do { _ = try SingBoxConfig.build(dup); check(false, "duplicate exit rejected") } catch { check(error as? SingBoxConfig.BuildError == .duplicateExit("Нидерланды"), "duplicate exit rejected") }
    var many = plan; many.exits = (0..<33).map { _ in ExitProfile(name: "x", code: "x", link: link) }
    do { _ = try SingBoxConfig.build(many); check(false, "too many exits rejected") } catch { check(error as? SingBoxConfig.BuildError == .tooManyExits, "too many exits rejected") }
    var clash = plan; clash.controllerPort = clash.probeBasePort + 1
    do { _ = try SingBoxConfig.build(clash); check(false, "port clash rejected") } catch { check(error as? SingBoxConfig.BuildError == .portClash, "port clash rejected") }
    var empty = plan; empty.sites[0].domains = ["not a domain", "bad_x.com"]
    do { _ = try SingBoxConfig.build(empty); check(false, "empty site rejected") } catch { check(error as? SingBoxConfig.BuildError == .emptySite("YouTube"), "empty site rejected") }

    // MARK: Root-side sanitising
    var hostile = plan
    hostile.cachePath = "/etc/sudoers"; hostile.tunName = "en0"; hostile.controllerPort = 22
    hostile.exits.append(nl)
    let safe = try hostile.sanitizedForRoot()
    check(safe.cachePath == HelperPaths.cache && safe.tunName == "utun199", "root forces paths and interface")
    check(safe.controllerPort >= 1024 && safe.exits.count == 2, "root fixes port, drops duplicate exits")
    var weak = plan; weak.controllerSecret = "short"
    do { _ = try weak.sanitizedForRoot(); check(false, "weak secret rejected") } catch { check(true, "weak secret rejected") }
} catch { check(false, "config: \(error)") }

// MARK: Protocol decoding
do {
    let p = try JSONDecoder().decode(RoutingPlan.self, from: Data("{}".utf8))
    check(p.exits.isEmpty && p.controllerSecret.count == 64 && (20000...29999).contains(p.controllerPort), "empty plan decodes with safe defaults")
    let s = try JSONDecoder().decode(DesiredState.self, from: Data(#"{"engine":true}"#.utf8))
    check(s.engine && !s.killSwitch && s.revision == 0, "partial state decodes")
    let site = try JSONDecoder().decode(SiteRoute.self, from: Data(#"{"name":"x","domains":["a.com"]}"#.utf8))
    check(site.target == .block, "site without target fails closed (block)")
    let oldStatus = try JSONDecoder().decode(HelperStatus.self, from: Data(#"{"revision":3,"ok":true,"message":"x","engine":false,"killSwitch":false,"date":0}"#.utf8))
    check(oldStatus.version == nil, "status from an old helper has no version")
} catch { check(false, "decoding: \(error)") }

// MARK: Proxies
do {
    // Password with ':' and '@' in the shop form: everything after login is the password.
    let a = try ProxyServer.parse("203.0.113.30:8000:user1:p@ss:word")
    check(a.host == "203.0.113.30" && a.port == 8000 && a.username == "user1" && a.password == "p@ss:word", "shop form keeps ':'/'@' in password")
} catch { check(false, "shop form with ':'/'@' in password: \(error)") }
do {
    let a = try ProxyServer.parse("203.0.113.30:8000:user1:secret")
    check(a.kind == .socks5 && a.host == "203.0.113.30" && a.port == 8000 && a.username == "user1" && a.password == "secret", "ip:port:login:pass")
    let b = try ProxyServer.parse("http://u:p@proxy.example.com:3128/")
    check(b.kind == .http && b.host == "proxy.example.com" && b.port == 3128 && b.username == "u" && b.password == "p", "http://user:pass@host:port")
    let c = try ProxyServer.parse("u:p@1.2.3.4:1080", kind: .http)
    check(c.kind == .http && c.username == "u" && c.host == "1.2.3.4", "user:pass@host:port keeps chosen type")
    let d = try ProxyServer.parse("socks5://[2001:db8::1]:1080")
    check(d.host == "2001:db8::1" && d.port == 1080 && d.username == nil, "IPv6 proxy")
    for bad in ["", "1.2.3.4", "1.2.3.4:99999", "ftp://1.2.3.4:21"] {
        check((try? ProxyServer.parse(bad)) == nil, "bad proxy rejected: '\(bad)'")
    }

    let link = try VLESSLink.parse(realityURI)
    let vps = ExitProfile(name: "NL", code: "nl", link: link)
    let px = ExitProfile(name: "Статика", code: "st", proxy: try ProxyServer.parse("203.0.113.30:8000:user1:secret"), via: vps.id)
    var plan = RoutingPlan(exits: [vps, px])
    plan.apps = [AppRoute(bundlePath: "/Applications/X.app", bundleID: "x", displayName: "X", target: .exit(px.id))]
    let c2 = try SingBoxConfig.build(plan)
    let obs = c2["outbounds"] as! [[String: Any]]
    let so = obs.first { $0["tag"] as? String == px.tag }!
    check(so["type"] as? String == "socks" && so["version"] as? String == "5" && so["server_port"] as? Int == 8000, "socks outbound")
    check(so["username"] as? String == "user1" && so["password"] as? String == "secret", "socks credentials")
    check(so["detour"] as? String == vps.tag, "proxy chained through VLESS exit")
    var loop = plan; loop.exits[1].via = px.id
    check((try? SingBoxConfig.build(loop)) == nil, "proxy through itself rejected")
    var p2p = plan
    let px2 = ExitProfile(name: "P2", code: "p2", proxy: try ProxyServer.parse("1.1.1.1:1080"), via: px.id)
    p2p.exits.append(px2)
    check((try? SingBoxConfig.build(p2p)) == nil, "proxy through proxy rejected")
    var vlessVia = plan; vlessVia.exits[0].via = px.id
    check((try? SingBoxConfig.build(vlessVia)) == nil, "via on a VLESS exit rejected")

    // Auto groups.
    let vps2 = ExitProfile(name: "NL2", code: "nl2", link: link)
    let auto = ExitProfile(name: "Авто", code: "au", group: [vps.id, vps2.id])
    var gp = RoutingPlan(exits: [vps, vps2, auto, ExitProfile(id: px.id, name: px.name, code: px.code, proxy: px.proxy!, via: auto.id)])
    gp.apps = [AppRoute(bundlePath: "/Applications/T.app", bundleID: "t", displayName: "T", target: .exit(auto.id))]
    let gc = try SingBoxConfig.build(gp)
    let gobs = gc["outbounds"] as! [[String: Any]]
    let go = gobs.first { $0["tag"] as? String == auto.tag }!
    check(go["type"] as? String == "urltest" && go["outbounds"] as? [String] == [vps.tag, vps2.tag], "auto group is urltest of its members")
    check(gobs.first { $0["tag"] as? String == px.tag }?["detour"] as? String == auto.tag, "proxy chained through auto group")
    var g1 = gp; g1.exits[2].group = [vps.id, px.id]
    check((try? SingBoxConfig.build(g1)) == nil, "proxy inside a group rejected")
    var g2 = gp; g2.exits[2].group = [vps.id, auto.id]
    check((try? SingBoxConfig.build(g2)) == nil, "group inside itself rejected")
    var g3 = gp; g3.exits[2].group = [vps.id, UUID()]
    check((try? SingBoxConfig.build(g3)) == nil, "group with a missing member rejected")
    if CommandLine.arguments.count > 3 { try HelperRequestEncoder.write(gp, to: CommandLine.arguments[3]) }

    // Round trip and old-format compatibility.
    let data = try JSONEncoder().encode(plan)
    let back = try JSONDecoder().decode(RoutingPlan.self, from: data)
    check(back.exits[1].proxy == px.proxy && back.exits[1].via == vps.id && back.exits[0].link == link, "plan with proxy round-trips")
    let json = String(decoding: try JSONEncoder().encode(RoutingPlan(exits: [vps])), as: UTF8.self)
    check(!json.contains("\"proxy\"") && !json.contains("\"via\""), "VLESS-only plan has no new keys (old helper reads it)")
    if CommandLine.arguments.count > 2 { try HelperRequestEncoder.write(plan, to: CommandLine.arguments[2]) }
} catch { check(false, "proxy: \(error)") }

// MARK: Subscriptions
do {
    let l1 = realityURI, l2 = "vless://\(uuid)@0.0.0.0:1?type=tcp&security=none#%D0%92%D0%BA%D0%BB%D1%8E%D1%87%D0%B8%D1%82%D0%B5%20HWID"
    let b64 = Data("\(l1)\ntuic://abc@203.0.113.9:443#TU\n\(l2)\n".utf8).base64EncodedString()
    let r = Subscription.parse(Data(b64.utf8))
    check(r.links.count == 1 && r.links[0].host == "203.0.113.10", "base64 subscription parsed")
    check(r.notices == ["Включите HWID"], "placeholder servers become notices")
    check(r.skipped.count == 1 && r.skipped[0].contains("TUIC"), "unsupported protocol reported")

    let xray = """
    [{"remarks":"🇳🇱 Нидерланды","outbounds":[{"protocol":"vless","tag":"proxy","settings":{"vnext":[{"address":"203.0.113.20","port":443,"users":[{"id":"\(uuid)","encryption":"none","flow":"xtls-rprx-vision"}]}]},
      "streamSettings":{"network":"tcp","security":"reality","realitySettings":{"serverName":"www.google.com","publicKey":"\(pbk)","shortId":"ab12","fingerprint":"chrome"}}},
      {"protocol":"freedom","tag":"direct"}]},
     {"remarks":"Германия","outbounds":[{"protocol":"vless","settings":{"vnext":[{"address":"de.example.com","port":8443,"users":[{"id":"\(uuid)","encryption":"none"}]}]},
      "streamSettings":{"network":"ws","security":"tls","tlsSettings":{"serverName":"de.example.com"},"wsSettings":{"path":"/ray","headers":{"Host":"de.example.com"}}}}]},
     {"remarks":"Trojan","outbounds":[{"protocol":"trojan"}]}]
    """
    let x = Subscription.parse(Data(xray.utf8))
    check(x.links.count == 2, "xray JSON: two VLESS servers")
    check(x.links.first?.security == .reality && x.links.first?.sni == "www.google.com" && x.links.first?.shortID == "ab12" && x.links.first?.flow == "xtls-rprx-vision", "xray JSON reality fields")
    if case .ws(let path, let host, _)? = x.links.last?.transport { check(path == "/ray" && host == "de.example.com", "xray JSON ws fields") } else { check(false, "xray JSON ws fields") }
    check(x.links.first?.name == "🇳🇱 Нидерланды" && x.skipped.count == 1, "xray names kept, trojan skipped")
    check(Subscription.guessCode("🇳🇱 Нидерланды") == "nl" && Subscription.guessCode("Нидерланды 2") == "nl2"
          && Subscription.guessCode("США | Основной") == "us" && Subscription.guessCode("Германия") == "de", "codes from names")
}

// MARK: default through a plain proxy
do {
    var p = RoutingPlan()
    let proxy = ExitProfile(name: "Main", code: "au", proxy: ProxyServer(kind: .socks5, host: "203.0.113.5", port: 1080))
    p.exits = [proxy]
    p.apps = [AppRoute(bundlePath: "/Applications/Happ.app", bundleID: "su.ffg.happ", displayName: "Happ", target: .direct)]
    p.defaultTarget = .exit(proxy.id)
    let c = try SingBoxConfig.build(p)
    let route = c["route"] as! [String: Any]
    let rules = route["rules"] as! [[String: Any]]
    let ntp = rules.firstIndex { ($0["port"] as? [Int]) == [123] && $0["outbound"] as? String == "direct" }
    let udpReject = rules.firstIndex { ($0["network"] as? [String]) == ["udp"] && $0["action"] as? String == "reject" && $0["port"] == nil }
    let happ = rules.firstIndex { ($0["process_path_regex"] as? [String])?.first?.contains("Happ") == true }
    let lan = rules.firstIndex { $0["ip_is_private"] as? Bool == true }
    check(route["final"] as? String == proxy.tag, "default proxy: everything else goes to the proxy")
    check(ntp != nil && udpReject != nil && happ != nil && lan != nil && lan! < happ! && happ! < ntp! && ntp! < udpReject!,
          "default proxy: LAN and app rules first, then NTP direct, then all other UDP refused")
    check(!rules.contains { ($0["network"] as? [String]) == ["udp"] && $0["outbound"] as? String == "direct" && ($0["port"] as? [Int]) != [123] },
          "default proxy: no UDP goes direct except NTP (no home-IP leak)")
    var direct = p; direct.defaultTarget = .direct
    let dr = (try SingBoxConfig.build(direct)["route"] as! [String: Any])["rules"] as! [[String: Any]]
    check(!dr.contains { ($0["network"] as? [String]) == ["udp"] }, "default direct: no UDP rules added")
} catch { check(false, "default proxy config: \(error)") }

// MARK: pf rules
let pf = KillSwitchRules.text()
let pfLines = pf.split(separator: "\n").map(String.init)
check(pfLines.last == "block drop out quick all", "pf ends with block all")
check(pf.contains("pass out quick on utun199 all no state") && pf.contains("pass out quick on lo0 all no state") && pf.contains("user 0") && pf.contains("port { 53 853 } user != 0"), "pf allows tunnel and root, blocks user DNS")
check(!pf.contains("172.16.0.0/12"), "pf LAN table keeps the TUN subnet out")
if let upnp = pfLines.firstIndex(where: { $0.contains("1900 5350 5351") }), let lanPass = pfLines.firstIndex(where: { $0.contains("<lanes_lan> no state") }) {
    check(upnp < lanPass && pfLines[upnp].contains("user != 0"), "pf blocks UPnP/NAT-PMP for apps before the LAN pass")
} else { check(false, "pf blocks UPnP/NAT-PMP for apps before the LAN pass") }

// MARK: audit hardening (rule order, NTP, captive portal, symlinks)
do {
    var p = RoutingPlan()
    let proxy = ExitProfile(name: "Main", code: "us", proxy: ProxyServer(kind: .socks5, host: "203.0.113.5", port: 1080))
    p.exits = [proxy]
    p.defaultTarget = .exit(proxy.id)
    p.probeClientPath = "/Applications/Lanes.app"
    let rules = (try SingBoxConfig.build(p)["route"] as! [String: Any])["rules"] as! [[String: Any]]
    let probeReject = rules.firstIndex { ($0["inbound"] as? [String]) != nil && $0["action"] as? String == "reject" }
    let lan = rules.firstIndex { $0["ip_is_private"] as? Bool == true }
    check(probeReject != nil && lan != nil && probeReject! < lan!, "probe ports are closed before the LAN rule")
    let ntp = rules.first { ($0["port"] as? [Int]) == [123] }
    check((ntp?["process_path"] as? [String]) == SingBoxConfig.ntpClients, "NTP exception only for the system clock")
    let cna = rules.filter { ($0["process_path_regex"] as? [String]) == [SingBoxConfig.captivePortalRegex] }
    check(cna.count == 2 && cna[0]["action"] as? String == "resolve" && cna[1]["outbound"] as? String == "direct", "captive portal window goes direct with the network's DNS")
    let tmp = NSTemporaryDirectory() + "lanes-symlink-test-\(getpid())"
    try? FileManager.default.createDirectory(atPath: tmp + "/Real.app", withIntermediateDirectories: true)
    try? FileManager.default.createSymbolicLink(atPath: tmp + "/Link.app", withDestinationPath: tmp + "/Real.app")
    let rx = SingBoxConfig.processRegexes(tmp + "/Link.app")
    check(rx.count == 2 && rx[1].contains("Real"), "symlinked app also matches its real path")
    check(SingBoxConfig.processRegexes("/Applications/NoSuch.app").count == 1, "plain app path gives one regex")
    try? FileManager.default.removeItem(atPath: tmp)
} catch { check(false, "audit hardening config: \(error)") }

// MARK: audit fixes (app side: decoding, limits, parsing, codes, site entries)
do {
    // Lenient decoding: fields added later may be missing.
    let oldLink = #"{"uuid":"\#(uuid)","host":"1.2.3.4","port":443,"name":"x","security":"tls","sni":"a.com","transport":{"tcp":{}}}"#
    let l = try JSONDecoder().decode(VLESSLink.self, from: Data(oldLink.utf8))
    check(l.alpn.isEmpty && !l.allowInsecure && l.sni == "a.com", "old link without alpn/allowInsecure decodes")
    let exitJSON = #"{"name":"NL","code":"nl","link":\#(oldLink)}"#
    let e = try JSONDecoder().decode(ExitProfile.self, from: Data(exitJSON.utf8))
    check(e.link?.host == "1.2.3.4", "exit without id decodes")
    let planJSON = #"{"exits":[\#(exitJSON)],"apps":[{"bundlePath":"/Applications/A.app","bundleID":"a","displayName":"A","target":{"warp":{}}},{"bundlePath":"/Applications/B.app","target":{"direct":{}}}],"sites":[{"name":"S","domains":["a.com"],"target":{"future":{}}}],"defaultTarget":{"direct":{}}}"#
    let dec = JSONDecoder()
    let issues = DecodeIssues()
    dec.userInfo[DecodeIssues.key] = issues
    let p = try dec.decode(RoutingPlan.self, from: Data(planJSON.utf8))
    check(p.apps.count == 2 && p.apps[0].target == .block && p.apps[1].target == .direct && p.apps[1].displayName == "B", "unknown app target → block, rest of plan kept")
    check(p.sites.first?.target == .block && issues.items.count == 2, "unknown site target → block, issues reported")
} catch { check(false, "lenient decoding: \(error)") }

// Helper limits.
do {
    var p = RoutingPlan()
    check(HelperLimits.violation(p) == nil, "empty plan within limits")
    p.apps = (0..<501).map { AppRoute(bundlePath: "/A\($0).app", bundleID: "a\($0)", displayName: "A", target: .direct) }
    check(HelperLimits.violation(p) != nil, "501 apps refused")
    p.apps = []
    p.sites = [SiteRoute(name: "big", domains: (0..<2001).map { "d\($0).com" }, target: .direct)]
    check(HelperLimits.violation(p) != nil, "2001 domains refused")
    p.sites = [SiteRoute(name: "s", domains: ["a.com"], target: .direct, onlyApps: (0..<101).map { "/X\($0).app" })]
    check(HelperLimits.violation(p) != nil, "101 onlyApps refused")
    p.sites = (0..<201).map { SiteRoute(name: "s\($0)", domains: ["a.com"], target: .direct) }
    check(HelperLimits.violation(p) != nil, "201 sites refused")
    check(HelperLimits.violation(requestBytes: 900_001) != nil && HelperLimits.violation(requestBytes: 900_000) == nil, "request byte cap")
}

// VLESS parsing fixes.
for fp in ["android", "360", "qq"] {
    parses(realityURI.replacingOccurrences(of: "fp=chrome", with: "fp=\(fp)"), "reality fp \(fp) → chrome") { $0.fingerprint == "chrome" }
}
parses("\(base)?security=tls&sni=a.com&fp=android", "tls keeps fp android") { $0.fingerprint == "android" }
parses(realityURI.replacingOccurrences(of: "xtls-rprx-vision", with: "none"), "flow=none means no flow") { $0.flow == nil }
parses("\(base)?security=tls&sni=a.com#  My   Server 1  ", "spaces inside name kept, ends trimmed") { $0.name == "My   Server 1" }
parses("\(base)?type=ws&security=tls&sni=a.com&path=/a b", "raw space inside path kept") { if case .ws(let p, _, _) = $0.transport { return p == "/a b" }; return false }
parses("\(base)?type=ws&security=tls&sni=a.com&path=%2Fa%20b#X", "encoded space inside path kept") { if case .ws(let p, _, _) = $0.transport { return p == "/a b" }; return false }
parses("vless://\(uuid)@1.2.3.4:4\n43?security=tls&sni=a.com", "line break from wrapping removed") { $0.port == 443 }

// Subscription bodies.
do {
    let bom = Subscription.parse(Data(("\u{FEFF}" + realityURI + "\n").utf8))
    check(bom.links.count == 1, "UTF-8 BOM stripped")
    let bom64 = Subscription.parse(Data(("\u{FEFF}" + Data(realityURI.utf8).base64EncodedString()).utf8))
    check(bom64.links.count == 1, "UTF-8 BOM before base64 stripped")
    let html = Subscription.parse(Data("<!DOCTYPE html><html><body>Login</body></html>".utf8))
    check(html.links.isEmpty && html.problem == Subscription.htmlProblem, "HTML page reported")
    let yaml = Subscription.parse(Data("mixed-port: 7890\nproxies:\n  - name: a\n    type: vless\n".utf8))
    check(yaml.links.isEmpty && yaml.problem == Subscription.clashProblem, "Clash YAML reported")
}

// Server identity includes the transport; the old key still exists for stored hashes.
do {
    let ws1 = try VLESSLink.parse("\(base)?type=ws&security=tls&sni=a.com&path=%2Fa")
    let ws2 = try VLESSLink.parse("\(base)?type=ws&security=tls&sni=a.com&path=%2Fb")
    let grpc = try VLESSLink.parse("\(base)?type=grpc&security=tls&sni=a.com&serviceName=s")
    check(Subscription.serverKey(ws1) != Subscription.serverKey(ws2) && Subscription.serverKey(ws1) != Subscription.serverKey(grpc), "server key has transport and path")
    check(Subscription.legacyServerKey(ws1) == Subscription.legacyServerKey(ws2), "legacy key unchanged")
} catch { check(false, "server key: \(error)") }

// Device id: salted hash, stable, UUID-shaped, not the raw hardware UUID.
do {
    let raw = "12345678-90AB-CDEF-1234-567890ABCDEF"
    let a = Subscription.deviceID(platformUUID: raw), b = Subscription.deviceID(platformUUID: raw)
    check(a == b && UUID(uuidString: a) != nil && a != raw && Subscription.deviceID(platformUUID: "other") != a, "hashed device id")
}

// Proxies: trimming, https refused.
do {
    let a = try ProxyServer.parse(" 1.2.3.4 : 8000 : user : pass ")
    check(a.host == "1.2.3.4" && a.port == 8000 && a.username == "user" && a.password == "pass", "spaces around parts trimmed")
    let b = try ProxyServer.parse("proxy.example.com:3128:u:p%41")
    check(b.password == "p%41", "shop form password taken literally")
    let c = try ProxyServer.parse("u:p@1.2.3.4:1080")
    check(c.host == "1.2.3.4" && c.username == "u", "login:pass@host:port still works")
    do { _ = try ProxyServer.parse("https://u:p@proxy.example.com:443"); check(false, "https proxy refused") }
    catch { check(error as? ProxyServer.ParseError == .tlsProxy, "https proxy refused") }
} catch { check(false, "proxy parsing: \(error)") }

// Country codes from names: whole words only.
check(Subscription.guessCode("Ukraine") == "ua" && Subscription.guessCode("Austria") == "at", "Ukraine/Austria not uk/au")
check(Subscription.guessCode("Украина") == "ua" && Subscription.guessCode("Австрия 3") == "at3" && Subscription.guessCode("Австралия") == "au", "Russian names")
check(Subscription.guessCode("United Kingdom") == "gb" && Subscription.guessCode("Hong Kong 2") == "hk2" && Subscription.guessCode("US East") == "us", "phrases and codes")
check(Subscription.guessCode("Main") == "ma" && Subscription.guessCode("203.0.113.65") == "px" && Subscription.guessCode("365") == "px", "never digits-only")
check(Subscription.validCode("365", name: "🇺🇸 US East") == "us" && Subscription.validCode("de", name: "x") == "de", "digit codes replaced")
check(ExitProfile(name: "Main", code: "365", proxy: ProxyServer(kind: .socks5, host: "1.2.3.4", port: 1)).displayCode == "ma", "saved digit code shown as unknown")

// Site entries: over-broad refused, IPv4 canonical.
check(SiteEntry.parse("co.uk") == nil && SiteEntry.parse("com.ru") == nil && SiteEntry.parse("com") == nil && SiteEntry.parse("ru") == nil, "bare public suffix refused")
check(SiteEntry.parse("bbc.co.uk") == .domain("bbc.co.uk") && SiteEntry.parse("co.com") == .domain("co.com"), "real domains kept")
check(SiteEntry.parse("0.0.0.0/0") == nil && SiteEntry.parse("::/0") == nil && SiteEntry.parse("10.0.0.0/7") == nil, "too broad ranges refused")
check(SiteEntry.parse("01.2.3.4") == .cidr("1.2.3.4/32") && SiteEntry.parse("010.0.0.0/8") == .cidr("10.0.0.0/8"), "IPv4 canonicalised")
if case .failure(let p) = SiteEntry.check("0.0.0.0/0") { check(p.message.contains("/8"), "clear error for broad range") } else { check(false, "clear error for broad range") }
if case .failure(let p) = SiteEntry.check("co.uk") { check(p.message.contains("зона"), "clear error for public suffix") } else { check(false, "clear error for public suffix") }

// MARK: review fixes (Xray chains, usage header)
do {
    let chained = """
    [{"remarks":"Chain","outbounds":[{"protocol":"vless","settings":{"vnext":[{"address":"203.0.113.30","port":443,"users":[{"id":"\(uuid)","encryption":"none"}]}]},
      "streamSettings":{"network":"tcp","security":"tls","tlsSettings":{"serverName":"a.com"},"sockopt":{"dialerProxy":"front"}}},
      {"protocol":"vless","tag":"front","settings":{"vnext":[{"address":"203.0.113.31","port":443,"users":[{"id":"\(uuid)"}]}]}}]},
     {"remarks":"Plain","outbounds":[{"protocol":"vless","settings":{"vnext":[{"address":"203.0.113.32","port":443,"users":[{"id":"\(uuid)","encryption":"none"}]}]},
      "streamSettings":{"network":"tcp","security":"tls","tlsSettings":{"serverName":"a.com"}}}]}]
    """
    let r = Subscription.parse(Data(chained.utf8))
    check(r.links.count == 1 && r.links[0].host == "203.0.113.32" && r.skipped.first?.contains("dialerProxy") == true, "Xray dialerProxy chain skipped with a reason")
    let u = Subscription.parseUserInfo("upload=9223372036854775807; download=5; total=-3; expire=99999999999")
    check(u.upload == nil && u.download == 5 && u.total == nil && u.expire == nil, "absurd usage values dropped")
    let ok = Subscription.parseUserInfo("upload=10; download=20; total=100; expire=1900000000")
    check(ok.upload == 10 && ok.total == 100 && ok.expire == Date(timeIntervalSince1970: 1_900_000_000), "normal usage header parsed")
    check(Subscription.usedBytes(upload: .max, download: .max) == .max && Subscription.usedBytes(upload: 1, download: nil) == 1, "used bytes saturate")
}

// MARK: Other protocols: Hysteria2, Trojan, Shadowsocks, VMess
func b64url(_ s: String) -> String {
    Data(s.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
func srv(_ s: String) -> ServerLink? {
    guard let l = try? ShareLink.parse(s), case .server(let x) = l else { return nil }
    return x
}
func refuses(_ s: String, _ name: String, _ text: String) {
    do { _ = try ShareLink.parse(s); check(false, name) }
    catch { let m = (error as? LocalizedError)?.errorDescription ?? "\(error)"; check(text.isEmpty || m.contains(text), "\(name) (\(m))") }
}
let ss2022Key = "YWJjZGVmZ2hpamtsbW5vcA==" // 16 bytes, base64
let hyURI = "hysteria2://p%40ss@203.0.113.40:443,20000-30000/?sni=hy.example.com&insecure=1&alpn=h3&obfs=salamander&obfs-password=ob1#HY%20Finland"
let trWS = "trojan://tr-secret@203.0.113.50:443?security=tls&sni=t.example.com&type=ws&path=%2Fws&host=t.example.com&fp=chrome&alpn=h2,http/1.1#TR"
let ssB64 = "ss://\(b64url("aes-256-gcm:ss-secret"))@203.0.113.60:8388#SS%20one"
let ss2022 = "ss://2022-blake3-aes-128-gcm:\(ss2022Key.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)@203.0.113.61:8388#S2"
let vmJSON: [String: Any] = ["v": "2", "ps": "VM", "add": "203.0.113.70", "port": "443", "id": uuid, "aid": "0", "scy": "auto",
                             "net": "ws", "type": "none", "host": "v.example.com", "path": "/vm", "tls": "tls", "sni": "v.example.com"]
let vmURI = "vmess://" + (try! JSONSerialization.data(withJSONObject: vmJSON)).base64EncodedString()
let tuicURI = "tuic://\(uuid):tu%2Fpw@203.0.113.90:443?congestion_control=bbr&udp_relay_mode=native&alpn=h3&sni=tu.example.com&allow_insecure=1#TU"
let anyURI = "anytls://any%40pw@203.0.113.93:443?sni=a.example.com&fp=chrome#AT"
let hy1URI = "hysteria://203.0.113.92:443?protocol=udp&auth=h1auth&peer=h1.example.com&upmbps=30&downmbps=200&alpn=hysteria&obfs=xplus&obfsParam=ob#H1"
let wgPriv = Data(repeating: 7, count: 32).base64EncodedString(), wgPub = Data(repeating: 9, count: 32).base64EncodedString()
let wgURI = "wireguard://\(wgPriv.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)@203.0.113.94:51820?publickey=\(wgPub.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)&presharedkey=\(wgPub.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)&address=10.66.0.2%2F32,fd00::2&reserved=1,2,3&mtu=1380#WG"
do {
    if let h = srv(hyURI) {
        check(h.kind == .hysteria2 && h.host == "203.0.113.40" && h.port == 443 && h.password == "p@ss", "hy2: host, port, auth")
        check(h.serverPorts == ["20000:30000"], "hy2: port hopping range")
        check(h.allowInsecure && h.sni == "hy.example.com" && h.alpn == ["h3"] && h.obfsPassword == "ob1", "hy2: insecure, sni, alpn, obfs")
        check(h.name == "HY Finland" && h.protocolLine == "Hysteria2 · UDP", "hy2: name and protocol line")
    } else { check(false, "hy2 parsed") }
    if let h = srv("hy2://secret@hy.example.com:443?mport=443,5000-6000") {
        check(h.serverPorts.contains("5000:6000") && h.port == 443, "hy2://, mport")
    } else { check(false, "hy2:// with mport parsed") }
    check(srv("hysteria2://secret@hy.example.com:443?auth=x")?.password == "secret", "hy2: userinfo wins over auth param")
    check(srv("hysteria2://hy.example.com:443?auth=fromquery")?.password == "fromquery", "hy2: auth from query")
    refuses("hysteria2://hy.example.com:443", "hy2 without password refused", "пароля")
    refuses("hysteria2://pw@hy.example.com:443?obfs=salamander", "salamander without password refused", "obfs-password")
    refuses("hysteria2://pw@hy.example.com:443?obfs=gecko&obfs-password=x", "unknown obfs refused", "salamander")
    refuses("hysteria2://pw@hy.example.com:99999", "hy2 bad port refused", "")
    refuses("hysteria2://pw@hy.example.com:443,30000-20000", "hy2 reversed range refused", "")

    // Shadowsocks passwords with "/", "+", "=", "?" and "@" (2022 keys are base64; panels don't always percent-encode).
    let rawKey = "+/+/+/+/+/+/+/+/+/+//g==", odd = "p?a/s@s"
    if let x = srv("ss://2022-blake3-aes-128-gcm:\(rawKey)@203.0.113.62:8388#Raw") {
        check(x.method == "2022-blake3-aes-128-gcm" && x.password == rawKey && x.host == "203.0.113.62" && x.port == 8388, "ss: unencoded 2022 key with / + =")
    } else { check(false, "ss: unencoded 2022 key parsed") }
    if let x = srv("ss://" + Data("aes-256-gcm:\(odd)@203.0.113.63:8388".utf8).base64EncodedString() + "#Legacy") {
        check(x.password == odd && x.host == "203.0.113.63" && x.port == 8388, "ss: legacy base64 with ? / @ in password")
    } else { check(false, "ss: legacy base64 with odd password parsed") }
    if let x = srv("ss://" + Data("aes-256-gcm:\(odd)@203.0.113.64:8388".utf8).base64EncodedString() + "/?outline=1") {
        check(x.password == odd && x.port == 8388, "ss: legacy base64 with a query after it")
    } else { check(false, "ss: legacy base64 with query parsed") }
    if let x = srv("ss://\(b64url("chacha20-ietf-poly1305:\(odd)"))@203.0.113.65:8388/?plugin=") {
        check(x.password == odd && x.host == "203.0.113.65", "ss: SIP002 base64 user with odd password, empty plugin")
    } else { check(false, "ss: SIP002 odd password parsed") }
    refuses("ss://aes-256-gcm:pw@203.0.113.66:8388?plugin=kcptun", "ss: unknown plugin refused", "плагин")

    if let t = srv(trWS) {
        check(t.kind == .trojan && t.password == "tr-secret" && t.security == .tls && t.sni == "t.example.com", "trojan: tls fields")
        check(t.transport == .ws(path: "/ws", host: "t.example.com", earlyData: nil) && t.fingerprint == "chrome" && t.alpn == ["h2", "http/1.1"], "trojan: ws, fp, alpn")
        check(t.protocolLine == "Trojan · TLS · WS", "trojan: protocol line")
    } else { check(false, "trojan ws parsed") }
    if let t = srv("trojan://pw@203.0.113.51:443?security=reality&pbk=\(pbk)&sid=ab&sni=www.microsoft.com&type=grpc&serviceName=g") {
        check(t.security == .reality && t.publicKey == pbk && t.shortID == "ab" && t.transport == .grpc(service: "g") && t.sni == "www.microsoft.com", "trojan: reality + grpc")
    } else { check(false, "trojan reality parsed") }
    check(srv("trojan://pw@t.example.com:443")?.security == .tls, "trojan: TLS by default")
    check(srv("trojan://pw@t.example.com:443?allowInsecure=1")?.allowInsecure == true, "trojan: allowInsecure")
    check(srv("trojan://pw@t.example.com:80?security=none&type=httpupgrade&path=%2Fu")?.protocolLine == "Trojan · HTTPUpgrade", "trojan: no TLS, httpupgrade")
    refuses("trojan://t.example.com:443", "trojan without password refused", "пароля")
    refuses("trojan://pw@t.example.com:443?type=xhttp", "trojan xhttp refused", "xhttp")

    if let s = srv(ssB64) {
        check(s.kind == .shadowsocks && s.method == "aes-256-gcm" && s.password == "ss-secret" && s.port == 8388 && s.name == "SS one", "ss: SIP002 base64url userinfo")
        check(s.protocolLine == "Shadowsocks", "ss: protocol line")
    } else { check(false, "ss SIP002 parsed") }
    check(srv(ss2022)?.method == "2022-blake3-aes-128-gcm" && srv(ss2022)?.password == ss2022Key, "ss: 2022 plain userinfo")
    let legacy = "ss://" + Data("chacha20-ietf-poly1305:old-pw@203.0.113.62:8389".utf8).base64EncodedString() + "#Old"
    check(srv(legacy).map { $0.method == "chacha20-ietf-poly1305" && $0.password == "old-pw" && $0.host == "203.0.113.62" && $0.port == 8389 && $0.name == "Old" } == true, "ss: legacy whole-URI base64")
    check(srv("ss://\(b64url("aes-128-gcm:pa:ss"))@203.0.113.63:8388")?.password == "pa:ss", "ss: ':' inside password kept")
    check(srv("ss://\(b64url("aes-256-gcm:pw"))@203.0.113.60:8388/?plugin=obfs-local%3Bobfs%3Dhttp#P")?.pluginOpts == "obfs=http", "ss: obfs-local after a slash")
    refuses("ss://\(b64url("rc4-md5:pw"))@203.0.113.60:8388", "ss stream cipher refused", "rc4-md5")
    refuses("ss://\(b64url("aes-256-gcm:"))@203.0.113.60:8388", "ss empty password refused", "")
    refuses("ss://2022-blake3-aes-128-gcm:short@203.0.113.61:8388", "ss 2022 bad key refused", "2022")
    refuses("ss://2022-blake3-aes-256-gcm:\(ss2022Key.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)@203.0.113.61:8388", "ss 2022 key of wrong size refused", "32")

    if let v = srv(vmURI) {
        check(v.kind == .vmess && v.uuid == uuid && v.port == 443 && v.method == "auto" && v.name == "VM", "vmess: v2rayN JSON")
        check(v.security == .tls && v.sni == "v.example.com" && v.transport == .ws(path: "/vm", host: "v.example.com", earlyData: nil), "vmess: tls + ws")
        check(v.protocolLine == "VMess · TLS · WS", "vmess: protocol line")
    } else { check(false, "vmess parsed") }
    var vmBad = vmJSON; vmBad["scy"] = "rc4"
    refuses("vmess://" + (try! JSONSerialization.data(withJSONObject: vmBad)).base64EncodedString(), "vmess unknown security refused", "")
    refuses("vmess://auto:\(uuid)@203.0.113.70:443", "vmess non-JSON form refused", "")

    // TUIC, AnyTLS, Hysteria v1, WireGuard, Shadowsocks plugins.
    if let t = srv(tuicURI) {
        check(t.kind == .tuic && t.uuid == uuid && t.password == "tu/pw" && t.port == 443 && t.congestion == "bbr" && t.udpRelayMode == "native", "tuic: user, password, congestion, relay mode")
        check(t.sni == "tu.example.com" && t.allowInsecure && t.alpn == ["h3"] && t.protocolLine == "TUIC · UDP" && t.name == "TU", "tuic: tls fields, name, protocol line")
    } else { check(false, "tuic parsed") }
    refuses("tuic://not-a-uuid:pw@203.0.113.90:443", "tuic: bad uuid refused", "UUID")
    refuses("tuic://\(uuid)@203.0.113.90:443", "tuic: no password refused", "пароля")
    refuses("tuic://\(uuid):pw@203.0.113.90:443?congestion_control=reno2", "tuic: unknown congestion refused", "перегрузкой")
    check(srv("tuic://\(uuid):pw@203.0.113.90:443?congestion_control=new-reno")?.congestion == "new_reno", "tuic: new-reno spelled with a dash")
    if let a = srv(anyURI) {
        check(a.kind == .anytls && a.password == "any@pw" && a.security == .tls && a.sni == "a.example.com" && a.fingerprint == "chrome" && a.protocolLine == "AnyTLS · TLS", "anytls: password, tls, fp")
    } else { check(false, "anytls parsed") }
    check(srv("anytls://pw@203.0.113.93:443?security=reality&pbk=\(pbk)&sni=www.microsoft.com")?.security == .reality, "anytls: reality")
    refuses("anytls://pw@203.0.113.93:443?security=none", "anytls: no TLS refused", "TLS")
    if let h = srv(hy1URI) {
        check(h.kind == .hysteria && h.password == "h1auth" && h.sni == "h1.example.com" && h.upMbps == 30 && h.downMbps == 200 && h.obfsPassword == "ob" && h.alpn == ["hysteria"], "hysteria v1: auth, speeds, obfs")
        check(h.protocolLine == "Hysteria · UDP" && ShareLink.server(h).isUDP, "hysteria v1: UDP")
    } else { check(false, "hysteria v1 parsed") }
    check(srv("hysteria://203.0.113.92:443?auth=x").map { $0.upMbps == 50 && $0.downMbps == 100 } == true, "hysteria v1: default speeds")
    refuses("hysteria://203.0.113.92:443?protocol=faketcp&auth=x", "hysteria v1: faketcp refused", "UDP")
    if let w = srv(wgURI) {
        check(w.kind == .wireguard && w.password == wgPriv && w.publicKey == wgPub && w.localAddresses == ["10.66.0.2/32", "fd00::2/128"], "wireguard: keys and addresses")
        check(w.reserved == [1, 2, 3] && w.mtu == 1380 && w.preSharedKey == wgPub && w.port == 51820 && w.protocolLine == "WireGuard · UDP", "wireguard: reserved, mtu, psk")
    } else { check(false, "wireguard parsed") }
    check(srv("wg://\(wgPriv)@203.0.113.95:51820?publickey=\(wgPub)&address=10.0.0.2")?.localAddresses == ["10.0.0.2/32"], "wg:// with a bare address")
    refuses("wireguard://key@203.0.113.91:51820#W", "wireguard: bad private key refused", "WireGuard")
    refuses("wireguard://\(wgPriv)@203.0.113.91:51820?publickey=\(wgPub)", "wireguard: no address refused", "address")
    if let o = srv("ss://\(b64url("aes-256-gcm:pw"))@203.0.113.96:8388?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dwww.bing.com#O") {
        check(o.plugin == "obfs-local" && o.pluginOpts == "obfs=http;obfs-host=www.bing.com" && o.protocolLine == "Shadowsocks · obfs", "ss: obfs-local plugin")
    } else { check(false, "ss obfs plugin parsed") }
    check(srv("ss://\(b64url("aes-256-gcm:pw"))@203.0.113.96:8388/?plugin=simple-obfs%3Bobfs%3Dtls")?.plugin == "obfs-local", "ss: simple-obfs is obfs-local")
    check(srv("ss://\(b64url("aes-256-gcm:pw"))@203.0.113.96:443?plugin=v2ray-plugin%3Btls%3Bhost%3Dv.example.com%3Bpath%3D%2Fws")?.plugin == "v2ray-plugin", "ss: v2ray-plugin")
    refuses("ss://\(b64url("aes-256-gcm:pw"))@203.0.113.96:443?plugin=v2ray-plugin%3Bmode%3Dquic", "ss: v2ray-plugin quic refused", "QUIC")
    refuses("https://sub.example.com/abc", "subscription link in server field", "подписк")

    // Same server under another name = same key; another password = another server.
    let k1 = try ShareLink.parse(hyURI).key, k2 = try ShareLink.parse(hyURI.replacingOccurrences(of: "#HY%20Finland", with: "#Renamed")).key
    let k3 = try ShareLink.parse(hyURI.replacingOccurrences(of: "p%40ss", with: "other")).key
    check(k1 == k2 && k1 != k3, "server key ignores the name, not the password")
    check(try ShareLink.parse(trWS).key != ShareLink.parse(trWS.replacingOccurrences(of: "type=ws", with: "type=grpc")).key, "server key includes transport")
} catch { check(false, "other protocols: \(error)") }

// MARK: Mixed subscription: every usable server kept, the rest summed up by reason
do {
    let xh = (1...3).map { "vless://\(uuid)@203.0.113.8\($0):443?type=xhttp&security=tls&sni=x.example.com#XH\($0)" }
    let lines = [realityURI, hyURI, trWS, ssB64, vmURI, ss2022] + xh + ["juicity://\(uuid):pw@203.0.113.90:443#J"]
    let r = Subscription.parse(Data(Data(lines.joined(separator: "\n").utf8).base64EncodedString().utf8))
    check(r.entries.count == 6 && r.links.count == 1 && r.problem == nil, "mixed: all six supported servers imported")
    check(r.skips.count == 4 && r.skipSummary == "транспорт xhttp есть только в Xray (3); Протокол juicity пока не поддерживается (1)", "mixed: skips grouped by reason with counts (\(r.skipSummary))")
    let none = Subscription.parse(Data(xh.joined(separator: "\n").utf8))
    check(none.entries.isEmpty && none.skips.count == 3 && none.skipSummary == "транспорт xhttp есть только в Xray (3)", "nothing usable: reasons kept for the error")

    let xray = """
    [{"remarks":"Trojan NL","outbounds":[{"protocol":"trojan","settings":{"servers":[{"address":"203.0.113.100","port":443,"password":"tr/pw+1"}]},
      "streamSettings":{"network":"ws","security":"tls","tlsSettings":{"serverName":"t.example.com"},"wsSettings":{"path":"/t"}}}]},
     {"remarks":"SS DE","outbounds":[{"protocol":"shadowsocks","settings":{"servers":[{"address":"203.0.113.101","port":8388,"method":"chacha20-ietf-poly1305","password":"s:s"}]}}]},
     {"remarks":"VMess FI","outbounds":[{"protocol":"vmess","settings":{"vnext":[{"address":"203.0.113.102","port":443,"users":[{"id":"\(uuid)","alterId":0,"security":"auto"}]}]},
      "streamSettings":{"network":"grpc","security":"tls","tlsSettings":{"serverName":"v.example.com"},"grpcSettings":{"serviceName":"vg"}}}]},
     {"remarks":"HY2 SE","outbounds":[{"protocol":"hysteria2","settings":{"servers":[{"address":"203.0.113.103","port":443,"password":"hy-pw"}]},
      "streamSettings":{"security":"tls","tlsSettings":{"serverName":"hy.example.com"}}}]},
     {"remarks":"Chain","outbounds":[{"protocol":"trojan","settings":{"servers":[{"address":"203.0.113.104","port":443,"password":"x"}]},
      "streamSettings":{"security":"tls","sockopt":{"dialerProxy":"front"}}},{"protocol":"vless","tag":"front"}]}]
    """
    let x = Subscription.parse(Data(xray.utf8))
    let xs = x.entries.compactMap { if case .server(let s) = $0 { return s }; return nil }
    check(xs.map(\.kind) == [.trojan, .shadowsocks, .vmess, .hysteria2], "xray: trojan, shadowsocks, vmess, hysteria2 outbounds")
    check(xs.first.map { $0.password == "tr/pw+1" && $0.transport == .ws(path: "/t", host: nil, earlyData: nil) && $0.sni == "t.example.com" && $0.name == "Trojan NL" } == true, "xray trojan fields")
    check(xs.count > 1 && xs[1].password == "s:s" && xs[1].method == "chacha20-ietf-poly1305", "xray shadowsocks fields")
    check(xs.count > 2 && xs[2].transport == .grpc(service: "vg") && xs[2].uuid == uuid && xs[2].name == "VMess FI", "xray vmess fields")
    check(xs.count > 3 && xs[3].password == "hy-pw" && xs[3].sni == "hy.example.com", "xray hysteria2 fields")
    check(x.skipped.count == 1 && x.skipped[0].contains("dialerProxy"), "xray: chained trojan skipped")
    let xwg = """
    [{"remarks":"WG","outbounds":[{"protocol":"wireguard","settings":{"secretKey":"\(wgPriv)","address":["10.7.0.2/32"],
      "peers":[{"publicKey":"\(wgPub)","endpoint":"wg.example.com:51820"}],"reserved":[4,5,6],"mtu":1400}}]}]
    """
    let w = Subscription.parse(Data(xwg.utf8)).entries.first
    if case .server(let ws)? = w {
        check(ws.kind == .wireguard && ws.host == "wg.example.com" && ws.port == 51820 && ws.password == wgPriv && ws.localAddresses == ["10.7.0.2/32"] && ws.reserved == [4, 5, 6] && ws.mtu == 1400 && ws.name == "WG", "xray wireguard outbound")
    } else { check(false, "xray wireguard parsed") }
}

// MARK: Config with all four kinds, groups and via
do {
    let hy = ExitProfile(name: "HY", code: "fi", share: try ShareLink.parse(hyURI))
    let tr = ExitProfile(name: "TR", code: "nl", share: try ShareLink.parse(trWS))
    let ss = ExitProfile(name: "SS", code: "de", share: try ShareLink.parse(ssB64))
    let s2 = ExitProfile(name: "S2", code: "de", share: try ShareLink.parse(ss2022))
    let vm = ExitProfile(name: "VM", code: "se", share: try ShareLink.parse(vmURI))
    let tre = ExitProfile(name: "TRR", code: "us", share: try ShareLink.parse("trojan://pw@203.0.113.51:443?security=reality&pbk=\(pbk)&sid=ab&sni=www.microsoft.com&type=grpc&serviceName=g"))
    let vl = ExitProfile(name: "VL", code: "nl", link: try VLESSLink.parse(realityURI))
    var group = ExitProfile(name: "Авто", code: "au", group: [hy.id, vm.id, vl.id])
    group.id = UUID()
    let px = ExitProfile(name: "PX", code: "px", proxy: try ProxyServer.parse("203.0.113.30:8000:user1:secret"), via: ss.id)
    let px2 = ExitProfile(name: "PX2", code: "px", proxy: try ProxyServer.parse("203.0.113.31:8000"), via: group.id)
    let tu = ExitProfile(name: "TU", code: "jp", share: try ShareLink.parse(tuicURI))
    let at = ExitProfile(name: "AT", code: "jp", share: try ShareLink.parse(anyURI))
    let h1 = ExitProfile(name: "H1", code: "jp", share: try ShareLink.parse(hy1URI))
    let wg = ExitProfile(name: "WG", code: "jp", share: try ShareLink.parse(wgURI))
    let so = ExitProfile(name: "SO", code: "jp", share: try ShareLink.parse("ss://\(b64url("aes-256-gcm:pw"))@203.0.113.96:8388?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dwww.bing.com"))
    var group2 = ExitProfile(name: "Авто 2", code: "au", group: [tu.id, wg.id, h1.id])
    group2.id = UUID()
    let px3 = ExitProfile(name: "PX3", code: "px", proxy: try ProxyServer.parse("203.0.113.32:8000"), via: wg.id)
    check(hy.isServer && hy.server != nil && hy.link == nil && hy.protocolLine == "Hysteria2 · UDP", "ExitProfile(share:) stores a server")
    check(!hy.serverForDisplay.contains("p@ss") && !vm.serverForDisplay.contains(uuid) && !ss.serverForDisplay.contains("ss-secret"), "no secrets in the displayed address")
    // An HTTPS proxy, as the first Lanes had them: TLS with a pinned public key.
    let pin = Data(repeating: 7, count: 32).base64EncodedString()
    let pxs = ExitProfile(name: "PXS", code: "ps", proxy: ProxyServer(kind: .http, host: "203.0.113.33", port: 8443, username: "u", password: "p",
                                                                      tlsServerName: "proxy.example.com", tlsPin: pin))
    var plan = RoutingPlan(exits: [hy, tr, ss, s2, vm, tre, vl, group, px, px2, tu, at, h1, wg, so, group2, px3, pxs])
    plan.probeClientPath = "/Applications/Lanes.app"
    plan.cachePath = NSTemporaryDirectory() + "lanes-test-cache.db"
    plan.apps = [AppRoute(bundlePath: "/Applications/X.app", bundleID: "x", displayName: "X", target: .exit(group.id))]
    plan.defaultTarget = .exit(tr.id)
    let c = try SingBoxConfig.build(plan)
    let obs = c["outbounds"] as! [[String: Any]]
    func ob(_ e: ExitProfile) -> [String: Any] { obs.first { $0["tag"] as? String == e.tag } ?? [:] }
    let ho = ob(hy), hot = ho["tls"] as? [String: Any] ?? [:]
    check(ho["type"] as? String == "hysteria2" && ho["password"] as? String == "p@ss" && ho["server_ports"] as? [String] == ["20000:30000"], "hysteria2 outbound")
    check((ho["obfs"] as? [String: Any])?["type"] as? String == "salamander" && hot["insecure"] as? Bool == true && hot["alpn"] as? [String] == ["h3"], "hysteria2 obfs and tls")
    let to = ob(tr)
    check(to["type"] as? String == "trojan" && (to["tls"] as? [String: Any])?["server_name"] as? String == "t.example.com" && (to["transport"] as? [String: Any])?["type"] as? String == "ws", "trojan outbound")
    let trt = ob(tre)["tls"] as? [String: Any] ?? [:]
    check((trt["reality"] as? [String: Any])?["public_key"] as? String == pbk && (trt["utls"] as? [String: Any])?["fingerprint"] as? String == "chrome", "trojan reality outbound, uTLS defaulted")
    check(ob(ss)["type"] as? String == "shadowsocks" && ob(ss)["method"] as? String == "aes-256-gcm" && ob(ss)["tls"] == nil, "shadowsocks outbound")
    let vo = ob(vm)
    check(vo["type"] as? String == "vmess" && vo["uuid"] as? String == uuid && vo["security"] as? String == "auto" && vo["alter_id"] as? Int == 0, "vmess outbound")
    check((ob(group)["outbounds"] as? [String]) == [hy.tag, vm.tag, vl.tag], "auto group of mixed protocols")
    check(ob(px)["detour"] as? String == ss.tag && ob(px2)["detour"] as? String == group.tag, "proxy via a Shadowsocks exit and via a group")
    let tuo = ob(tu), tut = tuo["tls"] as? [String: Any] ?? [:]
    check(tuo["type"] as? String == "tuic" && tuo["uuid"] as? String == uuid && tuo["password"] as? String == "tu/pw" && tuo["congestion_control"] as? String == "bbr" && tuo["udp_relay_mode"] as? String == "native", "tuic outbound")
    check(tut["server_name"] as? String == "tu.example.com" && tut["insecure"] as? Bool == true && tut["alpn"] as? [String] == ["h3"], "tuic tls")
    let ato = ob(at)
    check(ato["type"] as? String == "anytls" && ato["password"] as? String == "any@pw" && (ato["tls"] as? [String: Any])?["server_name"] as? String == "a.example.com", "anytls outbound")
    let h1o = ob(h1)
    check(h1o["type"] as? String == "hysteria" && h1o["auth_str"] as? String == "h1auth" && h1o["up_mbps"] as? Int == 30 && h1o["down_mbps"] as? Int == 200 && h1o["obfs"] as? String == "ob", "hysteria v1 outbound")
    check(ob(so)["plugin"] as? String == "obfs-local" && ob(so)["plugin_opts"] as? String == "obfs=http;obfs-host=www.bing.com", "shadowsocks plugin outbound")
    let eps = c["endpoints"] as? [[String: Any]] ?? []
    let wge = eps.first { $0["tag"] as? String == wg.tag } ?? [:]
    let peer = (wge["peers"] as? [[String: Any]])?.first ?? [:]
    check(ob(wg).isEmpty && wge["type"] as? String == "wireguard" && wge["private_key"] as? String == wgPriv && wge["address"] as? [String] == ["10.66.0.2/32", "fd00::2/128"] && wge["mtu"] as? Int == 1380, "wireguard endpoint, not an outbound")
    check(peer["address"] as? String == "203.0.113.94" && peer["port"] as? Int == 51820 && peer["public_key"] as? String == wgPub && peer["reserved"] as? [Int] == [1, 2, 3], "wireguard peer")
    check((ob(group2)["outbounds"] as? [String]) == [tu.tag, wg.tag, h1.tag] && ob(px3)["detour"] as? String == wg.tag, "group and proxy through UDP protocols")
    let pso = ob(pxs), pst = pso["tls"] as? [String: Any] ?? [:]
    check(pso["type"] as? String == "http" && pst["enabled"] as? Bool == true && pst["server_name"] as? String == "proxy.example.com"
          && pst["certificate_public_key_sha256"] as? [String] == [pin], "HTTPS proxy: TLS with the pinned key")
    check(ob(px)["tls"] == nil, "plain proxy has no TLS")
    let resolver = (c["route"] as? [String: Any])?["default_domain_resolver"] as? [String: Any]
    check(resolver?["strategy"] as? String == "ipv4_only", "direct lookups ask for IPv4 only (no 10 s wait on dropped AAAA)")
    check(pxs.protocolLine == "HTTPS-прокси", "HTTPS proxy is named so")
    var bad = plan; bad.exits[7].group = [hy.id, px.id]
    check((try? SingBoxConfig.build(bad)) == nil, "proxy still cannot be a group member")

    // sing-box itself accepts the config.
    let bin = FileManager.default.currentDirectoryPath + "/Vendor/sing-box"
    if FileManager.default.isExecutableFile(atPath: bin) {
        let file = NSTemporaryDirectory() + "lanes-test-config-\(UUID().uuidString).json"
        try JSONSerialization.data(withJSONObject: c, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: file))
        let p = Process(); p.executableURL = URL(fileURLWithPath: bin); p.arguments = ["check", "-c", file]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        try p.run(); p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        check(p.terminationStatus == 0, "sing-box check passes on every protocol\(out.isEmpty ? "" : ": " + out)")
        try? FileManager.default.removeItem(atPath: file)
    } else { print("skip sing-box check: Vendor/sing-box not found") }

    // Root-side checks.
    let safe = try plan.sanitizedForRoot()
    check(safe.exits.count == plan.exits.count, "valid servers pass the root checks")
    func rejected(_ change: (inout ServerLink) -> Void, _ name: String) {
        var p = plan
        var s = p.exits[0].server!; change(&s); p.exits[0].server = s
        do { _ = try p.sanitizedForRoot(); check(false, name) } catch { check(error as? RoutingPlan.SanitizeError == .badExit("HY"), name) }
    }
    rejected({ $0.password = "a\nb" }, "root rejects control characters in a password")
    rejected({ $0.host = "evil\u{0}.com" }, "root rejects control characters in a host")
    rejected({ $0.port = 0 }, "root rejects port 0")
    rejected({ $0.kind = .shadowsocks; $0.method = "rc4-md5"; $0.security = .none; $0.serverPorts = []; $0.obfsPassword = nil }, "root rejects a non-AEAD method")
    rejected({ $0.serverPorts = ["1:99999"] }, "root rejects a bad port range")
    rejected({ $0.password = String(repeating: "x", count: 5000) }, "root rejects an oversized password")
    rejected({ $0.transport = .ws(path: "/", host: nil, earlyData: nil) }, "root rejects Hysteria2 with a transport")
    rejected({ $0.kind = .vmess; $0.uuid = uuid; $0.method = "rc4" }, "root rejects an unknown VMess security")
    func proxyRejected(_ change: (inout ProxyServer) -> Void, _ name: String) {
        var p = plan
        let i = p.exits.firstIndex { $0.id == pxs.id }!
        var x = p.exits[i].proxy!; change(&x); p.exits[i].proxy = x
        do { _ = try p.sanitizedForRoot(); check(false, name) } catch { check(error as? RoutingPlan.SanitizeError == .badExit("PXS"), name) }
    }
    proxyRejected({ $0.tlsServerName = "evil\ncom" }, "root rejects a bad TLS name on a proxy")
    proxyRejected({ $0.tlsPin = "short" }, "root rejects a bad certificate pin")
    var socksTLS = plan
    let si = socksTLS.exits.firstIndex { $0.id == pxs.id }!
    socksTLS.exits[si].proxy!.kind = .socks5
    check(try socksTLS.sanitizedForRoot().exits[si].proxy?.tlsServerName == nil, "root drops TLS from a SOCKS5 proxy")

    // An old helper must still read a VLESS-only plan; servers add a new key.
    let enc = JSONEncoder()
    let vOnly = String(decoding: try enc.encode(RoutingPlan(exits: [vl])), as: UTF8.self)
    check(!vOnly.contains("\"server\""), "VLESS-only plan has no server key")
    let back = try JSONDecoder().decode(RoutingPlan.self, from: try enc.encode(plan))
    check(back.exits.map(\.server) == plan.exits.map(\.server), "servers survive encode/decode")
} catch { check(false, "server config: \(error)") }

// Malformed links must be refused, never crash the app or the root helper.
// An empty plugin name reads as no plugin; reaching the check at all means no crash.
for odd in ["ss://aes-256-gcm:pw@203.0.113.66:8388?plugin=;", "ss://aes-256-gcm:pw@203.0.113.66:8388?plugin=;tls"] {
    check((try? ServerLink.parse(odd))?.plugin == nil, "empty plugin name ignored without a crash: \(odd.prefix(60))")
}
for bad in ["wireguard://key@203.0.113.91:51820?publickey=k&address=/", "wireguard://key@203.0.113.91:51820?publickey=k&address=/24"] {
    check((try? ServerLink.parse(bad)) == nil, "refused without a crash: \(bad.prefix(60))")
}

// v2ray-plugin's cert=<path> never reaches root: sing-box would read that file (or hang on a FIFO).
check((try? ServerLink.parse("ss://aes-256-gcm:pw@203.0.113.66:8388?plugin=v2ray-plugin%3Btls%3Bcert%3D%2Fdev%2Fzero%3Bhost%3Da.example.com")) == nil,
      "v2ray-plugin link with cert= refused")
check(ServerLink.safePluginOpts("tls; CERT=/etc/master.passwd;certRaw=abc") == "tls;certRaw=abc", "cert= dropped, certRaw kept")

// MARK: pre-release audit: DNS leaks, DoH, engine group, CORS, network DNS, Tailscale, addresses
do {
    func inLAN(_ ip: String) -> Bool {
        SingBoxConfig.lanRanges.filter { !$0.contains(":") }.contains { r in
            let p = r.split(separator: "/"); let bits = Int(p[1])!
            let mask: UInt32 = bits == 0 ? 0 : ~UInt32(0) << (32 - bits)
            return (v4(String(p[0])) & mask) == (v4(ip) & mask)
        }
    }
    // Addresses: the TUN /30 stays inside, the rest of 172.16/12 (old 172.19 included) and Tailscale stay outside.
    check(SingBoxConfig.tunAddress == "172.31.255.1/30" && SingBoxConfig.tunDNS == "172.31.255.2", "TUN moved to 172.31.255.0/30")
    check(!inLAN("172.31.255.1") && !inLAN("172.31.255.2") && inLAN("172.31.254.255") && inLAN("172.16.0.1") && inLAN("172.19.0.2") && inLAN("172.30.9.9"),
          "172.16/12 is LAN except the TUN's /24")
    check(inLAN("100.64.0.1") && inLAN("100.127.255.254") && inLAN("100.100.100.100") && !inLAN("100.128.0.1"), "Tailscale range kept off the TUN")
    check(SingBoxConfig.fakeIPRange == "198.18.0.0/16", "fake IP pool leaves 198.19/16 (OrbStack) alone")

    // Exits with names, with IPs, a proxy through an exit and a WireGuard one.
    let vlh = ExitProfile(name: "VLH", code: "nl", share: try ShareLink.parse("vless://\(uuid)@NL.Example.com:443?type=tcp&security=reality&pbk=\(pbk)&sid=ab&sni=www.microsoft.com&fp=chrome#V"))
    let hyh = ExitProfile(name: "HYH", code: "fi", share: try ShareLink.parse("hysteria2://pw@hy.example.com:443/?sni=hy.example.com#H"))
    let wgh = ExitProfile(name: "WGH", code: "de", share: try ShareLink.parse("wireguard://\(wgPriv.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)@wg.example.net:51820?publickey=\(wgPub.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)&address=10.66.0.2%2F32#W"))
    let ip = ExitProfile(name: "IP", code: "us", share: try ShareLink.parse(trWS))
    let pxv = ExitProfile(name: "PXV", code: "px", proxy: try ProxyServer.parse("proxy.example.org:8000"), via: vlh.id)
    var p = RoutingPlan(exits: [vlh, hyh, wgh, ip, pxv])
    p.probeClientPath = "/Applications/Lanes.app"
    p.sites = [
        SiteRoute(name: "YT", domains: ["youtube.com"], target: .exit(vlh.id), onlyApps: ["/Applications/Google Chrome.app"]),
        SiteRoute(name: "Mail", domains: ["proton.me", "10.9.0.0/16"], target: .exit(hyh.id)),
        SiteRoute(name: "OnlyIP", domains: ["10.8.0.0/16"], target: .exit(wgh.id)),
        SiteRoute(name: "Gos", domains: ["gosuslugi.ru"], target: .direct),
        SiteRoute(name: "Ads", domains: ["ads.example"], target: .block),
    ]
    let c = try SingBoxConfig.build(p)
    let dns = c["dns"] as! [String: Any]
    let servers = dns["servers"] as! [[String: Any]], dr = dns["rules"] as! [[String: Any]]
    let route = c["route"] as! [String: Any], rr = route["rules"] as! [[String: Any]]
    func server(_ tag: String?) -> [String: Any]? { servers.first { $0["tag"] as? String == tag } }
    let fake = dr.firstIndex { ($0["query_type"] as? [String]) == ["A", "AAAA"] && $0["server"] as? String == "dns-fake" } ?? -1

    // 1. Other record types of exit-routed sites go through that exit, after the fake-IP rule.
    let ytDNS = dr.firstIndex { ($0["domain_suffix"] as? [String]) == ["youtube.com"] }
    let mailDNS = dr.firstIndex { ($0["domain_suffix"] as? [String]) == ["proton.me"] }
    check(ytDNS != nil && mailDNS != nil && ytDNS! > fake && mailDNS! > ytDNS!, "exit sites get DNS rules after fake IP, in site order")
    check(server(dr[ytDNS ?? 0]["server"] as? String)?["detour"] as? String == vlh.tag && server(dr[ytDNS ?? 0]["server"] as? String)?["type"] as? String == "https"
          && dr[ytDNS ?? 0]["process_path_regex"] == nil, "MX/TXT of an exit site: DoH through that exit, for every app")
    check(server(dr[mailDNS ?? 0]["server"] as? String)?["detour"] as? String == hyh.tag, "each exit gets its own DNS detour")
    check(!dr.contains { ($0["domain_suffix"] as? [String])?.contains("gosuslugi.ru") == true || ($0["domain_suffix"] as? [String])?.contains("ads.example") == true },
          "direct and blocked sites add no DNS rule")
    check(dns["final"] as? String == "dns-direct", "default direct: final DNS still direct")
    var viaDefault = p; viaDefault.defaultTarget = .exit(vlh.id)
    let dr2 = ((try SingBoxConfig.build(viaDefault))["dns"] as! [String: Any])["rules"] as! [[String: Any]]
    check(dr2.first { ($0["domain_suffix"] as? [String]) == ["youtube.com"] }?["server"] as? String == "dns-remote", "site through the default exit reuses dns-remote")

    // 2. DoH/ECH: canary and DoH names fail, DoH IPs on 443/853 are refused, only for TUN traffic.
    check(dr.contains { ($0["domain"] as? [String]) == [SingBoxConfig.dohCanary] && $0["rcode"] as? String == "NXDOMAIN" }, "Firefox DoH canary answered NXDOMAIN")
    let dohDNS = dr.firstIndex { ($0["domain_suffix"] as? [String]) == SingBoxConfig.dohDomains && $0["rcode"] as? String == "NXDOMAIN" }
    check(dohDNS != nil && dohDNS! < fake, "DoH hosts answered NXDOMAIN before fake IP")
    let dohName = rr.firstIndex { ($0["domain_suffix"] as? [String]) == SingBoxConfig.dohDomains && $0["action"] as? String == "reject" }
    let dohIP = rr.firstIndex { ($0["ip_cidr"] as? [String]) == SingBoxConfig.dohIPs && $0["action"] as? String == "reject" }
    let firstSite = rr.firstIndex { ($0["domain_suffix"] as? [String]) == ["youtube.com"] }
    check(dohName != nil && dohIP != nil && firstSite != nil && dohName! < firstSite! && dohIP! < firstSite!, "DoH rejected before any site or app rule")
    check(rr[dohIP ?? 0]["port"] as? [Int] == [443, 853] && rr[dohIP ?? 0]["inbound"] as? [String] == ["tun-in"]
          && rr[dohName ?? 0]["inbound"] as? [String] == ["tun-in"], "DoH block only for TUN traffic on 443/853")
    check(SingBoxConfig.dohIPs.contains("1.1.1.1/32") && SingBoxConfig.dohIPs.contains("2001:4860:4860::8888/128") && SingBoxConfig.dohDomains.contains("dns.google"), "DoH lists")
    let remote = ((try SingBoxConfig.build(viaDefault))["dns"] as! [String: Any])["servers"] as! [[String: Any]]
    check(remote.contains { $0["tag"] as? String == "dns-remote" && $0["server"] as? String == p.remoteDNS }, "engine's own DoH upstream (1.1.1.1) is untouched: it never passes route rules")

    // 3. pf: the engine group when there is one, root as before when not.
    let pfg = KillSwitchRules.text(engineGroup: 250)
    check(pfg.contains("pass out quick proto { tcp udp } from any to any group 250") && pfg.contains("port { 53 853 } group != 250")
          && pfg.contains("port { 1900 5350 5351 } group != 250") && !pfg.contains("user 0"), "pf lets out only the _lanes group")
    let pfr = KillSwitchRules.text(engineGroup: nil)
    check(pfr.contains("from any to any user 0") && pfr.contains("port { 53 853 } user != 0") && !pfr.contains("group"), "pf falls back to root without the group")
    check(pfr == KillSwitchRules.text(), "pf default is the fallback")
    let pfl = pfg.split(separator: "\n").map(String.init)
    let ts = pfl.firstIndex { $0.contains("to \(SingBoxConfig.tailscaleDNS) port 53") }, dnsBlock = pfl.firstIndex { $0.contains("port { 53 853 }") }
    check(ts != nil && dnsBlock != nil && ts! < dnsBlock! && pfl[ts!].hasPrefix("pass out quick"), "pf: MagicDNS allowed, before the DNS block")
    check(pfl.first?.contains("100.64.0.0/10") == true && pfl.last == "block drop out quick all", "pf: Tailscale in the LAN table, block all last")

    // 4. Clash API readable by no web page.
    let api = (c["experimental"] as! [String: Any])["clash_api"] as! [String: Any]
    check(api["access_control_allow_origin"] as? [String] == ["http://127.0.0.1:\(p.controllerPort)"] && api["access_control_allow_private_network"] as? Bool == false,
          "clash API CORS limited to its own origin")

    // 5 and 8. Exit names: network resolver first, IPv4 preferred; direct sites stay IPv4-only.
    func ob(_ e: ExitProfile) -> [String: Any] {
        ((c["outbounds"] as! [[String: Any]]) + (c["endpoints"] as? [[String: Any]] ?? [])).first { $0["tag"] as? String == e.tag } ?? [:]
    }
    let res = ob(vlh)["domain_resolver"] as? [String: Any]
    check(res?["server"] as? String == SingBoxConfig.selfDNSServer && res?["strategy"] as? String == "prefer_ipv4", "exit name resolved with prefer_ipv4 through the DNS rules")
    check(ob(hyh)["domain_resolver"] != nil && ob(wgh)["domain_resolver"] != nil, "hysteria2 and WireGuard names too")
    check(ob(ip)["domain_resolver"] == nil && ob(pxv)["domain_resolver"] == nil, "no resolver for IP exits or proxies behind an exit")
    check((route["default_domain_resolver"] as? [String: Any])?["strategy"] as? String == "ipv4_only", "direct sites still IPv4 only")
    let selfIn = (c["inbounds"] as! [[String: Any]]).first { $0["tag"] as? String == SingBoxConfig.selfDNSInbound }
    check(selfIn?["listen"] as? String == "127.0.0.1" && selfIn?["listen_port"] as? Int == p.controllerPort && selfIn?["network"] as? String == "udp", "loopback DNS inbound on the controller port, UDP")
    check(server(SingBoxConfig.selfDNSServer)?["server_port"] as? Int == p.controllerPort, "exit resolver points at it")
    check(rr.firstIndex { ($0["inbound"] as? [String]) == [SingBoxConfig.selfDNSInbound] && $0["action"] as? String == "hijack-dns" } == 2, "its queries go to the DNS rules")
    let hosts = ["captive.apple.com", "nl.example.com", "hy.example.com", "wg.example.net"]
    let ev = dr.firstIndex { ($0["domain"] as? [String]) == hosts && $0["action"] as? String == "evaluate" && $0["server"] as? String == "dns-lan" }
    check(ev != nil && ev! < fake, "captive check and exit names: network resolver first, before fake IP")
    if let ev, ev + 3 < dr.count {
        check(dr[ev + 1]["action"] as? String == "respond" && dr[ev + 1]["match_response"] as? Bool == true && dr[ev + 1]["response_rcode"] as? String == "NOERROR",
              "its answer is used whenever it gives one")
        check(dr[ev + 2]["query_type"] as? [String] == ["AAAA"] && dr[ev + 2]["rcode"] as? String == "NOERROR", "fallback: no AAAA wait on outside resolvers")
        check(dr[ev + 3]["server"] as? String == "dns-direct" && dr[ev + 3]["domain"] as? [String] == hosts, "fallback: configured resolver")
    } else { check(false, "network-first DNS chain") }
    check(servers.contains { $0["tag"] as? String == "dns-lan" && $0["type"] as? String == "dhcp" }, "network resolver learnt over DHCP")
    var ipOnly = RoutingPlan(exits: [ip]); ipOnly.defaultTarget = .exit(ip.id)
    let co = try SingBoxConfig.build(ipOnly)
    check(!(co["inbounds"] as! [[String: Any]]).contains { $0["tag"] as? String == SingBoxConfig.selfDNSInbound }
          && !((co["dns"] as! [String: Any])["servers"] as! [[String: Any]]).contains { $0["tag"] as? String == SingBoxConfig.selfDNSServer }, "no loopback DNS without exit names")
    check(SingBoxConfig.exitHosts(RoutingPlan(exits: [vlh, vlh])) == ["nl.example.com"] && SingBoxConfig.isIPLiteral("2001:db8::5") && !SingBoxConfig.isIPLiteral("a.b"), "exit host list")

    // 7. DNS restore after an upgrade from the 172.19 TUN.
    check(SystemDNS.pointsIntoTunnel("172.19.0.2\n") && SystemDNS.pointsIntoTunnel(SingBoxConfig.tunDNS) && !SystemDNS.pointsIntoTunnel("8.8.8.8")
          && !SystemDNS.pointsIntoTunnel("There aren't any DNS Servers set on Wi-Fi."), "old and new tunnel DNS recognised")
    check(SystemDNS.backupValue("172.19.0.2") == "Empty" && SystemDNS.backupValue("There aren't any DNS Servers set on Wi-Fi.") == "Empty"
          && SystemDNS.backupValue("8.8.8.8\n1.1.1.1\n") == "8.8.8.8 1.1.1.1", "a tunnel address is never saved as the user's DNS")
    check(SystemDNS.restoreArguments("172.19.0.2") == ["Empty"] && SystemDNS.restoreArguments("Empty") == ["Empty"]
          && SystemDNS.restoreArguments("1.1.1.1 8.8.8.8") == ["1.1.1.1", "8.8.8.8"], "restore drops tunnel addresses")
    let cwd = FileManager.default.currentDirectoryPath
    if let sh = try? String(contentsOfFile: cwd + "/Daemon/restore-common.sh", encoding: .utf8) {
        check(SystemDNS.tunnelAddresses.allSatisfy { sh.contains($0.replacingOccurrences(of: ".", with: "\\.")) }, "restore-common.sh knows every tunnel DNS address")
    }
    if let plist = NSDictionary(contentsOfFile: cwd + "/Daemon/app.lanes.engine.plist") {
        check(plist["GroupName"] as? String == HelperPaths.engineGroup && (plist["UserName"] as? String ?? "root") == "root", "engine runs as root in group _lanes")
    }

    // sing-box accepts it.
    let bin = cwd + "/Vendor/sing-box"
    if FileManager.default.isExecutableFile(atPath: bin) {
        for (n, plan) in [("direct", p), ("exit", viaDefault), ("ip", ipOnly)] {
            let file = NSTemporaryDirectory() + "lanes-audit-\(n)-\(UUID().uuidString).json"
            try SingBoxConfig.json(plan).write(to: URL(fileURLWithPath: file))
            let pr = Process(); pr.executableURL = URL(fileURLWithPath: bin); pr.arguments = ["check", "-c", file]
            let pipe = Pipe(); pr.standardOutput = pipe; pr.standardError = pipe
            try pr.run(); pr.waitUntilExit()
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            check(pr.terminationStatus == 0, "sing-box check: audit plan \(n)\(out.isEmpty ? "" : ": " + out)")
            try? FileManager.default.removeItem(atPath: file)
        }
    } else { print("skip sing-box check: Vendor/sing-box not found") }
} catch { check(false, "audit config: \(error)") }

// Links and subscriptions (audit)
do {
    // Reality keys: other clients' forms rewritten to what sing-box decodes (RawURL, no padding); 31 bytes refused.
    let keyBytes = Data((200..<232).map { UInt8($0) })
    let std = keyBytes.base64EncodedString()                       // "+", "/" and "=" padding
    let raw = std.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    check(VLESSLink.realityKey(std) == raw && VLESSLink.realityKey(pbk + "=") == pbk && VLESSLink.realityKey(pbk) == pbk, "reality key normalised to RawURL")
    check(VLESSLink.realityKey(String(pbk.dropLast(2))) == nil && VLESSLink.realityKey(pbk + "AA") == nil, "reality key of another size refused")
    let pct = std.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
    parses("\(base)?security=reality&sni=a.com&pbk=\(pct)", "vless: standard base64 pbk normalised") { $0.publicKey == raw }
    check(srv("trojan://pw@203.0.113.20:443?security=reality&sni=t.example.com&pbk=\(pct)")?.publicKey == raw, "trojan: standard base64 pbk normalised")
    fails("\(base)?security=reality&sni=a.com&pbk=\(pbk)&sid=%EF%BC%A1%EF%BC%A2", "full-width hex sid refused") { $0 == .badShortID }
    var stored = try VLESSLink.parse("\(base)?security=reality&sni=a.com&pbk=\(pbk)")
    stored.publicKey = pbk + "="
    check((try? stored.validate()) == nil, "root refuses a padded reality key")
    let back = try JSONDecoder().decode(VLESSLink.self, from: JSONEncoder().encode(stored))
    check(back.publicKey == pbk && (try? back.validate()) != nil, "stored padded reality key fixed on load")

    // VMess aes-128-ctr: sing-box refuses it; read as auto (the client picks the cipher, the server follows).
    var ctr = vmJSON; ctr["scy"] = "aes-128-ctr"
    let ctrURI = "vmess://" + (try JSONSerialization.data(withJSONObject: ctr)).base64EncodedString()
    check(!ServerLink.vmessSecurities.contains("aes-128-ctr") && srv(ctrURI)?.method == "auto", "vmess aes-128-ctr read as auto")
    var ctrStored = srv(vmURI)!; ctrStored.method = "aes-128-ctr"
    check((try? ctrStored.validate()) == nil, "root refuses vmess aes-128-ctr")
    check(try JSONDecoder().decode(ServerLink.self, from: JSONEncoder().encode(ctrStored)).method == "auto", "stored aes-128-ctr fixed on load")

    // WireGuard addresses: canonical, checked by inet_pton; odd input no longer crashes.
    check((try? ServerLink.cidr("01.2.3.4")) == "1.2.3.4/32" && (try? ServerLink.cidr("FD00:0::2/64")) == "fd00::2/64", "wireguard address canonicalised")
    check(["::::", ":::1", "1.2.3", "10.0.0.256", "/", "/32", "10.0.0.2/", "10.0.0.2/33", "fe80::1%en0", "10.0.0.2/+8"].allSatisfy { (try? ServerLink.cidr($0)) == nil },
          "bad wireguard addresses refused")
    let wgEnc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
    let wgPadded = wgEnc(wgPriv + "=")
    check(srv("wireguard://\(wgPadded)@203.0.113.94:51820?publickey=\(wgEnc(wgPub))&address=10.0.0.2")?.password == wgPriv, "wireguard key with extra padding rewritten")
    var wgStored = srv(wgURI)!; wgStored.localAddresses = ["010.66.0.2/32"]
    check((try? wgStored.validate()) == nil, "root refuses a non-canonical wireguard address")
    check(try JSONDecoder().decode(ServerLink.self, from: JSONEncoder().encode(wgStored)).localAddresses == ["10.66.0.2/32"], "stored wireguard address fixed on load")

    // Shadowsocks plugins: options rebuilt from what sing-box reads; what it would refuse is refused now.
    let ssp = { (opts: String) in "ss://\(b64url("aes-256-gcm:pw"))@203.0.113.96:8388?plugin=" + opts.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
    check(srv(ssp(";")).map { $0.plugin == nil } == true, "ss: plugin \";\" alone does not crash")
    refuses(ssp("obfs-local;obfs=xyz"), "ss: unknown obfs mode refused", "obfs")
    refuses(ssp("v2ray-plugin;mux=abc"), "ss: bad v2ray-plugin mux refused", "плагина")
    refuses(ssp("v2ray-plugin;tls;cert=/etc/ssl/a.pem"), "ss: v2ray-plugin cert file refused", "сертификат")
    check(srv(ssp("obfs-local;obfs=http;;foo;obfs-host=a\\;b"))?.pluginOpts == "obfs=http;obfs-host=a\\;b", "ss: plugin options cleaned, escapes kept")
    check(srv(ssp("v2ray-plugin;path=/ws%zz;tls"))?.pluginOpts == "tls;path=/ws%25zz", "ss: v2ray-plugin path made URL-safe")
    let key32 = Data(repeating: 3, count: 32).base64EncodedString()
    refuses("ss://2022-blake3-chacha20-poly1305:\(wgEnc(key32 + ":" + key32))@203.0.113.61:8388", "ss: 2022 chacha with several keys refused", "AES")
    check(srv("ss://2022-blake3-aes-128-gcm:\(wgEnc(ss2022Key + "="))@203.0.113.61:8388")?.password == ss2022Key, "ss: 2022 key with extra padding rewritten")

    // Paths sing-box parses as URLs: a stray "%" is escaped; root refuses one that is not.
    parses("\(base)?type=ws&security=tls&sni=a.com&path=%25zz%2541", "ws path: stray % escaped") { if case .ws(let p, _, _) = $0.transport { return p == "%25zz%41" }; return false }
    parses("\(base)?type=ws&security=tls&sni=a.com&path=%2Fws%3Fed%3D-5", "negative early data dropped") { $0.transport == .ws(path: "/ws", host: nil, earlyData: nil) }
    var badPath = try VLESSLink.parse("\(base)?type=httpupgrade&security=tls&sni=a.com&path=%2Fup")
    badPath.transport = .httpUpgrade(path: "/a%", host: nil)
    check((try? badPath.validate()) == nil, "root refuses a path sing-box cannot parse")
    // A VLESS link now gets the same checks as at root while parsing (no control characters).
    fails("vless://a1b2c3d4-00%00-4000-8000-00000000abcd@1.2.3.4:443?security=tls&sni=a.com", "vless: control character in the user id refused")

    // Identity: what panels rotate (address, SNI, short id) is not part of it; credentials and transport are.
    let r1 = try ShareLink.parse("vless://\(uuid)@203.0.113.10:443?security=reality&sni=a.example.com&pbk=\(pbk)&sid=01ab#NL")
    let r2 = try ShareLink.parse("vless://\(uuid)@203.0.113.11:443?security=reality&sni=b.example.com&pbk=\(pbk)&sid=cd02#NL")
    let de = try ShareLink.parse("vless://\(uuid)@203.0.113.20:443?security=reality&sni=a.example.com&pbk=\(pbk)&sid=01ab#DE")
    let other = try ShareLink.parse("vless://\(uuid)@203.0.113.10:8443?security=reality&sni=a.example.com&pbk=\(pbk)&sid=01ab#NL")
    check(r1.key != r2.key && r1.identityKey == r2.identityKey && r1.identityKey != other.identityKey, "identity ignores address/SNI/sid, keeps port")
    check(r1.isSameServer(as: r2) && !r1.isSameServer(as: de), "same server across rotation; another node with the same user id is not")
    check(Subscription.matchIndex(r2, in: [de, r1]) == 1 && Subscription.matchIndex(other, in: [de]) == nil, "in-place match picks the right node")
    let renamedCreds = try ShareLink.parse("vless://b1b2c3d4-0000-4000-8000-00000000abcd@203.0.113.10:443?security=reality&sni=a.example.com&pbk=\(pbk)#NL")
    check(Subscription.matchIndex(renamedCreds, in: [nil, de, r1]) == 2, "new user id on the same name and address still updates in place")
    let h1 = try ShareLink.parse(hyURI), h2 = try ShareLink.parse(hyURI.replacingOccurrences(of: "203.0.113.40", with: "203.0.113.41").replacingOccurrences(of: "hy.example.com", with: "hy2.example.com"))
    check(h1.identityKey == h2.identityKey && h1.isSameServer(as: h2), "hysteria2 identity survives a new address and SNI")
    check(Set(r1.ignoreHashes).intersection(r2.ignoreHashes).count == 1 && Set(r1.ignoreHashes).isDisjoint(with: de.ignoreHashes), "deleted server stays deleted across rotation, other nodes unaffected")
    check(r1.keyHashes.contains(Subscription.sha256Hex(r1.key)) && r1.keyHashes.contains(Subscription.sha256Hex(r1.legacyKey)), "key hashes include the stored exact and legacy keys")
    if case .vless(var padded) = r1 {
        padded.publicKey = pbk + "="
        check(r1.keyHashes.contains(Subscription.sha256Hex(Subscription.serverKey(padded))), "key hashes include the old padded-key form")
    }

    // subscription-userinfo: floats rounded, expire in milliseconds.
    let f = Subscription.parseUserInfo("upload=1.5e9; download=2048.4; total=1e12; expire=1900000000000")
    check(f.upload == 1_500_000_000 && f.download == 2048 && f.total == 1_000_000_000_000 && f.expire == Date(timeIntervalSince1970: 1_900_000_000), "usage floats and ms expire")
    let junk = Subscription.parseUserInfo("upload=nan; download=inf; total=1e30; expire=-5")
    check(junk.upload == nil && junk.download == nil && junk.total == nil && junk.expire == nil, "usage junk dropped")

    // profile-update-interval (hours) reaches the parse result.
    check(Subscription.parseUpdateInterval("12") == 43_200 && Subscription.parseUpdateInterval("0.01") == 900
          && Subscription.parseUpdateInterval("0") == nil && Subscription.parseUpdateInterval("x") == nil && Subscription.parseUpdateInterval(nil) == nil, "update interval parsed and bounded")
    let withHeader = Subscription.parse(Data(realityURI.utf8), headers: ["Profile-Update-Interval": "6", "Content-Type": "text/plain"])
    check(withHeader.links.count == 1 && withHeader.updateInterval == 21_600 && Subscription.parse(Data(realityURI.utf8)).updateInterval == nil, "update interval from headers")

    // Limits: the count follows a colon, so no "1 адресов".
    var big = RoutingPlan()
    big.sites = [SiteRoute(name: "S", domains: (0...HelperLimits.domainsPerSite).map { "d\($0).example.com" }, target: .direct)]
    check(HelperLimits.violation(big) == "Слишком много адресов в группе сайтов «S»: \(HelperLimits.domainsPerSite + 1), можно не больше \(HelperLimits.domainsPerSite)", "limit message reads with any count")
} catch { check(false, "links and subscriptions (audit): \(error)") }

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)

enum HelperRequestEncoder {
    static func write(_ plan: RoutingPlan, to path: String) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(HelperRequest(state: DesiredState(engine: true, killSwitch: true, revision: 1), plan: plan)).write(to: URL(fileURLWithPath: path))
    }
}
