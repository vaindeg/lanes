import SwiftUI
import AppKit
import CryptoKit

/// How a fetched icon is framed in the UI.
enum SiteIconStyle: Sendable {
    /// Opaque square (apple-touch-icon): just round the corners.
    case fullBleed
    /// Transparent and dark: needs a light plate to be visible.
    case lightPlate
    /// Transparent and light: sits on a dark plate.
    case darkPlate
}

struct LoadedSiteIcon: Sendable {
    var png: Data
    var style: SiteIconStyle
    /// Largest side of the source image in pixels; small ones are kept only if nothing better turns up.
    var sourceSide = 0
    var isSharp: Bool { sourceSide >= 64 }
}

/// How a site group's icon may be fetched: the way the group's own traffic goes.
enum SiteIconRoute: Hashable, Sendable {
    /// The group goes direct: fetch from this Mac.
    case direct
    /// Through the group's exit, via that exit's loopback probe port (only the Lanes app may use it).
    case socks(Int)
    /// Not now (exit-routed with the engine off, or blocked): disk cache only, the letter otherwise.
    case none
}

/// Site icons fetched from the sites themselves (no third-party favicon services), cached on disk and in memory.
@MainActor
final class SiteIconCache: ObservableObject {
    static let shared = SiteIconCache()

    struct Icon {
        let image: NSImage
        let style: SiteIconStyle
    }

    @Published private(set) var icons: [String: Icon] = [:]
    private var inFlight: Set<String> = []
    /// Last failure per key and the route it was tried on: a new route (the engine came up) tries again.
    private var failedAt: [String: (date: Date, route: SiteIconRoute, transient: Bool)] = [:]
    /// Set by the model: where a group's traffic goes. Without it nothing is fetched (previews).
    var router: ((SiteRoute) -> SiteIconRoute)?

    func route(for site: SiteRoute) -> SiteIconRoute { router?(site) ?? .none }

    /// Plain domains to try, in order: no IPs, CIDRs or wildcards; "*." and "." stripped; at most four.
    nonisolated static func candidates(for site: SiteRoute) -> [String] {
        var out: [String] = []
        for raw in site.domains {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if IPRange.normalize(s) != nil { continue }
            if s.hasPrefix("*.") { s.removeFirst(2) } else if s.hasPrefix(".") { s.removeFirst() }
            guard !s.contains("*"), let d = DomainName.normalize(s), !out.contains(d) else { continue }
            out.append(d)
            if out.count == 4 { break }
        }
        return out
    }

    func request(_ domains: [String], via route: SiteIconRoute) {
        guard let key = domains.first, icons[key] == nil, !inFlight.contains(key) else { return }
        if let f = failedAt[key], f.route == route,
           Date().timeIntervalSince(f.date) < (f.transient ? SiteIconLoader.transientRetry : SiteIconLoader.retryAfter) { return }
        inFlight.insert(key)
        Task.detached(priority: .utility) {
            let outcome = await SiteIconLoader.load(key: key, domains: domains, route: route)
            await self.finish(key, route, outcome)
        }
    }

    private func finish(_ key: String, _ route: SiteIconRoute, _ outcome: SiteIconLoader.Outcome) {
        inFlight.remove(key)
        if let loaded = outcome.icon, let image = NSImage(data: loaded.png) {
            icons[key] = Icon(image: image, style: loaded.style)
        } else {
            failedAt[key] = (Date(), route, outcome.transient)
        }
    }
}

/// Network and disk work; never runs on the main actor.
enum SiteIconLoader {
    static let retryAfter: TimeInterval = 24 * 3600
    /// Nothing answered at all (engine starting, kill switch, no network): soon again, and no miss is written to disk.
    static let transientRetry: TimeInterval = 300
    static let htmlLimit = 256 * 1024
    static let imageLimit = 512 * 1024
    static let side = 128

