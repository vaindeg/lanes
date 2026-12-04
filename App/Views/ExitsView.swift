import SwiftUI
import AppKit

struct ExitsView: View {
    @Environment(AppModel.self) var model
    @State private var editing: ExitDraft?
    /// The card or the section header being dragged (only one at a time).
    @State private var dragging: UUID?
    @State private var draggingSection: String?
    // Section layout is a UI preference, kept out of AppModel: order, collapsed sections, custom names.
    @AppStorage("exitSections.order") private var orderRaw = ""
    @AppStorage("exitSections.collapsed") private var collapsedRaw = ""
    @AppStorage("exitSections.names") private var namesRaw = ""
    @State private var renaming: Block?
    @State private var newName = ""
    /// Sections the tour opened to show what is inside; closed again when the tour ends.
    @ObservedObject private var tour = TourCenter.shared
    @State private var openedForTour: Set<String> = []

    /// One titled block of exits: proxies, one subscription, servers added by link, auto groups.
    struct Block: Identifiable {
        let id: String          // "proxy", "vless", "groups" or "sub-<uuid>"
        let defaultTitle: String
        let exits: [ExitProfile]
        let sub: SubscriptionInfo?

        var symbol: String {
            if sub != nil { return SectionGlyph.subscription }
            switch id {
            case "proxy": return "network"
            case "groups": return "arrow.triangle.2.circlepath"
            default: return "link"
            }
        }
        /// Section glyph tint: subscriptions gold, auto groups violet, the rest accent.
        var tint: Color { sub != nil ? Theme.gold : id == "groups" ? Theme.violet : Theme.accent }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            topRow
            if model.plan.exits.isEmpty && model.subscriptions.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("Добавьте первый сервер").uppercased()).font(Theme.ui(12, .bold)).tracking(0.8)
                        Text(L("Три способа: ссылка на подписку VPN (https://…), ссылка на один сервер (vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess://, wireguard://) или обычный прокси «IP:порт:логин:пароль»."))
                            .font(Theme.ui(11)).foregroundStyle(Theme.text2)
                        HStack {
                            Button(L("Подписка")) { editing = ExitDraft(mode: .subscription) }.buttonStyle(PrimaryButtonStyle())
                            Button(L("Ссылка")) { editing = ExitDraft(mode: .link) }.buttonStyle(OutlineButtonStyle())
                            Button(L("Прокси")) { editing = ExitDraft(mode: .proxy) }.buttonStyle(OutlineButtonStyle())
                        }
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    if !model.plan.exits.isEmpty && !model.engineRunning {
                        Text(L("VPN выключен: «Пинг» меряет задержку до сервера (TCP), внешний IP виден при включённом VPN."))
                            .font(Theme.ui(10)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let error = model.subsLoadError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger)
                            Text(L(error)).font(Theme.ui(11)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Theme.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.danger.opacity(0.35), lineWidth: 1))
                    }
                    if model.subscriptions.count > 1 { SubscriptionsTotal() }
                    ForEach(blocks) { b in section(b).tourAnchor(b.id == "groups" ? "vpn.groups" : nil, radius: Theme.cardRadius) }
                }
            }
            .onDrop(of: [.text], isTargeted: nil) { _ in dragging = nil; draggingSection = nil; return true }
            Spacer(minLength: 0)
        }
        .sheet(item: $editing) { draft in ExitEditor(draft: draft).environment(model) }
        .onChange(of: tour.reveal) { _, ids in openForTour(ids) }
        .onChange(of: tour.scope == nil) { _, ended in
            guard ended, !openedForTour.isEmpty else { return }
            let c = collapsed.union(openedForTour)
            openedForTour = []
            withAnimation(.easeInOut(duration: 0.18)) { collapsedRaw = c.sorted().joined(separator: ",") }
        }
        .alert(L("Переименовать раздел"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("Название"), text: $newName)
            Button(L("Сохранить")) { if let b = renaming { setName(b.id, newName) } }
            Button(L("Как было")) { if let b = renaming { setName(b.id, "") } }
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(L("Название видно только в Lanes."))
        }
        .tourAnchor("page.exits")
    }

    // MARK: Top row

    /// One row: a summary of all exits on the left, the actions on the right.
    private var topRow: some View {
        HStack(alignment: .center, spacing: 12) {
            // Inset like the section headers' content (12 pt), so the summary starts on one line with the chevrons.
            if !model.plan.exits.isEmpty {
                ExitsSummary(exits: model.plan.exits).tourAnchor("vpn.summary", radius: 4).padding(.leading, 12)
            }
            // Errors show in `ErrorBanner` over the screen (wrapped, selectable), not cut to one line here.
            Spacer(minLength: 12)
            Button(L("Проверить все")) { model.trace("нажато «Проверить все»"); model.checkAll() }
                .buttonStyle(OutlineButtonStyle()).disabled(model.plan.exits.isEmpty)
                .tourAnchor("vpn.checkAll", onEdge: true)
            Button(L("Добавить сервер")) { editing = ExitDraft() }.buttonStyle(PrimaryButtonStyle())
                .tourAnchor("vpn.add", onEdge: true)
            TourHelpButton(page: .exits)
        }
        .frame(height: 30)
    }

    // MARK: Sections

    /// Default order: proxies, subscriptions, servers added by link, auto groups. Then the user's order on top of it.
    private var blocks: [Block] {
        let ordered = model.orderedExits
        let owner: [UUID: UUID] = Dictionary(ordered.compactMap { e in model.subscription(of: e).map { (e.id, $0.id) } }, uniquingKeysWith: { a, _ in a })
        let own = ordered.filter { owner[$0.id] == nil }
        var list = [Block(id: "proxy", defaultTitle: "Прокси", exits: own.filter { !$0.isGroup && $0.proxy != nil }, sub: nil)]
        list += model.subscriptions.map { s in
            Block(id: "sub-" + s.id.uuidString, defaultTitle: s.title, exits: ordered.filter { owner[$0.id] == s.id }, sub: s)
        }
        list.append(Block(id: "vless", defaultTitle: "Серверы", exits: own.filter { !$0.isGroup && $0.proxy == nil }, sub: nil))
        list.append(Block(id: "groups", defaultTitle: "Авто-группы", exits: own.filter(\.isGroup), sub: nil))
        list = list.filter { $0.sub != nil || !$0.exits.isEmpty }

        // Sections the user has placed keep their place; new ones go right after their default neighbour.
        let rank = Dictionary(orderRaw.split(separator: ",").map(String.init).enumerated().map { ($1, Double($0)) }, uniquingKeysWith: { a, _ in a })
        var last = -1.0, step = 0.0
        let keyed = list.map { b -> (Double, Block) in
            if let r = rank[b.id] { last = r; step = 0; return (r, b) }
            step += 0.001
            return (last + step, b)
        }
        return keyed.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: ",").map(String.init)) }

    private var names: [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: Data(namesRaw.utf8))) ?? [:]
    }

    /// Built-in section names are translated; a subscription's own title and the user's names are shown as they are.
    private func title(_ b: Block) -> String { names[b.id] ?? (b.sub == nil ? L(b.defaultTitle) : b.defaultTitle) }

    private func toggle(_ id: String) {
        var c = collapsed
        if c.contains(id) { c.remove(id) } else { c.insert(id) }
        withAnimation(.easeInOut(duration: 0.18)) { collapsedRaw = c.sorted().joined(separator: ",") }
    }

    /// The tour looks for the subscription panel or an output card: open the first section that has one, when every
    /// such section is collapsed.
    private func openForTour(_ ids: Set<String>) {
        let list = blocks
        var pick: Block?
        if ids.contains("vpn.sub"), !list.contains(where: { $0.sub != nil && !collapsed.contains($0.id) }) {
            pick = list.first { $0.sub != nil }
        } else if ids.contains("vpn.card"), !list.contains(where: { !$0.exits.isEmpty && !collapsed.contains($0.id) }) {
            pick = list.first { !$0.exits.isEmpty }
        }
        guard let b = pick, collapsed.contains(b.id) else { return }
        openedForTour.insert(b.id)
        var c = collapsed
        c.remove(b.id)
        withAnimation(.easeInOut(duration: 0.18)) { collapsedRaw = c.sorted().joined(separator: ",") }
    }

    /// Puts section `id` where `target` is (live, while its header is dragged).
    private func moveSection(_ id: String, onto target: String) {
        guard id != target else { return }
        var ids = blocks.map(\.id)
        guard let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return }
        ids.remove(at: from)
        ids.insert(id, at: to)
        withAnimation(.easeInOut(duration: 0.18)) { orderRaw = ids.joined(separator: ",") }
    }

    private func setName(_ id: String, _ name: String) {
        var n = names
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        n[id] = trimmed.isEmpty ? nil : trimmed
        namesRaw = (try? String(data: JSONEncoder().encode(n), encoding: .utf8)) ?? ""
        renaming = nil
    }

    /// Every section is the same panel: a 44 pt header bar, and when expanded its content below a hairline, inside the same border.
    private func section(_ b: Block) -> some View {
        let isCollapsed = collapsed.contains(b.id)
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader(b, collapsed: isCollapsed)
            if !isCollapsed {
                Divider1()
                VStack(alignment: .leading, spacing: Theme.gap) {
                    if let s = b.sub { SubscriptionPanel(sub: s).tourAnchor("vpn.sub", onEdge: true) }
                    if b.exits.isEmpty {
                        Text(L("Серверы этой подписки появятся здесь после «Обновить»."))
                            .font(Theme.ui(10)).foregroundStyle(Theme.text2)
                    } else {
                        exitGrid(b)
                    }
                }
                .padding(Theme.gap)
            }
        }
        .background(shape.fill(Theme.panel.opacity(0.35)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(draggingSection == b.id ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1))
        .opacity(draggingSection == b.id ? 0.5 : 1)
        .onDrop(of: [.text], delegate: SectionDropDelegate(target: b.id, dragging: $draggingSection, move: moveSection))
    }

    private func sectionHeader(_ b: Block, collapsed: Bool) -> some View {
        let name = title(b)
        return HStack(spacing: 10) {
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.text2)
                .rotationEffect(.degrees(collapsed ? 0 : 90))
                .frame(width: 12)
            SectionGlyph(symbol: b.symbol, tint: b.tint, size: 26)
            Text(name.uppercased()).font(Theme.display(15, .medium)).lineLimit(1).truncationMode(.tail)
                .layoutPriority(1)
            Text("\(b.exits.count)").font(Theme.display(13, .medium)).foregroundStyle(Theme.accent).fixedSize()
            meta(b, collapsed: collapsed)
            Spacer(minLength: 8)
            if let s = b.sub, model.refreshingSubs.contains(s.id) { ProgressView().controlSize(.mini) }
            Menu {
                Button(L("Переименовать…")) { newName = name; renaming = b }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.text2)
                    .frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(L("Название раздела"))
            .accessibilityLabel(L("Действия с разделом «\(name)»"))
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Theme.panel)
        .contentShape(Rectangle())
        .onTapGesture { toggle(b.id) }
        .onDrag {
            dragging = nil
            draggingSection = b.id
            return NSItemProvider(object: "lanes-section:\(b.id)" as NSString)
        }
        .help(L(collapsed ? "Развернуть" : "Свернуть") + " · " + L("перетащите, чтобы изменить порядок"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name), " + L("серверов") + ": \(b.exits.count)")
        .accessibilityValue(L(collapsed ? "свёрнуто" : "развёрнуто"))
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityAction { toggle(b.id) }
        .tourAnchor("vpn.section", radius: Theme.cardRadius)
    }

    /// After the count, subscriptions only: a failed refresh, or while collapsed the traffic left and the end date
    /// (expanded, the usage block below shows them). Other sections show nothing here.
    @ViewBuilder private func meta(_ b: Block, collapsed: Bool) -> some View {
        if let s = b.sub, s.lastError != nil {
            Text(L("не обновилась")).font(Theme.ui(11)).foregroundStyle(Theme.danger).lineLimit(1)
                .help(L(s.lastError ?? ""))
        } else if let s = b.sub, collapsed, !Self.summary(s).isEmpty {
            Text(Self.summary(s)).font(Theme.ui(11, .medium)).foregroundStyle(Theme.text).lineLimit(1)
        }
    }

    /// Collapsed subscription: traffic left and the end date, one line.
    static func summary(_ s: SubscriptionInfo) -> String {
        var parts: [String] = []
        if let left = s.left { parts.append(L("осталось \(AppModel.gb(left))")) } else if s.total == 0 { parts.append(L("без лимита")) }
        if let e = s.expire { parts.append(L("до \(e.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Lang.locale)))")) }
        return parts.joined(separator: " · ")
    }

    /// As many 260 pt cards per row as fit: 4 at the default 1180 pt window, 3 at the 1000 pt minimum.
    private func exitGrid(_ b: Block) -> some View {
        let scope = Set(b.exits.map(\.id))
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
            ForEach(b.exits) { e in
                ExitCard(exit: e, retired: b.sub != nil && model.isRetired(e)) { editing = ExitDraft(editing: e) }
                    .opacity(dragging == e.id ? 0.35 : 1)
                    .onDrag {
                        draggingSection = nil
                        dragging = e.id
                        return NSItemProvider(object: e.id.uuidString as NSString)
                    }
                    .onDrop(of: [.text], delegate: CardDropDelegate(target: e.id, section: b.id, scope: scope,
                                                                    dragging: $dragging, draggingSection: $draggingSection,
                                                                    model: model, moveSection: moveSection))
            }
        }
    }
}

