import SwiftUI
import Charts

/// Screen title plus optional buttons. The owner wants titles only, so `subtitle` is accepted but not shown.
struct ScreenHeader: View {
    var title: String
    var subtitle: String = ""
    var trailing: AnyView? = nil
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased()).font(Theme.display(26, .medium)).tracking(1)
            Spacer()
            if let error = model.lastError {
                Text(error).font(Theme.ui(11)).foregroundStyle(Theme.danger).lineLimit(1).truncationMode(.tail).frame(maxWidth: 420, alignment: .trailing)
            }
            if let trailing { trailing }
        }
    }
}

struct OverviewView: View {
    @EnvironmentObject var model: AppModel
    @State private var range = 1
    private let ranges: [(String, TimeInterval)] = [("5М", 300), ("15М", 900), ("1Ч", 3600)]

    var body: some View {
        VStack(spacing: Theme.gap) {
            ScreenHeader(title: "Обзор")
            GeometryReader { geo in
                // Traffic gets ~43% of the height (300 pt at 1180×780); the top row the rest.
                let trafficH = min(440, max(260, geo.size.height * 0.43))
                let topH = max(340, geo.size.height - trafficH - Theme.gap)
                let heroW = max(380, (geo.size.width - Theme.gap) * 0.43)
                VStack(spacing: Theme.gap) {
                    HStack(alignment: .top, spacing: Theme.gap) {
                        heroCard.frame(width: heroW)
                        VStack(spacing: Theme.gap) {
                            routeCard
                            summaryCard.frame(maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(height: topH)
                    trafficCard.frame(maxHeight: .infinity)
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
        // Status, button and kill switch as one centred group.
        VStack(spacing: 22) {
            PowerHero()
            KillSwitchCard()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overviewSurface()
    }

    // MARK: Default route + components

    private var routeCard: some View {
        let online = model.plan.exits.filter { model.health[$0.id]?.tone == .ok }.count
        let picker = TargetMenu(current: model.plan.defaultTarget) { if let t = $0 { model.setDefault(t) } }
            .help("Куда идут приложения без своего правила")
        return Surface(title: "Маршрут по умолчанию", trailing: AnyView(picker)) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    defaultExitLine
                    VStack(alignment: .leading, spacing: 7) {
                        CapsLabel(text: "Компоненты", size: 8)
                        ComponentStrip()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 0) {
                    KeyValueRow(key: "Выходы в работе", value: "\(online) / \(model.plan.exits.count)")
                    KeyValueRow(key: "Правил для приложений", value: "\(model.plan.apps.count)")
                    KeyValueRow(key: "Групп сайтов", value: "\(model.plan.sites.count)")
                    KeyValueRow(key: "Движок", value: model.engineVersion.map { "sing-box \($0)" } ?? "не запущен")
                }
                .frame(width: 210)
            }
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
                        HStack(spacing: 6) {
                            Text(e.shownName).font(Theme.ui(13, .semibold)).lineLimit(1)
                            if e.isGroup { AutoBadge() }
                        }
                        Text(h?.ip.map { "\($0)\(h?.country.map { " · \($0)" } ?? "")" } ?? (e.isGroup ? model.groupLine(e) : e.serverForDisplay))
                            .font(Theme.mono(10)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 3) {
                        StatusDot(tone: h?.tone ?? .neutral)
                        Text(h?.latencyText ?? "—").font(Theme.display(12)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                EmptyHint(text: "Выход удалён — выберите другой")
            }
        case .direct:
            fallbackLine(icon: "house", text: "Напрямую, с домашнего IP")
        case .block:
            fallbackLine(icon: "nosign", text: "Без правила — интернет закрыт", color: Theme.danger)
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

    private static let rowHeight: CGFloat = 36
    private static let columnHeader: CGFloat = 30

    private var summaryCard: some View {
        HStack(alignment: .top, spacing: 14) {
            summaryColumn(title: "Приложения", count: model.plan.apps.count, section: .apps,
                          empty: "Назначьте приложению выход на вкладке «Приложения»") { rows in
                ForEach(model.plan.apps.prefix(rows)) { SummaryAppRow(route: $0) }
            }
            Rectangle().fill(Theme.line).frame(width: 1).frame(maxHeight: .infinity)
            summaryColumn(title: "Выходы", count: model.plan.exits.count, section: .exits,
                          empty: "Добавьте подписку или vless:// ссылку на вкладке «Выходы»") { rows in
                ForEach(model.orderedExits.prefix(rows)) { SummaryExitRow(exit: $0) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overviewSurface()
    }

    /// Shows as many rows as fit the height, so the card never overflows.
    private func summaryColumn<Rows: View>(title: String, count: Int, section: Section, empty: String,
                                           @ViewBuilder rows: @escaping (Int) -> Rows) -> some View {
        GeometryReader { geo in
            let fit = max(1, Int((geo.size.height - Self.columnHeader) / Self.rowHeight))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title.uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1)
                    Text("\(count)").font(Theme.display(12, .medium)).foregroundStyle(Theme.text2)
                    Spacer()
                    if count > fit {
                        Text("ещё \(count - fit)").font(Theme.ui(10)).foregroundStyle(Theme.text2)
                    }
                    Button("Все") { model.section = section }.buttonStyle(.plain)
                        .font(Theme.ui(10, .semibold)).foregroundStyle(Theme.accent)
                        .accessibilityLabel("Все: \(title.lowercased())")
                }
                .frame(height: Self.columnHeader, alignment: .top)
                if count == 0 {
                    EmptyHint(text: empty)
                } else {
                    rows(fit)
                }
            }
        }
        .frame(maxWidth: .infinity)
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
                    .accessibilityLabel("Через выходы сейчас: \(Self.rate(now))")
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
                            .help("Доля трафика за час, ушедшая напрямую, мимо выходов")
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
                        TargetGlyph(target: route.target, size: 15).help(model.targetName(route.target))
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

    static func rate(_ bytesPerSecond: Double) -> String { bytes(bytesPerSecond) + "/с" }

    /// Binary units with Russian names (the shared formatter follows the bundle locale, which is English).
    static func bytes(_ value: Double) -> String {
        guard value.isFinite, value >= 1 else { return "0 КБ" }
        let units = ["Б", "КБ", "МБ", "ГБ", "ТБ"]
        var v = value, i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        let number = i == 0 || v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
        return "\(number) \(units[i])"
    }
}

/// One app in the overview summary: icon, name, where it goes, current speed.
struct SummaryAppRow: View {
    @EnvironmentObject var model: AppModel
    var route: AppRoute
    var body: some View {
        let rate = model.appRates[route.bundlePath] ?? 0
        HStack(spacing: 6) {
            AppIcon(path: route.bundlePath, size: 18)
            Text(route.displayName).font(Theme.ui(12, .medium)).lineLimit(1).truncationMode(.tail)
                .frame(minWidth: 44, maxWidth: .infinity, alignment: .leading)
                .help(route.displayName)
            Pill(text: route.target == .block ? "Блок" : Self.short(Self.targetShown(model, route.target)),
                 color: model.targetTone(route.target) == .blocked ? Theme.danger : (route.target == .direct ? Theme.text2 : Theme.accent))
                .fixedSize()
                .frame(width: 84, alignment: .leading)
                .help(model.targetName(route.target))
            Text(rate >= 1024 ? OverviewView.rate(rate) : "—")
                .font(Theme.display(11)).foregroundStyle(Theme.text2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 44, alignment: .trailing)
        }
        .frame(height: 36)
        .overlay(alignment: .bottom) { Divider1() }
        .accessibilityElement(children: .combine)
    }

    /// Exit targets by their shown name (no flags, no "Авто:" prefix).
    static func targetShown(_ model: AppModel, _ t: RouteTarget) -> String {
        if case .exit(let id) = t, let e = model.exit(id) { return e.shownName }
        return model.targetName(t)
    }

    /// Pill labels stay whole up to 9 letters; longer exit names get an ellipsis (full name in the tooltip).
    static func short(_ s: String) -> String { s.count > 8 ? String(s.prefix(7)) + "…" : s }
}

/// One exit in the overview summary: chip, name, IP, status and latency.
struct SummaryExitRow: View {
    @EnvironmentObject var model: AppModel
    var exit: ExitProfile
    var body: some View {
        let h = model.health[exit.id]
        HStack(spacing: 8) {
            ExitChip(exit: exit, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(exit.shownName).font(Theme.ui(12, .semibold)).lineLimit(1)
                    if exit.isGroup { AutoBadge() }
                }
                Text(exit.isGroup ? model.groupLine(exit) : (h?.ip.map { "\($0)\(h?.country.map { " · \($0)" } ?? "")" } ?? exit.serverForDisplay))
                    .font(Theme.mono(9)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusDot(tone: h?.tone ?? .neutral)
            Text(h?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—")
                .font(Theme.display(11)).foregroundStyle(Theme.text2).monospacedDigit().lineLimit(1)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .frame(height: 36)
        .overlay(alignment: .bottom) { Divider1() }
        .accessibilityElement(children: .combine)
        .accessibilityValue(h?.label ?? "не проверен")
    }
}

struct SetupBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
            Text("СЛУЖБА НЕ УСТАНОВЛЕНА").font(Theme.ui(11, .bold)).tracking(1).foregroundStyle(Theme.warning)
            Text("Без неё правила не действуют. Установка — одна команда в Терминале.").font(Theme.ui(11)).foregroundStyle(Theme.text2)
            Spacer()
            Button("Как установить") { model.section = .system }.buttonStyle(OutlineButtonStyle(color: Theme.warning))
        }
        .padding(.horizontal, 14).frame(height: 42)
        .background(Theme.warning.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.warning.opacity(0.35), lineWidth: 1))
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
                Text(unit.uppercased()).font(Theme.ui(10, .semibold)).foregroundStyle(Theme.text2).lineLimit(1)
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

/// Traffic through exits, ready to draw: the top 3 exits of the range plus the rest merged,
/// each averaged into ~72 time buckets and smoothed, so 1-second samples don't turn into spikes.
struct TrafficSeries: Identifiable {
    struct Point: Identifiable { var date: Date; var value: Double; var id: Date { date } }
    var id: String
    var name: String
    var color: Color
    var points: [Point]

    static let buckets = 72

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
        if !rest.isEmpty { groups.append(("rest", "Остальные", Theme.axis, rest)) }

        let width = range / Double(buckets)
        return groups.map { g in
            var sum = [Double](repeating: 0, count: buckets), count = [Int](repeating: 0, count: buckets)
            for p in pts {
                let i = min(buckets - 1, max(0, Int(p.date.timeIntervalSince(cutoff) / width)))
                sum[i] += g.tags.reduce(0) { $0 + (p.rates[$1] ?? 0) }
                count[i] += 1
            }
            let raw: [(Int, Double)] = (0..<buckets).compactMap { i in count[i] > 0 ? (i, sum[i] / Double(count[i])) : nil }
            // Moving average over three neighbouring buckets.
            let smooth = raw.indices.map { k -> Point in
                let window = raw[max(0, k - 1)...min(raw.count - 1, k + 1)].map(\.1)
                return Point(date: cutoff.addingTimeInterval((Double(raw[k].0) + 0.5) * width),
                             value: window.reduce(0, +) / Double(window.count))
            }
            return TrafficSeries(id: g.id, name: g.name, color: g.color, points: smooth)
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

struct TrafficChart: View {
    var range: TimeInterval
    var series: [TrafficSeries]

    var body: some View {
        let now = Date()
        let peak = series.flatMap(\.points).map(\.value).max() ?? 0
        let mb = peak >= 1024 * 1024
        let div = mb ? 1024.0 * 1024 : 1024
        let unit = mb ? "МБ/с" : "КБ/с"
        if series.isEmpty || peak <= 0 {
            EmptyHint(text: "График появится, когда через выходы пойдёт трафик")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart {
                ForEach(series) { s in
                    ForEach(s.points) { p in
                        AreaMark(x: .value("Время", p.date), yStart: .value(unit, 0), yEnd: .value(unit, p.value / div),
                                 series: .value("Выход", s.name))
                            .foregroundStyle(LinearGradient(colors: [s.color.opacity(0.13), s.color.opacity(0)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Время", p.date), y: .value(unit, p.value / div), series: .value("Выход", s.name))
                            .foregroundStyle(s.color)
                            .lineStyle(StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                }
            }
            .chartLegend(.hidden)
            .chartXScale(domain: now.addingTimeInterval(-range)...now)
            .chartYScale(domain: 0...(peak / div * 1.15))
            .chartXAxis {
                // Inner points only, so no label is clipped at the edges.
                AxisMarks(values: [0.25, 0.5, 0.75].map { now.addingTimeInterval(-range * (1 - $0)) }) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute()).font(Theme.ui(8.5)).foregroundStyle(Theme.axis.opacity(0.75))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.lineStrong.opacity(0.7))
                    AxisValueLabel {
                        if let d = v.as(Double.self) { Text(d == 0 ? "0" : "\(d.formatted(.number.precision(.fractionLength(0...1)))) \(unit)") }
                    }
                    .font(Theme.ui(8.5)).foregroundStyle(Theme.axis.opacity(0.75))
                }
            }
            .accessibilityLabel("График трафика по выходам")
        }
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
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack {
                    Text(title.uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1).foregroundStyle(Theme.text)
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .overviewSurface()
    }
}

struct EmptyHint: View {
    var text: String
    var body: some View {
        Text(text).font(Theme.ui(11)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    }
}
