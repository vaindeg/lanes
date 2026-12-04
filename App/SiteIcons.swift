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
    private var failedAt: [String: Date] = [:]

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

    func request(_ domains: [String]) {
        guard let key = domains.first, icons[key] == nil, !inFlight.contains(key) else { return }
        if let f = failedAt[key], Date().timeIntervalSince(f) < SiteIconLoader.retryAfter { return }
        inFlight.insert(key)
        Task.detached(priority: .utility) {
            let loaded = await SiteIconLoader.load(key: key, domains: domains)
            await self.finish(key, loaded)
        }
    }

    private func finish(_ key: String, _ loaded: LoadedSiteIcon?) {
        inFlight.remove(key)
        if let loaded, let image = NSImage(data: loaded.png) {
            icons[key] = Icon(image: image, style: loaded.style)
        } else {
            failedAt[key] = Date()
        }
    }
}

/// Network and disk work; never runs on the main actor.
enum SiteIconLoader {
    static let retryAfter: TimeInterval = 24 * 3600
    static let htmlLimit = 300 * 1024
    static let imageLimit = 512 * 1024
    static let side = 128

    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 16
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        c.httpMaximumConnectionsPerHost = 2
        c.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Language": "ru,en;q=0.8"]
        return URLSession(configuration: c)
    }()

    private static var dir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lanes/icons", isDirectory: true)
    }

    private static func base(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func load(key: String, domains: [String]) async -> LoadedSiteIcon? {
        let fm = FileManager.default
        let png = dir.appendingPathComponent(base(key) + ".png")
        let miss = dir.appendingPathComponent(base(key) + ".miss")

        if let data = try? Data(contentsOf: png), let cg = cgImage(data), let icon = render(cg) { return icon }
        if let date = (try? fm.attributesOfItem(atPath: miss.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(date) < retryAfter { return nil }

        var best: LoadedSiteIcon?
        for domain in domains {
            guard let icon = await fetch(domain: domain) else { continue }
            if icon.sourceSide > best?.sourceSide ?? -1 { best = icon }
            if icon.isSharp { break }
        }
        ensureDir()
        if let best {
            try? best.png.write(to: png, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: png.path)
            try? fm.removeItem(at: miss)
        } else {
            try? Data().write(to: miss, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: miss.path)
        }
        return best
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

    private static func fetch(domain: String) async -> LoadedSiteIcon? {
        guard let root = URL(string: "https://\(domain)/") else { return nil }
        // First sharp icon wins; a tiny one is kept only as a fallback.
        var best: LoadedSiteIcon?
        func consider(_ icon: LoadedSiteIcon?) -> Bool {
            guard let icon else { return false }
            if icon.sourceSide > best?.sourceSide ?? -1 { best = icon }
            return icon.isSharp
        }
        do {
            if consider(try await image(root.appendingPathComponent("apple-touch-icon.png"))) { return best }
            if let (html, base) = try await download(root, limit: htmlLimit, truncate: true, accept: "text/html,*/*;q=0.8") {
                for url in iconLinks(in: String(decoding: html, as: UTF8.self), base: base ?? root).prefix(4) {
                    if consider(try? await image(url)) { return best }
                }
            }
            if best == nil { _ = consider(try await image(root.appendingPathComponent("favicon.ico"))) }
        } catch {}
        return best
    }

    /// Throws `HostFailed` when the host itself is unreachable.
    private static func image(_ url: URL) async throws -> LoadedSiteIcon? {
        guard let (data, _) = try await download(url, limit: imageLimit, truncate: false, accept: "image/*,*/*;q=0.5"),
              let cg = cgImage(data) else { return nil }
        return render(cg)
    }

    private static func download(_ url: URL, limit: Int, truncate: Bool, accept: String) async throws -> (Data, URL?)? {
        guard url.scheme == "https" || url.scheme == "data" else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue(accept, forHTTPHeaderField: "Accept")
        let bytes: URLSession.AsyncBytes, resp: URLResponse
        do {
            (bytes, resp) = try await session.bytes(for: req)
        } catch let e as URLError where hostErrors.contains(e.code) {
            throw HostFailed()
        } catch {
            return nil
        }
        defer { bytes.task.cancel() }
        if let http = resp as? HTTPURLResponse {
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

    private var fetched: some View {
        let domains = SiteIconCache.candidates(for: site)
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
        .task(id: domains) { cache.request(domains) }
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
