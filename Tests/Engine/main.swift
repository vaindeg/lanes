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
check(!excluded, "tun DNS 172.19.0.2 stays inside the TUN")
check(SingBoxConfig.lanRanges.contains("192.168.0.0/16") && SingBoxConfig.lanRanges.contains("172.20.0.0/14"), "LAN ranges excluded")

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
    check(dnsRules.last?["server"] as? String == "dns-fake", "A/AAAA get fake IPs")
    check(dns["final"] as? String == "dns-direct", "default direct: other lookups do not depend on any exit")
    check(!(dns["servers"] as! [[String: Any]]).contains { $0["tag"] as? String == "dns-remote" }, "no remote DNS when default is direct")
    check(dnsRules.contains { ($0["domain_suffix"] as? [String])?.contains("168.192.in-addr.arpa") == true && $0["rcode"] as? String == "NXDOMAIN" }, "private reverse lookups answered locally")
    check(dnsRules.contains { ($0["domain"] as? [String]) == ["captive.apple.com"] && $0["server"] as? String == "dns-direct" }, "captive check resolves via public DNS")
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
    let b64 = Data("\(l1)\nvmess://abc#VM\n\(l2)\n".utf8).base64EncodedString()
    let r = Subscription.parse(Data(b64.utf8))
    check(r.links.count == 1 && r.links[0].host == "203.0.113.10", "base64 subscription parsed")
    check(r.notices == ["Включите HWID"], "placeholder servers become notices")
    check(r.skipped.count == 1 && r.skipped[0].contains("vmess"), "unsupported protocol reported")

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
check(!pf.contains("172.16.0.0/12"), "pf LAN table keeps 172.19 out")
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

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)

enum HelperRequestEncoder {
    static func write(_ plan: RoutingPlan, to path: String) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(HelperRequest(state: DesiredState(engine: true, killSwitch: true, revision: 1), plan: plan)).write(to: URL(fileURLWithPath: path))
    }
}
