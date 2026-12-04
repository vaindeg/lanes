import SwiftUI
import AppKit

// MARK: - Tour
//
// A dimmed layer over the real window. Each step lights real controls of a screen (a rounded hole in the dim) and
// puts a card next to them. The full tour runs once (`onboardingDone`) and again from Settings; the «?» in a screen's
// top row runs that screen's steps only.
//
// Controls are marked with `.tourAnchor("web.quickAdd")`. The overlay sits in a sibling `.overlay` of RootView, so it
// cannot read the screens' preferences: each anchor reports its window frame into `TourAnchors` instead, and the
// overlay converts it into its own space. Only the visible screen has anchors; a step whose anchors are missing
// (empty states) or scrolled out of sight is skipped.

enum Onboarding {
    static let doneKey = "onboardingDone"

    /// Shows the full tour again (Settings → «Показать знакомство с Lanes»): the overlay watches the flag.
    static func restart() { UserDefaults.standard.set(false, forKey: doneKey) }
    static func markDone() { UserDefaults.standard.set(true, forKey: doneKey) }

    /// The tour of one screen only (its «?» button).
    @MainActor static func showPage(_ page: Section) { TourCenter.shared.start(.page(page)) }

    struct Step {
        /// Screen to open; nil = the welcome card in the middle, nothing lit.
        var section: Section?
        /// Lit together as one spot (their union). Missing ones are left out.
        var spot: [String] = []
        /// Lit when none of `spot` is on screen.
        var fallback: [String] = []
        /// A second, quieter spot inside or next to the first: the control the text is about.
        var extra: [String] = []
        /// Only in the full tour (not in the «?» tour of the screen).
        var fullOnly = false
        /// What a new user has to do first (install the service, add a server): «Перед началом» in the header.
        var setup = false
        var title: String
        var lines: [String]
    }

    static let welcome = Step(section: nil, title: "Добро пожаловать в Lanes",
        lines: ["Lanes разводит трафик: каждое приложение и сайт идёт своим путём — через VPN, напрямую или блокируется.",
                "Пройдём по всем пяти экранам и покажем, что где. ← и → листают шаги, Esc закрывает тур."])

    static let pages: [Section] = Section.tabs

    /// The lines of the «add a server» step, shared by the setup step and the VPN screen's own step.
    static let addServerLines = [
        "Подписка: ссылка https://… от вашего VPN-сервиса, серверы из неё появятся сами.",
        "Сервер: одна ссылка vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess:// или wireguard://.",
        "Прокси: «IP:порт:логин:пароль».",
    ]

    /// Without the service the power button does nothing: the first thing to do.
    static let installLines = [
        "Без неё Lanes не может включить VPN: кнопка включения пока неактивна.",
        "Нажмите «Установить службу» и введите пароль от Mac. Его спрашивает macOS, Lanes его не видит.",
    ]

    /// What is still missing before Lanes can work: the advanced tour opens with it.
    static func setupSteps(_ s: TourSetup) -> [Step] {
        var out: [Step] = []
        if s.serviceMissing {
            out.append(Step(section: .system, spot: ["settings.vpn"], setup: true, title: "Сначала установите службу", lines: installLines))
        }
        if s.noServers {
            out.append(Step(section: .exits, spot: ["vpn.add"], setup: true, title: "Добавьте сервер",
                            lines: ["Серверов пока нет, трафику некуда идти. Нажмите «Добавить сервер» и вставьте ссылку."] + addServerLines))
        }
        return out
    }

