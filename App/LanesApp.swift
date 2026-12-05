import SwiftUI
import AppKit

@main
struct LanesApp: App {
    @NSApplicationDelegateAdaptor(LanesAppDelegate.self) private var appDelegate
    @State private var model: AppModel

    init() {
        Theme.registerBundledFonts()
        _model = State(initialValue: AppModel())
        // The Dock keeps an old icon cached per path; the running tile always shows the bundle's current one.
        DispatchQueue.main.async {
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
                NSApplication.shared.applicationIconImage = icon
            }
        }
    }

    var body: some Scene {
        Window("Lanes", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 1000, minHeight: 850)
                .preferredColorScheme(.dark)
                // The Dock icon comes and goes with this window; Lanes itself stays in the menu bar.
                .onAppear { _ = MainWindow.didAppear() }
                .onDisappear { MainWindow.didDisappear() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 880)

        MenuBarExtra {
            MenuBarView().environment(model).preferredColorScheme(.dark)
        } label: {
            MenuBarLabel().environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Top bar (wordmark), the screen, the bottom tab bar (which carries the alert when something needs attention).
struct RootView: View {
    @Environment(AppModel.self) var model
    /// Every view is rebuilt when the language changes, so all `L(…)` texts switch at once.
    @AppStorage(Lang.key) private var lang = "ru"
    /// The screen on show. Follows `model.section` with a slide, the way the tabs are ordered.
    @State private var shown: Section?
    /// Screens built so far. They stay alive once built (hidden off to the side), so switching tabs only slides
    /// ready views instead of building a whole screen mid-animation. All tabs are prebuilt under the splash, and under
    /// the mode chooser the screens of both modes, so the chosen one is ready when the chooser fades out.
    @State private var built: Set<Slot> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A built screen. «Главная» of the simple mode and «Обзор» of the advanced one share `.overview`.
    struct Slot: Hashable {
        var section: Section
        var simple = false
    }

    private static func order(_ s: Section) -> Int {
        switch s {
        case .overview: return 0
        case .apps: return 1
        case .sites: return 2
        case .exits: return 3
        case .system: return 4
        case .log: return 5
        }
    }

    /// Tabs of a mode: the simple mode has only its hub («Главная») and Settings.
    static func tabs(_ mode: AppMode?) -> [Section] { mode == .simple ? SimpleTabBar.tabs : Section.tabs }

    /// The screens a mode shows; with no mode yet (the chooser is up), those of both modes.
    private static func slots(_ mode: AppMode?) -> [Slot] {
        switch mode {
        case .simple: return SimpleTabBar.tabs.map { Slot(section: $0, simple: $0 == .overview) }
        case .advanced: return Section.tabs.map { Slot(section: $0) }
        case nil: return slots(.advanced) + [Slot(section: .overview, simple: true)]
        }
    }

    private static func slot(_ s: Section, _ mode: AppMode?) -> Slot { Slot(section: s, simple: mode == .simple && s == .overview) }

    var body: some View {
        let mode = model.appMode
        VStack(spacing: 0) {
            TopBar().zIndex(1)
            if mode == nil, model.legacy != nil {
                // First run after an earlier Lanes: bring its settings over (or not) before the mode is picked.
                LegacyImportView()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                ZStack {
                    // Under the chooser the screens are laid out but unseen; picking a mode fades them in.
                    VStack(spacing: 0) {
                        screens(mode: mode)
                        Group {
                            if mode == .simple { SimpleTabBar() } else { TabBar() }
                        }
                        .zIndex(1)
                    }
                    .opacity(mode == nil ? 0 : 1)
                    .allowsHitTesting(mode != nil)
                    .accessibilityHidden(mode == nil)
                    if mode == nil {
                        // First run: the mode is picked before anything else (the splash covers this until it is done).
                        ModeChooser { choose($0) }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.bg)
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .ignoresSafeArea()
        .id(lang)
        .overlay {
            // New version: a card above the tab bar's corner; after an update, a short "updated" note.
            if mode != nil {
                UpdateNotice()
                UpdatedNotice()
            }
        }
        .overlay {
            // Each mode has its own tour; none over the mode chooser.
            switch mode {
            case .advanced: OnboardingOverlay()
            case .simple: SimpleTourOverlay()
            case nil: EmptyView()
            }
        }
        .lanesSplash(isReady: model.helperStatus != nil || !model.helperInstalled)
    }

    private func screens(mode: AppMode?) -> some View {
        let current = shown ?? model.section
        let wanted = Self.slots(mode)
        let list = built.union([Self.slot(current, mode)]).filter { wanted.contains($0) || $0.section == .log }
            .sorted { Self.order($0.section) < Self.order($1.section) || (Self.order($0.section) == Self.order($1.section) && !$0.simple) }
        return ZStack {
            ForEach(list, id: \.self) { s in
                let on = mode != nil && s == Self.slot(current, mode)
                screen(s)
                    // A little air above the screens that have no card frame of their own.
                    .padding(.top, s.section == .overview ? 0 : 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    // Under the chooser nothing is aside: the chosen screen fades in where it stands.
                    .offset(x: on || reduceMotion || mode == nil ? 0 : (Self.order(s.section) < Self.order(current) ? -140 : 140))
                    .opacity(on ? 1 : 0)
                    .allowsHitTesting(on)
                    .accessibilityHidden(!on)
                    .environment(\.screenActive, on)
                    .zIndex(on ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Theme.gap)
        .clipped()   // the overview's ambient glow and the sliding screens stay inside the content area
        // Errors float over the top of the screen, so nothing below moves when one comes or goes.
        .overlay(alignment: .top) { ErrorBanner().padding(.horizontal, Theme.gap).padding(.top, 8) }
        .onChange(of: model.section) { _, new in
            built.insert(Self.slot(new, model.appMode))
            withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.92)) { shown = new }
        }
        .onChange(of: model.appMode) { _, m in
            // A screen the other mode does not have: back to its first tab.
            if !Self.tabs(m).contains(model.section) && model.section != .log { model.section = .overview }
            Task { await prebuild(Self.slots(m)) }
        }
        .task {
            built.insert(Self.slot(model.section, model.appMode))
            // Build the other screens right away, behind the splash or the chooser, one per frame or so.
            await prebuild(Self.slots(model.appMode))
        }
    }

    private func prebuild(_ slots: [Slot]) async {
        for s in slots where !built.contains(s) {
            try? await Task.sleep(for: .milliseconds(120))
            built.insert(s)
        }
    }

    /// The chooser fades out and the chosen mode's screens, built under it, fade in; its tour starts by itself.
    private func choose(_ mode: AppMode) {
        model.section = .overview
        withAnimation(.smooth(duration: 0.5)) { _ = model.setAppMode(mode) }
    }

    @ViewBuilder private func screen(_ s: Slot) -> some View {
        switch s.section {
        case .overview: if s.simple { SimpleView() } else { OverviewView() }
        case .apps: AppsView()
        case .sites: SitesView()
        case .exits: ExitsView()
        case .log: LogView()
        case .system: SystemView()
        }
    }
}

/// Slim row in the title bar area, right of the window buttons: the wordmark.
/// The title-bar strip, shared with the window's traffic-light buttons. Empty: the wordmark lives in the tab bar's
/// bottom-left corner (`TabBarBrand`).
struct TopBar: View {
    var body: some View {
        Color.clear.frame(height: 30)
    }
}

/// Mark and wordmark for the tab bar's bottom-left corner.
struct TabBarBrand: View {
    var body: some View {
        HStack(spacing: 11) {
            // The mark draws its glow past its frame; the bar has room for it (no clipping).
            LanesMark(size: 24)
            Text("LANES").font(Theme.display(20, .semibold)).tracking(2.5)
        }
        // The window's rounded bottom edge eats the last points of the bar: 3 pt up looks centred (picked by eye
        // between 2 and 4 pt).
        .offset(y: -3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Lanes")
    }
}

/// Bottom navigation: icon over a short label, the active tab in accent with a glowing line on its top edge.
/// The wordmark sits in the bottom-left corner; when something needs attention, a pulsing red alert sits in the
/// bottom-right one (see `TabBarAlert`).
struct TabBar: View {
    @Environment(AppModel.self) var model
    /// When the protection failure was first seen: short gaps (the engine is starting) are not worth an alert.
    @State private var troubleSince: Date?

    @Namespace private var indicator

    var body: some View {
        let issue = TabBarAlert.issue(model: model, troubleSince: troubleSince)
        GeometryReader { geo in
            // Room kept on each side of the tabs for the corners: the wordmark, and the alert while it shows.
            let update = issue == nil && UpdateCorner.shows(model.updater)
            let side = issue == nil && !update ? TourTabBarLayout.sidePadding : TourTabBarLayout.alertSidePadding
            // Tabs share a centred strip, so on a wide window they stay a thumb's reach apart, like a phone tab bar.
            let strip = max(0, min(TourTabBarLayout.stripMaxWidth, geo.size.width - side * 2))
            ZStack(alignment: .leading) {
                TabBarBrand().padding(.leading, TabBarAlert.cornerInset)
                HStack(spacing: 0) {
                    ForEach(Section.tabs) { tab in
                        TabBarItem(tab: tab, active: model.section == tab || (tab == .system && model.section.isSettings),
                                   alert: tab == .system && (!model.helperInstalled || model.helperOutdated),
                                   indicator: indicator) { model.section = tab }
                    }
                }
                .frame(width: strip)
                .frame(maxWidth: .infinity)
                if let issue {
                    TabBarAlert(issue: issue)
                        .frame(width: max(0, (geo.size.width - strip) / 2 - 22), alignment: .trailing)
                        .padding(.trailing, TabBarAlert.cornerInset)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else if update {
                    // A new version takes the alert's corner while nothing is wrong.
                    TabBarUpdate()
                        .frame(width: max(0, (geo.size.width - strip) / 2 - 12), alignment: .trailing)
                        .padding(.trailing, TabBarAlert.cornerInset)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .frame(height: geo.size.height)
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: model.section)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: update)
        }
        .frame(height: 58)
        .frame(maxWidth: .infinity)
        .background(Theme.panel)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .onChange(of: failure, initial: true) { _, f in troubleSince = f == nil ? nil : (troubleSince ?? Date()) }
    }

    private var failure: String? {
        if case .failed(let message) = model.protection { return message }
        return nil
    }
}

private struct TabBarItem: View {
    var tab: Section
    var active: Bool
    var alert = false
    var indicator: Namespace.ID
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 17, weight: active ? .semibold : .regular))
                    .frame(height: 20)
                    .shadow(color: active ? Theme.accent.opacity(0.55) : .clear, radius: 6)
                    .overlay(alignment: .topTrailing) {
                        if alert { StatusDot(tone: .blocked).offset(x: 6, y: -2) }
                    }
                Text(tab.tabTitle.uppercased()).font(Theme.ui(9.5, .semibold)).tracking(0.9)
            }
            .foregroundStyle(active ? Theme.accent : (hover ? Theme.text : Theme.text2))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if active { TabIndicator().matchedGeometryEffect(id: "tabIndicator", in: indicator) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(tab.tabTitle)
        .accessibilityValue(alert ? L("требует внимания") : "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The lit edge over the active tab: almost the tab's width, brightest in the middle and fading towards the ends,
/// with a soft glow spilling down onto the tab.
private struct TabIndicator: View {
    var body: some View {
        let fade = LinearGradient(stops: [.init(color: Theme.accent.opacity(0), location: 0),
                                          .init(color: Theme.accent, location: 0.5),
                                          .init(color: Theme.accent.opacity(0), location: 1)],
                                  startPoint: .leading, endPoint: .trailing)
        ZStack(alignment: .top) {
            // Glow under the line, also fading to the sides.
            Rectangle()
                .fill(LinearGradient(colors: [Theme.accent.opacity(0.14), Theme.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(height: 30)
                .mask(LinearGradient(colors: [.clear, .black, .clear], startPoint: .leading, endPoint: .trailing))
            Rectangle().fill(fade).frame(height: 2)
                .shadow(color: Theme.accent.opacity(0.7), radius: 4)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }
}

/// Bottom-left corner of the tab bar: a pulsing red dot and a short caps line when protection needs attention.
/// The full text is in the tooltip; a click opens Settings.
struct TabBarAlert: View {
    struct Issue: Equatable {
        /// Short caps line for the corner.
        var short: String
        /// The full title (and detail) for the tooltip and VoiceOver.
        var title: String
        var detail: String?
        var tooltip: String
    }

    /// Very bright red, brighter than `Theme.danger`, so the corner reads at a glance.
    static let red = Color(hex: 0xFF2E4D)
    /// Distance from the window edge to the wordmark (left) and to the alert (right).
    static let cornerInset: CGFloat = 20

    static func issue(model: AppModel, troubleSince: Date?) -> Issue? {
        if !model.helperInstalled {
            return Issue(short: "Служба не установлена", title: "Служба не установлена · подключение не защищено", tooltip: ProtectionState.noHelper.hint)
        }
        if case .failed(let message) = model.protection, let t = troubleSince, model.now.timeIntervalSince(t) > 8 {
            if model.desired.engine && !model.engineRunning && message == "Движок не отвечает" {
                // pf still loaded means nothing leaks past the dead engine: "closed", not "unprotected".
                let sealed = model.helperStatus?.killSwitch == true
                return Issue(short: "Движок не отвечает",
                             title: sealed ? "Движок не отвечает · интернет закрыт" : "Движок не отвечает · подключение не защищено",
                             tooltip: message)
            }
            return Issue(short: shortFailure(message), title: short(L(message)), tooltip: message)
        }
        if model.helperOutdated {
            return Issue(short: "Обновите службу", title: "Подключение может быть не защищено", detail: "Обновите службу", tooltip: model.helperOutdatedText)
        }
        return nil
    }

    /// A few words for the corner, by the kind of failure.
    static func shortFailure(_ message: String) -> String {
        if message == AppModel.staleText { return "Служба не отвечает" }
        if message.hasPrefix("Трафик идёт мимо туннеля") { return "Трафик мимо туннеля" }
        if message.hasPrefix("Kill switch не загрузился") { return "Kill switch не загрузился" }
        return "Защита не работает"
    }

    /// First clause of a model message: "Трафик идёт мимо туннеля: другой VPN…" → "Трафик идёт мимо туннеля".
    static func short(_ message: String) -> String {
        let cut = [": ", ". "].compactMap { message.range(of: $0)?.lowerBound }.min()
        let head = cut.map { String(message[..<$0]) } ?? message
        return head.count > 90 ? String(head.prefix(88)) + "…" : head
    }

    @Environment(AppModel.self) var model
    var issue: Issue
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { model.section = .system } label: {
            // In the bottom-right corner: the text reads towards the pulsing dot at the window's edge.
            HStack(spacing: 8) {
                Text(L(issue.short).uppercased())
                    .font(Theme.ui(10, .bold)).tracking(0.9)
                    .foregroundStyle(Self.red)
                    .shadow(color: Self.red.opacity(0.55), radius: 5)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(hover ? 0.8 : 1)
                PulsingDot(color: NSColor(Self.red), pulsing: !reduceMotion)
                    .frame(width: 34, height: 34)
                    .padding(-10)
                    .allowsHitTesting(false)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(helpText)
        .accessibilityLabel(spoken)
        .accessibilityHint(L("Открывает настройки"))
    }

    private var helpText: String {
        let detail = issue.detail.map { " · " + L($0) } ?? ""
        return L(issue.title) + detail + "\n" + L(issue.tooltip) + "\n" + L("Нажмите, чтобы открыть настройки.")
    }

    private var spoken: String {
        let detail = issue.detail.map { ". " + L($0) } ?? ""
        return L("Внимание") + ": " + L(issue.title) + detail
    }
}

/// Compact kill switch for the menu bar popover: a label and a switch, details in the tooltip.
struct KillSwitchToggle: View {
    static let helpText = "Закрывает интернет, пока VPN выключен. Пока VPN включён, мимо него ничего не уходит и без этого переключателя."
    @Environment(AppModel.self) var model

    var body: some View {
        let on = model.desired.killSwitch
        HStack(spacing: 8) {
            Image(systemName: on ? "lock.shield.fill" : "lock.shield")
                .font(.system(size: 12)).foregroundStyle(on ? Theme.accent : Theme.text2)
            Text(L("Kill switch").uppercased()).font(Theme.ui(10, .bold)).tracking(0.8).lineLimit(1).fixedSize()
            Spacer()
            Toggle(L("Kill switch"), isOn: Binding(get: { on }, set: { model.setKillSwitch($0, from: .menuBar) }))
                .labelsHidden()
                .toggleStyle(.switch).tint(Theme.accent).controlSize(.mini)
                .disabled(!model.helperInstalled)
        }
        .help(L(Self.helpText))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Kill switch"))
        .accessibilityValue(L(on ? "включён" : "выключен"))
    }
}

struct MenuBarLabel: View {
    @Environment(AppModel.self) var model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        HStack(spacing: 3) {
            switch model.protection {
            case .blockedByKillSwitch: Image(systemName: "xmark.shield")
            case .failed: Image(systemName: "exclamationmark.shield")
            default: Image(nsImage: LanesMark.menuBarImage(on: model.protection == .working))
            }
            // The number of app rules; the simple mode has none, so it shows just the mark.
            if model.protectionOK && !model.isSimple { Text("\(model.plan.apps.count)") }
            // A new version: an arrow next to the mark (hidden for a day after «Позже», never for a critical one).
            if let r = model.updater.available, r.critical || !model.updater.snoozed {
                Image(systemName: r.critical ? "exclamationmark.arrow.circlepath" : "arrow.down.circle")
            }
        }
        // Always on screen, so it notices protection turning on/off from anywhere.
        .tracksProtectionClock()
        // Always alive, so it is the one that opens the main window when Lanes is reopened from Finder or Spotlight.
        .onReceive(NotificationCenter.default.publisher(for: MainWindow.openRequest)) { _ in openWindow(id: "main") }
    }
}

struct MenuBarView: View {
    @Environment(AppModel.self) var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Lang.key) private var lang = "ru"

    var body: some View {
        content.id(lang)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 7) {
                    LanesMark(size: 16)
                    Text("LANES").font(Theme.display(16, .semibold)).tracking(1.5)
                }
                Spacer()
                Button {
                    MainWindow.show()
                    openWindow(id: "main")
                } label: {
                    HStack(spacing: 4) {
                        Text(L("Открыть Lanes")).font(Theme.ui(10, .semibold))
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(Theme.text2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Открыть окно Lanes"))
            }
            // A new version sits right of the status, where it can't be missed.
            HStack(alignment: .center, spacing: 8) {
                PowerHero(size: 60, compact: true)
                MenuUpdateBadge()
            }
            .animation(.easeInOut(duration: 0.25), value: model.updater.available)
            ComponentStrip()
            trafficBlock
            KillSwitchToggle()
            Divider1()
            VStack(alignment: .leading, spacing: 4) {
                // 8 pt from the divider above (12 − 4) and 8 pt to the first row below (4 + 4): centred between them.
                exitsHeader.padding(.bottom, 4)
                if case .exit = model.effectiveDefaultTarget {} else { defaultNote }
                VStack(spacing: 2) {
                    ForEach(menuExits) { exitRow($0) }
                }
                .padding(.horizontal, -6)
            }
            .padding(.top, -4)
            if model.plan.exits.isEmpty {
                Text(L("Серверов пока нет")).font(Theme.ui(11)).foregroundStyle(Theme.text2)
            }
        }
        .padding(14)
        .frame(width: 340)
        .foregroundStyle(Theme.text)
        .background(Theme.bg)
    }

    // MARK: Traffic: two numbers left, the last 5 minutes as a graph right

    private var trafficBlock: some View {
        let series = model.series(nil, last: 300)
        let now = series.last ?? 0
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                stat(L("Сейчас"), OverviewView.rate(now))
                stat(L("За час"), OverviewView.bytes(Double(model.bytesLastHour)))
            }
            .frame(width: 96, alignment: .leading)
            Rectangle().fill(Theme.line).frame(width: 1, height: 64)
            Sparkline(values: series.count > 1 ? series : [0, 0], color: now > 0 ? Theme.accent : Theme.axis)
                .frame(height: 56)
                .frame(maxWidth: .infinity)
                .help(L("Трафик через серверы за 5 минут"))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("Через серверы сейчас") + ": " + OverviewView.rate(now))
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            CapsLabel(text: label, size: 8)
            Text(value).font(Theme.display(15, .medium)).monospacedDigit().lineLimit(1)
        }
    }

    // MARK: Exits

    @State private var checking = false

    private var exitsHeader: some View {
        HStack(spacing: 8) {
            CapsLabel(text: "Серверы", size: 9)
            Spacer()
            Button {
                model.trace("нажато «Проверить» в меню")
                checkAll()
            } label: {
                // The same green «Проверить» as on the dashboard's servers card.
                HStack(spacing: 5) {
                    if checking {
                        ProgressView().controlSize(.mini).tint(Theme.accent).frame(width: 11, height: 11)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .bold))
                    }
                    Text(L("Проверить").uppercased()).font(Theme.ui(9, .semibold)).tracking(1).lineLimit(1)
                }
                .foregroundStyle(checking ? Theme.text2 : Theme.accent)
                .padding(.horizontal, 8).frame(height: 22)
                .background(Theme.accent.opacity(checking ? 0 : 0.06), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(checking ? Theme.line : Theme.accent.opacity(0.35), lineWidth: 1))
                .fixedSize()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(checking || !model.engineRunning)
            .help(L("Проверить связь со всеми серверами"))
            .accessibilityValue(checking ? L("идёт проверка") : "")
        }
    }

    /// Busy until every check has answered (the model spreads them 0.3 s apart), as on the dashboard.
    private func checkAll() {
        checking = true
        model.checkAll()
        let spread = Double(menuExits.count) * 0.3 + 0.6
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(spread))
            var waited = 0.0
            while !model.checking.isEmpty && waited < 30 {
                try? await Task.sleep(for: .milliseconds(250))
                waited += 0.25
            }
            checking = false
        }
    }

    /// The simple mode lists its auto group first, then the servers; a click there sends all traffic through that row.
    private var menuExits: [ExitProfile] {
        guard model.isSimple else { return model.orderedExits }
        return (model.simpleGroupExit.map { [$0] } ?? []) + model.orderedExits.filter { !$0.isGroup }
    }

    /// Shown when the default route is not an exit (direct or block), so it is still clear where traffic goes.
    private var defaultNote: some View {
        HStack(spacing: 6) {
            TargetGlyph(target: model.effectiveDefaultTarget, size: 16)
            Text(L("Основной маршрут") + ": " + model.targetLabel(model.effectiveDefaultTarget).withoutFlags)
                .font(Theme.ui(11, .medium)).foregroundStyle(Theme.text2)
        }
    }

    private func exitRow(_ e: ExitProfile) -> some View {
        MenuExitRow(exit: e)
    }
}

/// A server in the menu bar list. In the simple mode the others are buttons: a click sends all traffic through them.
private struct MenuExitRow: View {
    @Environment(AppModel.self) var model
    var exit: ExitProfile
    @State private var hover = false

    var body: some View {
        let e = exit
        let main = model.effectiveDefaultTarget == .exit(e.id)
        if model.isSimple && !main {
            Button {
                model.setSimpleTarget(e.id == SimpleMode.groupID ? .group : .exit(e.id))
            } label: {
                row(main: false)
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.15), value: hover)
            .accessibilityHint(L("Весь трафик пойдёт через этот сервер"))
        } else {
            row(main: main)
        }
    }

    private func row(main: Bool) -> some View {
        let e = exit
        let h = model.health[e.id]
        return HStack(spacing: 8) {
            // The simple mode's auto group has no country: the group mark, as in the main window (its name gave a flag, «Group» → GR).
            if e.id == SimpleMode.groupID { GroupGlyph(size: 22) } else { ExitChip(exit: e, size: 22) }
            Text(e.shownName).font(Theme.ui(12, main ? .semibold : .medium)).lineLimit(1)
            if main {
                Text(L("основной")).font(Theme.ui(10, .semibold)).foregroundStyle(Theme.accent).fixedSize()
            }
            Spacer(minLength: 6)
            Text(L(h?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—"))
                .font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2).fixedSize()
            StatusDot(tone: h?.tone ?? .neutral)
        }
        .padding(.horizontal, 6).frame(height: 30)
        .background {
            if main {
                RoundedRectangle(cornerRadius: 7).fill(Theme.accent.opacity(0.08))
                RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1)
            } else if hover {
                RoundedRectangle(cornerRadius: 7).fill(Theme.field)
            }
        }
        .contentShape(Rectangle())
        .help([h?.ip, h.map { L($0.label) }].compactMap { $0 }.joined(separator: " · "))
    }
}

/// App icons by bundle path: NSWorkspace builds a fresh image on every call, which made screens with many apps slow to draw.
enum AppIconCache {
    private static let cache = NSCache<NSString, NSImage>()
    static func icon(_ path: String) -> NSImage {
        if let img = cache.object(forKey: path as NSString) { return img }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(img, forKey: path as NSString)
        return img
    }
}

struct AppIcon: View {
    var path: String
    var size: CGFloat = 22
    var body: some View {
        Image(nsImage: AppIconCache.icon(path))
            .resizable().interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Picks a route target, shared by apps, sites and the default route:
/// a themed button (chip + name + chevron) that opens a dark list of exits.
struct TargetMenu: View {
    @Environment(AppModel.self) var model
    var current: RouteTarget?
    var allowUnset = false
    var unsetLabel = "По умолчанию"
    /// Widest the name may get before it is cut with an ellipsis (tight rows pass less).
    var maxLabelWidth: CGFloat = 170
    /// `.field`: boxed control, only for the default-route picker. `.inline`: text + chevron, for rows and cards.
    var style: Style = .inline
    /// Fixed overall width (the name truncates inside, chevron at the right end); nil sizes to the name.
    var width: CGFloat? = nil
    var onPick: (RouteTarget?) -> Void
    @State private var open = false
    @State private var hover = false

    enum Style { case field, inline }
    /// Where the icon starts inside the `.field` style: a caps label above the menu starts here.
    static let fieldContentInset: CGFloat = 5

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: style == .inline ? 6 : 7) {
                if let current {
                    TargetGlyph(target: current, size: style == .inline ? 16 : 18)
                    Text(model.targetLabel(current).withoutFlags).font(Theme.ui(12, style == .inline ? .medium : .semibold))
                        .foregroundStyle(current == .block ? Theme.danger : (current == .direct ? Theme.text2 : Theme.text))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: width == nil ? maxLabelWidth : .infinity, alignment: .leading)
                } else {
                    Text(L(unsetLabel)).font(Theme.ui(12)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: width == nil ? maxLabelWidth + 23 : .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.text2)
                    .opacity(style == .inline && !(hover || open) ? 0.55 : 1)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.leading, style == .inline ? 6 : (current == nil ? Theme.fieldInset : Self.fieldContentInset)).padding(.trailing, style == .inline ? 6 : 10)
            .frame(width: width, height: style == .inline ? 24 : 28)
            .background {
                if style == .field {
                    RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.field)
                    RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(open ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1)
                } else if hover || open {
                    RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.field)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
        .popover(isPresented: $open, arrowEdge: .bottom) {
            TargetPickerList(current: current, allowUnset: allowUnset, unsetLabel: unsetLabel) { pick in
                open = false
                onPick(pick)
            }
            .environment(model)
        }
        .accessibilityLabel(L("Сервер") + ": " + (current.map { model.targetLabel($0) } ?? L(unsetLabel)))
        .accessibilityHint(L("Открывает список серверов"))
    }
}

/// Flag chip for an exit, a small round icon for «напрямую» / «блокировать».
struct TargetGlyph: View {
    @Environment(AppModel.self) var model
    var target: RouteTarget
    var size: CGFloat = 18

    var body: some View {
        switch target {
        case .exit(let id):
            if let e = model.exit(id) { ExitChip(exit: e, size: size) } else { symbol("questionmark", Theme.axis) }
        case .direct: symbol("house.fill", Theme.text2)
        case .block: symbol("nosign", Theme.danger)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(Circle().fill(color.opacity(0.1)))
            .overlay(Circle().strokeBorder(color.opacity(0.45), lineWidth: 1))
    }
}

/// The dark list inside the picker popover.
private struct TargetPickerList: View {
    @Environment(AppModel.self) var model
    var current: RouteTarget?
    var allowUnset: Bool
    var unsetLabel: String
    var onPick: (RouteTarget?) -> Void
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if allowUnset {
                row(key: "unset", selected: current == nil, action: { onPick(nil) }) {
                    Image(systemName: "arrow.turn.down.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text2)
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L(unsetLabel)).font(Theme.ui(12, .semibold))
                        Text(model.targetLabel(model.plan.defaultTarget).withoutFlags).font(Theme.ui(10)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                }
                Divider1()
            }
            if !model.plan.exits.isEmpty {
                // Auto groups first, under their own heading: at the end of a long server list they were out of sight.
                let groups = model.orderedExits.filter(\.isGroup)
                let servers = model.orderedExits.filter { !$0.isGroup }
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !groups.isEmpty {
                            CapsLabel(text: "Авто-группы", size: 9).padding(.horizontal, 8).padding(.bottom, 4)
                            ForEach(groups) { exitRow($0) }
                        }
                        if !servers.isEmpty {
                            CapsLabel(text: "Серверы", size: 9).padding(.horizontal, 8).padding(.bottom, 4)
                                .padding(.top, groups.isEmpty ? 0 : 8)
                            ForEach(servers) { exitRow($0) }
                        }
                    }
                }
                .frame(maxHeight: 300)
                .fixedSize(horizontal: false, vertical: true)
                Divider1()
            }
            VStack(spacing: 2) {
                special(.direct, L("Напрямую"), L("Без сервера, с домашнего IP"), Theme.text)
                special(.block, L("Блокировать"), L("Не пускать в интернет"), Theme.danger)
            }
        }
        .padding(10)
        .frame(width: 300)
        .foregroundStyle(Theme.text)
        .background(Theme.panel)
        .presentationBackground(Theme.panel)
        .preferredColorScheme(.dark)
    }

    private func exitRow(_ e: ExitProfile) -> some View {
        let h = model.health[e.id]
        return row(key: e.id.uuidString, selected: current == .exit(e.id), action: { onPick(.exit(e.id)) }) {
            ExitChip(exit: e, size: 22)
            Text(e.shownName).font(Theme.ui(12, .semibold)).lineLimit(1)
            Spacer(minLength: 8)
            StatusDot(tone: h?.tone ?? .neutral, glow: false)
            Text(L(h?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—"))
                .font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2)
                .frame(minWidth: 40, alignment: .trailing)
        }
    }

    private func row<Content: View>(key: String, selected: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                content()
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0).frame(width: 12)
            }
            .padding(.horizontal, 8).frame(height: 34)
            .background(hovered == key ? Theme.field : (selected ? Theme.accent.opacity(0.06) : .clear),
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .onHover { hovered = $0 ? key : (hovered == key ? nil : hovered) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// «Напрямую» / «Блокировать» as ordinary list rows, same as the exits above them.
    private func special(_ target: RouteTarget, _ title: String, _ note: String, _ color: Color) -> some View {
        row(key: title, selected: current == target, action: { onPick(target) }) {
            TargetGlyph(target: target, size: 22)
            Text(title).font(Theme.ui(12, .semibold)).foregroundStyle(color).lineLimit(1)
            Spacer(minLength: 8)
            Text(note).font(Theme.ui(10)).foregroundStyle(Theme.text2).lineLimit(1)
        }
    }
}

/// The alert's red dot and its ripple, run by Core Animation. As a SwiftUI `repeatForever` it redrew the whole
/// window every frame for as long as the alert was up.
struct PulsingDot: NSViewRepresentable {
    var color: NSColor
    var pulsing: Bool

    final class DotView: NSView {
        let ripple = CALayer(), dot = CALayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = false
            for l in [ripple, dot] { l.cornerRadius = 4; layer?.addSublayer(l) }
            dot.shadowOffset = .zero
            dot.shadowOpacity = 0.8
            dot.shadowRadius = 4
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> DotView { DotView() }

    func updateNSView(_ v: DotView, context: Context) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let r = CGRect(x: 13, y: 13, width: 8, height: 8)
        v.ripple.frame = r
        v.dot.frame = r
        v.ripple.backgroundColor = color.withAlphaComponent(0.45).cgColor
        v.dot.backgroundColor = color.cgColor
        v.dot.shadowColor = color.cgColor
        CATransaction.commit()

        let running = v.ripple.animation(forKey: "pulse") != nil
        if pulsing && !running {
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1.0; grow.toValue = 2.6
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1.0; fade.toValue = 0.0
            let group = CAAnimationGroup()
            group.animations = [grow, fade]
            group.duration = 1.3
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            v.ripple.add(group, forKey: "pulse")
            v.ripple.opacity = 0
        } else if !pulsing && running {
            v.ripple.removeAnimation(forKey: "pulse")
            v.ripple.opacity = 0
        }
    }
}
