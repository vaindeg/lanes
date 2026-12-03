import SwiftUI
import AppKit

struct ExitsView: View {
    @EnvironmentObject var model: AppModel
    @State private var editing: ExitDraft?
    @State private var dragging: UUID?
    // Section layout is a UI preference, kept out of AppModel: order, collapsed sections, custom names.
    @AppStorage("exitSections.order") private var orderRaw = ""
    @AppStorage("exitSections.collapsed") private var collapsedRaw = ""
    @AppStorage("exitSections.names") private var namesRaw = ""
    @State private var renaming: Block?
    @State private var newName = ""

    /// One titled block of exits: proxies, one subscription, VLESS links, auto groups.
    struct Block: Identifiable {
        let id: String          // "proxy", "vless", "groups" or "sub-<uuid>"
        let defaultTitle: String
        let exits: [ExitProfile]
        let sub: SubscriptionInfo?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Выходы",
                         trailing: AnyView(HStack {
                             Button("Проверить все") { model.trace("нажато «Проверить все»"); model.checkAll() }
                                 .buttonStyle(OutlineButtonStyle()).disabled(model.plan.exits.isEmpty)
                             Button("Добавить выход") { editing = ExitDraft() }.buttonStyle(PrimaryButtonStyle())
                         }))
            if model.plan.exits.isEmpty && model.subscriptions.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ДОБАВЬТЕ ПЕРВЫЙ ВЫХОД").font(Theme.ui(12, .bold)).tracking(0.8)
                        Text("Три способа: ссылка на подписку VPN (https://…), отдельная vless:// ссылка или обычный прокси «IP:порт:логин:пароль».")
                            .font(Theme.ui(11)).foregroundStyle(Theme.text2)
                        HStack {
                            Button("Подписка") { editing = ExitDraft(mode: .subscription) }.buttonStyle(PrimaryButtonStyle())
                            Button("vless:// ссылка") { editing = ExitDraft(mode: .link) }.buttonStyle(OutlineButtonStyle())
                            Button("Прокси") { editing = ExitDraft(mode: .proxy) }.buttonStyle(OutlineButtonStyle())
                        }
                    }
                }
            }
            ScrollView {
                if !model.plan.exits.isEmpty && !model.engineRunning {
                    Text("Движок выключен: «Пинг» меряет задержку до сервера (TCP), IP выхода видно при включённом движке.")
                        .font(Theme.ui(10)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                }
                if let error = model.subsLoadError {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger)
                        Text(error).font(Theme.ui(11)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Theme.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.danger.opacity(0.35), lineWidth: 1))
                    .padding(.bottom, Theme.gap)
                }
                if model.subscriptions.count > 1 { SubscriptionsTotal().padding(.bottom, Theme.gap) }
                let blocks = self.blocks
                ForEach(Array(blocks.enumerated()), id: \.element.id) { i, b in
                    section(b, index: i, count: blocks.count)
                }
            }
            .onDrop(of: [.text], isTargeted: nil) { _ in dragging = nil; return true }
            Spacer(minLength: 0)
        }
        .sheet(item: $editing) { draft in ExitEditor(draft: draft).environmentObject(model) }
        .alert("Переименовать раздел", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Название", text: $newName)
            Button("Сохранить") { if let b = renaming { setName(b.id, newName) } }
            Button("Как было") { if let b = renaming { setName(b.id, "") } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Название видно только в Lanes.")
        }
    }

    // MARK: Sections

    /// Default order: proxies, subscriptions, VLESS links, auto groups. Then the user's order on top of it.
    private var blocks: [Block] {
        let ordered = model.orderedExits
        let owner: [UUID: UUID] = Dictionary(ordered.compactMap { e in model.subscription(of: e).map { (e.id, $0.id) } }, uniquingKeysWith: { a, _ in a })
        let own = ordered.filter { owner[$0.id] == nil }
        var list = [Block(id: "proxy", defaultTitle: "Прокси", exits: own.filter { !$0.isGroup && $0.proxy != nil }, sub: nil)]
        list += model.subscriptions.map { s in
            Block(id: "sub-" + s.id.uuidString, defaultTitle: s.title, exits: ordered.filter { owner[$0.id] == s.id }, sub: s)
        }
        list.append(Block(id: "vless", defaultTitle: "VLESS-серверы", exits: own.filter { !$0.isGroup && $0.proxy == nil }, sub: nil))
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

    private func title(_ b: Block) -> String { names[b.id] ?? b.defaultTitle }

    private func toggle(_ id: String) {
        var c = collapsed
        if c.contains(id) { c.remove(id) } else { c.insert(id) }
        withAnimation(.easeInOut(duration: 0.18)) { collapsedRaw = c.sorted().joined(separator: ",") }
    }

    private func move(_ id: String, by delta: Int) {
        var ids = blocks.map(\.id)
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + delta) else { return }
        ids.swapAt(i, i + delta)
        withAnimation(.easeInOut(duration: 0.18)) { orderRaw = ids.joined(separator: ",") }
    }

    private func setName(_ id: String, _ name: String) {
        var n = names
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        n[id] = trimmed.isEmpty ? nil : trimmed
        namesRaw = (try? String(data: JSONEncoder().encode(n), encoding: .utf8)) ?? ""
        renaming = nil
    }

    @ViewBuilder private func section(_ b: Block, index: Int, count: Int) -> some View {
        let isCollapsed = collapsed.contains(b.id)
        let body = VStack(alignment: .leading, spacing: Theme.gap) {
            sectionHeader(b, collapsed: isCollapsed, index: index, count: count)
            if !isCollapsed {
                if let s = b.sub { SubscriptionCard(sub: s, compactHeader: true) }
                if b.exits.isEmpty {
                    Text("Серверы этой подписки появятся здесь после «Обновить».")
                        .font(Theme.ui(10)).foregroundStyle(Theme.text2)
                } else {
                    exitGrid(b.exits)
                }
            }
        }
        if b.sub != nil {
            body.padding(Theme.gap)
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius + 4).strokeBorder(Theme.line, lineWidth: 1))
                .padding(.bottom, Theme.gap)
        } else {
            body.padding(.bottom, Theme.gap + 4)
        }
    }

    private func sectionHeader(_ b: Block, collapsed: Bool, index: Int, count: Int) -> some View {
        let name = title(b)
        return HStack(spacing: 8) {
            Button { toggle(b.id) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.text2)
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                        .frame(width: 12)
                    if let s = b.sub {
                        SubscriptionLogo(sub: s, title: name, size: 30)
                        Text(name.uppercased()).font(Theme.display(17, .medium)).lineLimit(1)
                    } else {
                        CapsLabel(text: name, color: Theme.text, size: 10)
                    }
                    Text("\(b.exits.count)").font(Theme.display(12, .medium)).foregroundStyle(Theme.accent)
                    if let s = b.sub, collapsed {
                        Text(Self.summary(s)).font(Theme.ui(10)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(collapsed ? "Развернуть" : "Свернуть")
            .accessibilityLabel("\(name), выходов: \(b.exits.count)")
            .accessibilityValue(collapsed ? "свёрнуто" : "развёрнуто")
            .accessibilityAddTraits(.isHeader)

            Menu {
                Button("Выше") { move(b.id, by: -1) }.disabled(index == 0)
                Button("Ниже") { move(b.id, by: 1) }.disabled(index == count - 1)
                Divider()
                Button("Переименовать…") { newName = name; renaming = b }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.text2)
                    .frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Порядок и название раздела")
            .accessibilityLabel("Действия с разделом «\(name)»")
        }
    }

    /// Collapsed subscription: traffic left and the end date, one line.
    static func summary(_ s: SubscriptionInfo) -> String {
        var parts: [String] = []
        if let left = s.left { parts.append("осталось \(AppModel.gb(left))") } else if s.total == 0 { parts.append("без лимита") }
        if let e = s.expire { parts.append("до \(e.formatted(date: .numeric, time: .omitted))") }
        return parts.joined(separator: " · ")
    }

    private func exitGrid(_ exits: [ExitProfile]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.gap), GridItem(.flexible(), spacing: Theme.gap)], spacing: Theme.gap) {
            ForEach(exits) { e in
                ExitCard(exit: e) { editing = ExitDraft(editing: e) }
                    .opacity(dragging == e.id ? 0.35 : 1)
                    .onDrag {
                        dragging = e.id
                        return NSItemProvider(object: e.id.uuidString as NSString)
                    }
                    .onDrop(of: [.text], delegate: ExitDropDelegate(target: e.id, dragging: $dragging, model: model))
            }
        }
    }
}

