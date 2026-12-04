import SwiftUI
import AppKit

// MARK: - Simple mode tour
//
// The simple mode's own short tour, in the full tour's look (Onboarding.swift): a dim with a lit spot over the real
// control and a card next to it. It reuses the anchors (`.tourAnchor`, `TourAnchors`) and the card placement
// (`TourPlacement`), but has its own steps and controller, since `TourCenter` only knows the advanced screens.
// Shown once after the simple mode is chosen, and from the «?» on «Главная» (hub) and on Settings (settings).

enum SimpleTour {
    static let doneKey = "simpleTourDone"

    enum Scope: Equatable { case hub, settings }

    static func steps(_ scope: Scope, _ s: TourSetup = TourSetup()) -> [Onboarding.Step] {
        switch scope {
        case .hub:
            // First what is missing: the service (on Settings), then a server.
            var first: [Onboarding.Step] = []
            if s.serviceMissing {
                first.append(Onboarding.Step(section: .system, spot: ["settings.vpn"], setup: true, title: "Сначала установите службу",
                                             lines: Onboarding.installLines))
            }
            if s.noServers {
                first.append(Onboarding.Step(section: .overview, spot: ["simple.add"], setup: true, title: "Добавьте VPN",
                                             lines: ["Серверов пока нет. Нажмите «Добавить» и вставьте ссылку на подписку от VPN-сервиса, ссылку на сервер или прокси."]))
            }
            return first + [
                Onboarding.Step(section: .overview, spot: ["simple.power"], title: "Кнопка включения",
                                lines: ["Включает VPN: весь трафик пойдёт через выбранный сервер, сайты увидят его IP, а не ваш."]),
                Onboarding.Step(section: .overview, spot: ["simple.killSwitch"], title: "Kill switch",
                                lines: ["Закрывает интернет, пока VPN выключен, чтобы ваш настоящий IP никуда не ушёл."]),
                Onboarding.Step(section: .overview, spot: ["simple.whitelist"], title: "Белые списки",
                                lines: [WhitelistCard.helpText + "."]),
                Onboarding.Step(section: .overview, spot: ["simple.vpn"], extra: s.noServers ? [] : ["simple.add"], title: "VPN",
                                lines: ["«Добавить»: ссылка на подписку, ссылка на сервер или прокси.",
                                        "Нажмите на сервер, и весь трафик пойдёт через него. «…» в строке проверит, переименует или удалит его.",
                                        "«Группа» сама выбирает лучший рабочий сервер. Значок справа в её строке открывает список серверов группы.",
                                        "Нужно больше контроля над приложениями и сайтами — включите продвинутый режим в настройках."]),
            ]
        case .settings: return [
            Onboarding.Step(section: .system, spot: ["settings.language", "settings.mode"], title: "Язык и режим",
                            lines: ["Русский, английский или китайский — интерфейс переключается сразу.",
                                    "Продвинутый режим даёт правила для каждого приложения и сайта. Серверы, приложения и сайты сохраняются при любом переключении."]),
            Onboarding.Step(section: .system, spot: ["settings.vpn"], title: "VPN и служба",
                            lines: ["Здесь видно, установлена ли служба Lanes и работает ли VPN.",
                                    "«Перезапустить VPN» заново отправит настройки, если что-то пошло не так. Интернет пропадёт на 2–4 секунды."]),
            Onboarding.Step(section: .system, spot: ["settings.emergency"], title: "Если сеть пропала",
                            lines: ["Если после сбоя интернет не возвращается, скопируйте эту команду и выполните её в Терминале — она снимет блокировку kill switch."]),
        ]
        }
    }
}

/// Runs the simple tour: opens the screen, waits for its controls to settle, skips steps whose controls are missing.
@MainActor
final class SimpleTourCenter: ObservableObject {
    static let shared = SimpleTourCenter()

    @Published private(set) var scope: SimpleTour.Scope?
    @Published private(set) var index = -1
    private(set) var steps: [Onboarding.Step] = []
    weak var model: AppModel?
    weak var window: NSWindow?
    /// The overlay's frame in window coordinates (the anchors' space).
    var overlay: CGRect = .zero
    private var monitor: Any?
    private var ticket = 0

    var current: Onboarding.Step? { steps.indices.contains(index) ? steps[index] : nil }