    static func steps(for page: Section, _ s: TourSetup = TourSetup()) -> [Step] {
        switch page {
        case .overview: return [
            Step(section: .overview, spot: ["overview.power"], title: "Включение и kill switch",
                 lines: ["Большая кнопка включает VPN — с ней начинают действовать все правила Lanes."]
                     + (s.serviceMissing ? ["Пока служба не установлена, кнопка неактивна: установите её в настройках."] : [])
                     + ["Kill switch закрывает интернет, пока VPN выключен, чтобы ничего не ушло мимо него."]),
            Step(section: .overview, spot: ["overview.route"], title: "Маршрут по умолчанию",
                 lines: ["Сюда идут приложения без своего правила.",
                         "Сервер VPN, «Напрямую» или «Блокировать» выбирается справа вверху. Ниже — компоненты, справа — сколько серверов в работе и сколько правил задано."]),
            Step(section: .overview, spot: ["overview.apps"], title: "Приложения с правилом",
                 lines: s.noApps
                     ? ["Здесь появятся приложения, которым вы выбрали сервер, и их скорость прямо сейчас.",
                        "Правила задаются на вкладке «Приложения»."]
                     : ["Все приложения, которым вы выбрали сервер, и их скорость прямо сейчас.",
                        "«Статус» и «Трафик» меняют порядок, повторное нажатие разворачивает его."]),
            Step(section: .overview, spot: ["overview.exits"], extra: s.noServers ? [] : ["overview.refresh"], title: "Серверы",
                 lines: s.noServers
                     ? ["Здесь появятся ваши серверы VPN: IP, статус и задержка.", "Добавьте их на вкладке VPN."]
                     : ["Ваши серверы VPN: IP, статус и задержка.", "«Проверить» заново проверяет их все."]),
            Step(section: .overview, spot: ["overview.traffic"], title: "Трафик",
                 lines: ["Сколько идёт через серверы сейчас, загрузка и отдача, кто качает больше всего.",
                         "График разбит по серверам; 5М, 15М и 1Ч меняют период."]),
        ]
        case .apps: return [
            Step(section: .apps, spot: ["apps.search", "apps.show"], title: "Поиск и «Показать»",
                 lines: ["Найдите программу по названию или bundle id.",
                         "«Все» — все программы из /Applications, «С правилом» — только те, которым вы выбрали сервер."]),
            Step(section: .apps, spot: ["apps.statusHeader", "apps.route"], title: "Статус — куда идёт приложение",
                 lines: ["Нажмите на статус в строке и выберите: сервер VPN, «Напрямую» или «Блокировать».",
                         "«По умолчанию» значит, что своего правила нет. Фильтр у заголовка покажет только нужный статус."]),
            Step(section: .apps, spot: ["apps.default"], title: "Остальные приложения",
                 lines: ["Сюда идут все программы без своего правила.",
                         "Это тот же маршрут по умолчанию, что и на главном экране: поменяете здесь — поменяется и там.",
                         "Надёжнее всего: весь трафик через сервер, нужное — напрямую. Часть трафика программ идёт через системные процессы macOS, и правило для самой программы его не ловит."]),
            Step(section: .apps, spot: ["apps.rescan"], title: "Обновить список",
                 lines: ["Только что установили программу? Нажмите — и она появится в списке."]),
        ]
        case .sites: return [
            Step(section: .sites, spot: ["web.quickAdd"], extra: ["web.dest"], title: "Добавить сайт",
                 lines: ["Вставьте домен или любую ссылку с сайта — Lanes оставит только адрес.",
                         "В «Куда» выберите группу, в которую его добавить, или маршрут — тогда сайт станет новой группой."]),
            Step(section: .sites, spot: ["web.card"], extra: ["web.route"], title: "Группа сайтов",
                 lines: ["Одна карточка — одно правило для всех её доменов.",
                         "Маршрут после стрелки → можно сменить прямо здесь: нажмите на него.",
                         "Правило сайта важнее правила приложения."]),
            Step(section: .sites, spot: ["web.edit"], title: "«Изменить»",
                 lines: ["Список доменов, маршрут и программы, в которых правило действует. Там же группу можно удалить."]),
            Step(section: .sites, spot: ["web.newGroup"], title: "Новая группа",
                 lines: ["Создайте свою группу: название, домены и маршрут."]),
            Step(section: .sites, spot: ["web.presets"], title: "Готовые наборы",
                 lines: ["Telegram Web, YouTube, ChatGPT, Claude, «Белые списки» и другие уже собраны. Нажмите набор, проверьте маршрут и сохраните.",
                         "Добавленный набор пропадает из этого списка."]),
        ]
        case .exits: return [
            Step(section: .exits, spot: ["vpn.add"], title: "Добавить сервер",
                 lines: ["Добавьте сервер, через который пойдёт трафик."] + addServerLines
                     + ["«Авто-группа» объединяет несколько серверов и сама переключается на рабочий."]),
            Step(section: .exits, spot: ["vpn.summary"], extra: ["vpn.checkAll"], title: "Сводка и «Проверить все»",
                 lines: ["Сколько серверов в работе из общего числа.",
                         "«Проверить все» заново меряет задержку и IP у каждого сервера. Когда VPN выключен, Lanes меряет пинг до сервера."]),
            Step(section: .exits, spot: ["vpn.sub"], title: "Подписка",
                 lines: ["Полоска показывает остаток трафика, сколько использовано и до какого числа действует подписка.",
                         "«Обновить» заново загружает список серверов.",
                         "«Нет в подписке» — сервер, который подписка больше не выдаёт. Он остался, потому что его используют; его можно удалить."]),
            Step(section: .exits, spot: ["vpn.section"], title: "Разделы",
                 lines: ["Нажмите на заголовок, чтобы свернуть или развернуть раздел.",
                         "Перетащите заголовок, чтобы поменять разделы местами, а карточку — чтобы поменять порядок внутри раздела. «…» переименует раздел."]),
            Step(section: .exits, spot: ["vpn.card"], extra: ["vpn.cardCheck", "vpn.cardEdit"], title: "Карточка сервера",
                 lines: ["Задержка, внешний IP и протокол; «Используют» — кто идёт через этот сервер.",
                         "Внизу: ↻ проверить связь (или пинг, когда VPN выключен) и ✎ изменить. Булавка закрепит сервер первым в списке."]),
            // Only while there is one; otherwise the «Добавить сервер» step above already tells about it.
            Step(section: .exits, spot: ["vpn.groups"], title: "Авто-группы",
                 lines: ["Авто-группа объединяет несколько серверов: Lanes держит рабочий и сам переключается, если он перестал отвечать.",
                         "Создаётся через «Добавить сервер» → «Авто-группа». Выбирайте её как обычный сервер."]),
        ]
        case .system, .log: return [
            Step(section: .system, spot: ["settings.language"], title: "Язык",
                 lines: ["Русский, английский или китайский — интерфейс переключается сразу."]),
            Step(section: .system, spot: ["settings.vpn"], title: "VPN и служба",
                 lines: ["Здесь видно, установлена ли служба Lanes и работает ли VPN.",
                         "«Перезапустить VPN» заново отправит настройки, если что-то пошло не так. Интернет пропадёт на 2–4 секунды."]),
            Step(section: .system, spot: ["settings.emergency"], title: "Если сеть пропала",
                 lines: ["Если после сбоя интернет не возвращается, скопируйте эту команду и выполните её в Терминале — она снимет блокировку kill switch."]),
            Step(section: .system, spot: ["settings.debug"], title: "Для отладки",
                 lines: ["Состояние службы, DNS для «напрямую» и журнал. Пригодится, если что-то не работает и нужно разобраться."]),
            Step(section: .system, spot: ["help.system"], extra: ["settings.tour"], fullOnly: true, title: "Тур по одному экрану",
                 lines: ["Кнопка «?» вверху каждого экрана покажет тур только по нему.",
                         "Весь тур целиком запускается здесь, в «Знакомстве»."]),
        ]
        }
    }

    /// The welcome, what is missing (the service, a server), then every screen. A screen's step that lights the same
    /// control as a setup step is left out: the setup step has already said it.
    static func fullTour(_ s: TourSetup) -> [Step] {
        let first = setupSteps(s)
        let lit = Set(first.flatMap(\.spot))
        return [welcome] + first + pages.flatMap { steps(for: $0, s) }.filter { !$0.spot.contains(where: lit.contains) }
    }
    static func pageTour(_ page: Section, _ s: TourSetup) -> [Step] { steps(for: page, s).filter { !$0.fullOnly } }
}