/// One line over several subscriptions: traffic left in all of them and the nearest end date.
struct SubscriptionsTotal: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let subs = model.subscriptions
        let limited = subs.filter { ($0.total ?? 0) > 0 }
        let left = limited.compactMap(\.left).reduce(0, +)
        let nearest = subs.compactMap(\.expire).min()
        HStack(spacing: 18) {
            CapsLabel(text: "Подписки: \(subs.count)", size: 10)
            Text("осталось " + (limited.isEmpty ? "без лимита" : AppModel.gb(left)) + (limited.count < subs.count && !limited.isEmpty ? " + без лимита" : ""))
                .font(Theme.ui(11, .medium))
            if let d = nearest {
                Text("ближайшая заканчивается " + d.formatted(date: .numeric, time: .omitted)).font(Theme.ui(11)).foregroundStyle(Theme.text2)
            }
            Spacer()
        }
    }
}

struct ExitDraft: Identifiable {
    enum Mode: String, CaseIterable { case subscription = "Подписка", link = "vless:// ссылка", proxy = "Прокси", group = "Авто-группа" }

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
        return p
    }
}

struct ExitCard: View {
    @EnvironmentObject var model: AppModel
    var exit: ExitProfile
    var onEdit: () -> Void

    var body: some View {
        let h = model.health[exit.id]
        VStack(alignment: .leading, spacing: 12) {
            header(h)
            metrics(h)
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    CapsLabel(text: "Используют", size: 8)
                    usage.frame(height: 20)
                }
                Spacer(minLength: 8)
                Button(model.engineRunning ? "Проверить" : "Пинг") { model.trace("нажато «Проверить» у «\(exit.name)»"); model.checkExit(exit.id) }
                    .buttonStyle(OutlineButtonStyle()).disabled(model.checking.contains(exit.id))
                Button("Изменить", action: onEdit).buttonStyle(OutlineButtonStyle())
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }

    // MARK: Header

    private func header(_ h: ExitHealth?) -> some View {
        HStack(spacing: 12) {
            ExitChip(exit: exit, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(exit.shownName.uppercased()).font(Theme.display(18, .medium)).lineLimit(1)
                    if exit.isGroup { AutoBadge() }
                }
                Text(exit.isGroup ? model.groupLine(exit) : exit.serverForDisplay)
                    .font(Theme.mono(10)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if model.checking.contains(exit.id) {
                HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("ПРОВЕРЯЮ").font(Theme.ui(10, .bold)).tracking(1).foregroundStyle(Theme.text2) }
                    .fixedSize()
            } else {
                StatusTag(tone: h?.tone ?? .neutral, text: h?.label ?? "не проверен").fixedSize()
            }
            let pinned = model.pinnedExits.contains(exit.id)
            Button { model.togglePin(exit.id) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pinned ? Theme.accent : Theme.text2)
                    .rotationEffect(.degrees(pinned ? 0 : 45))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(pinned ? "Открепить" : "Закрепить вверху списка")
        }
    }

    // MARK: Metrics

    /// IP (with the country it reports) gets its full width first; latency is fixed; protocol takes the rest.
    private func metrics(_ h: ExitHealth?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                CapsLabel(text: "Внешний IP", size: 8)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(h?.ip ?? "—").font(Theme.mono(12)).foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.middle)
                    if let c = country(h) {
                        Text("· \(c)").font(Theme.ui(10, .medium)).foregroundStyle(Theme.text2).fixedSize()
                    }
                }
                .help(h?.ip.map { ip in country(h).map { "\(ip) · \($0)" } ?? ip } ?? "IP появится после проверки при включённом движке")
            }
            .frame(minWidth: 140, alignment: .leading)
            .layoutPriority(1)

            VStack(alignment: .leading, spacing: 4) {
                CapsLabel(text: "Задержка", size: 8)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(latency(h).value).font(Theme.display(14, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    if latency(h).isPing { Text("пинг").font(Theme.ui(9, .medium)).foregroundStyle(Theme.text2) }
                }
                .fixedSize()
            }
            .frame(width: 84, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                CapsLabel(text: "Протокол", size: 8)
                Text(protocolLabel).font(Theme.display(14, .medium)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.tail)
                    .help(protocolLabel)
            }
            .frame(minWidth: 60, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func country(_ h: ExitHealth?) -> String? {
        guard let c = h?.country?.trimmingCharacters(in: .whitespaces), !c.isEmpty, c != "??", h?.ip != nil else { return nil }
        return c.uppercased()
    }

    /// Same source as `ExitHealth.latencyText`, but "пинг" goes into a small grey suffix.
    private func latency(_ h: ExitHealth?) -> (value: String, isPing: Bool) {
        if let d = h?.delayMs { return ("\(d) мс", false) }
        if let p = h?.pingMs { return ("\(p) мс", true) }
        return ("—", false)
    }

    private var protocolLabel: String {
        if let g = exit.group, !g.isEmpty {
            let now = model.health[exit.id]?.current.flatMap { model.exit($0) }
            return now.map { "Авто · сейчас \($0.displayCode.uppercased())" } ?? "Авто · \(g.compactMap { model.exit($0)?.displayCode.uppercased() }.joined(separator: ", "))"
        }
        if let p = exit.proxy {
            let via = exit.via.flatMap { model.exit($0) }.map { " · через \($0.displayCode.uppercased())" } ?? ""
            return (p.kind == .http ? "HTTP" : "SOCKS5") + via
        }
        guard let l = exit.link else { return "—" }
        let t: String
        switch l.transport { case .tcp: t = "TCP"; case .ws: t = "WS"; case .grpc: t = "gRPC"; case .http: t = "H2"; case .httpUpgrade: t = "HTTPUpgrade" }
        return "\(l.security == .reality ? "Reality" : l.security == .tls ? "TLS" : "без TLS") · \(t)"
    }

    // MARK: Users

    /// App icons, then as many whole site names as fit (3 → 0), then "+N".
    @ViewBuilder private var usage: some View {
        let apps = model.plan.apps.filter { $0.target == .exit(exit.id) }
        let sites = model.plan.sites.filter { $0.target == .exit(exit.id) }
        if apps.isEmpty && sites.isEmpty {
            Text("—").font(Theme.ui(10)).foregroundStyle(Theme.axis)
                .accessibilityLabel("никто")
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach(Array(stride(from: min(sites.count, 3), through: 0, by: -1)), id: \.self) { k in
                    usageLine(apps: apps, sites: sites, shown: k)
                }
            }
            .help(usageHelp(apps: apps, sites: sites))
        }
    }

    private func usageLine(apps: [AppRoute], sites: [SiteRoute], shown: Int) -> some View {
        let appLimit = 4
        return HStack(spacing: 6) {
            if !apps.isEmpty {
                HStack(spacing: 3) {
                    ForEach(apps.prefix(appLimit)) { AppIcon(path: $0.bundlePath, size: 16) }
                    if apps.count > appLimit { more(apps.count - appLimit) }
                }
            }
            ForEach(sites.prefix(shown)) { Pill(text: $0.name, color: Theme.text2).fixedSize() }
            if sites.count > shown { more(sites.count - shown, sites: shown == 0) }
        }
        .fixedSize()
    }

    private func more(_ n: Int, sites: Bool = false) -> some View {
        Text(sites ? "+\(n) \(n == 1 ? "сайт" : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "сайта" : "сайтов")" : "+\(n)")
            .font(Theme.ui(10, .semibold)).foregroundStyle(Theme.text2)
    }

    private func usageHelp(apps: [AppRoute], sites: [SiteRoute]) -> String {
        var lines: [String] = []
        if !apps.isEmpty { lines.append("Приложения: " + apps.map(\.displayName).joined(separator: ", ")) }
        if !sites.isEmpty { lines.append("Сайты: " + sites.map(\.name).joined(separator: ", ")) }
        return lines.joined(separator: "\n")
    }
}