    func start(_ scope: SimpleTour.Scope) {
        guard model != nil else { return }
        ticket += 1
        let mine = ticket
        steps = SimpleTour.steps(scope, TourSetup(model))
        index = -1
        self.scope = scope
        TourAnchors.shared.live = true
        installKeys()
        Task { @MainActor [weak self] in await self?.go(from: -1, dir: +1, ticket: mine) }
    }

    func next() { isLast ? finish() : move(+1) }
    func back() { move(-1) }

    /// The dots: a step of the screen on show.
    func jump(to i: Int) {
        guard steps.indices.contains(i), i != index, steps[i].section == current?.section, available(steps[i]) else { return }
        ticket += 1
        index = i
    }

    /// `completed`: the user went through it or closed it (the first-run tour is then not shown again).
    func finish(completed: Bool = true) {
        guard scope != nil else { return }
        ticket += 1
        removeKeys()
        if completed && scope == .hub { UserDefaults.standard.set(true, forKey: SimpleTour.doneKey) }
        scope = nil
        index = -1
        TourAnchors.shared.live = false
    }

    /// Lit on the screen on show; a step of another screen counts as there (its screen opens first).
    func available(_ step: Onboarding.Step) -> Bool {
        step.section != current?.section || TourAnchors.shared.spot(step, overlay: overlay) != nil
    }

    var isLast: Bool {
        guard index >= 0 else { return false }
        return !steps.indices.contains { $0 > index && available(steps[$0]) }
    }

    var canGoBack: Bool {
        guard index > 0 else { return false }
        return steps.indices.contains { $0 < index && available(steps[$0]) }
    }

    /// The dots: the steps of the screen on show that can be lit.
    var shownSteps: [Int] {
        steps.indices.filter { steps[$0].section == current?.section && ($0 == index || available(steps[$0])) }
    }

    private func move(_ dir: Int) {
        guard scope != nil else { return }
        ticket += 1
        let mine = ticket
        let from = index
        Task { @MainActor [weak self] in await self?.go(from: from, dir: dir, ticket: mine) }
    }

    /// The next step in `dir` that can be lit: opens its screen first, skips steps whose controls are not there.
    private func go(from: Int, dir: Int, ticket mine: Int) async {
        var i = from + dir
        while steps.indices.contains(i) {
            let step = steps[i]
            var switched = false
            if let page = step.section, let model, model.section != page {
                model.section = page
                switched = true
                // The screen slides in with a ~0.45 s spring: read nothing of it before that is over.
                try? await Task.sleep(for: .milliseconds(480))
                guard mine == ticket else { return }
            }
            if await settle(step, timeout: switched ? 1.6 : (from < 0 ? 1.0 : 0.35), ticket: mine) { index = i; return }
            guard mine == ticket else { return }
            i += dir
        }
        guard mine == ticket else { return }
        if dir > 0 && from < 0 { finish(completed: false) } else if dir > 0 { finish() }
        // Nothing earlier could be lit: back to the current step's screen.
        else if let page = current?.section, let model, model.section != page { model.section = page }
    }

    /// True once the step's spot is on screen and has stopped moving.
    private func settle(_ step: Onboarding.Step, timeout: Double, ticket mine: Int) async -> Bool {
        var last: CGRect?
        var waited = 0.0
        while waited <= timeout {
            guard mine == ticket else { return false }
            if let r = TourAnchors.shared.spot(step, overlay: overlay) {
                if let l = last, abs(l.minX - r.minX) < 0.5, abs(l.minY - r.minY) < 0.5,
                   abs(l.width - r.width) < 0.5, abs(l.height - r.height) < 0.5 { return true }
                last = r
            } else {
                last = nil
            }
            try? await Task.sleep(for: .milliseconds(50))
            waited += 0.05
        }
        return false
    }

    // →/Enter next, ← back, Esc close. Only for the main window, only while the tour is up.
    private func installKeys() {
        removeKeys()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let code = e.keyCode
            let win = e.window.map(ObjectIdentifier.init)
            let handled: Bool = MainActor.assumeIsolated {
                guard let self, self.scope != nil, let win, let mine = self.window, win == ObjectIdentifier(mine) else { return false }
                switch code {
                case 124, 36, 76: self.next(); return true
                case 123: self.back(); return true
                case 53: self.finish(); return true
                default: return false
                }
            }
            return handled ? nil : e
        }
    }

    private func removeKeys() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

// MARK: - Overlay