/// What a new user still has to do, read from the model when a tour starts.
struct TourSetup: Equatable {
    var serviceMissing = false
    var noServers = false
    var noApps = false

    init() {}

    @MainActor init(_ model: AppModel?) {
        guard let model else { return }
        serviceMissing = !model.helperInstalled
        noServers = model.plan.exits.isEmpty
        noApps = model.plan.apps.isEmpty
    }
}

/// Tours wait this long after their overlay appeared before anything shows, so the dim and the card come in together
/// once the window has settled (the mode chooser has faded out, the screens are laid out).
enum TourTiming {
    static let settle: TimeInterval = 0.7

    /// Starts `action` once `appeared` is `settle` seconds old (at once when it already is).
    @MainActor static func afterSettle(since appeared: Date, _ action: @escaping @MainActor () -> Void) {
        let wait = max(0, settle - Date().timeIntervalSince(appeared))
        Task { @MainActor in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            action()
        }
    }
}

/// Bottom tab bar geometry, as `TabBar` in LanesApp.swift lays it out. Keep the two in step.
enum TourTabBarLayout {
    static let height: CGFloat = 58
    /// The empty title-bar strip above the screens (`TopBar`), beside the traffic-light buttons.
    static let topBarHeight: CGFloat = 30
    static let stripMaxWidth: CGFloat = 760
    /// Room on each side of the strip: 140 for the wordmark in the left corner, 170 while the red alert shows
    /// in the right one.
    static let sidePadding: CGFloat = 140
    static let alertSidePadding: CGFloat = 170
    static let tabs: [Section] = Section.tabs
    /// Size of the lit spot around a tab item.
    static let spot = CGSize(width: 104, height: 50)

    /// Frame of a tab item in a window-sized container.
    static func itemFrame(_ section: Section, in size: CGSize, alertShown: Bool) -> CGRect {
        let side = alertShown ? alertSidePadding : sidePadding
        let strip = max(0, min(stripMaxWidth, size.width - side * 2))
        let w = strip / CGFloat(tabs.count)
        let i = CGFloat(tabs.firstIndex(of: section == .log ? .system : section) ?? 0)
        return CGRect(x: (size.width - strip) / 2 + i * w, y: size.height - height, width: w, height: height)
    }

    static func spotFrame(_ section: Section, in size: CGSize, alertShown: Bool) -> CGRect {
        let item = itemFrame(section, in: size, alertShown: alertShown)
        let w = min(spot.width, item.width - 6)
        return CGRect(x: item.midX - w / 2, y: item.midY - spot.height / 2, width: w, height: spot.height)
    }

    /// Where the screens are drawn (between the top bar and the tab bar): anchors outside it are scrolled away.
    static func content(in size: CGSize) -> CGRect {
        CGRect(x: 0, y: topBarHeight, width: size.width, height: max(0, size.height - topBarHeight - height))
    }
}

// MARK: - Anchors

extension View {
    /// Marks a control the tour can light. Several views may share an id (rows, cards): the top-left visible one is used.
    /// `radius`: the control's own corner radius, so the lit spot follows its shape (spot radius = radius + padding).
    /// A card (radius ≥ Theme.cardRadius) is lit exactly along its own border: room around it would show a second
    /// edge and a slice of the neighbouring card. A smaller control gets `TourOverlayMetrics.pad` of room.
    /// `onEdge`: a control with its own border (a button, a bar, a panel) is lit along that border too.
    func tourAnchor(_ id: String?, radius: CGFloat = Theme.controlRadius, onEdge: Bool = false) -> some View {
        modifier(TourAnchorModifier(id: id, radius: radius, outset: EdgeInsets(),
                                    pad: onEdge || radius >= Theme.cardRadius ? 0 : TourOverlayMetrics.pad))
    }

    /// For a part of a bigger card (a column): `fit` is how far the card's own edges lie beyond this view on each
    /// side, so the spot lands exactly on the card edges and the column divider. `radius` is the card's corner radius.
    func tourAnchor(_ id: String?, cardRadius radius: CGFloat, fit: EdgeInsets) -> some View {
        modifier(TourAnchorModifier(id: id, radius: radius, outset: fit, pad: 0))
    }
}

enum TourOverlayMetrics {
    /// Room the lit spot leaves around a marked control.
    static let pad: CGFloat = 6
}

private struct TourAnchorModifier: ViewModifier {
    let id: String?
    let radius: CGFloat
    let outset: EdgeInsets
    let pad: CGFloat
    @State private var key = UUID()
    /// Off inside the mode chooser's previews: their scaled copies of the screens must not be lit by a tour.
    @Environment(\.tourAnchorsOn) private var on

    struct Sample: Equatable {
        var id: String?
        var frame: CGRect
    }

    func body(content: Content) -> some View {
        if on {
            content
                .onGeometryChange(for: Sample.self) { proxy in
                    let f = proxy.frame(in: .global)
                    return Sample(id: id, frame: CGRect(x: f.minX - outset.leading, y: f.minY - outset.top,
                                                        width: f.width + outset.leading + outset.trailing,
                                                        height: f.height + outset.top + outset.bottom))
                } action: { s in
                    TourAnchors.shared.set(s.id, key: key, frame: s.frame, radius: radius, pad: pad)
                }
                .onDisappear { TourAnchors.shared.set(nil, key: key, frame: .zero) }
        } else {
            content
        }
    }
}

private struct TourAnchorsOnKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// False under views that only picture the app (the mode chooser's previews): their controls are no tour anchors.
    var tourAnchorsOn: Bool {
        get { self[TourAnchorsOnKey.self] }
        set { self[TourAnchorsOnKey.self] = newValue }
    }
}