struct ExitEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: ExitDraft
    @State private var error: String?
    @State private var info: String?
    @State private var busy = false
    @State private var confirmDelete = false

    private var preview: VLESSLink? { try? VLESSLink.parse(draft.link) }
    private var vlessExits: [ExitProfile] { model.plan.exits.filter { $0.link != nil && $0.id != draft.exitID } }
    private var hopExits: [ExitProfile] { model.plan.exits.filter { ($0.link != nil || $0.isGroup) && $0.id != draft.exitID } }

    var body: some View {
        let isNew = draft.exitID == nil
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "НОВЫЙ ВЫХОД" : "ВЫХОД").font(Theme.display(20, .medium))
            if isNew {
                Picker("", selection: $draft.mode) {
                    ForEach(ExitDraft.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .onChange(of: draft.mode) { _, m in error = nil; info = nil; model.trace("окно выхода: режим «\(m.rawValue)»") }
            }
            switch draft.mode {
            case .subscription: subscriptionForm
            case .link: linkForm(isNew: isNew)
            case .proxy: proxyForm
            case .group: groupForm
            }
            if draft.mode != .subscription {
                HStack(spacing: Theme.gap) {
                    ThemedField(label: "Название", text: $draft.name, placeholder: preview?.name ?? "Нидерланды")
                    ThemedField(label: "Код (2–3 буквы)", text: $draft.code, placeholder: "nl").frame(width: 120)
                }
                HStack(spacing: 10) {
                    CapsLabel(text: "Значок", size: 9)
                    Picker("", selection: $draft.icon) {
                        Text("Флаг или код").tag("")
                        Text("Claude").tag("claude")
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                    if draft.icon == "claude" { ClaudeMark().frame(width: 18, height: 18) }
                }
            }
            if let error { Text(error).font(Theme.ui(11)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true) }
            if let info { Text(info).font(Theme.ui(11)).foregroundStyle(Theme.accent).fixedSize(horizontal: false, vertical: true) }
            if draft.mode != .group { Text(draft.mode == .proxy
                 ? "Логин и пароль хранятся только на этом Mac и передаются службе Lanes."
                 : "Ссылка содержит ключ доступа. Она хранится только на этом Mac и передаётся службе Lanes.")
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
            Text("Её выдаёт VPN-сервис: в боте или личном кабинете («Моя подписка», «Ссылка для подключения»). Lanes загрузит все серверы VLESS из неё.")
                .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            if SubscriptionFetcher.happInstalled {
                Toggle(isOn: $draft.sameAsHapp) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Считаться тем же устройством, что Happ").font(Theme.ui(12))
                        Text("Если у подписки лимит устройств: Lanes отправит идентификатор, который Happ уже передал сервису с этого Mac, и не займёт новое место. macOS может спросить, разрешить ли Lanes доступ к данным Happ.")
                            .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch).tint(Theme.accent)
            }
        }
    }

    private func linkForm(isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            CapsLabel(text: isNew ? "vless:// ссылка" : "Новая vless:// ссылка (пусто — оставить прежнюю)", size: 9)
            TextEditor(text: $draft.link)
                .font(Theme.mono(11)).scrollContentBackground(.hidden)
                .padding(6).frame(height: 80)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
            if let p = preview {
                Text("\(p.hostForDisplay) · \(p.security.rawValue) · sni \(p.sni ?? "—") · \(p.flow ?? "без flow")")
                    .font(Theme.mono(10)).foregroundStyle(Theme.accent)
            } else if !draft.link.isEmpty {
                Text(draft.link.lowercased().hasPrefix("http") ? "Это ссылка на подписку: переключитесь на вкладку «Подписка»" : (linkError ?? ""))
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
                        Text("SOCKS5").tag(ProxyServer.Kind.socks5)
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
                    Text("Напрямую").tag(UUID?.none)
                    ForEach(hopExits) { e in Text(e.isGroup ? "Через авто-группу «\(e.name)»" : "Через VLESS «\(e.name)»").tag(UUID?.some(e.id)) }
                }.labelsHidden()
                Text(draft.via == nil
                     ? "Напрямую: провайдер видит, что вы подключаетесь к прокси, а логин и пароль идут открытым текстом. В России такой прокси легко заблокировать."
                     : "Через VLESS: провайдер видит только VLESS, а сайты — IP вашего прокси.")
                    .font(Theme.ui(10)).foregroundStyle(draft.via == nil ? Theme.warning : Theme.text2).fixedSize(horizontal: false, vertical: true)
                if draft.proxyKind == .http {
                    Text("HTTP-прокси не пропускает UDP: звонки в Telegram и WebRTC через него не заработают. Для звонков нужен SOCKS5 с UDP.")
                        .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var groupForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Выберите серверы. Движок раз в минуту проверяет каждый, держится за рабочий и сам переходит на другой, если тот отвалился. Начинает с самого быстрого.")
                .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(vlessExits) { e in
                        let on = draft.members.contains(e.id)
                        Button {
                            if on { draft.members.removeAll { $0 == e.id } } else { draft.members.append(e.id) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Theme.text2)
                                ExitChip(exit: e, size: 22)
                                Text(e.name.withoutFlags).font(Theme.ui(12))
                                Spacer()
                                Text(model.health[e.id]?.latencyText ?? "").font(Theme.mono(10)).foregroundStyle(Theme.text2)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(maxHeight: 180)
            Text("Если сайты ходят прямо через группу, при переключении меняется их IP и страна. Если через группу идёт ваш прокси, сайты всегда видят IP прокси, и переключение им не заметно.")
                .font(Theme.ui(10)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func buttons(isNew: Bool) -> some View {
        HStack {
            if let id = draft.exitID {
                Button("Удалить") { confirmDelete = true }.buttonStyle(OutlineButtonStyle(color: Theme.danger))
                    .confirmationDialog("Удалить выход?", isPresented: $confirmDelete) {
                        if model.plan.defaultTarget == .exit(id) {
                            Button("Удалить, остальным — напрямую", role: .destructive) { model.deleteExit(id, newDefault: .direct); dismiss() }
                            Button("Удалить, остальным — блок", role: .destructive) { model.deleteExit(id, newDefault: .block); dismiss() }
                        } else {
                            Button("Удалить", role: .destructive) { model.deleteExit(id); dismiss() }
                        }
                    } message: {
                        Text(model.plan.defaultTarget == .exit(id)
                             ? "Через этот выход идут все приложения без правила. Выберите, куда их направить. Приложения и сайты с правилом на этот выход будут заблокированы."
                             : "Приложения и сайты, которые шли через него, будут заблокированы, пока вы не выберете им другой выход. Прокси, которые шли через него, тоже удалятся.")
                    }
            }
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Button("Отмена") { model.trace("окно выхода закрыто без сохранения"); dismiss() }.buttonStyle(OutlineButtonStyle())
            Button(draft.mode == .subscription ? "Загрузить серверы" : "Сохранить") { save() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || !canSave(isNew: isNew))
        }
    }

    private func canSave(isNew: Bool) -> Bool {
        switch draft.mode {
        case .subscription: return draft.subscription.lowercased().hasPrefix("http")
        case .link: return isNew ? preview != nil : (draft.link.isEmpty || preview != nil)
        case .proxy: return !draft.proxyHost.trimmingCharacters(in: .whitespaces).isEmpty
        case .group: return draft.members.count >= 2
        }
    }

    private var linkError: String? {
        do { _ = try VLESSLink.parse(draft.link); return nil } catch { return (error as? LocalizedError)?.errorDescription ?? "\(error)" }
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
                    info = summary + ". Окно можно закрыть."
                } catch {
                    busy = false
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        case .link, .proxy, .group:
            do {
                if draft.mode == .group {
                    if let id = draft.exitID {
                        try model.updateGroup(id, name: draft.name.isEmpty ? "Авто" : draft.name, code: draft.code.isEmpty ? "au" : draft.code, members: draft.members)
                    } else {
                        try model.addGroupExit(name: draft.name, code: draft.code, members: draft.members)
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
                model.trace("сохранение выхода не удалось: \(text)")
            }
        }
    }
}


struct SubscriptionCard: View {
    @EnvironmentObject var model: AppModel
    var sub: SubscriptionInfo
    /// Inside a section block, whose header already shows the logo and name.
    var compactHeader = false
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if compactHeader {
                    Text(updatedText).font(Theme.ui(10)).foregroundStyle(sub.lastError == nil ? Theme.text2 : Theme.danger).lineLimit(2)
                } else {
                    SubscriptionLogo(sub: sub, title: sub.title, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.title.uppercased()).font(Theme.display(17, .medium))
                        Text(updatedText).font(Theme.ui(10)).foregroundStyle(sub.lastError == nil ? Theme.text2 : Theme.danger).lineLimit(2)
                    }
                }
                Spacer()
                if model.refreshingSubs.contains(sub.id) { ProgressView().controlSize(.small) }
                Button("Обновить") { model.refreshSubscription(sub.id) }.buttonStyle(OutlineButtonStyle())
                    .disabled(model.refreshingSubs.contains(sub.id))
                Button("Убрать") { confirmDelete = true }.buttonStyle(OutlineButtonStyle(color: Theme.danger))
                    .confirmationDialog("Убрать подписку «\(sub.title)»?", isPresented: $confirmDelete) {
                        Button("Убрать", role: .destructive) { model.deleteSubscription(sub.id) }
                    } message: { Text("Серверы останутся в списке выходов, но перестанут обновляться, и остаток трафика пропадёт.") }
            }
            if let total = sub.total, total > 0, let used = sub.used {
                let frac = min(1, Double(used) / Double(total))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.line)
                        Capsule().fill(frac > 0.9 ? Theme.danger : frac > 0.7 ? Theme.warning : Theme.accent).frame(width: max(4, g.size.width * frac))
                    }
                }.frame(height: 6)
            }
            HStack(spacing: 0) {
                metric("Осталось", sub.left.map(AppModel.gb) ?? (sub.total == 0 ? "без лимита" : "—"))
                metric("Использовано", sub.used.map(AppModel.gb) ?? "—")
                metric("Всего", sub.total.map { $0 > 0 ? AppModel.gb($0) : "∞" } ?? "—")
                metric("Действует до", expiryText)
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }

    private var updatedText: String {
        if let e = sub.lastError { return e }
        guard let d = sub.updatedAt else { return sub.host }
        return "\(sub.host) · обновлено \(d.formatted(.relative(presentation: .named)))"
    }

    private var expiryText: String {
        guard let e = sub.expire else { return "—" }
        let days = Int(e.timeIntervalSinceNow / 86400)
        return e.formatted(date: .numeric, time: .omitted) + (days >= 0 ? " (\(days) дн.)" : " (истекла)")
    }

    private func metric(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            CapsLabel(text: k, size: 8)
            Text(v).font(Theme.display(14, .medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