/// Put over RootView's content in the simple mode. Starts the hub tour once, after the splash and the mode chooser.
struct SimpleTourOverlay: View {
    @Environment(AppModel.self) var model
    @AppStorage(SimpleTour.doneKey) private var done = false
    @Environment(\.lanesSplashVisible) private var splashVisible
    @ObservedObject private var center = SimpleTourCenter.shared
    @State private var appeared = Date()

    var body: some View {
        // The dim and the card come in together, once the first step is found; until then the window only stops clicks.
        let visible = center.scope != nil && center.index >= 0
        ZStack {
            // Always laid out, so the tour knows the window's frame before its first step.
            GeometryReader { g in
                Color.clear
                    .onChange(of: g.frame(in: .global), initial: true) { _, f in center.overlay = f }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            if visible {
                SimpleTourView()
                    .transition(.opacity)
            } else if center.scope != nil {
                Color.clear.contentShape(Rectangle()).onTapGesture {}.ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.3), value: visible)
        .onAppear { center.model = model; appeared = Date() }
        .onChange(of: !done && !splashVisible, initial: true) { _, due in
            center.model = model
            guard due else { return }
            // After the chooser's fade, once «Главная» is laid out.
            TourTiming.afterSettle(since: appeared) {
                if !UserDefaults.standard.bool(forKey: SimpleTour.doneKey), center.scope == nil { center.start(.hub) }
            }
        }
        // Leaving the simple mode closes it (not counted as seen).
        .onDisappear { center.finish(completed: false) }
    }
}

private struct SimpleTourView: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var center = SimpleTourCenter.shared
    @ObservedObject private var anchors = TourAnchors.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var heights: [Int: CGFloat] = [:]
    /// The step the card and the spot show. It trails `center.index`: the old text fades out, then the card and the
    /// spot move with an empty text area, then the new text fades in.
    @State private var shown = -1
    @State private var textOn = false
    @State private var cardOn = true
    @State private var sequence = 0

    private static let maxCardWidth: CGFloat = 380
    private static let pad: CGFloat = 6
    private static let margin: CGFloat = 16

    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let overlay = geo.frame(in: .global)
            let bounds = CGRect(origin: .zero, size: size)
            let step = center.steps.indices.contains(shown) ? center.steps[shown] : nil
            let live = step.flatMap { anchors.spot($0, overlay: overlay) }
            let seed = CGRect(x: size.width / 2, y: size.height / 2, width: 0, height: 0)
            let spotPad = step.map { anchors.spotPad($0, overlay: overlay) } ?? Self.pad
            let main = live.map { hole($0, in: bounds, pad: spotPad) } ?? seed
            let extra = step.flatMap { anchors.extra($0, overlay: overlay) }.map { hole($0, in: bounds, pad: 3) }
            let mainRadius = step.map { anchors.spotRadius($0, overlay: overlay) + spotPad } ?? 12
            let extraRadius = (step.map { anchors.radius($0.extra, overlay: overlay) } ?? Theme.controlRadius) + 3
            let cardWidth = min(Self.maxCardWidth, size.width - Self.margin * 2)
            let cardSize = CGSize(width: cardWidth, height: heights[shown] ?? 200)
            let placed = TourPlacement.place(cardSize, near: live.map { hole($0, in: bounds, pad: spotPad) }, avoid: [],
                                             in: bounds.insetBy(dx: Self.margin, dy: Self.margin))
            let noExtra = CGRect(x: main.midX, y: main.midY, width: 0, height: 0)

            ZStack(alignment: .topLeading) {
                SimpleSpotlightDim(main: main, mainRadius: mainRadius, extra: extra ?? noExtra, extraRadius: extraRadius)
                    .fill(Color.black.opacity(0.6))
                    .contentShape(Rectangle())
                    .onTapGesture {}   // the tour owns the window until it is closed
                ring(main, radius: mainRadius, lit: live != nil, strong: true)
                ring(extra ?? noExtra, radius: extraRadius, lit: extra != nil, strong: false)
                if shown >= 0 {
                    card(width: cardWidth, height: cardSize.height, caret: placed.caret)
                        .frame(width: cardWidth, height: cardSize.height)
                        .position(x: placed.frame.midX, y: placed.frame.midY)
                        .opacity(cardOn ? 1 : 0)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .background(alignment: .topLeading) { measurements(width: cardWidth) }
            .animation(motion, value: heights)
        }
        .onChange(of: center.index, initial: true) { _, i in advance(to: i) }
        .ignoresSafeArea()
        .background(SimpleWindowReader { center.window = $0 })
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Знакомство с Lanes"))
        .accessibilityAddTraits(.isModal)
    }