/// Window frames of the marked controls on screen now. Publishes only while a tour is up.
@MainActor
final class TourAnchors: ObservableObject {
    static let shared = TourAnchors()

    @Published private(set) var revision = 0
    var live = false { didSet { if live != oldValue { revision &+= 1 } } }
    private var frames: [String: [UUID: CGRect]] = [:]
    private var owners: [UUID: String] = [:]
    private var radii: [String: CGFloat] = [:]
    private var pads: [String: CGFloat] = [:]

    /// Corner radius of the first of `ids` that is on screen.
    func radius(_ ids: [String], overlay: CGRect) -> CGFloat {
        let content = TourTabBarLayout.content(in: overlay.size).offsetBy(dx: overlay.minX, dy: overlay.minY)
        return ids.first { frame($0, visible: content) != nil }.flatMap { radii[$0] } ?? Theme.controlRadius
    }

    func spotRadius(_ step: Onboarding.Step, overlay: CGRect) -> CGFloat {
        let content = TourTabBarLayout.content(in: overlay.size).offsetBy(dx: overlay.minX, dy: overlay.minY)
        let main = step.spot.contains { frame($0, visible: content) != nil }
        return radius(main ? step.spot : step.fallback, overlay: overlay)
    }

    /// Room the spot leaves around the step's target: none for cards, so the ring sits on the card's own border.
    func spotPad(_ step: Onboarding.Step, overlay: CGRect) -> CGFloat {
        let content = TourTabBarLayout.content(in: overlay.size).offsetBy(dx: overlay.minX, dy: overlay.minY)
        let main = step.spot.contains { frame($0, visible: content) != nil }
        let ids = main ? step.spot : step.fallback
        return ids.first { frame($0, visible: content) != nil }.flatMap { pads[$0] } ?? TourOverlayMetrics.pad
    }

    func set(_ id: String?, key: UUID, frame: CGRect, radius: CGFloat = 0, pad: CGFloat = TourOverlayMetrics.pad) {
        if let id { radii[id] = radius; pads[id] = pad }
        if let old = owners[key], old != id {
            frames[old]?[key] = nil
            owners[key] = nil
        }
        if let id, frame.width > 0.5, frame.height > 0.5 {
            owners[key] = id
            frames[id, default: [:]][key] = frame
        } else if let id {
            frames[id]?[key] = nil
            owners[key] = nil
        }
        if live { revision &+= 1 }
    }

    /// The top-left instance of `id` that is mostly visible, clipped to `visible` (window coordinates).
    func frame(_ id: String, visible: CGRect) -> CGRect? {
        let shown = (frames[id] ?? [:]).values.compactMap { f -> CGRect? in
            let v = f.intersection(visible)
            guard !v.isNull, v.height >= min(20, f.height * 0.6), v.width >= min(20, f.width * 0.6) else { return nil }
            return v
        }
        return shown.min { a, b in
            let ya = (a.minY / 4).rounded(), yb = (b.minY / 4).rounded()
            return ya != yb ? ya < yb : a.minX < b.minX
        }
    }

    /// Union of the ids that are on screen, in the overlay's coordinates (`overlay` is its window frame).
    func union(_ ids: [String], overlay: CGRect) -> CGRect? {
        let content = TourTabBarLayout.content(in: overlay.size).offsetBy(dx: overlay.minX, dy: overlay.minY)
        let found = ids.compactMap { frame($0, visible: content) }
        guard let first = found.first else { return nil }
        return found.dropFirst().reduce(first) { $0.union($1) }.offsetBy(dx: -overlay.minX, dy: -overlay.minY)
    }

    /// The step's main spot, from its fallback when the main anchors are missing. Nil while its screen is not on show.
    func spot(_ step: Onboarding.Step, overlay: CGRect) -> CGRect? {
        guard onShow(step.section, overlay: overlay) else { return nil }
        return union(step.spot, overlay: overlay) ?? (step.fallback.isEmpty ? nil : union(step.fallback, overlay: overlay))
    }

    func extra(_ step: Onboarding.Step, overlay: CGRect) -> CGRect? {
        guard !step.extra.isEmpty, onShow(step.section, overlay: overlay) else { return nil }
        return union(step.extra, overlay: overlay)
    }

    /// RootView keeps every built screen alive, the hidden ones slid 140 pt aside and transparent, so their anchors stay
    /// registered. A screen is on show when its root (`page.<section>`) sits centred in the window, at rest.
    func onShow(_ page: Section?, overlay: CGRect) -> Bool {
        guard let page else { return true }
        guard let root = frames["page." + (page == .log ? Section.system : page).rawValue]?.values.first else { return false }
        return abs(root.midX - overlay.midX) < 2
    }
}

// MARK: - Controller

@MainActor
final class TourCenter: ObservableObject {
    static let shared = TourCenter()

    enum Scope: Equatable { case full, page(Section) }

    /// nil = no tour on screen.
    @Published private(set) var scope: Scope?
    /// Index into `steps`; -1 while the first step is being looked for.
    @Published private(set) var index = -1
    /// Set while the screen changes: the spot waits on this tab until the new screen's controls are in place.
    @Published private(set) var hop: Section?
    private(set) var steps: [Onboarding.Step] = []
    /// Where the current step's spot was when it was shown, for the card while the next screen comes in.
    private(set) var shownSpot: CGRect?
    /// Anchors the tour is looking for right now. Screens open a collapsed part that holds one of them (VPN sections)
    /// and close it again when the tour ends.
    @Published private(set) var reveal: Set<String> = []

    weak var model: AppModel?
    weak var window: NSWindow?
    /// The overlay's frame in window coordinates (the anchors' space).
    var overlay: CGRect = .zero
    private var startSection: Section?
    private var monitor: Any?
    private var ticket = 0

    var current: Onboarding.Step? { steps.indices.contains(index) ? steps[index] : nil }
    /// The screen the tour is on now (the tab that stays lit).
    var page: Section? { hop ?? current?.section }