/// «6 из 8 в работе», from the latest checks. No average latency: it says nothing useful.
struct ExitsSummary: View {
    @Environment(AppModel.self) var model
    var exits: [ExitProfile]

    var body: some View {
        let health = exits.map { model.health[$0.id] }
        let ok = health.filter { $0?.tone == .ok }.count
        let checked = health.contains { ($0?.tone ?? .neutral) != .neutral }
        HStack(spacing: 6) {
            // «10 из 10 в работе» in one phrase, like the dashboard; before the first check, how many there are.
            if checked {
                StatusDot(tone: ok == exits.count ? .ok : ok == 0 ? .blocked : .checking, glow: false)
                Text(L("\(ok) из \(exits.count) в работе")).foregroundStyle(Theme.text)
            } else {
                Text(Plural.count(exits.count, "сервер", "сервера", "серверов")).foregroundStyle(Theme.text)
                dot
                Text(L("ещё не проверены")).foregroundStyle(Theme.text2)
            }
        }
        .font(Theme.ui(12, .medium))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var dot: some View { Text("·").foregroundStyle(Theme.axis) }
}

/// Counted words: Russian picks one of three forms; English uses the first form only for 1.
/// The phrase goes through `L`, so each form has a "%@ …" template in L10nTable+VPN.
enum Plural {
    static func count(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let form: String
        if !Lang.isRU {  // English, and Chinese (whose table gives all three forms the same text)
            form = n == 1 ? one : many
        } else {
            let m10 = n % 10, m100 = n % 100
            form = m10 == 1 && m100 != 11 ? one : (2...4).contains(m10) && !(12...14).contains(m100) ? few : many
        }
        return L("\(n) \(form)")
    }
}

/// Live reordering of sections while a header is dragged over another section.
struct SectionDropDelegate: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let move: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target else { return }
        move(d, target)
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

/// Cards trade places only within their own section; a section header dragged over a card moves that card's section.
struct CardDropDelegate: DropDelegate {
    let target: UUID
    let section: String
    let scope: Set<UUID>
    @Binding var dragging: UUID?
    @Binding var draggingSection: String?
    let model: AppModel
    let moveSection: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        if let s = draggingSection { moveSection(s, section); return }
        guard let d = dragging, d != target, scope.contains(d) else { return }
        withAnimation(.easeInOut(duration: 0.18)) { model.moveExit(d, onto: target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        if let d = dragging, let pos = model.orderedExits.firstIndex(where: { $0.id == d }) {
            model.trace("сервер «\(model.exit(d)?.name ?? "?")» перемещён на место \(pos + 1)")
        }
        dragging = nil
        draggingSection = nil
        return true
    }
}

/// Small bordered button for cards and the subscription row: 24 pt high, 10 pt caps.
struct CompactButtonStyle: ButtonStyle {
    var color: Color = Theme.text
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(10, .semibold)).tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).frame(height: 24)
            .background(configuration.isPressed ? Theme.field : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineStrong, lineWidth: 1))
    }
}