    /// Old text out, then the card and the spot move with no text, then the new text in.
    private func advance(to i: Int) {
        sequence += 1
        let mine = sequence
        guard i >= 0 else { return }
        if shown < 0 {
            shown = i
            withAnimation(.easeOut(duration: 0.25)) { textOn = true }
            return
        }
        Task { @MainActor in
            if reduceMotion {
                withAnimation(.easeIn(duration: 0.15)) { cardOn = false }
                try? await Task.sleep(for: .milliseconds(160))
                guard mine == sequence else { return }
                shown = i
                textOn = true
                withAnimation(.easeOut(duration: 0.2)) { cardOn = true }
                return
            }
            if textOn {
                withAnimation(.easeIn(duration: 0.15)) { textOn = false }
                try? await Task.sleep(for: .milliseconds(160))
                guard mine == sequence else { return }
            }
            withAnimation(motion) { shown = i }
            try? await Task.sleep(for: .milliseconds(360))
            guard mine == sequence else { return }
            withAnimation(.easeOut(duration: 0.2)) { textOn = true }
        }
    }

    private func hole(_ r: CGRect, in bounds: CGRect, pad: CGFloat = pad) -> CGRect {
        let h = r.insetBy(dx: -pad, dy: -pad).intersection(bounds.insetBy(dx: 2, dy: 2))
        return h.isNull ? CGRect(x: r.midX, y: r.midY, width: 0, height: 0) : h
    }

    private func ring(_ r: CGRect, radius: CGFloat, lit: Bool, strong: Bool) -> some View {
        RoundedRectangle(cornerRadius: max(0, min(radius, r.height / 2, r.width / 2)), style: .continuous)
            .strokeBorder(Theme.accent.opacity(strong ? 1 : 0.75), lineWidth: strong ? 1.5 : 1)
            .shadow(color: Theme.accent.opacity(strong ? (pulse ? 0.9 : 0.5) : 0.4), radius: strong ? (pulse ? 12 : 6) : 4)
            .shadow(color: Theme.accent.opacity(strong ? 0.3 : 0), radius: 20)
            .frame(width: max(0, r.width), height: max(0, r.height))
            .position(x: r.midX, y: r.midY)
            .opacity(lit && r.width > 1 ? 1 : 0)
            .allowsHitTesting(false)
    }

    // MARK: Card