    struct Outcome: Sendable {
        var icon: LoadedSiteIcon?
        var transient = false
    }

    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static func configuration(socks port: Int?) -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 16
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        c.httpMaximumConnectionsPerHost = 2
        c.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Language": "ru,en;q=0.8"]
        if let port {
            // SOCKS5 carries the host name: the lookup happens at the exit, not on this Mac.
            c.connectionProxyDictionary = [
                kCFNetworkProxiesSOCKSEnable as String: true,
                kCFNetworkProxiesSOCKSProxy as String: "127.0.0.1",
                kCFNetworkProxiesSOCKSPort as String: port,
            ]
        } else {
            // Never a system proxy: a direct group goes direct.
            c.connectionProxyDictionary = [:]
        }
        return c
    }

    private static let directSession = URLSession(configuration: configuration(socks: nil))
    /// One session per probe port; the ports change on every switch-on, so old ones are dropped.
    private static let socksLock = NSLock()
    nonisolated(unsafe) private static var socksSessions: [Int: URLSession] = [:]

    private static func session(_ route: SiteIconRoute) -> URLSession? {
        switch route {
        case .direct: return directSession
        case .none: return nil
        case .socks(let port):
            socksLock.lock(); defer { socksLock.unlock() }
            if let s = socksSessions[port] { return s }
            if socksSessions.count >= 4 {
                socksSessions.values.forEach { $0.finishTasksAndInvalidate() }
                socksSessions = [:]
            }
            let s = URLSession(configuration: configuration(socks: port))
            socksSessions[port] = s
            return s
        }
    }

    private static var dir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lanes/icons", isDirectory: true)
    }

    private static func base(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func load(key: String, domains: [String], route: SiteIconRoute) async -> Outcome {
        let fm = FileManager.default
        let png = dir.appendingPathComponent(base(key) + ".png")
        let miss = dir.appendingPathComponent(base(key) + ".miss")

        if let data = try? Data(contentsOf: png), let cg = cgImage(data), let icon = render(cg) { return Outcome(icon: icon) }
        guard let session = session(route) else { return Outcome(transient: true) }
        if let date = (try? fm.attributesOfItem(atPath: miss.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(date) < retryAfter { return Outcome() }

        var best: LoadedSiteIcon?
        var reached = false
        for domain in domains {
            let r = await fetch(domain: domain, session: session)
            reached = reached || r.reached
            guard let icon = r.icon else { continue }
            if icon.sourceSide > best?.sourceSide ?? -1 { best = icon }
            if icon.isSharp { break }
        }
        // No host answered at all: the way out is down (engine starting, kill switch), not the sites. Not a miss.
        if best == nil && !reached { return Outcome(transient: true) }
        ensureDir()
        if let best {
            try? best.png.write(to: png, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: png.path)
            try? fm.removeItem(at: miss)
        } else {
            try? Data().write(to: miss, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: miss.path)
        }
        return Outcome(icon: best)
    }

    private static func ensureDir() {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
    }

    // MARK: Fetching

    /// The host itself does not answer (TLS, DNS, connect): move on to the next domain.
    private struct HostFailed: Error {}

    private static let hostErrors: Set<URLError.Code> = [
        .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
        .clientCertificateRequired, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
        .timedOut, .notConnectedToInternet, .appTransportSecurityRequiresSecureConnection,
    ]

    /// `reached`: the host answered at least once (any HTTP status), so a failure is the site's, not the route's.
    private static func fetch(domain: String, session: URLSession) async -> (icon: LoadedSiteIcon?, reached: Bool) {
        guard let root = URL(string: "https://\(domain)/") else { return (nil, false) }
        // Links and redirects may only lead to this site (or its subdomains): a page must not be able to make
        // Lanes contact any other host.
        let site = Fetcher(session: session, scope: siteScope(domain))
        // First sharp icon wins; a tiny one is kept only as a fallback.
        var best: LoadedSiteIcon?
        func consider(_ icon: LoadedSiteIcon?) -> Bool {
            guard let icon else { return false }
            if icon.sourceSide > best?.sourceSide ?? -1 { best = icon }
            return icon.isSharp
        }
        do {
            if consider(try await image(root.appendingPathComponent("apple-touch-icon.png"), site)) { return (best, true) }
            if let (html, base) = try await site.download(root, limit: htmlLimit, truncate: true, accept: "text/html,*/*;q=0.8") {
                let links = iconLinks(in: String(decoding: html, as: UTF8.self), base: base ?? root).filter { inScope($0, site.scope) }
                for url in links.prefix(4) {
                    if consider(try? await image(url, site)) { return (best, true) }
                }
            }
            if best == nil { _ = consider(try await image(root.appendingPathComponent("favicon.ico"), site)) }
        } catch {}
        return (best, site.reached)
    }

    /// The hosts an icon may come from: the site's domain without a leading "www.", and its subdomains.
    static func siteScope(_ domain: String) -> String {
        let d = domain.lowercased()
        return d.hasPrefix("www.") ? String(d.dropFirst(4)) : d
    }

    /// data: URLs need no network; https only on the site's own host or below it.
    static func inScope(_ url: URL, _ scope: String) -> Bool {
        if url.scheme == "data" { return true }
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == scope || host.hasSuffix("." + scope)
    }

    /// Throws `HostFailed` when the host itself is unreachable.
    private static func image(_ url: URL, _ site: Fetcher) async throws -> LoadedSiteIcon? {
        guard let (data, _) = try await site.download(url, limit: imageLimit, truncate: false, accept: "image/*,*/*;q=0.5"),
              let cg = cgImage(data) else { return nil }
        return render(cg)
    }

    /// Downloads for one site: its session (direct or through the exit), its scope, and whether anything answered.
    private final class Fetcher: @unchecked Sendable {
        let session: URLSession
        let scope: String
        private(set) var reached = false
        init(session: URLSession, scope: String) { self.session = session; self.scope = scope }

        func download(_ url: URL, limit: Int, truncate: Bool, accept: String) async throws -> (Data, URL?)? {
            try await SiteIconLoader.download(url, session: session, scope: scope, limit: limit, truncate: truncate,
                                              accept: accept, answered: { self.reached = true })
        }
    }

    /// Refuses redirects off the site or off HTTPS.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let scope: String
        init(scope: String) { self.scope = scope }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let ok = request.url.map { $0.scheme == "https" && SiteIconLoader.inScope($0, scope) } ?? false
            completionHandler(ok ? request : nil)
        }
    }

    private static func download(_ url: URL, session: URLSession, scope: String, limit: Int, truncate: Bool, accept: String,
                                 answered: () -> Void) async throws -> (Data, URL?)? {
        guard inScope(url, scope) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue(accept, forHTTPHeaderField: "Accept")
        let bytes: URLSession.AsyncBytes, resp: URLResponse
        do {
            (bytes, resp) = try await session.bytes(for: req, delegate: RedirectGuard(scope: scope))
        } catch let e as URLError where hostErrors.contains(e.code) {
            throw HostFailed()
        } catch {
            return nil
        }
        defer { bytes.task.cancel() }
        if let http = resp as? HTTPURLResponse {
            answered()
            guard (200..<300).contains(http.statusCode) else { return nil }
        } else if url.scheme != "data" {
            return nil
        }
        if !truncate, resp.expectedContentLength > Int64(limit) { return nil }
        var data = Data()
        do {
            for try await b in bytes {
                data.append(b)
                if data.count > limit {
                    if truncate { break } else { return nil }
                }
            }
        } catch {
            return nil
        }
        return (data, resp.url)
    }

    /// `<link rel="…icon…" href>` URLs, best first: apple-touch / larger sizes / PNG; SVG last.
    static func iconLinks(in html: String, base: URL) -> [URL] {
        guard let tagRE = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: [.caseInsensitive]),
              let attrRE = try? NSRegularExpression(pattern: "([a-zA-Z_:-]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))") else { return [] }
        let ns = html as NSString
        var found: [(url: URL, score: Int)] = []
        for m in tagRE.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: m.range)
            let tns = tag as NSString
            var attrs: [String: String] = [:]
            for a in attrRE.matches(in: tag, range: NSRange(location: 0, length: tns.length)) {
                let name = tns.substring(with: a.range(at: 1)).lowercased()
                let value = (2...4).lazy.map { a.range(at: $0) }.first { $0.location != NSNotFound }.map { tns.substring(with: $0) } ?? ""
                attrs[name] = value
            }
            let rel = (attrs["rel"] ?? "").lowercased()
            let relWords = Set(rel.split(separator: " ").map(String.init))
            guard relWords.contains("icon") || rel.contains("apple-touch-icon"), !rel.contains("mask-icon"),
                  let rawHref = attrs["href"], !rawHref.isEmpty else { continue }
            let href = rawHref.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces)
            guard let url = URL(string: href, relativeTo: base)?.absoluteURL, url.scheme == "https" || url.scheme == "data" else { continue }
            let type = (attrs["type"] ?? "").lowercased()
            let path = url.scheme == "data" ? href.lowercased() : url.path.lowercased()
            let isSVG = type.contains("svg") || path.hasSuffix(".svg") || path.hasPrefix("data:image/svg")
            var size = rel.contains("apple-touch-icon") ? 180 : 32
            if let sizes = attrs["sizes"]?.lowercased() {
                let dims = sizes.split(separator: " ").compactMap { $0.split(separator: "x").first.flatMap { Int($0) } }
                if let m = dims.max() { size = m } else if sizes.contains("any") { size = 256 }
            }
            var score = min(size, 512)
            if type.contains("png") || path.hasSuffix(".png") { score += 20 }
            if isSVG { score = -1 }
            found.append((url, score))
        }
        var seen = Set<URL>()
        return found.sorted { $0.score > $1.score }.map(\.url).filter { seen.insert($0).inserted }
    }

    // MARK: Images

    /// Any format NSImage can read (PNG, ICO, JPEG, SVG where supported). Picks the best representation for 128 px.
    private static func cgImage(_ data: Data) -> CGImage? {
        guard !data.isEmpty, let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil), cg.width >= 8, cg.height >= 8 else { return nil }
        return cg
    }

    /// Draws into a 128 px square, encodes PNG and decides how to frame it.
    private static func render(_ src: CGImage) -> LoadedSiteIcon? {
        let n = side
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        let scale = min(CGFloat(n) / CGFloat(src.width), CGFloat(n) / CGFloat(src.height))
        let w = CGFloat(src.width) * scale, h = CGFloat(src.height) * scale
        ctx.draw(src, in: CGRect(x: (CGFloat(n) - w) / 2, y: (CGFloat(n) - h) / 2, width: w, height: h))
        guard let out = ctx.makeImage(), let raw = ctx.data else { return nil }

        let px = raw.bindMemory(to: UInt8.self, capacity: n * n * 4)
        func alpha(_ x: Int, _ y: Int) -> Int { Int(px[(y * n + x) * 4 + 3]) }
        let inset = 6
        let corners = [alpha(inset, inset), alpha(n - 1 - inset, inset), alpha(inset, n - 1 - inset), alpha(n - 1 - inset, n - 1 - inset)]
        var lum = 0.0, count = 0.0, visible = 0
        for i in stride(from: 0, to: n * n * 4, by: 4) {
            let a = Double(px[i + 3])
            guard a > 128 else { continue }
            visible += 1
            // Premultiplied → straight colour.
            let r = Double(px[i]) / a, g = Double(px[i + 1]) / a, b = Double(px[i + 2]) / a
            lum += 0.2126 * r + 0.7152 * g + 0.0722 * b
            count += 1
        }
        guard visible > n * n / 40 else { return nil }  // blank image
        let style: SiteIconStyle
        // Opaque corners, or a rounded-square app icon covering most of the canvas.
        if corners.allSatisfy({ $0 > 230 }) || visible > n * n * 85 / 100 {
            style = .fullBleed
        } else {
            style = (count > 0 ? lum / count : 0) < 0.42 ? .lightPlate : .darkPlate
        }
        guard let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return nil }
        return LoadedSiteIcon(png: png, style: style, sourceSide: max(src.width, src.height))
    }
}