/// Square icon button, 24 pt.
struct IconButton: View {
    var symbol: String
    var help: String
    var color: Color = Theme.text2
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(IconButtonStyle())
        .help(L(help))
        .accessibilityLabel(L(help))
    }
}

private struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.field : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineStrong, lineWidth: 1))
    }
}

/// One line over several subscriptions: traffic left in all of them and the nearest end date.
struct SubscriptionsTotal: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let subs = model.subscriptions
        let limited = subs.filter { ($0.total ?? 0) > 0 }
        let left = limited.compactMap(\.left).reduce(0, +)
        let nearest = subs.compactMap(\.expire).min()
        HStack(spacing: 18) {
            CapsLabel(text: "Подписки: \(subs.count)", size: 10)
            // «осталось 12 ГБ» as one phrase, so English can say "12 GB left".
            Text((limited.isEmpty ? L("без лимита") : L("осталось \(AppModel.gb(left))")) + (limited.count < subs.count && !limited.isEmpty ? " + " + L("без лимита") : ""))
                .font(Theme.ui(11, .medium))
            if let d = nearest {
                Text(L("ближайшая заканчивается") + " " + d.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Lang.locale))).font(Theme.ui(11)).foregroundStyle(Theme.text2)
            }
            Spacer()
        }
    }
}

