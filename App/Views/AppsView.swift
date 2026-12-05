import SwiftUI
import AppKit

struct AppsView: View {
    @Environment(AppModel.self) var model
    @State private var query = ""
    @State private var filter = 0
    @State private var statusFilter: StatusFilter = .all
    @State private var sort: SortKey = .status
    @State private var ascending = true
    /// Measured width of the «Остальные приложения» label: the default-route picker under it is exactly as wide.
    @State private var defaultLabelWidth: CGFloat = 150
    /// App speeds the traffic order was taken from, at the last click on a sort: rows don't jump with every poll.
    @State private var sortRates: [String: Double] = [:]
    @State private var scanning = false

    enum SortKey { case name, status, traffic }

    /// From this list width on, rows go in two columns side by side.
    static let twoColumnWidth: CGFloat = 1060
    static let statusWidth: CGFloat = 170
    static let trafficWidth: CGFloat = 80
    static let rowHeight: CGFloat = 46
    /// Single column on a narrower window: the name stops growing here, so status and traffic stay near it.
    static let singleNameMax: CGFloat = 420

    /// One line of the list: an installed app, or a rule whose app is no longer in /Applications.
    struct Item: Identifiable {
        var id: String
        var name: String
        var sub: String
        var path: String
        var reason: String?
        var current: RouteTarget?
        var orphan: AppRoute?
        var app: CatalogApp?
    }