    func start(_ scope: Scope) {
        guard let model else { return }
        ticket += 1
        startSection = model.section
        switch scope {
        case .full: steps = Onboarding.fullTour(TourSetup(model))
        case .page(let p): steps = Onboarding.pageTour(p, TourSetup(model))
        }
        index = -1
        hop = nil
        shownSpot = nil
        self.scope = scope
        TourAnchors.shared.live = true
        installKeys()
        if scope == .full { index = 0 } else { move(+1) }
    }

    func next() { isLast ? finish() : move(+1) }
    func back() { move(-1) }

    /// Jumps to a step of the screen on show now (the dots).
    func jump(to i: Int) {
        guard steps.indices.contains(i), i != index, steps[i].section == current?.section, available(steps[i]) else { return }
        ticket += 1
        hop = nil
        commit(i)
    }

    func finish() {
        guard scope != nil else { return }
        ticket += 1
        removeKeys()
        // The full tour ends where the user was when it started (Settings, when it was reopened from there).
        if scope == .full {
            if let s = startSection { model?.section = s }
            Onboarding.markDone()
        }
        scope = nil
        index = -1
        hop = nil
        reveal = []
        TourAnchors.shared.live = false
    }

    /// The step can be lit now (its screen is the visible one).
    func available(_ step: Onboarding.Step) -> Bool {
        step.section == nil || TourAnchors.shared.spot(step, overlay: overlay) != nil
    }

    /// No later step is left: those of the visible screen are checked, other screens always have some.
    var isLast: Bool {
        guard index >= 0 else { return false }
        return !steps.indices.contains { i in
            i > index && (steps[i].section != current?.section || available(steps[i]))
        }
    }

    var canGoBack: Bool {
        guard index > 0 else { return false }
        return steps.indices.contains { i in
            i < index && (steps[i].section != current?.section || available(steps[i]))
        }
    }

    /// Steps of the visible screen that can be shown, for the dots.
    var pageSteps: [Int] {
        guard let page = current?.section else { return [] }
        return steps.indices.filter { steps[$0].section == page && ($0 == index || available(steps[$0])) }
    }

    /// Finds the next step in `dir` that can be lit: opens its screen, waits for the screen to come in, skips
    /// steps whose controls are not there.
    private func move(_ dir: Int) {
        guard scope != nil, let model else { return }
        ticket += 1
        let mine = ticket
        let from = index
        Task { @MainActor [weak self] in
            guard let self else { return }
            var i = from + dir
            while self.steps.indices.contains(i) {
                let step = self.steps[i]
                var switched = false
                if let page = step.section, model.section != page {
                    self.hop = page
                    model.section = page
                    switched = true
                    // Hidden screens sit 140 pt aside and slide in with a ~0.45 s spring: read nothing of the new
                    // screen before that is over (the settle check below then wants two equal frames in a row).
                    try? await Task.sleep(for: .milliseconds(480))
                    guard mine == self.ticket else { return }
                }
                if step.section == nil { self.commit(i); return }
                // Ask the screen to open what holds the step's controls (a collapsed section), if it is closed.
                let wanted = Set(step.spot + step.extra)
                let opening = !wanted.isEmpty && TourAnchors.shared.spot(step, overlay: self.overlay) == nil
                if self.reveal != wanted { self.reveal = wanted }
                // Longer when a screen comes in, a section opens, or on the first step (the overlay may only now be laid out).
                let timeout = switched || self.hop != nil ? 1.6 : (opening ? 0.9 : (from < 0 ? 1.0 : 0.35))
                if await self.settle(step, timeout: timeout, ticket: mine) {
                    self.commit(i); return
                }
                guard mine == self.ticket else { return }
                i += dir
            }
            guard mine == self.ticket else { return }
            if dir > 0 { self.finish(); return }
            // Nothing earlier to show: stay, back on the current step's screen.
            self.hop = nil
            if let page = self.current?.section, model.section != page { model.section = page }
        }
    }

    /// True once the step's spot is on screen and has stopped moving (the screen's own transition is over).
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

    private func commit(_ i: Int) {
        shownSpot = TourAnchors.shared.spot(steps[i], overlay: overlay)
        index = i
        hop = nil
    }

    // →/Enter next, ← back, Esc skip. Only for the main window, only while the tour is up.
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

/// Put over RootView's content (`.overlay { OnboardingOverlay() }`). The full tour appears by itself on first run,
/// after the splash; the «?» buttons start a screen's tour through `TourCenter`.
struct OnboardingOverlay: View {
    @Environment(AppModel.self) var model
    @AppStorage(Onboarding.doneKey) private var done = false
    @Environment(\.lanesSplashVisible) private var splashVisible
    @ObservedObject private var center = TourCenter.shared
    /// When this overlay appeared: right after the mode chooser, the tour waits for the chooser to fade out.
    @State private var appeared = Date()

