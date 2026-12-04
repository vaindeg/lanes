import SwiftUI

/// Screen title plus optional buttons. The owner wants titles only, so `subtitle` is accepted but not shown.
struct ScreenHeader: View {
    var title: String
    var subtitle: String = ""
    var trailing: AnyView? = nil
    @Environment(AppModel.self) var model

    /// The screen's name is no longer shown (the tab bar says where you are); the row stays only for actions.
    /// Errors go in `ErrorBanner` over the screen, so the layout does not jump when one comes.
    var body: some View {
        if let trailing {
            HStack(alignment: .center) {
                Spacer()
                trailing
            }
        }
    }
}

/// The last error, floating over the top of the screen (nothing below moves): up to 3 lines, the whole text
/// selectable and in the tooltip; × hides it.
struct ErrorBanner: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        ZStack {
            if let error = model.lastError {
                let text = L(error)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Theme.danger)
                        .padding(.top, 1)
                    Text(text).font(Theme.ui(11.5)).foregroundStyle(Theme.text)
                        .lineLimit(3).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .help(text)
                    Button { model.lastError = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text2)
                            .frame(width: 18, height: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L("Скрыть"))
                    .accessibilityLabel(L("Скрыть"))
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(shape.fill(Theme.danger.opacity(0.07)).background(shape.fill(Theme.panel)))
                .overlay(shape.strokeBorder(Theme.danger.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
                .frame(maxWidth: 720)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.lastError)
    }
}

struct OverviewView: View {
    @Environment(AppModel.self) var model
    @State private var range = 1
    /// Sort of the apps list: by traffic (busiest first) or by status (outputs in the VPN tab's order, then direct, block).
    @State private var appSort: AppSort = .traffic
    @State private var appSortAscending = false
    /// Natural height of the default-route card; the apps and outputs card below it is cut to whole rows.
    @State private var routeNatural: CGFloat = 150
    @State private var refreshingExits = false
    /// App speeds the traffic order is taken from: renewed every 10 s (and on a click), so rows don't jump every poll.
    @State private var sortRates: [String: Double] = [:]
    @State private var sortRatesAt = Date.distantPast
    private let ranges: [(String, TimeInterval)] = [("5М", 300), ("15М", 900), ("1Ч", 3600)]