    var body: some View {
        let items = sorted(visibleItems)

        VStack(alignment: .leading, spacing: Theme.gap) {
            // Shows only when there is an error to report.
            ScreenHeader(title: "Приложения")
            HStack(alignment: .bottom, spacing: Theme.gap) {
                ThemedField(label: "Поиск", text: $query, placeholder: "Название или bundle id").frame(maxWidth: 320)
                    .tourAnchor("apps.search")
                VStack(alignment: .leading, spacing: 5) {
                    CapsLabel(text: "Показать", size: 9)
                    Tabs(items: ["Все", "С правилом"], selection: $filter).frame(height: 30)
                }
                .tourAnchor("apps.show")
                Spacer(minLength: Theme.gap)
                Button(L("Добавить программу"), action: addProgram)
                    .buttonStyle(OutlineButtonStyle())
                    .help(L("Любая программа, файл или папка: например консольная утилита, скрипт или приложение не из /Applications"))
                Button(action: rescan) {
                    HStack(spacing: 6) {
                        if scanning { ProgressView().controlSize(.mini) }
                        Text(L("Обновить список")).lineLimit(1).fixedSize()
                    }
                }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(scanning)
                    .help(L("Заново найти программы в /Applications, например только что установленные"))
                    .tourAnchor("apps.rescan", onEdge: true)
                VStack(alignment: .leading, spacing: 5) {
                    // Caps labels start at the control's own edge (owner's rule).
                    CapsLabel(text: "Остальные приложения", size: 9)
                        .fixedSize()
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { defaultLabelWidth = g.size.width }
                                .onChange(of: g.size.width) { _, w in defaultLabelWidth = w }
                        })
                    // As wide as the label above it, but never too narrow for a country name ("All other apps" is short
                    // in English). The field is 28 pt high: sit it on the 30 pt row's bottom, level with the button's bottom edge.
                    TargetMenu(current: model.plan.defaultTarget, style: .field, width: max(defaultLabelWidth, 176)) { if let t = $0 { model.setDefault(t) } }
                        .frame(height: 30, alignment: .bottom)
                        .help(L("Куда идут программы без своего правила. Надёжнее всего: весь трафик через сервер, нужное — напрямую."))
                }
                .tourAnchor("apps.default")
                TourHelpButton(page: .apps).frame(height: 30)
            }
            GeometryReader { geo in
                let two = geo.size.width >= Self.twoColumnWidth
                let nameMax: CGFloat? = two ? nil : Self.singleNameMax
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        if two {
                            HStack(spacing: 0) {
                                header(nameMax: nil)
                                Rectangle().fill(Theme.line).frame(width: 1, height: 18)
                                header(nameMax: nil)
                            }
                            .frame(height: 32)
                            .overlay(alignment: .bottom) { Divider1() }
                        } else {
                            header(nameMax: nameMax)
                                .frame(height: 32)
                                .overlay(alignment: .bottom) { Divider1() }
                        }
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: two ? 2 : 1), spacing: 0) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                    // Dividers only between rows: none under a row with nothing below it in its column.
                                    row(item, nameMax: nameMax, divider: i + (two ? 2 : 1) < items.count)
                                        // The divider between the two columns.
                                        .overlay(alignment: .trailing) {
                                            if two && i % 2 == 0 { Rectangle().fill(Theme.line).frame(width: 1) }
                                        }
                                }
                            }
                            if items.isEmpty {
                                EmptyHint(text: filter == 1 && model.plan.apps.isEmpty && query.isEmpty
                                          ? "Правил пока нет. Надёжнее всего: весь трафик через сервер, нужное — напрямую."
                                          : "Ничего не найдено").padding(14)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .tourAnchor("page.apps")
        .onAppear { sortRates = model.appRates }
    }

    /// Reads the app folders off the main thread; the button spins meanwhile.
    private func rescan() {
        scanning = true
        Task {
            let apps = await Task.detached(priority: .userInitiated) { AppCatalog.scan() }.value
            WebKitCheck.shared.forget()
            model.catalog = apps
            scanning = false
        }
    }

    /// Any app, program file or folder: it gets a rule on the current default route, then a route of its own below.
    private func addProgram() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = L("Добавить")
        panel.message = L("Выберите приложение, программу или папку")
        guard panel.runModal() == .OK, let url = panel.url?.resolvingSymlinksInPath() else { return }
        let app = url.pathExtension == "app" ? AppCatalog.describe(url) : nil
        let entry = app ?? CatalogApp(bundleID: url.path, name: url.lastPathComponent, url: url)
        if model.route(for: entry) == nil { model.assign(entry, to: model.plan.defaultTarget) }
        query = entry.name
        filter = 0
    }

    /// Where a program lives, short: ~ for the home folder.
    static func shortPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    // MARK: Data

    private var visibleItems: [Item] {
        let assigned = Set(model.plan.apps.map(\.bundlePath))
        // Routes whose app is no longer in /Applications.
        // Rules outside the app folders: a program added by hand (shown with its path), or an app that is gone.
        let orphans = model.plan.apps.filter { r in !model.catalog.contains { $0.url.path == r.bundlePath } }
            .map { r in Item(id: "route:" + r.id.uuidString, name: r.displayName,
                             sub: FileManager.default.fileExists(atPath: r.bundlePath) ? Self.shortPath(r.bundlePath) : "Не найдено в /Applications",
                             path: r.bundlePath, reason: nil, current: r.target, orphan: r) }
        let apps = model.catalog.filter { filter == 0 || assigned.contains($0.url.path) }
            .map { a in Item(id: a.id, name: a.name, sub: a.bundleID, path: a.url.path, reason: a.unsupportedReason,
                             current: model.route(for: a)?.target, app: a) }
        // Programs seen going online that are in neither list: they can get a route right here.
        let catalogPaths = Set(model.catalog.map(\.url.path))
        let seen = filter == 1 ? [] : model.seenPrograms.keys
            .filter { !assigned.contains($0) && !catalogPaths.contains($0) }
            .map { path -> Item in
                let url = URL(fileURLWithPath: path)
                let a = (url.pathExtension == "app" ? AppCatalog.describe(url) : nil)
                    ?? CatalogApp(bundleID: path, name: url.lastPathComponent, url: url)
                return Item(id: "seen:" + path, name: a.name, sub: Self.shortPath(path), path: path, reason: nil, current: nil, app: a)
            }
        return (orphans + apps + seen).filter { item in
            (query.isEmpty || item.name.localizedCaseInsensitiveContains(query) || item.sub.localizedCaseInsensitiveContains(query)
                || (item.app?.bundleID.localizedCaseInsensitiveContains(query) ?? false))
                && (statusFilter == .all || (item.reason == nil && statusFilter.matches(item.current)))
        }
    }

    /// Status order: outputs as on the VPN tab, then direct, block, default, unavailable.
    private func statusRank(_ item: Item) -> Int {
        if item.reason != nil { return 10_000 }
        switch item.current {
        case .exit(let id): return model.orderedExits.firstIndex { $0.id == id } ?? 9_000
        case .direct: return 9_001
        case .block: return 9_002
        case nil: return 9_003
        }
    }

    private func rate(_ item: Item) -> Double { model.appRates[item.path] ?? 0 }
    private func sortRate(_ item: Item) -> Double { sortRates[item.path] ?? 0 }

    private func sorted(_ items: [Item]) -> [Item] {
        let byName = { (a: Item, b: Item) -> Bool in a.name.localizedStandardCompare(b.name) == .orderedAscending }
        switch sort {
        case .name:
            return items.sorted { ascending ? byName($0, $1) : byName($1, $0) }
        case .status:
            let rank = Dictionary(items.map { ($0.id, statusRank($0)) }, uniquingKeysWith: { a, _ in a })
            return items.sorted { a, b in
                let ra = rank[a.id] ?? 0, rb = rank[b.id] ?? 0
                if ra != rb { return ascending ? ra < rb : ra > rb }
                return byName(a, b)
            }
        case .traffic:
            return items.sorted { a, b in
                let ra = sortRate(a), rb = sortRate(b)
                if ra != rb { return ascending ? ra < rb : ra > rb }
                return byName(a, b)
            }
        }
    }

    private func pick(_ key: SortKey) {
        sortRates = model.appRates
        if sort == key { ascending.toggle() } else {
            sort = key
            // Traffic starts with the busiest, names and statuses from the top.
            ascending = key != .traffic
        }
    }

    // MARK: WebKit

    static let webKitLong = "Встроенные в приложение веб-страницы (например, превью ссылок) macOS загружает отдельно, и это правило на них не действует: они идут по маршруту «Остальные приложения»."

    /// Sent to a server or blocked while the rest go elsewhere: its web pages would still take the default route.
    private func webKitWarning(_ item: Item) -> Bool {
        guard item.reason == nil, item.app != nil, let t = item.current, t != model.plan.defaultTarget, t != .direct else { return false }
        return WebKitCheck.shared.linksWebKit(item.path) == true
    }

    // MARK: Views

    private func header(nameMax: CGFloat?) -> some View {
        HStack(spacing: 10) {
            SortHeader(title: "Приложение", active: sort == .name, ascending: ascending) { pick(.name) }
                .padding(.leading, 34)
                .frame(maxWidth: nameMax ?? .infinity, alignment: .leading)
            HStack(spacing: 8) {
                SortHeader(title: "Статус", active: sort == .status, ascending: ascending) { pick(.status) }
                StatusFilterMenu(filter: $statusFilter, includeUnset: true, title: "Все", maxWidth: 90)
            }
            .frame(width: Self.statusWidth, alignment: .leading)
            .tourAnchor("apps.statusHeader")
            SortHeader(title: "Трафик", active: sort == .traffic, ascending: ascending) { pick(.traffic) }
                .frame(width: Self.trafficWidth, alignment: .leading)
            if nameMax != nil { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
    }

    private func row(_ item: Item, nameMax: CGFloat?, divider: Bool = true) -> some View {
        HStack(spacing: 10) {
            AppIcon(path: item.path, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.name).font(Theme.ui(12, .semibold)).lineLimit(1).truncationMode(.tail)
                    // A quiet mark, not a line in place of the bundle id: the risk is real but small.
                    if webKitWarning(item) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.warning).help(L(Self.webKitLong))
                            .accessibilityLabel(L(Self.webKitLong))
                    }
                }
                // The bundle id in mono; «not found» and Safari's reason are words.
                Text(item.reason.map(L) ?? L(item.sub))
                    .font(item.app != nil && item.reason == nil ? Theme.mono(10) : Theme.ui(10))
                    .foregroundStyle(item.reason == nil ? Theme.text2 : Theme.warning)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: nameMax.map { $0 - 34 } ?? .infinity, alignment: .leading)
            .help(item.name + "\n" + (item.reason.map(L) ?? (webKitWarning(item) ? L(Self.webKitLong) : L(item.sub))))
            Group {
                if item.reason == nil {
                    TargetMenu(current: item.current, allowUnset: true, unsetLabel: "По умолчанию", maxLabelWidth: 118, style: .inline) { target in
                        if let r = item.orphan { model.setRoute(r.id, to: target) }
                        else if let a = item.app { model.assign(a, to: target) }
                    }
                } else {
                    Text(L("недоступно")).font(Theme.ui(11)).foregroundStyle(Theme.axis)
                }
            }
            .frame(width: Self.statusWidth, alignment: .leading)
            .tourAnchor(item.reason == nil ? "apps.route" : nil)
            Group {
                let r = rate(item)
                if r > 0 {
                    Text(OverviewView.rate(r)).font(Theme.display(12)).foregroundStyle(Theme.accent).monospacedDigit()
                } else {
                    Text("—").font(Theme.display(12)).foregroundStyle(Theme.axis)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: Self.trafficWidth, alignment: .leading)
            if nameMax != nil { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 14).frame(height: Self.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { if divider { Divider1() } }
    }
}