    var body: some View {
        // The dim and the card come in together, once the first step is found; until then the window only stops
        // taking clicks (nothing dark without a card, nothing clickable under a tour about to show).
        let visible = center.scope != nil && center.index >= 0
        ZStack {
            // Always laid out, so the tour knows the window's frame before its first step.
            // Same shape as the tour view's own reader (a GeometryReader past the safe area), so both see one frame.
            GeometryReader { g in
                Color.clear
                    .onChange(of: g.frame(in: .global), initial: true) { _, f in center.overlay = f }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            if visible {
                OnboardingTourView()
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
            TourTiming.afterSettle(since: appeared) {
                guard !UserDefaults.standard.bool(forKey: Onboarding.doneKey), center.scope != .full else { return }
                center.start(.full)
            }
        }
    }
}

private struct OnboardingTourView: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var center = TourCenter.shared
    @ObservedObject private var anchors = TourAnchors.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    /// Card height per step, measured from hidden copies, so the card goes straight to its new size and place.
    @State private var heights: [Int: CGFloat] = [:]
    /// The step the card and the spot show. It trails `center.index`: the old text fades out, then the card and the
    /// spot move with an empty text area, then the new text fades in. Text never moves with the card's frame.
    @State private var shown = -1
    @State private var textOn = false
    /// Reduce Motion: the whole card crossfades in place of moving.
    @State private var cardOn = true
    @State private var sequence = 0
    /// Card width the heights were measured at; the hidden copies are laid out only until every step is measured
    /// (they are costly, and the view updates on every anchor move while screens slide).
    @State private var measuredWidth: CGFloat = 0
    /// New hidden copies on every re-measure: a copy reports its height only when it appears or the height changes,
    /// so clearing `heights` under living copies left them empty and the card fell back to 230 pt, cutting it off.
    @State private var measureKey = UUID()

    private static let maxCardWidth: CGFloat = 380
    /// Room around the lit control.
    private static let pad: CGFloat = TourOverlayMetrics.pad
    private static let margin: CGFloat = 16

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let overlay = geo.frame(in: .global)
            let bounds = CGRect(origin: .zero, size: size)
            // The red corner alert widens the tab bar's side room.
            let alert = TabBarAlert.issue(model: model, troubleSince: .distantPast) != nil
            let step = center.steps.indices.contains(shown) ? center.steps[shown] : nil
            let page = center.hop ?? step?.section
            let first = TourTabBarLayout.spotFrame(page ?? .overview, in: size, alertShown: alert)
            let seed = CGRect(x: first.midX, y: first.midY, width: 0, height: 0)
            let live = step.flatMap { anchors.spot($0, overlay: overlay) }
            // While the screen changes the spot sits on the new tab; the card stays where it was.
            let spot: CGRect? = center.hop != nil ? nil
                : (live ?? (step?.section != nil && shown == center.index ? center.shownSpot : nil))
            let tab = page.map { TourTabBarLayout.spotFrame($0, in: size, alertShown: alert) }
            let spotPad = step.map { anchors.spotPad($0, overlay: overlay) } ?? Self.pad
            let main = center.hop != nil ? (tab ?? seed) : (spot.map { hole($0, in: bounds, pad: spotPad) } ?? seed)
            let extra = center.hop == nil ? step.flatMap { anchors.extra($0, overlay: overlay) }.map { hole($0, in: bounds, pad: 3) } : nil
            // The target's own corner radius plus the padding, so the spot runs parallel to its edges.
            let mainRadius = center.hop != nil || step == nil ? 12 : anchors.spotRadius(step!, overlay: overlay) + spotPad
            let extraRadius = (step.map { anchors.radius($0.extra, overlay: overlay) } ?? Theme.controlRadius) + 3
            let cardWidth = min(Self.maxCardWidth, size.width - Self.margin * 2)
            let cardSize = CGSize(width: cardWidth, height: heights[shown] ?? 230)
            let placed = TourPlacement.place(cardSize, near: spot.map { hole($0, in: bounds, pad: spotPad) },
                                             avoid: [tab, extra].compactMap { $0 },
                                             in: bounds.insetBy(dx: Self.margin, dy: Self.margin))

            ZStack(alignment: .topLeading) {
                dim(main: main, mainRadius: mainRadius, extra: extra ?? CGRect(x: main.midX, y: main.midY, width: 0, height: 0),
                    extraRadius: extraRadius, tab: tab ?? seed)

                ring(main, radius: mainRadius, lit: center.hop != nil || spot != nil, strong: true)
                ring(extra ?? CGRect(x: main.midX, y: main.midY, width: 0, height: 0), radius: extraRadius, lit: extra != nil, strong: false)
                if let tab, tab != main {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1)
                        .frame(width: tab.width, height: tab.height)
                        .position(x: tab.midX, y: tab.midY)
                        .allowsHitTesting(false)
                }

                if shown >= 0 {
                    card(width: cardWidth, height: cardSize.height, caret: placed.caret)
                        .frame(width: cardWidth, height: cardSize.height)
                        .position(x: placed.frame.midX, y: placed.frame.midY)
                        .opacity(cardOn ? 1 : 0)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .background(alignment: .topLeading) {
                if measuredWidth != cardWidth || heights.count < center.steps.count { measurements(width: cardWidth) }
            }
            .onChange(of: cardWidth, initial: true) { _, w in
                if measuredWidth != w { measuredWidth = w; heights = [:]; measureKey = UUID() }
            }
            // Heights are per step index: another screen's tour (or another language) has other cards at those
            // indices, so measure again. Before, the VPN tour borrowed the Web tour's heights and cut its buttons off.
            .onChange(of: center.steps.map(\.title).joined(separator: "\u{1F}") + Lang.current) { _, _ in
                heights = [:]
                measureKey = UUID()
            }
            .animation(motion, value: center.hop)
            .animation(motion, value: heights)
        }
        .onChange(of: center.index, initial: true) { _, i in advance(to: i) }
        .onChange(of: center.hop) { _, hop in
            // Leaving the screen: the text goes first, the card waits with an empty text area.
            if hop != nil, textOn { withAnimation(.easeIn(duration: 0.15)) { textOn = false } }
            // The screen change was called off (nothing to go back to): bring the text back.
            if hop == nil { restoreText(after: 0.4) }
        }
        .ignoresSafeArea()
        .background(WindowReader { center.window = $0 })
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Знакомство с Lanes"))
        .accessibilityAddTraits(.isModal)
    }

    /// Old text out (~0.12 s), then the card and the spot move to the new step with no text, then the new text in.
    /// Reduce Motion: the card fades out, jumps, and fades back in.
    private func advance(to i: Int) {
        sequence += 1
        let mine = sequence
        guard i >= 0 else { return }
        if shown < 0 {
            shown = i
            withAnimation(.easeOut(duration: 0.25)) { textOn = true }
            return
        }
        // Text already gone (the screen was changing): move now, in this same update.
        let moveNow = !reduceMotion && !textOn
        if moveNow { withAnimation(motion) { shown = i } }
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
            if !moveNow { withAnimation(motion) { shown = i } }
            // A fixed wait, not an animation completion: the text comes back even when nothing had to move.
            try? await Task.sleep(for: .milliseconds(360))
            guard mine == sequence else { return }
            withAnimation(.easeOut(duration: 0.2)) { textOn = true }
        }
    }

