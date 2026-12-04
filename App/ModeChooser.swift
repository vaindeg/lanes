import SwiftUI

/// First run, right after the splash: «Обычный» or «Продвинутый». Each card shows its mode's real main screen,
/// scaled down and inert. A click picks the mode (RootView fades the chooser out and the app in).
struct ModeChooser: View {
    @Environment(AppModel.self) var model
    var onChoose: (AppMode) -> Void
    @State private var hover: AppMode?
    @AppStorage(Lang.key) private var lang = "ru"

    private static let gap: CGFloat = 18
    private static let side: CGFloat = 36
    private static let cardPadding: CGFloat = 20
    private static let maxWidth: CGFloat = 1160

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - Self.side * 2, Self.maxWidth)
            let cardW = (width - Self.gap) / 2
            VStack(spacing: 0) {
                languagePicker
                    .padding(.bottom, 26)
                Text(L("Выберите режим").uppercased())
                    .font(Theme.display(24, .medium)).tracking(2)
                if !model.legacyNote.isEmpty {
                    // What the import from the earlier version did.
                    VStack(spacing: 4) {
                        ForEach(model.legacyNote, id: \.self) { line in
                            Text(L(line)).font(Theme.ui(12))
                                .foregroundStyle(line == model.legacyNote.first ? Theme.accent : Theme.text2)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: 640)
                    .padding(.top, 10)
                }
                HStack(alignment: .top, spacing: Self.gap) {
                    card(.simple, width: cardW)
                    card(.advanced, width: cardW)
                }
                // Both cards as tall as the taller one, so the previews line up.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 26)
                Text(L("Язык и режим можно сменить в любой момент в настройках"))
                    .font(Theme.ui(12)).foregroundStyle(Theme.text2)
                    .padding(.top, 20)
                if let error = model.lastError {
                    Text(L(error)).font(Theme.ui(11)).foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center).frame(maxWidth: 600)
                        .padding(.top, 8)
                }
            }
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The heading's leading adds air above its caps: a few points up centre the visible group.
            .offset(y: -6)
        }
    }

    /// The interface language, picked before the mode: the whole screen switches at once (RootView is keyed by it).
    /// Each name is written in its own language, so it can be found whatever is on.
    private var languagePicker: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2)
            HStack(spacing: 2) {
                ForEach([("ru", "Русский"), ("en", "English"), ("zh", "中文")], id: \.0) { code, name in
                    Button { lang = code } label: {
                        Text(name).font(Theme.ui(12, .semibold))
                            .foregroundStyle(lang == code ? Theme.onAccent : Theme.text2)
                            .padding(.horizontal, Theme.fieldInset - 2).frame(height: 28)
                            .background(lang == code ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(lang == code ? .isSelected : [])
                }
            }
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line, lineWidth: 1))
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Язык · Language · 语言")
    }

    private func title(_ m: AppMode) -> String { m == .simple ? "Обычный" : "Продвинутый" }

    private func text(_ m: AppMode) -> String {
        m == .simple
            ? "Обычный VPN с бесплатными белыми списками и без утечек реального IP."
            : "Полный контроль: какой IP видит каждый сайт и приложение, весь трафик под контролем. Для опытных пользователей и строгой анонимности."
    }

    private func card(_ m: AppMode, width: CGFloat) -> some View {
        let lit = hover == m
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { onChoose(m) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(L(title(m)).uppercased())
                    .font(Theme.display(22, .medium)).tracking(1.5)
                    .foregroundStyle(lit ? Theme.accent : Theme.text)
                    .shadow(color: lit ? Theme.accent.opacity(0.45) : .clear, radius: 6)
                Text(L(text(m)))
                    .font(Theme.ui(12.5)).foregroundStyle(Theme.text.opacity(0.82))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                Spacer(minLength: 18)
                ModePreview(mode: m, width: width - Self.cardPadding * 2, lit: lit)
            }
            .padding(Self.cardPadding)
            .frame(width: width)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Theme.panel, in: shape)
            .overlay(shape.strokeBorder(lit ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: 1))
            .shadow(color: lit ? Theme.accent.opacity(0.16) : .clear, radius: 18)
            .contentShape(shape)
        }
        .buttonStyle(ChooserPressStyle())
        .onHover { on in
            withAnimation(.easeOut(duration: 0.2)) { hover = on ? m : (hover == m ? nil : hover) }
        }
        .accessibilityLabel(L(title(m)))
        .accessibilityHint(L(text(m)))
    }
}