struct ExitDraft: Identifiable {
    enum Mode: String, CaseIterable { case subscription = "Подписка", link = "Ссылка", proxy = "Прокси", group = "Авто-группа" }

    let id = UUID()
    var mode: Mode = .subscription
    var exitID: UUID? = nil
    var name = ""
    var code = ""
    var link = ""
    var subscription = ""
    var sameAsHapp = true
    var proxyKind: ProxyServer.Kind = .socks5
    var proxyHost = ""
    var proxyPort = ""
    var proxyUser = ""
    var proxyPass = ""
    /// An HTTPS proxy's TLS settings (from the first Lanes): not editable here, kept while the type stays HTTP.
    var proxyTLSName: String? = nil
    var proxyPin: String? = nil
    var via: UUID? = nil
    var members: [UUID] = []
    var icon = ""

    init(mode: Mode = .subscription) { self.mode = mode }

    init(editing e: ExitProfile) {
        exitID = e.id; name = e.name; code = e.code
        if let g = e.group, !g.isEmpty {
            mode = .group; members = g
        } else if let p = e.proxy {
            mode = .proxy
            proxyKind = p.kind; proxyHost = p.host; proxyPort = String(p.port)
            proxyUser = p.username ?? ""; proxyPass = p.password ?? ""; via = e.via
            proxyTLSName = p.tlsServerName; proxyPin = p.tlsPin
        } else {
            mode = .link
        }
    }

    /// "1.2.3.4:8000:login:pass" pasted into the address field fills every field.
    mutating func splitPastedProxy() {
        guard proxyHost.contains(":") || proxyHost.contains("@"),
              let p = try? ProxyServer.parse(proxyHost, kind: proxyKind), p.host != proxyHost else { return }
        proxyKind = p.kind; proxyHost = p.host; proxyPort = String(p.port)
        if let u = p.username { proxyUser = u }
        if let pw = p.password { proxyPass = pw }
    }

    func proxy() throws -> ProxyServer {
        var s = proxyHost.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { throw ProxyServer.ParseError.empty }
        if s.contains(":") && !s.hasPrefix("[") && !proxyPort.isEmpty { s = "[\(s)]" }  // IPv6
        let full = proxyPort.isEmpty ? s : "\(s):\(proxyPort.trimmingCharacters(in: .whitespaces))"
        var p = try ProxyServer.parse(full, kind: proxyKind)
        let u = proxyUser.trimmingCharacters(in: .whitespaces)
        if !u.isEmpty { p.username = String(u.prefix(256)) }
        if !proxyPass.isEmpty { p.password = String(proxyPass.prefix(256)) }
        if u.isEmpty && proxyPass.isEmpty { p.username = nil; p.password = nil }
        if p.kind == .http, let n = proxyTLSName { p.tlsServerName = n; p.tlsPin = proxyPin }
        return p
    }
}