/// Site icon: the real one once loaded, the first letter on a tinted square until then.
struct SiteIcon: View {
    var site: SiteRoute
    var size: CGFloat = 30
    @ObservedObject private var cache = SiteIconCache.shared

    private static let palette: [Color] = [Theme.accent, Theme.gold, Theme.violet, Theme.warning, Theme.text2]

    /// Stable across launches (unlike `hashValue`).
    static func tint(for name: String) -> Color {
        var h: UInt32 = 2166136261
        for s in name.lowercased().unicodeScalars { h = (h ^ s.value) &* 16777619 }
        return palette[Int(h % UInt32(palette.count))]
    }

    var body: some View {
        if let mark = BuiltInSiteMark.match(site) {
            mark.view(size: size)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            fetched
        }
    }

    private struct IconRequest: Hashable { var domains: [String]; var route: SiteIconRoute }

    private var fetched: some View {
        let domains = SiteIconCache.candidates(for: site)
        // Read in the body, so the icon asks again when the route changes (the engine comes up, the group moves).
        let route = cache.route(for: site)
        let icon = domains.first.flatMap { cache.icons[$0] }
        let radius = size * 0.24
        return ZStack {
            if let icon {
                loaded(icon, radius: radius).transition(.opacity)
            } else {
                fallback(radius: radius)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.2), value: icon != nil)
        .task(id: IconRequest(domains: domains, route: route)) { cache.request(domains, via: route) }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func loaded(_ icon: SiteIconCache.Icon, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let image = Image(nsImage: icon.image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        switch icon.style {
        case .fullBleed:
            image.clipShape(shape).overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
        case .lightPlate:
            image.padding(size * 0.16).background(shape.fill(Theme.text))
        case .darkPlate:
            image.padding(size * 0.16)
                .background(shape.fill(Theme.field))
                .overlay(shape.strokeBorder(Theme.lineStrong, lineWidth: 1))
        }
    }

    private func fallback(radius: CGFloat) -> some View {
        let color = Self.tint(for: site.name)
        let letter = site.name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?"
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(color.opacity(0.13))
            .overlay(shape.strokeBorder(color.opacity(0.4), lineWidth: 1))
            .overlay(Text(letter).font(Theme.display(size * 0.5, .medium)).foregroundStyle(color))
    }
}

// MARK: - Built-in marks

/// Drawn icons for presets whose sites cannot be fetched (e.g. tbank.ru serves a certificate from the Russian
/// Ministry CA, which macOS does not trust). Checked before the network; matched by group name or by domain.
struct BuiltInSiteMark {
    /// Group names, compared case-insensitively.
    let names: [String]
    /// Domains: a group containing one of them (or a subdomain) gets the mark.
    let domains: [String]
    let draw: (CGFloat) -> AnyView

    func view(size: CGFloat) -> AnyView { draw(size) }

    static let all: [BuiltInSiteMark] = [
        // First: «Белые списки» contains tbank.ru, which the T-Bank mark below matches by domain. Names only, so a
        // group that merely has sberbank.ru and the like keeps its own icon.
        BuiltInSiteMark(names: [RussianWhitelist.groupName, "Whitelist (Russia)", "Белые списки"],
                        domains: [],
                        draw: { AnyView(RussianFlagMark(size: $0)) }),
        BuiltInSiteMark(names: ["Банки РФ", "Т-Банк", "Тинькофф", "T-Bank", "Tinkoff"],
                        domains: ["tbank.ru", "tinkoff.ru"],
                        draw: { AnyView(TBankMark(size: $0)) }),
        BuiltInSiteMark(names: ["Stripe"], domains: ["stripe.com", "stripe.network", "stripecdn.com"],
                        draw: { AnyView(StripeMark(size: $0)) }),
    ]

    static func match(_ site: SiteRoute) -> BuiltInSiteMark? {
        let name = site.name.trimmingCharacters(in: .whitespaces).lowercased()
        let domains = site.domains.map { d -> String in
            var s = d.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if s.hasPrefix("*.") { s.removeFirst(2) } else if s.hasPrefix(".") { s.removeFirst() }
            return s
        }
        return all.first { m in
            m.names.contains { $0.lowercased() == name }
                || domains.contains { d in m.domains.contains { d == $0 || d.hasSuffix("." + $0) } }
        }
    }
}

/// Russian flag on a rounded tile: white, blue, red in three equal bands. For «Белые списки (Россия)».
struct RussianFlagMark: View {
    var size: CGFloat
    static let blue = Color(red: 0x00 / 255, green: 0x39 / 255, blue: 0xA6 / 255)
    static let red = Color(red: 0xD5 / 255, green: 0x2B / 255, blue: 0x1E / 255)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        VStack(spacing: 0) {
            Color.white
            Self.blue
            Self.red
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// T-Bank-style mark: yellow shield with a dark «Т», on a dark rounded tile.
struct TBankMark: View {
    var size: CGFloat
    static let yellow = Color(red: 1, green: 0xDD / 255, blue: 0x2D / 255)
    static let ink = Color(red: 0x33 / 255, green: 0x33 / 255, blue: 0x33 / 255)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            // Shield: flat top, straight sides, a soft point at the bottom.
            var shield = Path()
            shield.move(to: p(0.2, 0.17))
            shield.addLine(to: p(0.8, 0.17))
            shield.addLine(to: p(0.8, 0.52))
            shield.addCurve(to: p(0.5, 0.86), control1: p(0.8, 0.70), control2: p(0.64, 0.80))
            shield.addCurve(to: p(0.2, 0.52), control1: p(0.36, 0.80), control2: p(0.2, 0.70))
            shield.closeSubpath()
            ctx.fill(shield, with: .color(Self.yellow))
            // «Т»: a bar and a stem.
            var t = Path()
            t.addRect(CGRect(x: 0.32 * s, y: 0.31 * s, width: 0.36 * s, height: 0.095 * s))
            t.addRect(CGRect(x: 0.4525 * s, y: 0.31 * s, width: 0.095 * s, height: 0.40 * s))
            ctx.fill(t, with: .color(Self.ink))
        }
        .frame(width: size, height: size)
        .background(shape.fill(Theme.field))
        .overlay(shape.strokeBorder(Theme.lineStrong, lineWidth: 1))
    }
}

/// Stripe-style mark: a white «S» on Stripe's indigo, on a rounded tile. Drawn here, so the group has its icon even
/// before (or without) a favicon fetch through its route.
struct StripeMark: View {
    var size: CGFloat
    static let indigo = Color(red: 0x63 / 255, green: 0x5B / 255, blue: 0xFF / 255)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        Text("S")
            .font(.system(size: size * 0.66, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Self.indigo)
            .clipShape(shape)
    }
}