/// A mode's main screen and tab bar as they look in a 1180-pt window, scaled to `width`. Inert: no clicks, no focus.
/// Drawn from sample data, not the user's (on first run there is nothing to show yet), and lit by no tour.
struct ModePreview: View {
    var mode: AppMode
    var width: CGFloat
    var lit = false
    /// The window's content below the title strip at the default size (1180 × 880).
    static let virtual = CGSize(width: 1180, height: 850)
    @State private var sample: AppModel

    init(mode: AppMode, width: CGFloat, lit: Bool = false) {
        self.mode = mode
        self.width = width
        self.lit = lit
        _sample = State(initialValue: ModeSample.make(mode))
    }

    var body: some View {
        let s = width / Self.virtual.width
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 0) {
            Group {
                if mode == .simple { SimpleView() } else { OverviewView() }
            }
            .padding(Theme.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            if mode == .simple { SimpleTabBar() } else { TabBar() }
        }
        .frame(width: Self.virtual.width, height: Self.virtual.height)
        .background(Theme.bg)
        .environment(sample)
        .environment(\.tourAnchorsOn, false)
        .scaleEffect(s, anchor: .topLeading)
        .frame(width: width, height: Self.virtual.height * s, alignment: .topLeading)
        .clipShape(shape)
        .overlay(shape.strokeBorder(lit ? Theme.accent.opacity(0.35) : Theme.line, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A preview model with a working setup: four servers, a few apps with rules, live traffic. Names follow the
/// interface language; nothing here touches the user's settings (a preview model saves and sends nothing).
enum ModeSample {
    private static func name(_ ru: String, _ en: String, _ zh: String) -> String { Lang.isRU ? ru : Lang.isZH ? zh : en }

    @MainActor static func make(_ mode: AppMode) -> AppModel {
        let m = AppModel(preview: true)
        let now = Date()
        let servers: [(String, String, String)] = [
            (name("Нидерланды", "Netherlands", "荷兰"), "nl",
             "vless://6f1b2c3d-1111-4a2b-9c3d-0123456789ab@nl1.example.net:443?security=reality&pbk=bGFuZXMtcHJldmlldy1zYW1wbGUta2V5LTAwMDAwMDA&sid=6ba85179e30d4fc2&sni=www.microsoft.com&fp=chrome&type=tcp&flow=xtls-rprx-vision"),
            (name("Германия", "Germany", "德国"), "de",
             "vless://6f1b2c3d-1111-4a2b-9c3d-0123456789ab@de1.example.net:443?security=tls&sni=de1.example.net&type=ws&path=%2F"),
            (name("Финляндия", "Finland", "芬兰"), "fi", "hysteria2://pass@fi1.example.net:443?sni=fi1.example.net"),
            (name("США", "USA", "美国"), "us", "trojan://pass@us1.example.net:443?sni=us1.example.net"),
        ]
        let exits = servers.compactMap { n, code, link in
            (try? ShareLink.parse(link)).map { ExitProfile(name: n, code: code, share: $0) }
        }
        var plan = RoutingPlan(exits: exits)
        let ips = ["203.0.113.12", "198.51.100.40", "192.0.2.77", "203.0.113.65"]   // documentation ranges (RFC 5737)
        let delays = [38, 52, 61, 118]
        for (i, e) in exits.enumerated() {
            m.health[e.id] = ExitHealth(delayMs: delays[i], ip: ips[i], country: servers[i].1.uppercased(), checkedAt: now)
        }
        let apps = ["Mail", "Messages", "Music", "Maps", "Podcasts", "FaceTime"]
        for (i, a) in apps.enumerated() where !exits.isEmpty {
            plan.apps.append(AppRoute(bundlePath: "/System/Applications/\(a).app", bundleID: "com.apple.\(a.lowercased())", displayName: a,
                                      target: i == 4 ? .direct : .exit(exits[i % exits.count].id)))
        }
        if let first = exits.first {
            plan.defaultTarget = .exit(first.id)
            m.health[SimpleMode.groupID] = ExitHealth(delayMs: delays[0], ip: ips[0], country: "NL", checkedAt: now, current: first.id)
        }
        if exits.count > 1 {
            plan.sites = [SiteRoute(name: "YouTube", domains: ["youtube.com", "googlevideo.com"], target: .exit(exits[1].id))]
        }
        m.setPreview(plan: plan, desired: DesiredState(engine: true, killSwitch: true))
        m.setPreview(mode: mode == .simple ? .simple : .advanced, simple: SimpleSettings())
        m.helperInstalled = true
        m.helperStatus = HelperStatus(revision: 0, ok: true, message: "ok", engine: true, killSwitch: true, date: now)
        m.engineVersion = "1.14.7"
        // Fifteen minutes of traffic, two seconds apart, as the dashboard keeps it. Shaped like real use, from a fixed
        // seed so every preview looks the same: video fetched in chunks (with a pause), page loads, one download, idle noise.
        var seed: UInt64 = 0x5EED_1A9E
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(UInt64(1) << 53)
        }
        let n = 451
        var series = [[Double]](repeating: [Double](repeating: 0, count: n), count: 4)
        for k in 0..<n {   // video: a steady stream with buffer refills, paused for a while
            let f = Double(k) / Double(n)
            guard !(f > 0.22 && f < 0.34) else { continue }
            series[0][k] += 240_000 * (0.75 + 0.5 * rnd()) + (k % 6 == 0 ? 160_000 * rnd() : 0)
        }
        for _ in 0..<38 {   // page loads: a sharp peak that fades in a few seconds
            let at = Int(rnd() * Double(n)), peak = 120_000 + rnd() * 380_000
            for k in 0..<4 where at + k < n { series[1][at + k] += peak * pow(0.42, Double(k)) }
        }
        let dl = Int(Double(n) * 0.6)   // one download on the second server
        for k in 0..<40 where dl + k < n { series[1][dl + k] += 620_000 * min(1, Double(k + 1) / 3) * (0.8 + 0.4 * rnd()) }
        for _ in 0..<14 {   // background sync on the third
            let at = Int(rnd() * Double(n)), peak = 40_000 + rnd() * 130_000
            for k in 0..<3 where at + k < n { series[2][at + k] += peak * pow(0.5, Double(k)) }
        }
        for _ in 0..<30 {   // direct sites
            let at = Int(rnd() * Double(n)), peak = 30_000 + rnd() * 160_000
            for k in 0..<3 where at + k < n { series[3][at + k] += peak * pow(0.45, Double(k)) }
        }
        let idle = [9_000.0, 6_000, 3_000, 14_000]
        for s in 0..<4 {
            for k in 0..<n { series[s][k] += idle[s] * (0.3 + rnd()) }
            // Rates are averaged over a few seconds, as a real meter shows them.
            for k in 1..<n { series[s][k] = 0.45 * series[s][k] + 0.55 * series[s][k - 1] }
        }
        let tags = exits.prefix(3).map(\.tag)
        m.traffic = (0..<n).map { k in
            var rates: [String: Double] = ["direct": series[3][k]]
            for (i, tag) in tags.enumerated() { rates[tag] = series[i][k] }
            return TrafficPoint(date: now.addingTimeInterval(-Double(n - 1 - k) * 2), rates: rates)
        }
        m.appRates = Dictionary(uniqueKeysWithValues: plan.apps.prefix(4).enumerated().map { i, r in (r.bundlePath, [380_000.0, 120_000, 46_000, 8_000][i]) })
        m.downRate = 520_000
        m.upRate = 64_000
        m.liveConnections = 42
        return m
    }
}

/// The card sinks a little while pressed.
private struct ChooserPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