    /// Safety net: whenever the card rests on the current step without text, the text comes back.
    private func restoreText(after delay: Double) {
        let mine = sequence
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard mine == sequence, center.hop == nil, shown == center.index, shown >= 0, !textOn else { return }
            withAnimation(.easeOut(duration: 0.2)) { textOn = true }
        }
    }

    /// The control's frame with room around it, kept inside the window.
    private func hole(_ r: CGRect, in bounds: CGRect, pad: CGFloat = pad) -> CGRect {
        let h = r.insetBy(dx: -pad, dy: -pad).intersection(bounds.insetBy(dx: 2, dy: 2))
        return h.isNull ? CGRect(x: r.midX, y: r.midY, width: 0, height: 0) : h
    }

    // MARK: Dim and rings

    /// The dark layer with up to three rounded holes (the spot, the control inside it, the screen's tab).
    private func dim(main: CGRect, mainRadius: CGFloat, extra: CGRect, extraRadius: CGFloat, tab: CGRect) -> some View {
        SpotlightDim(main: main, mainRadius: mainRadius, extra: extra, extraRadius: extraRadius, tab: tab)
            .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
            .drawingGroup()
            .contentShape(Rectangle())
            .onTapGesture {}   // the tour owns the window until it is closed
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
            header(shown, measuring: false)
                .padding(.bottom, 12)
            // Only shown once the card has its final size and place: nothing here is moved or cut by the frame.
            content(shown)
                .opacity(textOn ? 1 : 0)
                .offset(y: textOn || reduceMotion ? 0 : 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
                .padding(.top, 16)
        }
        .padding(20)
        .frame(width: width, height: height, alignment: .top)
        .background(Theme.panel, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
        .overlay(alignment: .topLeading) {
            if let caret {
                CaretShape(edge: caret.edge)
                    .fill(Theme.panel)
                    .overlay(CaretShape(edge: caret.edge).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                    .frame(width: caret.edge.isVertical ? 18 : 9, height: caret.edge.isVertical ? 9 : 18)
                    .position(caret.point(width: width, height: height))
                    .transition(.opacity)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
        .shadow(color: Theme.accent.opacity(0.10), radius: 30)
    }

    @ViewBuilder
    private func header(_ i: Int, measuring: Bool) -> some View {
        let step = center.steps.indices.contains(i) ? center.steps[i] : nil
        HStack(alignment: .center, spacing: 8) {
            Group {
            if let s = step?.section {
                HStack(spacing: 6) {
                    Image(systemName: s.icon).font(.system(size: 11, weight: .semibold))
                    Text(s.tabTitle.uppercased()).font(Theme.ui(10, .bold)).tracking(1.1)
                }
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                if step?.setup == true {
                    Text(L("Перед началом"))
                        .font(Theme.ui(10, .medium)).foregroundStyle(Theme.text2)
                        .lineLimit(1)
                } else if center.scope == .full, let n = Onboarding.pages.firstIndex(of: s) {
                    Text(L("Экран \(n + 1) из \(Onboarding.pages.count)"))
                        .font(Theme.ui(10, .medium)).foregroundStyle(Theme.text2)
                        .lineLimit(1)
                }
            } else if measuring {
                Color.clear.frame(width: 52, height: 52).padding(.vertical, 2)
            } else {
                LanesMark(size: 52, animated: true)
                    .padding(.vertical, 2)
            }
            }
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
                    .font(Theme.display(step.section == nil ? 24 : 20, .semibold))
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
                Button(L("Назад")) { center.back() }
                    .buttonStyle(OutlineButtonStyle())
            }
            Button(L(center.isLast ? "Готово" : "Далее")) { center.next() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(height: 30)
    }

    /// One dot per step of the screen on show.
    private var dots: some View {
        let list = center.pageSteps
        return HStack(spacing: 6) {
            ForEach(Array(list.enumerated()), id: \.element) { n, i in
                TourDot(current: i == center.index, number: n + 1, count: list.count) { center.jump(to: i) }
            }
        }
    }

    /// Hidden copies of every step's card at the card's width; their heights size the visible card.
    private func measurements(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(center.steps.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 0) {
                    header(i, measuring: true).padding(.bottom, 12)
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
        .id(measureKey)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Dim shape

/// The whole rect minus up to three rounded holes (they may overlap). The holes animate between steps.
private struct SpotlightDim: Shape {
    var main: CGRect
    var mainRadius: CGFloat
    var extra: CGRect
    var extraRadius: CGFloat
    var tab: CGRect

    typealias RectData = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>

    private static func data(_ r: CGRect) -> RectData {
        AnimatablePair(AnimatablePair(r.origin.x, r.origin.y), AnimatablePair(r.width, r.height))
    }
    private static func rect(_ d: RectData) -> CGRect {
        CGRect(x: d.first.first, y: d.first.second, width: d.second.first, height: d.second.second)
    }

    var animatableData: AnimatablePair<AnimatablePair<RectData, AnimatablePair<CGFloat, CGFloat>>, AnimatablePair<RectData, RectData>> {
        get {
            AnimatablePair(AnimatablePair(Self.data(main), AnimatablePair(mainRadius, extraRadius)),
                           AnimatablePair(Self.data(extra), Self.data(tab)))
        }
        set {
            main = Self.rect(newValue.first.first)
            mainRadius = newValue.first.second.first
            extraRadius = newValue.first.second.second
            extra = Self.rect(newValue.second.first)
            tab = Self.rect(newValue.second.second)
        }
    }

    /// Even-odd: the window rect plus each hole. A hole that overlaps another (the extra spot inside the main one)
    /// is left out, so the overlap stays clear; no path booleans per animation frame (they made the move stutter).
    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        var added: [CGRect] = []
        for (r, radius) in [(main, mainRadius), (extra, extraRadius), (tab, 12)] where r.width > 0.5 && r.height > 0.5 {
            guard !added.contains(where: { $0.intersects(r) }) else { continue }
            p.addRoundedRect(in: r, cornerSize: CGSize(width: min(radius, r.width / 2, r.height / 2),
                                                       height: min(radius, r.width / 2, r.height / 2)), style: .continuous)
            added.append(r)
        }
        return p
    }
}

// MARK: - Card placement

enum TourPlacement {
    struct Caret {
        /// The card's edge the caret sits on (it points out of it, at the spot).
        var edge: Edge
        /// Position along that edge, from the card's left or top.
        var offset: CGFloat

        func point(width: CGFloat, height: CGFloat) -> CGPoint {
            switch edge {
            case .top: return CGPoint(x: offset, y: -4)
            case .bottom: return CGPoint(x: offset, y: height + 4)
            case .leading: return CGPoint(x: -4, y: offset)
            case .trailing: return CGPoint(x: width + 4, y: offset)
            }
        }
    }

    /// Next to the spot — below, above, right or left, whichever fits inside `bounds` without covering it; tall spots
    /// try the sides first. Centred when there is no spot.
    static func place(_ card: CGSize, near spot: CGRect?, avoid: [CGRect], in bounds: CGRect, gap: CGFloat = 14) -> (frame: CGRect, caret: Caret?) {
        let w = card.width, h = card.height
        guard let t = spot, t.width > 1, t.height > 1 else {
            return (CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h), nil)
        }
        func x(_ v: CGFloat) -> CGFloat { min(max(v, bounds.minX), max(bounds.minX, bounds.maxX - w)) }
        func y(_ v: CGFloat) -> CGFloat { min(max(v, bounds.minY), max(bounds.minY, bounds.maxY - h)) }
        let below = CGRect(x: x(t.midX - w / 2), y: t.maxY + gap, width: w, height: h)
        let above = CGRect(x: x(t.midX - w / 2), y: t.minY - gap - h, width: w, height: h)
        let right = CGRect(x: t.maxX + gap, y: y(t.midY - h / 2), width: w, height: h)
        let left = CGRect(x: t.minX - gap - w, y: y(t.midY - h / 2), width: w, height: h)
        let tall = t.height > bounds.height * 0.42
        let options: [(CGRect, Edge)] = tall
            ? [(right, .leading), (left, .trailing), (below, .top), (above, .bottom)]
            : [(below, .top), (above, .bottom), (right, .leading), (left, .trailing)]
        let room = bounds.insetBy(dx: -0.5, dy: -0.5)
        let fitting = options.filter { room.contains($0.0) && !$0.0.intersects(t) }
        // Among the sides that fit, the one covering the least of the other lit areas (none, ideally); order breaks ties.
        func covered(_ r: CGRect) -> CGFloat {
            avoid.reduce(0) { sum, a in let i = a.intersection(r); return sum + (i.isNull ? 0 : i.width * i.height) }
        }
        let pick = fitting.enumerated().min { a, b in
            let ca = covered(a.element.0), cb = covered(b.element.0)
            return ca == cb ? a.offset < b.offset : ca < cb
        }?.element ?? {
            // Nothing fits: the side with the most room, pushed inside the window.
            let space: [(CGFloat, CGRect, Edge)] = [
                (bounds.maxY - t.maxY, CGRect(x: x(below.minX), y: y(below.minY), width: w, height: h), .top),
                (t.minY - bounds.minY, CGRect(x: x(above.minX), y: y(above.minY), width: w, height: h), .bottom),
                (bounds.maxX - t.maxX, CGRect(x: x(right.minX), y: y(right.minY), width: w, height: h), .leading),
                (t.minX - bounds.minX, CGRect(x: x(left.minX), y: y(left.minY), width: w, height: h), .trailing),
            ]
            let best = space.max { $0.0 < $1.0 }!
            return (best.1, best.2)
        }()
        let f = pick.0
        let caret: Caret
        switch pick.1 {
        case .top, .bottom: caret = Caret(edge: pick.1, offset: min(max(t.midX - f.minX, 26), w - 26))
        case .leading, .trailing: caret = Caret(edge: pick.1, offset: min(max(t.midY - f.minY, 26), h - 26))
        }
        // No caret when the card had to sit over the spot.
        return (f, f.intersects(t) ? nil : caret)
    }
}

/// Small triangle on the card's edge, pointing out of it at the lit control.
private struct CaretShape: Shape {
    var edge: Edge

    func path(in rect: CGRect) -> Path {
        var p = Path()
        // Open path: the stroke draws the two slanted sides only, not the base on the card's border.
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

private extension Edge {
    var isVertical: Bool { self == .top || self == .bottom }
}

// MARK: - Step dot

/// One step dot on a tour card (both tours): a button that jumps to the step, read out as «Шаг N из M».
struct TourDot: View {
    var current: Bool
    var number: Int
    var count: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule()
                .fill(current ? Theme.accent : Theme.lineStrong)
                .frame(width: current ? 16 : 6, height: 6)
                .shadow(color: current ? Theme.accent.opacity(0.6) : .clear, radius: 4)
                .padding(.vertical, 6)
                .contentShape(Rectangle().inset(by: -3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Шаг \(number) из \(count)"))
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

// MARK: - «?» button

/// Small «?» for a screen's top row: runs that screen's part of the tour.
struct TourHelpButton: View {
    var page: Section
    @State private var hover = false

    var body: some View {
        Button { Onboarding.showPage(page) } label: {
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
        .tourAnchor("help.\(page.rawValue)", radius: 6)
    }
}

/// Hands back the hosting NSWindow (for the tour's key monitor).
private struct WindowReader: NSViewRepresentable {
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