/// Compact exit card (min 260 pt wide): header, one row of latency / IP / protocol, then who uses it and the actions.
struct ExitCard: View {
    @Environment(AppModel.self) var model
    var exit: ExitProfile
    /// Its subscription no longer lists it; it stays because something uses it.
    var retired = false
    var onEdit: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        let h = model.health[exit.id]
        VStack(alignment: .leading, spacing: 10) {
            header
            if model.skipsCertCheck(exit) { InsecureCertNote() }
            // Horizontal dividers set the metrics apart from the header and from «who uses it».
            Divider1()
            metrics(h)
            Divider1()
            // The label on its own line, then the users on the same centre line as the buttons.
            CapsLabel(text: "Используют", size: 8)
                .padding(.bottom, -6)
            HStack(alignment: .center, spacing: 6) {
                usage.frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
                if retired {
                    IconButton(symbol: "trash", help: "Удалить", color: Theme.danger) { confirmDelete = true }
                        .exitDeleteConfirmation(exit.id, isPresented: $confirmDelete)
                }
                if model.checking.contains(exit.id) {
                    ProgressView().controlSize(.mini).frame(width: 24, height: 24)
                } else {
                    IconButton(symbol: model.engineRunning ? "arrow.clockwise" : "waveform.path.ecg",
                               help: model.engineRunning ? "Проверить" : "Пинг") {
                        model.trace("нажато «Проверить» у «\(exit.name)»"); model.checkExit(exit.id)
                    }
                    .tourAnchor("vpn.cardCheck", radius: 6, onEdge: true)
                }
                IconButton(symbol: "pencil", help: "Изменить", action: onEdit)
                    .tourAnchor("vpn.cardEdit", radius: 6, onEdge: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(retired ? Theme.warning.opacity(0.45) : Theme.line, lineWidth: 1))
        .tourAnchor("vpn.card", radius: Theme.cardRadius)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 9) {
            ExitChip(exit: exit, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(exit.shownName.uppercased()).font(Theme.display(14, .medium)).lineLimit(1).truncationMode(.tail)
                        .help(exit.name)
                }
                if retired {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 9, weight: .semibold))
                        Text(L("нет в подписке")).font(Theme.ui(10, .medium)).lineLimit(1)
                    }
                    .foregroundStyle(Theme.warning)
                    .help(L("Подписка больше не выдаёт этот сервер. Он остался, потому что его используют. Можно удалить."))
                } else {
                    // An auto group shows the server of the member in use; a blank line keeps the card height until it is known.
                    let line = model.serverLine(exit)
                    Text(line.isEmpty ? " " : L(line))
                        .font(Theme.mono(9.5)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            let pinned = model.pinnedExits.contains(exit.id)
            Button { model.togglePin(exit.id) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(pinned ? Theme.accent : Theme.text2)
                    .rotationEffect(.degrees(pinned ? 0 : 45))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L(pinned ? "Открепить" : "Закрепить вверху списка"))
        }
    }

    // MARK: Metrics

    /// Small key/value grid: latency (with the status dot), external IP, protocol. One line each, no boxes.
    private func metrics(_ h: ExitHealth?) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            GridRow {
                key("Задержка")
                latency(h)
            }
            GridRow {
                key("Внешний IP")
                ViewThatFits(in: .horizontal) {
                    ipLine(h, withCountry: true).fixedSize()
                    ipLine(h, withCountry: false)
                }
                .frame(height: 16)
                .help(h?.ip.map { ip in country(h).map { "\(ip) · \($0)" } ?? ip } ?? L("IP появится после проверки при включённом VPN"))
            }
            GridRow {
                key("Протокол")
                Text(protocolLabel).font(Theme.ui(11, .medium)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(height: 16)
                    .help(protocolLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func key(_ title: String) -> some View {
        CapsLabel(text: title, size: 8).lineLimit(1).fixedSize().gridColumnAlignment(.leading)
    }

    private func ipLine(_ h: ExitHealth?, withCountry: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(h?.ip ?? "—").font(Theme.mono(10.5)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
            if withCountry, let c = country(h) {
                Text("· \(c)").font(Theme.ui(10, .medium)).foregroundStyle(Theme.text2).fixedSize()
            }
        }
    }

    /// Status dot and the latency, or a short word when it does not answer. The full status is in the tooltip.
    @ViewBuilder private func latency(_ h: ExitHealth?) -> some View {
        let ms = Lang.isRU ? "мс" : "ms"
        HStack(alignment: .center, spacing: 5) {
            if model.checking.contains(exit.id) {
                ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 8, height: 8)
                Text(L("Проверяю")).font(Theme.ui(10)).foregroundStyle(Theme.text2)
            } else {
                StatusDot(tone: h?.tone ?? .neutral)
                if let d = h?.delayMs {
                    Text("\(d) \(ms)").font(Theme.display(13, .medium)).foregroundStyle(Theme.text)
                } else if let p = h?.pingMs {
                    Text("\(p) \(ms)").font(Theme.display(13, .medium)).foregroundStyle(Theme.text)
                    Text(L("пинг")).font(Theme.ui(9, .medium)).foregroundStyle(Theme.text2)
                } else if h?.pingNote != nil {
                    // TCP ping can't reach this exit (auto group, chained proxy): say so instead of a bare dash.
                    Text(L("TCP-пинг недоступен")).font(Theme.ui(10, .medium)).foregroundStyle(Theme.text2)
                } else if let h, h.checkedAt != nil || h.pingedAt != nil {
                    Text(L(h.tone == .blocked ? "не отвечает" : "нет ответа")).font(Theme.ui(10, .medium)).foregroundStyle(h.tone.color)
                } else {
                    Text("—").font(Theme.display(13, .medium)).foregroundStyle(Theme.text2)
                }
            }
        }
        .lineLimit(1)
        .frame(height: 16)
        .help(L(h?.label ?? "не проверен"))
    }

    private func country(_ h: ExitHealth?) -> String? {
        guard let c = h?.country?.trimmingCharacters(in: .whitespaces), !c.isEmpty, c != "??", h?.ip != nil else { return nil }
        return c.uppercased()
    }

    /// The real protocol; for an auto group, the protocol of the member it uses now (the IP row already names the country).
    private var protocolLabel: String { protocolText(exit) }

    private func protocolText(_ e: ExitProfile, depth: Int = 0) -> String {
        if e.isGroup {
            guard depth < 3, let m = model.groupMember(e) else { return "—" }
            return protocolText(m, depth: depth + 1)
        }
        if let p = e.proxy {
            let via = e.via.flatMap { model.exit($0) }.map { " · " + L("через") + " \($0.displayCode.uppercased())" } ?? ""
            return p.kindTitle + via
        }
        return e.share?.protocolLine ?? "—"
    }

    // MARK: Users

    /// Plain text, no boxes. Apps: 1–3 icons, 4+ «N приложений». Site groups: 1–2 names, 3+ «N сайтов». Nobody: «—».
    @ViewBuilder private var usage: some View {
        let apps = model.plan.apps.filter { $0.target == .exit(exit.id) }
        let sites = model.plan.sites.filter { $0.target == .exit(exit.id) }
        if apps.isEmpty && sites.isEmpty {
            Text("—").font(Theme.ui(11)).foregroundStyle(Theme.axis)
                .accessibilityLabel(L("никто"))
        } else {
            HStack(spacing: 5) {
                if !apps.isEmpty {
                    if apps.count <= 3 {
                        HStack(spacing: 3) { ForEach(apps) { AppIcon(path: $0.bundlePath, size: 16) } }
                    } else {
                        Text(Plural.count(apps.count, "приложение", "приложения", "приложений")).fixedSize()
                    }
                }
                if !apps.isEmpty && !sites.isEmpty { Text("·").foregroundStyle(Theme.axis) }
                if !sites.isEmpty {
                    if sites.count <= 2 {
                        Text(sites.map { L($0.name) }.joined(separator: ", ")).lineLimit(1).truncationMode(.tail)
                    } else {
                        Text(Plural.count(sites.count, "сайт", "сайта", "сайтов")).fixedSize()
                    }
                }
            }
            .font(Theme.ui(11, .medium)).foregroundStyle(Theme.text2)
            .help(usageHelp(apps: apps, sites: sites))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(usageHelp(apps: apps, sites: sites))
        }
    }

    private func usageHelp(apps: [AppRoute], sites: [SiteRoute]) -> String {
        var lines: [String] = []
        if !apps.isEmpty { lines.append(L("Приложения") + ": " + apps.map(\.displayName).joined(separator: ", ")) }
        if !sites.isEmpty { lines.append(L("Сайты") + ": " + sites.map { L($0.name) }.joined(separator: ", ")) }
        return lines.joined(separator: "\n")
    }
}

/// The existing delete flow (rules on it are blocked, the default route asks where to go, proxies through it go too).
struct ExitDeleteConfirmation: ViewModifier {
    @Environment(AppModel.self) var model
    let id: UUID
    @Binding var isPresented: Bool
    var onDone: () -> Void = {}

    func body(content: Content) -> some View {
        content.confirmationDialog(L("Удалить сервер?"), isPresented: $isPresented) {
            if model.plan.defaultTarget == .exit(id) {
                Button(L("Удалить, остальным — напрямую"), role: .destructive) { model.deleteExit(id, newDefault: .direct); onDone() }
                Button(L("Удалить, остальным — блок"), role: .destructive) { model.deleteExit(id, newDefault: .block); onDone() }
            } else {
                Button(L("Удалить"), role: .destructive) { model.deleteExit(id); onDone() }
            }
        } message: {
            Text(L(model.plan.defaultTarget == .exit(id)
                 ? "Через этот сервер идут все приложения без правила. Выберите, куда их направить. Приложения и сайты с правилом на этот сервер будут заблокированы."
                 : "Приложения и сайты, которые шли через него, будут заблокированы, пока вы не выберете им другой сервер. Прокси, которые шли через него, тоже удалятся."))
        }
    }
}

extension View {
    func exitDeleteConfirmation(_ id: UUID, isPresented: Binding<Bool>, onDone: @escaping () -> Void = {}) -> some View {
        modifier(ExitDeleteConfirmation(id: id, isPresented: isPresented, onDone: onDone))
    }
}

struct ExitEditor: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: ExitDraft
    @State private var error: String?
    @State private var info: String?
    @State private var busy = false
    @State private var confirmDelete = false
    /// The subscription loaded: the main button turns into «Готово».
    @State private var imported = false

    private var preview: ShareLink? { try? ShareLink.parse(draft.link) }
    private var serverExits: [ExitProfile] { model.plan.exits.filter { $0.isServer && $0.id != draft.exitID } }
    private var hopExits: [ExitProfile] { model.plan.exits.filter { ($0.isServer || $0.isGroup) && $0.id != draft.exitID } }

    var body: some View {
        let isNew = draft.exitID == nil
        VStack(alignment: .leading, spacing: 14) {
            Text(L(isNew ? "Новый сервер" : "Сервер").uppercased()).font(Theme.display(20, .medium))
            if isNew {
                Picker("", selection: $draft.mode) {
                    // The simple mode has its own auto group: no second kind of group there.
                    ForEach(ExitDraft.Mode.allCases.filter { !model.isSimple || $0 != .group }, id: \.self) { Text(L($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .onChange(of: draft.mode) { _, m in error = nil; info = nil; model.trace("окно сервера: режим «\(m.rawValue)»") }
            }
            switch draft.mode {
            case .subscription: subscriptionForm
            case .link: linkForm(isNew: isNew)
            case .proxy: proxyForm
            case .group: groupForm
            }
            if draft.mode != .subscription {
                HStack(spacing: Theme.gap) {
                    ThemedField(label: "Название", text: $draft.name, placeholder: preview?.name ?? (Lang.isRU ? "Нидерланды" : Lang.isZH ? "荷兰" : "Netherlands"))
                    ThemedField(label: "Код (2–3 буквы)", text: $draft.code, placeholder: "nl").frame(width: 120)
                }
                HStack(spacing: 10) {
                    CapsLabel(text: "Значок", size: 9)
                    Picker("", selection: $draft.icon) {
                        Text(L("Флаг или код")).tag("")
                        ForEach(ExitIconChoice.allCases, id: \.self) { Text(verbatim: $0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 320)
                    switch ExitIconChoice(rawValue: draft.icon) {
                    case .claude: ClaudeMark().frame(width: 18, height: 18)
                    case .telegram: TelegramMark.drawn.frame(width: 18, height: 18)
                    case nil: EmptyView()
                    }
                }
            }
            if let error { Text(L(error)).font(Theme.ui(11)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true) }
            if let info { Text(info).font(Theme.ui(11)).foregroundStyle(Theme.accent).fixedSize(horizontal: false, vertical: true) }
            if draft.mode != .group { Text(L(draft.mode == .proxy
                 ? "Логин и пароль хранятся только на этом Mac и передаются службе Lanes."
                 : "Ссылка содержит ключ доступа. Она хранится только на этом Mac и передаётся службе Lanes."))
                .font(Theme.ui(10)).foregroundStyle(Theme.text2) }
            buttons(isNew: isNew)
        }
        .padding(22)
        .frame(width: 580)
        .onAppear { if let id = draft.exitID { draft.icon = model.exitIcons[id] ?? "" } }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
    }

    // MARK: Forms

    private var subscriptionForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            ThemedField(label: "Ссылка на подписку", text: $draft.subscription, placeholder: "https://…")
            Text(L("Её выдаёт VPN-сервис: в боте или личном кабинете («Моя подписка», «Ссылка для подключения»). Lanes загрузит из неё серверы VLESS, Hysteria2, Trojan, Shadowsocks и VMess."))
                .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            if SubscriptionFetcher.happInstalled {
                Toggle(isOn: $draft.sameAsHapp) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Считаться тем же устройством, что Happ")).font(Theme.ui(12))
                        Text(L("Если у подписки лимит устройств: Lanes отправит идентификатор, который Happ уже передал сервису с этого Mac, и не займёт новое место. macOS может спросить, разрешить ли Lanes доступ к данным Happ."))
                            .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch).tint(Theme.accent)
            }
        }
    }

    private func linkForm(isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            CapsLabel(text: isNew ? "Ссылка на сервер: vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess://, wireguard://" : "Новая ссылка на сервер (пусто — оставить прежнюю)", size: 9)
            // Label and lines under the box start at the box edge; the text inside keeps its inset.
            TextEditor(text: $draft.link)
                .font(Theme.mono(11)).scrollContentBackground(.hidden)
                .padding(.horizontal, Theme.fieldInset - 5).padding(.vertical, 6).frame(height: 80)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
            if let p = preview {
                Text(previewLine(p))
                    .font(Theme.mono(10)).foregroundStyle(Theme.accent)
            } else if !draft.link.isEmpty {
                Text(draft.link.lowercased().hasPrefix("http") ? L("Это ссылка на подписку: переключитесь на вкладку «Подписка»") : L(linkError ?? ""))
                    .font(Theme.ui(10)).foregroundStyle(Theme.danger)
            }
        }
    }

    private var proxyForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: Theme.gap) {
                ThemedField(label: "Адрес (или вставьте всю строку)", text: $draft.proxyHost, placeholder: "1.2.3.4 или 1.2.3.4:8000:логин:пароль")
                    .onChange(of: draft.proxyHost) { _, _ in draft.splitPastedProxy() }
                ThemedField(label: "Порт", text: $draft.proxyPort, placeholder: "8000").frame(width: 90)
                VStack(alignment: .leading, spacing: 5) {
                    CapsLabel(text: "Тип", size: 9)
                    Picker("", selection: $draft.proxyKind) {
                        Text(verbatim: "SOCKS5").tag(ProxyServer.Kind.socks5)
                        Text("HTTP").tag(ProxyServer.Kind.http)
                    }.labelsHidden().frame(width: 100)
                }
            }
            HStack(spacing: Theme.gap) {
                ThemedField(label: "Логин", text: $draft.proxyUser, placeholder: "если есть")
                ThemedField(label: "Пароль", text: $draft.proxyPass, placeholder: "если есть", secure: true)
            }
            VStack(alignment: .leading, spacing: 5) {
                CapsLabel(text: "Как подключаться к прокси", size: 9)
                Picker("", selection: $draft.via) {
                    Text(L("Напрямую")).tag(UUID?.none)
                    ForEach(hopExits) { e in Text(L(e.isGroup ? "Через авто-группу «\(e.name)»" : "Через сервер «\(e.name)»")).tag(UUID?.some(e.id)) }
                }.labelsHidden()
                Text(L(draft.via == nil
                     ? "Напрямую: провайдер видит, что вы подключаетесь к прокси, а логин и пароль идут открытым текстом. В России такой прокси легко заблокировать."
                     : "Через сервер: провайдер видит только зашифрованное соединение с ним, а сайты — IP вашего прокси."))
                    .font(Theme.ui(10)).foregroundStyle(draft.via == nil ? Theme.warning : Theme.text2).fixedSize(horizontal: false, vertical: true)
                if draft.proxyKind == .http {
                    Text(L("HTTP-прокси не пропускает UDP: звонки в Telegram и WebRTC через него не заработают. Для звонков нужен SOCKS5 с UDP."))
                        .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var groupForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Выберите серверы. Lanes раз в минуту проверяет каждый, держится за рабочий и сам переходит на другой, если тот отвалился. Начинает с самого быстрого."))
                .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(serverExits) { e in
                        let on = draft.members.contains(e.id)
                        Button {
                            if on { draft.members.removeAll { $0 == e.id } } else { draft.members.append(e.id) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Theme.text2)
                                ExitChip(exit: e, size: 22)
                                Text(e.name.withoutFlags).font(Theme.ui(12))
                                Spacer()
                                Text(L(model.health[e.id]?.latencyText ?? "")).font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(maxHeight: 180)
            Text(L("Если сайты ходят прямо через группу, при переключении меняется их IP и страна. Если через группу идёт ваш прокси, сайты всегда видят IP прокси, и переключение им не заметно."))
                .font(Theme.ui(10)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func buttons(isNew: Bool) -> some View {
        HStack {
            if let id = draft.exitID {
                Button(L("Удалить")) { confirmDelete = true }.buttonStyle(OutlineButtonStyle(color: Theme.danger))
                    .exitDeleteConfirmation(id, isPresented: $confirmDelete) { dismiss() }
            }
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            if imported {
                // The subscription is in: nothing left to do here.
                Button(L("Готово")) { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(L("Отмена")) { model.trace("окно сервера закрыто без сохранения"); dismiss() }.buttonStyle(OutlineButtonStyle())
                Button(L(draft.mode == .subscription ? "Загрузить серверы" : "Сохранить")) { save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy || !canSave(isNew: isNew))
            }
        }
    }

    private func canSave(isNew: Bool) -> Bool {
        switch draft.mode {
        case .subscription: return draft.subscription.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("https://")
        case .link: return isNew ? preview != nil : (draft.link.isEmpty || preview != nil)
        case .proxy: return !draft.proxyHost.trimmingCharacters(in: .whitespaces).isEmpty
        case .group: return draft.members.count >= 2
        }
    }

    private var linkError: String? {
        do { _ = try ShareLink.parse(draft.link); return nil } catch { return (error as? LocalizedError)?.errorDescription ?? "\(error)" }
    }

    /// Address and protocol only: no passwords or ids on screen.
    private func previewLine(_ p: ShareLink) -> String {
        var parts = [p.hostForDisplay, p.protocolLine]
        if case .vless(let l) = p { parts += ["sni \(l.sni ?? "—")", l.flow ?? L("без flow")] }
        if case .server(let s) = p, let sni = s.sni { parts.append("sni \(sni)") }
        return parts.joined(separator: " · ")
    }

    private func save() {
        error = nil; info = nil
        switch draft.mode {
        case .subscription:
            busy = true
            let url = draft.subscription
            let same = draft.sameAsHapp && SubscriptionFetcher.happInstalled
            Task {
                do {
                    let summary = try await model.importSubscription(url, sameAsHapp: same)
                    busy = false
                    info = summary
                    imported = true
                } catch {
                    busy = false
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        case .link, .proxy, .group:
            do {
                if draft.mode == .group {
                    if let id = draft.exitID {
                        try model.updateGroup(id, name: draft.name.isEmpty ? L("Авто") : draft.name, code: draft.code.isEmpty ? L("авт") : draft.code, members: draft.members)
                    } else {
                        // Unnamed: «Авто» in the interface language; not "au", which would show the Australian flag.
                        try model.addGroupExit(name: draft.name.isEmpty ? L("Авто") : draft.name, code: draft.code.isEmpty ? L("авт") : draft.code,
                                               members: draft.members)
                    }
                } else if draft.mode == .proxy {
                    let p = try draft.proxy()
                    if let id = draft.exitID {
                        try model.updateExit(id, name: draft.name, code: draft.code, link: nil, proxy: p, via: draft.via)
                    } else {
                        try model.addProxyExit(p, name: draft.name, code: draft.code, via: draft.via)
                    }
                } else if let id = draft.exitID {
                    try model.updateExit(id, name: draft.name, code: draft.code, link: draft.link)
                } else {
                    try model.addExit(link: draft.link, name: draft.name, code: draft.code)
                }
                if let id = draft.exitID ?? model.plan.exits.last?.id { model.setIcon(id, draft.icon) }
                dismiss()
            } catch {
                let text = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                self.error = text
                model.trace("сохранение сервера не удалось: \(text)")
            }
        }
    }
}

/// Usage of one subscription: four equal cells (label over value) split by hairlines, a thin used/total bar along the
/// bottom edge, and the two actions at the right. Neutral surface, a shade lighter than the cards; the host and the
/// last refresh are only in the tooltip.
struct SubscriptionPanel: View {
    @Environment(AppModel.self) var model
    var sub: SubscriptionInfo
    @State private var confirmDelete = false

    private let shape = RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            cell("Осталось", L(sub.left.map(AppModel.gb) ?? (sub.total == 0 ? "без лимита" : "—")))
            divider
            cell("Использовано", L(sub.used.map(AppModel.gb) ?? "—"))
            divider
            cell("Всего", L(sub.total.map { $0 > 0 ? AppModel.gb($0) : "∞" } ?? "—"))
            divider
            expiryCell
            divider
            actions.padding(.horizontal, 14)
        }
        .frame(height: 54)
        .overlay(alignment: .bottom) { usageBar }
        .background(shape.fill(Theme.field))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
        .help(tooltip)
    }

    private var divider: some View {
        // lineStrong: Theme.line barely shows on the field fill.
        Rectangle().fill(Theme.lineStrong).frame(width: 1, height: 32)
    }

    private func cell(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CapsLabel(text: key, size: 8).lineLimit(1)
            Text(value).font(Theme.display(16, .medium)).monospacedDigit().foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// End date in bold, the days left after it in the same colour (red once it has run out).
    private var expiryCell: some View {
        VStack(alignment: .leading, spacing: 4) {
            CapsLabel(text: "Действует до", size: 8).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(sub.expire.map { $0.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Lang.locale)) } ?? "—")
                    .font(Theme.display(16, .medium)).monospacedDigit().foregroundStyle(Theme.text)
                if let e = sub.expire {
                    // Run out even by an hour is «истекла», not «0 дн.» (Int() rounds toward zero).
                    let days = e < Date() ? -1 : Int(e.timeIntervalSinceNow / 86400)
                    Text(days >= 0 ? L("\(days) дн.") : L("истекла")).font(Theme.ui(11, .medium))
                        .foregroundStyle(days >= 0 ? Theme.text : Theme.danger)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Used / total along the whole bottom edge; nothing when the plan has no limit.
    @ViewBuilder private var usageBar: some View {
        if let total = sub.total, total > 0, let used = sub.used {
            let frac = min(1, Double(used) / Double(total))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.line)
                    Rectangle().fill(frac > 0.9 ? Theme.danger : frac > 0.7 ? Theme.warning : Theme.accent.opacity(0.8))
                        .frame(width: max(2, geo.size.width * frac))
                }
            }
            .frame(height: 3)
            .accessibilityLabel(L("Использовано") + ": \(Int((frac * 100).rounded()))%")
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button(L("Обновить")) { model.refreshSubscription(sub.id) }.buttonStyle(CompactButtonStyle())
                .disabled(model.refreshingSubs.contains(sub.id))
            Button(L("Убрать")) { confirmDelete = true }.buttonStyle(CompactButtonStyle(color: Theme.danger))
                .confirmationDialog(L("Убрать подписку «\(sub.title)»?"), isPresented: $confirmDelete) {
                    Button(L("Убрать"), role: .destructive) { model.deleteSubscription(sub.id) }
                } message: { Text(L("Серверы останутся в списке, но перестанут обновляться, и остаток трафика пропадёт.")) }
        }
        .fixedSize()
    }

    /// Host, the last refresh (or its error) and the share used: tooltip only.
    private var tooltip: String {
        var lines = [sub.host]
        if let e = sub.lastError { lines.append(L(e)) }
        else if let d = sub.updatedAt { lines.append(L("обновлено") + " \(d.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Lang.locale)))") }
        if let total = sub.total, total > 0, let used = sub.used {
            lines.append(L("Использовано") + ": \(Int((min(1, Double(used) / Double(total)) * 100).rounded()))%")
        }
        return lines.joined(separator: "\n")
    }
}