    var body: some View {
        VStack(spacing: Theme.gap) {
            ScreenHeader(title: "Обзор")
            if SetupBanner.needed(model) {
                SetupBanner { model.section = .exits }
            }
            GeometryReader { geo in
                // Traffic gets ~43% of the height (300 pt at 1180×780); the top row the rest.
                let trafficH = min(440, max(260, geo.size.height * 0.43))
                let topH = max(340, geo.size.height - trafficH - Theme.gap)
                let heroW = max(380, (geo.size.width - Theme.gap) * 0.43)
                VStack(spacing: Theme.gap) {
                    HStack(alignment: .top, spacing: Theme.gap) {
                        heroCard.frame(width: heroW)
                        GeometryReader { col in
                            // The lists show whole rows only: the card below is cut to a row multiple and the route
                            // card above takes the few points left over, so no half row peeks out at the bottom.
                            let summaryH = Self.summaryHeight(column: col.size.height, route: routeNatural)
                            VStack(spacing: Theme.gap) {
                                routeCard(fill: true)
                                    .frame(height: max(routeNatural, col.size.height - Theme.gap - summaryH))
                                    .background(alignment: .top) {
                                        // An invisible copy at its natural height, to measure it.
                                        routeCard(fill: false).fixedSize(horizontal: false, vertical: true).hidden()
                                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { routeNatural = $0 }
                                            .accessibilityHidden(true).allowsHitTesting(false)
                                    }
                                    .tourAnchor("overview.route", radius: Theme.cardRadius)
                                summaryCard.frame(height: summaryH)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(height: topH)
                    trafficCard.frame(maxHeight: .infinity).tourAnchor("overview.traffic", radius: Theme.cardRadius)
                }
                // One soft light for the whole screen, centred on the power button; every card lets it through.
                .background(alignment: .topLeading) {
                    AmbientGlow(color: glowColor.0, strength: glowColor.1)
                        .position(x: heroW / 2, y: topH / 2)
                        .allowsHitTesting(false)
                }
            }
        }
        .tracksProtectionClock()
        .tourAnchor("page.overview")
        .onChange(of: model.appRates, initial: true) { _, rates in
            if Date().timeIntervalSince(sortRatesAt) >= 10 { takeSortRates(rates) }
        }
    }

    private func takeSortRates(_ rates: [String: Double]) {
        sortRates = rates
        sortRatesAt = Date()
    }

    private var glowColor: (Color, Double) {
        switch model.protection {
        case .working: return (Theme.accent, 1)
        case .blockedByKillSwitch: return (Theme.warning, 0.6)
        case .failed: return (Theme.danger, 0.6)
        default: return (Theme.axis, 0.25)
        }
    }

    // MARK: Hero

    private var heroCard: some View {
        // Status, button and kill switch as one centred group, scaled to the card so it fills it with ~32 pt of air.
        GeometryReader { geo in
            let s = Self.heroScale(geo.size)
            VStack(spacing: 22 * s) {
                PowerHero(size: 164 * s, scale: s)
                KillSwitchCard(scale: s)
            }
            // The status line's leading leaves extra air above its letters: 3.5 pt up evens the visible air top and bottom.
            .offset(y: -3.5)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .overviewSurface()
        .tourAnchor("overview.power", radius: Theme.cardRadius)
        .overlay(alignment: .topTrailing) { TourHelpButton(page: .overview).padding(8) }
    }

    /// Height of the hero composition at scale 1 (status line, button, kill switch row) and the air kept around it.
    private static let heroBaseHeight: CGFloat = 330
    private static let heroAir: CGFloat = 32

    /// Largest scale that leaves `heroAir` on every side (the kill switch row is the widest part), never below 1,
    /// capped so the button stays reasonable on a very tall window.
    static func heroScale(_ card: CGSize) -> CGFloat {
        let room = CGSize(width: card.width - 2 * heroAir, height: card.height - 2 * heroAir)
        let byH = room.height / heroBaseHeight
        var byW: CGFloat = 1
        while byW < 1.6, KillSwitchCard.width(scale: byW + 0.01) <= room.width { byW += 0.01 }
        return max(1, min(1.6, byH, byW))
    }

    // MARK: Default route + components

    /// Height of the apps/outputs card: its header, a whole number of 36 pt rows and the bottom padding.
    static func summaryHeight(column: CGFloat, route: CGFloat) -> CGFloat {
        let chrome = columnHeader + 14
        let room = column - Theme.gap - route - chrome
        let rows = max(1, floor(room / SummaryAppRow.height))
        return chrome + rows * SummaryAppRow.height
    }

    /// `fill`: stretch to the height it is given, its content centred under the title (the measuring copy doesn't).
    private func routeCard(fill: Bool) -> some View {
        let online = model.plan.exits.filter { model.health[$0.id]?.tone == .ok }.count
        let picker = TargetMenu(current: model.plan.defaultTarget, style: .field) { if let t = $0 { model.setDefault(t) } }
            .help(L("Куда идут приложения без своего правила"))
        return Surface(title: "Маршрут по умолчанию", trailing: AnyView(picker), fill: fill) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    defaultExitLine
                    Rectangle().fill(Theme.lineStrong).frame(height: 1)
                    VStack(alignment: .leading, spacing: 7) {
                        CapsLabel(text: "Компоненты", size: 8)
                        ComponentStrip()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(Theme.lineStrong).frame(width: 1).frame(maxHeight: .infinity)
                VStack(spacing: 0) {
                    KeyValueRow(key: "Серверы в работе", value: "\(online) / \(model.plan.exits.count)")
                    KeyValueRow(key: "Правил для приложений", value: "\(model.plan.apps.count)")
                    KeyValueRow(key: "Групп сайтов", value: "\(model.plan.sites.count)")
                    KeyValueRow(key: "Движок", value: model.engineVersion.map { "sing-box \($0)" } ?? L("не запущен"), divider: false)
                }
                .frame(width: 210)
            }
            // The divider between the halves is as tall as the content, not the card.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxHeight: fill ? .infinity : nil, alignment: .center)
        }
    }

    @ViewBuilder private var defaultExitLine: some View {
        switch model.plan.defaultTarget {
        case .exit(let id):
            if let e = model.exit(id) {
                let h = model.health[id]
                HStack(spacing: 10) {
                    ExitChip(exit: e, size: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(e.shownName).font(Theme.ui(13, .semibold)).lineLimit(1)
                        Text(h?.ip.map { "\($0)\(h?.country.map { " · \($0)" } ?? "")" } ?? model.serverLine(e))
                            .font(Theme.mono(10)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 3) {
                        StatusDot(tone: h?.tone ?? .neutral)
                        Text(L(h?.latencyText ?? "—")).font(Theme.display(12)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                EmptyHint(text: "Сервер удалён — выберите другой")
            }
        case .direct:
            fallbackLine(icon: "house", text: L("Напрямую, с домашнего IP"))
        case .block:
            fallbackLine(icon: "nosign", text: L("Без правила — интернет закрыт"), color: Theme.danger)
        }
    }

    private func fallbackLine(icon: String, text: String, color: Color = Theme.text2) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.field))
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
            Text(text).font(Theme.ui(12, .medium)).foregroundStyle(color).lineLimit(2)
        }
    }

    // MARK: Apps + exits summary

    /// Header band of both columns, from the card's top edge to the divider under it: the title row is centred in it,
    /// so the space above the title equals the space below it, and the two dividers line up.
    private static let columnHeader: CGFloat = 44

    private var summaryCard: some View {
        HStack(alignment: .top, spacing: 14) {
            appsColumn
            Rectangle().fill(Theme.line).frame(width: 1).frame(maxHeight: .infinity).padding(.top, 14)
            exitsColumn
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overviewSurface()
    }

    /// Every app with a rule, filtered by status and sorted by speed (then name); the list scrolls.
    private var appsColumn: some View {
        // Below 1 KB/s the row shows "—": such apps sort by name among themselves. The speeds are a 10 s snapshot,
        // so the order holds still while the numbers in the rows stay live.
        let rate = { (r: AppRoute) -> Double in let v = sortRates[r.bundlePath] ?? 0; return v >= 1024 ? v : 0 }
        let rank = { (r: AppRoute) -> Int in
            switch r.target {
            case .exit(let id): return model.orderedExits.firstIndex { $0.id == id } ?? 9_000
            case .direct: return 9_001
            case .block: return 9_002
            }
        }
        let apps = model.plan.apps.sorted { a, b in
            switch appSort {
            case .traffic:
                let ra = rate(a), rb = rate(b)
                if ra != rb { return appSortAscending ? ra < rb : ra > rb }
            case .status:
                let ra = rank(a), rb = rank(b)
                if ra != rb { return appSortAscending ? ra < rb : ra > rb }
            }
            return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
        }
        return VStack(alignment: .leading, spacing: 0) {
            columnTitle("Приложения", count: model.plan.apps.count) {
                if !model.plan.apps.isEmpty {
                    HStack(alignment: .center, spacing: 14) {
                        SortHeader(title: "Статус", active: appSort == .status, ascending: appSortAscending, size: 8.5) { pickSort(.status) }
                        SortHeader(title: "Трафик", active: appSort == .traffic, ascending: appSortAscending, size: 8.5) { pickSort(.traffic) }
                    }
                }
            }
            if model.plan.apps.isEmpty {
                EmptyHint(text: "Правила для приложений задаются на вкладке «Приложения». Надёжнее всего: весь трафик через сервер, нужное — напрямую.")
            } else {
                // No scroll indicator: it would run over the traffic column at the right edge.
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(apps) { SummaryAppRow(route: $0, divider: $0.id != apps.last?.id) }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The spot covers the card from its left, top and bottom edges to the column divider.
        .tourAnchor("overview.apps", cardRadius: Theme.cardRadius, fit: EdgeInsets(top: 0, leading: 14, bottom: 14, trailing: 7))
    }

    enum AppSort { case status, traffic }

    /// A click picks the order; a second click on the same one reverses it. Traffic starts with the busiest.
    private func pickSort(_ key: AppSort) {
        takeSortRates(model.appRates)
        if appSort == key { appSortAscending.toggle() } else {
            appSort = key
            appSortAscending = key == .status
        }
    }

    /// Every exit, in the VPN tab's order; «Проверить» re-checks them all.
    private var exitsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            columnTitle("Серверы", count: model.plan.exits.count) {
                if !model.plan.exits.isEmpty { refreshButton }
            }
            if model.plan.exits.isEmpty {
                EmptyHint(text: "Добавьте подписку или ссылку на сервер на вкладке VPN")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.orderedExits) { SummaryExitRow(exit: $0, divider: $0.id != model.orderedExits.last?.id) }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .tourAnchor("overview.exits", cardRadius: Theme.cardRadius, fit: EdgeInsets(top: 0, leading: 7, bottom: 14, trailing: 14))
    }

    private func columnTitle<Trailing: View>(_ title: String, count: Int, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                // On one baseline: Oswald digits and Montserrat caps have about the same cap height, so their
                // tops and bottoms line up (centring the boxes left the digits lower).
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(L(title).uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1).lineLimit(1).fixedSize()
                    Text("\(count)").font(Theme.display(12, .medium)).foregroundStyle(Theme.text2).fixedSize()
                }
                Spacer(minLength: 6)
                trailing()
            }
            // Centred between the card's 1 pt top border and the divider, so the visible gaps above and below match.
            .padding(.top, 1)
            .frame(height: Self.columnHeader - 1, alignment: .center)
            Divider1()
        }
    }

    private var refreshButton: some View {
        Button(action: refreshExits) {
            HStack(spacing: 5) {
                if refreshingExits {
                    ProgressView().controlSize(.mini).tint(Theme.accent).frame(width: 11, height: 11)
                } else {
                    Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .bold))
                }
                Text(L("Проверить").uppercased()).font(Theme.ui(9, .semibold)).tracking(1).lineLimit(1)
            }
            .foregroundStyle(refreshingExits ? Theme.text2 : Theme.accent)
            .padding(.horizontal, 8).frame(height: 20)
            .background(Theme.accent.opacity(refreshingExits ? 0 : 0.06), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(refreshingExits ? Theme.line : Theme.accent.opacity(0.35), lineWidth: 1))
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(refreshingExits)
        .help(L("Проверить все серверы заново: задержку и IP"))
        .accessibilityLabel(L("Проверить") + ": " + L("Серверы").lowercased())
        .accessibilityValue(refreshingExits ? L("идёт проверка") : "")
        .tourAnchor("overview.refresh", radius: 5, onEdge: true)
    }

    /// The model spreads the checks 0.3 s apart: stay busy until the last one has started and every check has answered.
    private func refreshExits() {
        refreshingExits = true
        model.checkAll()
        let spread = Double(model.plan.exits.count) * 0.3 + 0.6
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(spread))
            var waited = 0.0
            while !model.checking.isEmpty && waited < 30 {
                try? await Task.sleep(for: .milliseconds(250))
                waited += 0.25
            }
            refreshingExits = false
        }
    }

    // MARK: Live traffic

    private var trafficCard: some View {
        let now = model.traffic.last.map { $0.rates.filter { $0.key != "direct" }.values.reduce(0, +) } ?? 0
        let series = TrafficSeries.build(model: model, range: ranges[range].1)
        let header = HStack(spacing: 16) {
            TrafficLegend(series: series)
            Tabs(items: ranges.map(\.0), selection: $range)
        }
        return Surface(title: "Трафик", trailing: AnyView(header)) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 9) {
                    // Arrows as tall as the digits (Oswald cap height is about 0.7 of the size).
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(now > 0 ? Theme.accent : Theme.text2)
                        Text(Self.rate(now)).font(Theme.display(32, .medium)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Через серверы сейчас") + ": " + Self.rate(now))
                    HStack(spacing: 0) {
                        directionStat("arrow.down", "Загрузка", model.downRate, Theme.accent)
                        Rectangle().fill(Theme.line).frame(width: 1, height: 26)
                        directionStat("arrow.up", "Отдача", model.upRate, Theme.violet).padding(.leading, 14)
                    }
                    Divider1()
                    topApps
                    Spacer(minLength: 0)
                    Divider1()
                    HStack(spacing: 0) {
                        plainStat("За час", Self.bytes(Double(model.bytesLastHour)))
                        Rectangle().fill(Theme.line).frame(width: 1, height: 28)
                        plainStat("Соединений", "\(model.liveConnections)").padding(.leading, 12)
                        Rectangle().fill(Theme.line).frame(width: 1, height: 28)
                        plainStat("Напрямую", directShare.map { "\(Int(($0 * 100).rounded()))%" } ?? "—").padding(.leading, 12)
                            .help(L("Доля трафика за час, ушедшая напрямую, мимо серверов"))
                    }
                }
                .frame(width: 262)
                Rectangle().fill(Theme.line).frame(width: 1).frame(maxHeight: .infinity)
                TrafficChart(range: ranges[range].1, series: series)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
    }

    /// Label over value, no box: like DOWNLOAD | UPLOAD in consumer VPN apps.
    private func plainStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            CapsLabel(text: label, size: 8).lineLimit(1).fixedSize()
            Text(value).font(Theme.display(16, .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func directionStat(_ icon: String, _ label: String, _ rate: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 8, weight: .bold)).foregroundStyle(color)
                CapsLabel(text: label, size: 8)
            }
            Text(Self.rate(rate)).font(Theme.display(15, .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Top 3 apps by current speed, with where they go.
    private var topApps: some View {
        let top = model.appRates.filter { $0.value >= 1024 }.sorted { $0.value > $1.value }.prefix(3)
            .compactMap { kv in model.plan.apps.first { $0.bundlePath == kv.key }.map { ($0, kv.value) } }
        return VStack(alignment: .leading, spacing: 5) {
            CapsLabel(text: "Сейчас больше всего", size: 8)
            if top.isEmpty {
                Text("—").font(Theme.display(13)).foregroundStyle(Theme.axis).frame(height: 18)
            } else {
                ForEach(top, id: \.0.id) { route, rate in
                    HStack(spacing: 7) {
                        AppIcon(path: route.bundlePath, size: 15)
                        Text(route.displayName).font(Theme.ui(11, .medium)).lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        TargetGlyph(target: route.target, size: 15).help(model.targetLabel(route.target))
                        Text(Self.rate(rate)).font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2)
                            .lineLimit(1).frame(width: 62, alignment: .trailing)
                    }
                    .frame(height: 18)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Share of the last hour's bytes that went direct rather than through an exit.
    private var directShare: Double? {
        var direct = 0.0, all = 0.0
        for (a, b) in zip(model.traffic, model.traffic.dropFirst()) {
            let dt = b.date.timeIntervalSince(a.date)
            direct += (b.rates["direct"] ?? 0) * dt
            all += b.rates.values.reduce(0, +) * dt
        }
        return all > 0 ? direct / all : nil
    }

    static func rate(_ bytesPerSecond: Double) -> String { bytes(bytesPerSecond) + (Lang.isRU ? "/с" : "/s") }

    /// Binary units named in the interface language (the shared formatter follows the bundle locale, which is English).
    static func bytes(_ value: Double) -> String {
        let en = !Lang.isRU
        let units = en ? ["B", "KB", "MB", "GB", "TB"] : ["Б", "КБ", "МБ", "ГБ", "ТБ"]
        guard value.isFinite, value >= 1 else { return "0 " + units[1] }
        var v = value, i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        let number = i == 0 || v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: en ? "." : ",")
        return "\(number) \(units[i])"
    }
}

/// One app in the overview summary: icon, name, where it goes (plain text, no pill), current speed.
struct SummaryAppRow: View {
    /// Row height of both overview lists (apps and outputs); the card is cut to a multiple of it.
    static let height: CGFloat = 36
    @Environment(AppModel.self) var model
    var route: AppRoute
    /// Dividers go between rows only: the last one has none under it.
    var divider = true
    var body: some View {
        let rate = model.appRates[route.bundlePath] ?? 0
        HStack(spacing: 6) {
            AppIcon(path: route.bundlePath, size: 18)
            Text(route.displayName).font(Theme.ui(12, .medium)).lineLimit(1).truncationMode(.tail)
                .frame(minWidth: 44, maxWidth: .infinity, alignment: .leading)
                .help(route.displayName)
            RouteLabel(target: route.target, short: true)
                .frame(width: 96, alignment: .leading)
            Text(rate >= 1024 ? OverviewView.rate(rate) : "—")
                .font(Theme.display(11)).foregroundStyle(Theme.text2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 44, alignment: .trailing)
        }
        .frame(height: SummaryAppRow.height)
        .overlay(alignment: .bottom) { if divider { Divider1() } }
        .accessibilityElement(children: .combine)
    }
}

/// One exit in the overview summary: chip, name, IP, status and latency.
struct SummaryExitRow: View {
    @Environment(AppModel.self) var model
    var exit: ExitProfile
    /// Dividers go between rows only: the last one has none under it.
    var divider = true
    var body: some View {
        let h = model.health[exit.id]
        HStack(spacing: 8) {
            ExitChip(exit: exit, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(exit.shownName).font(Theme.ui(12, .semibold)).lineLimit(1)
                // IP · country for every exit, auto groups included; before the first check, the server.
                Text(h?.ip.map { "\($0)\(h?.country.map { " · \($0)" } ?? "")" } ?? (model.serverLine(exit).isEmpty ? " " : model.serverLine(exit)))
                    .font(Theme.mono(9)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusDot(tone: h?.tone ?? .neutral)
            Text(L(h?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—"))
                .font(Theme.display(11)).foregroundStyle(Theme.text2).monospacedDigit().lineLimit(1)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .frame(height: SummaryAppRow.height)
        .overlay(alignment: .bottom) { if divider { Divider1() } }
        .accessibilityElement(children: .combine)
        .accessibilityValue(L(h?.label ?? "не проверен"))
    }
}

/// What a new user still has to do, on «Обзор» and «Главная»: install the service first, then add a server.
struct SetupBanner: View {
    @Environment(AppModel.self) var model
    /// Opens adding a server (the VPN tab in the advanced mode, the add sheet in the simple one).
    var addServer: () -> Void

    static func needed(_ model: AppModel) -> Bool { !model.helperInstalled || model.plan.exits.isEmpty }

    var body: some View {
        let service = !model.helperInstalled
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
            Text(L(service ? "Служба не установлена" : "Серверов пока нет").uppercased())
                .font(Theme.ui(11, .bold)).tracking(1).foregroundStyle(Theme.warning)
                .lineLimit(1).fixedSize()
            Text(L(service ? "Без неё VPN не включится. Пароль от Mac спросит macOS." : "Добавьте подписку или ссылку на сервер, чтобы VPN было куда подключаться."))
                .font(Theme.ui(11)).foregroundStyle(Theme.text2)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if service {
                Button {
                    model.installHelperWithPrompt()
                } label: {
                    HStack(spacing: 6) {
                        if model.installingHelper { ProgressView().controlSize(.mini).tint(Theme.warning) }
                        Text(L("Установить службу")).lineLimit(1).fixedSize()
                    }
                }
                .buttonStyle(OutlineButtonStyle(color: Theme.warning))
                .disabled(model.installingHelper)
            } else {
                Button(action: addServer) { Text(L("Добавить сервер")).lineLimit(1).fixedSize() }
                    .buttonStyle(OutlineButtonStyle(color: Theme.warning))
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 42)
        .background(Theme.warning.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.warning.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

struct KPICard: View {
    var title: String
    var value: String
    var unit: String
    var series: [Double]
    var tone: Tone

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CapsLabel(text: title, color: Theme.text, size: 10)
                Spacer()
                StatusDot(tone: tone)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(Theme.display(28, .medium))
                Text(L(unit).uppercased()).font(Theme.ui(10, .semibold)).foregroundStyle(Theme.text2).lineLimit(1)
            }
            Sparkline(values: series.isEmpty ? [0, 0] : series, color: tone == .blocked ? Theme.danger : Theme.accent)
                .frame(height: 22)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// Traffic through exits, ready to draw: the top 3 exits of the range plus the rest merged.
/// No smoothing: every poll is its own point while they fit (5 minutes), longer ranges average a few polls
/// per bucket, so the line keeps the real noise like the menu bar graph. A stretch with no samples (Lanes
/// was closed) drops to zero instead of a straight line across it.
struct TrafficSeries: Identifiable {
    struct Point: Identifiable { var date: Date; var value: Double; var id: Date { date } }
    var id: String
    var name: String
    var color: Color
    var points: [Point]

    /// Points per line at most; polls come every ~2 s, so 5 minutes is drawn sample by sample.
    static let maxBuckets = 300

    @MainActor static func build(model: AppModel, range: TimeInterval, now: Date = Date()) -> [TrafficSeries] {
        let cutoff = now.addingTimeInterval(-range)
        let pts = model.traffic.filter { $0.date >= cutoff }
        guard !pts.isEmpty else { return [] }
        var totals: [String: Double] = [:]
        for p in pts { for (t, v) in p.rates where t != "direct" { totals[t, default: 0] += v } }
        let ranked = totals.filter { $0.value > 0 }.sorted { $0.value > $1.value }.map(\.key)
        guard !ranked.isEmpty else { return [] }
        let top = Array(ranked.prefix(3)), rest = Set(ranked.dropFirst(3))

        // Names: the exit's own name (two exits in one country would both read "US"), made unique.
        var used = Set<String>()
        func name(_ tag: String) -> String {
            let full = model.plan.exits.first { $0.tag == tag }?.name.withoutFlags ?? model.outboundLabel(tag)
            let base = full.count > 18 ? String(full.prefix(17)) + "…" : full
            var n = base, i = 2
            while !used.insert(n).inserted { n = "\(base) \(i)"; i += 1 }
            return n
        }
        let palette: [Color] = [Theme.accent, Theme.violet, Theme.gold]
        var groups: [(id: String, name: String, color: Color, tags: Set<String>)] =
            top.enumerated().map { i, t in (t, name(t), palette[i], [t]) }
        if !rest.isEmpty { groups.append(("rest", L("Остальные"), Theme.axis, rest)) }

        let buckets = max(1, min(maxBuckets, Int(range / 2)))
        let width = range / Double(buckets)
        let gap = max(12, width * 3)
        return groups.map { g in
            var sum = [Double](repeating: 0, count: buckets), count = [Int](repeating: 0, count: buckets)
            var last = [Date](repeating: .distantPast, count: buckets)
            for p in pts {
                let i = min(buckets - 1, max(0, Int(p.date.timeIntervalSince(cutoff) / width)))
                sum[i] += g.tags.reduce(0) { $0 + (p.rates[$1] ?? 0) }
                count[i] += 1
                last[i] = max(last[i], p.date)
            }
            var line: [Point] = []
            for i in 0..<buckets where count[i] > 0 {
                let date = count[i] == 1 ? last[i] : cutoff.addingTimeInterval((Double(i) + 0.5) * width)
                if let prev = line.last, date.timeIntervalSince(prev.date) > gap {
                    line.append(Point(date: prev.date.addingTimeInterval(1), value: 0))
                    line.append(Point(date: date.addingTimeInterval(-1), value: 0))
                }
                line.append(Point(date: date, value: sum[i] / Double(count[i])))
            }
            return TrafficSeries(id: g.id, name: g.name, color: g.color, points: line)
        }
    }
}

/// Small legend row: dot + name.
struct TrafficLegend: View {
    var series: [TrafficSeries]
    var body: some View {
        HStack(spacing: 12) {
            ForEach(series) { s in
                HStack(spacing: 5) {
                    Circle().fill(s.color).frame(width: 6, height: 6)
                    Text(s.name).font(Theme.ui(10)).foregroundStyle(Theme.text2).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Drawn in one Canvas pass instead of Swift Charts: up to 4 lines × 300 points redrawn every poll stays cheap,
/// so the dashboard doesn't stutter. Same look: Y grid with labels on the left, three time labels inside the range.
struct TrafficChart: View {
    var range: TimeInterval
    var series: [TrafficSeries]

    private static let labelWidth: CGFloat = 58
    private static let axisHeight: CGFloat = 16
    private static let labelFont = Theme.ui(8.5)

    var body: some View {
        let peak = series.flatMap(\.points).map(\.value).max() ?? 0
        if series.isEmpty || peak <= 0 {
            EmptyHint(text: "График появится, когда через серверы пойдёт трафик")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let now = Date()
            // MB as soon as the axis would reach 1000 KB, so it never says «1 000 КБ/с».
            let mb = peak * 1.15 >= 1000 * 1024
            let div = mb ? 1024.0 * 1024 : 1024
            let unit = Lang.isRU ? (mb ? "МБ/с" : "КБ/с") : (mb ? "MB/s" : "KB/s")
            let top = peak / div * 1.15
            let step = Self.niceStep(top / 4)
            let ticks = stride(from: 0.0, through: top, by: step).map { $0 }
            let start = now.addingTimeInterval(-range)
            let timeFormat = Date.FormatStyle.dateTime.hour().minute().locale(Lang.locale)
            Canvas { ctx, size in
                let plot = CGRect(x: Self.labelWidth, y: 4, width: max(1, size.width - Self.labelWidth),
                                  height: max(1, size.height - Self.axisHeight - 4))
                func y(_ v: Double) -> CGFloat { plot.maxY - CGFloat(v / top) * plot.height }
                func x(_ d: Date) -> CGFloat { plot.minX + CGFloat(d.timeIntervalSince(start) / range) * plot.width }
                let labelColor = Theme.axis.opacity(0.75)

                for t in ticks {
                    var grid = Path()
                    grid.move(to: CGPoint(x: plot.minX, y: y(t)))
                    grid.addLine(to: CGPoint(x: plot.maxX, y: y(t)))
                    ctx.stroke(grid, with: .color(Theme.lineStrong.opacity(0.7)), lineWidth: 0.5)
                    let text = t == 0 ? "0" : "\(t.formatted(.number.precision(.fractionLength(0...2)))) \(unit)"
                    ctx.draw(Text(text).font(Self.labelFont).foregroundColor(labelColor),
                             at: CGPoint(x: plot.minX - 8, y: y(t)), anchor: .trailing)
                }
                for f in [0.25, 0.5, 0.75] {
                    let d = start.addingTimeInterval(range * f)
                    ctx.draw(Text(d.formatted(timeFormat)).font(Self.labelFont).foregroundColor(labelColor),
                             at: CGPoint(x: x(d), y: plot.maxY + 4), anchor: .top)
                }

                var clipped = ctx
                clipped.clip(to: Path(plot.insetBy(dx: 0, dy: -2)))
                // The rest first, the busiest exit last, so it stays on top.
                for s in series.reversed() where s.points.count > 0 {
                    let pts = s.points.map { CGPoint(x: x($0.date), y: y($0.value / div)) }
                    var line = Path()
                    line.move(to: pts[0])
                    for p in pts.dropFirst() { line.addLine(to: p) }
                    var area = line
                    area.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: plot.maxY))
                    area.addLine(to: CGPoint(x: pts[0].x, y: plot.maxY))
                    area.closeSubpath()
                    clipped.fill(area, with: .linearGradient(Gradient(colors: [s.color.opacity(0.13), s.color.opacity(0)]),
                                                             startPoint: CGPoint(x: 0, y: plot.minY),
                                                             endPoint: CGPoint(x: 0, y: plot.maxY)))
                    clipped.stroke(line, with: .color(s.color),
                                   style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                }
            }
            .accessibilityElement()
            .accessibilityLabel(L("График трафика по серверам"))
        }
    }

    /// 1, 2, 2.5 or 5 times a power of ten, at least `raw`.
    static func niceStep(_ raw: Double) -> Double {
        guard raw > 0, raw.isFinite else { return 1 }
        let p = pow(10, floor(log10(raw)))
        for m in [1, 2, 2.5, 5, 10] where m * p >= raw { return m * p }
        return 10 * p
    }
}

/// Very low-opacity light behind the overview content.
struct AmbientGlow: View {
    var color: Color
    var strength: Double
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(0.11 * strength), color.opacity(0.04 * strength), .clear],
                                 center: .center, startRadius: 0, endRadius: 560))
            .frame(width: 1120, height: 1120)
            .animation(.easeInOut(duration: 0.8), value: strength)
    }
}

/// The one card material of «Обзор»: slightly translucent panel and the hairline border, so the ambient light shows through all cards alike.
private struct OverviewSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.panel.opacity(0.72), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }
}

extension View {
    func overviewSurface() -> some View { modifier(OverviewSurface()) }
}

/// `Card` with the overview material.
struct Surface<Content: View>: View {
    var title: String?
    var trailing: AnyView?
    var padding: CGFloat = 14
    /// Take all the height offered (the content decides where it sits), instead of hugging the content.
    var fill = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack {
                    Text(L(title).uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1).foregroundStyle(Theme.text)
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        .overviewSurface()
    }
}

struct EmptyHint: View {
    var text: String
    var body: some View {
        Text(L(text)).font(Theme.ui(11)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    }
}