    private func card(width: CGFloat, height: CGFloat, caret: TourPlacement.Caret?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            header(measuring: false).padding(.bottom, 12)
            content(shown)
                .opacity(textOn ? 1 : 0)
                .offset(y: textOn || reduceMotion ? 0 : 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer.padding(.top, 16)
        }
        .padding(20)
        .frame(width: width, height: height, alignment: .top)
        .background(Theme.panel, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
        .overlay(alignment: .topLeading) {
            if let caret {
                SimpleCaret(edge: caret.edge)
                    .fill(Theme.panel)
                    .overlay(SimpleCaret(edge: caret.edge).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                    .frame(width: caret.edge == .top || caret.edge == .bottom ? 18 : 9,
                           height: caret.edge == .top || caret.edge == .bottom ? 9 : 18)
                    .position(caret.point(width: width, height: height))
                    .transition(.opacity)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
        .shadow(color: Theme.accent.opacity(0.10), radius: 30)
    }

    private func header(measuring: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            // The screen of the step on show; the setup steps say «Перед началом».
            let step = center.steps.indices.contains(shown) ? center.steps[shown] : center.current
            let settings = step?.section == .system
            HStack(spacing: 6) {
                Image(systemName: step?.setup == true ? "flag" : settings ? "gearshape" : "house").font(.system(size: 11, weight: .semibold))
                Text((step?.setup == true ? L("Перед началом") : SimpleTabBar.title(settings ? .system : .overview)).uppercased())
                    .font(Theme.ui(10, .bold)).tracking(1.1)
            }
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .opacity(measuring || textOn ? 1 : 0)
            Spacer(minLength: 8)
            Button(L("Пропустить")) { center.finish() }
                .buttonStyle(.plain)
                .font(Theme.ui(11, .semibold))
                .foregroundStyle(Theme.text2)
                .help(L("Закрыть знакомство (Esc)"))
                .fixedSize()
        }
    }

    @ViewBuilder
    private func content(_ i: Int) -> some View {
        if center.steps.indices.contains(i) {
            let step = center.steps[i]
            VStack(alignment: .leading, spacing: 10) {
                Text(L(step.title))
                    .font(Theme.display(20, .semibold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(step.lines, id: \.self) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if step.lines.count > 1 {
                                Circle().fill(Theme.accent).frame(width: 4, height: 4)
                                    .shadow(color: Theme.accent.opacity(0.8), radius: 2)
                                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                            }
                            Text(L(line))
                                .font(Theme.ui(12.5))
                                .foregroundStyle(step.lines.count > 1 ? Theme.text : Theme.text.opacity(0.92))
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            dots
            Spacer(minLength: 8)
            if center.canGoBack {
                Button(L("Назад")) { center.back() }.buttonStyle(OutlineButtonStyle())
            }
            Button(L(center.isLast ? "Готово" : "Далее")) { center.next() }.buttonStyle(PrimaryButtonStyle())
        }
        .frame(height: 30)
    }

    private var dots: some View {
        let list = center.shownSteps
        return HStack(spacing: 6) {
            ForEach(Array(list.enumerated()), id: \.element) { n, i in
                TourDot(current: i == center.index, number: n + 1, count: list.count) { center.jump(to: i) }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.index)
    }

    /// Hidden copies of every step's card at the card's width; their heights size the visible card (no clipped text).
    private func measurements(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(center.steps.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 0) {
                    header(measuring: true).padding(.bottom, 12)
                    content(i)
                    Color.clear.frame(height: 30).padding(.top, 16)
                }
                .padding(20)
                .frame(width: width)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { ($0.size.height).rounded(.up) } action: { h in
                    if heights[i] != h { heights[i] = h }
                }
            }
        }
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The whole rect minus two rounded holes (the spot and the control inside it). The holes animate between steps.
private struct SimpleSpotlightDim: Shape {
    var main: CGRect
    var mainRadius: CGFloat
    var extra: CGRect
    var extraRadius: CGFloat

    typealias RectData = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>

    private static func data(_ r: CGRect) -> RectData {
        AnimatablePair(AnimatablePair(r.origin.x, r.origin.y), AnimatablePair(r.width, r.height))
    }
    private static func rect(_ d: RectData) -> CGRect {
        CGRect(x: d.first.first, y: d.first.second, width: d.second.first, height: d.second.second)
    }

    var animatableData: AnimatablePair<AnimatablePair<RectData, RectData>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(Self.data(main), Self.data(extra)), AnimatablePair(mainRadius, extraRadius)) }
        set {
            main = Self.rect(newValue.first.first)
            extra = Self.rect(newValue.first.second)
            mainRadius = newValue.second.first
            extraRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var holes = Path()
        for (r, radius) in [(main, mainRadius), (extra, extraRadius)] where r.width > 0.5 && r.height > 0.5 {
            holes = holes.union(Path(roundedRect: r, cornerRadius: min(radius, r.width / 2, r.height / 2), style: .continuous))
        }
        return holes.isEmpty ? Path(rect) : Path(rect).subtracting(holes)
    }
}

/// Small triangle on the card's edge, pointing at the lit control.
private struct SimpleCaret: Shape {
    var edge: Edge
    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch edge {
        case .top:
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.midX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        case .bottom:
            p.move(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        case .leading:
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.midY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        case .trailing:
            p.move(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        return p
    }
}

/// The «?» of the simple mode's screens, drawn like `TourHelpButton`.
struct SimpleTourHelpButton: View {
    var scope: SimpleTour.Scope
    @State private var hover = false

    var body: some View {
        Button { SimpleTourCenter.shared.start(scope) } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(hover ? Theme.accent : Theme.text2.opacity(0.8))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(L("Тур по этому экрану"))
        .accessibilityLabel(L("Тур по этому экрану"))
        .tourAnchor(scope == .hub ? "help.simple" : "help.system", radius: 6)
    }
}

/// Hands back the hosting NSWindow (for the tour's key monitor).
private struct SimpleWindowReader: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { [weak v] in onWindow(v?.window) }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { [weak nsView] in onWindow(nsView?.window) }
    }
}
