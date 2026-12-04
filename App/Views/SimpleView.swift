import SwiftUI

/// «Главная» of the simple mode: the power button with its two switches on the left, the VPN list on the right.
/// Everything goes through one VPN (or the auto group); app and site rules of the advanced mode are kept but not sent.
struct SimpleView: View {
    @Environment(AppModel.self) var model
    @State private var adding: ExitDraft?
    @State private var editingGroup = false

    var body: some View {
        VStack(spacing: Theme.gap) {
            ScreenHeader(title: "Главная")
            if SetupBanner.needed(model) {
                SetupBanner { adding = ExitDraft(mode: .subscription) }
            }
            GeometryReader { geo in
                // Same split as «Обзор»: the hero gets ~43% of the width.
                let heroW = max(380, (geo.size.width - Theme.gap) * 0.43)
                HStack(alignment: .top, spacing: Theme.gap) {
                    SimpleHero().frame(width: heroW)
                    SimpleVPNCard(adding: $adding, editingGroup: $editingGroup)
                        .frame(maxWidth: .infinity)
                }
                .frame(height: geo.size.height)
                .background(alignment: .topLeading) {
                    AmbientGlow(color: glow.0, strength: glow.1)
                        .position(x: heroW / 2, y: geo.size.height / 2)
                        .allowsHitTesting(false)
                }
            }
        }
        .tracksProtectionClock()
        .sheet(item: $adding) { ExitEditor(draft: $0).environment(model) }
        .sheet(isPresented: $editingGroup) { GroupMembersSheet().environment(model) }
        .tourAnchor("page.overview")
    }

    private var glow: (Color, Double) {
        switch model.protection {
        case .working: return (Theme.accent, 1)
        case .blockedByKillSwitch: return (Theme.warning, 0.6)
        case .failed: return (Theme.danger, 0.6)
        default: return (Theme.axis, 0.25)
        }
    }
}

// MARK: - Hero

/// Status, button and timer, then kill switch and whitelists: one centred group scaled to the card, as on «Обзор».
private struct SimpleHero: View {
    var body: some View {
        GeometryReader { geo in
            let s = Self.scale(geo.size)
            let k = 1 + (s - 1) * 0.5
            VStack(spacing: 22 * s) {
                PowerHero(size: 164 * s, scale: s)
                    .tourAnchor("simple.power", radius: 16)
                VStack(spacing: 10 * k) {
                    KillSwitchCard(scale: s).tourAnchor("simple.killSwitch", radius: Theme.cardRadius)
                    WhitelistCard(scale: s).tourAnchor("simple.whitelist", radius: Theme.cardRadius)
                }
            }
            // The status line's leading leaves extra air above its letters (as on «Обзор»).
            .offset(y: -3.5)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .overviewSurface()
        .overlay(alignment: .topTrailing) { SimpleTourHelpButton(scope: .hub).padding(8) }
    }

    /// Air kept around the group on every side.
    private static let air: CGFloat = 32

    /// Height of the group at scale `s`: the hero grows with `s`, the two switch rows half as fast.
    private static func height(_ s: CGFloat) -> CGFloat {
        let k = 1 + (s - 1) * 0.5
        return 284 * s + (46 + 10 + 46) * k
    }

    /// Largest scale (1…1.6) that keeps `air` free around the group; the switch rows are its widest part.
    static func scale(_ card: CGSize) -> CGFloat {
        let room = CGSize(width: card.width - 2 * air, height: card.height - 2 * air)
        var s: CGFloat = 1
        while s < 1.6, KillSwitchCard.width(scale: s + 0.01) <= room.width, height(s + 0.01) <= room.height { s += 0.01 }
        return s
    }
}

/// «Белые списки» in the kill switch card's style: Russian sites that refuse foreign IPs go direct.
struct WhitelistCard: View {
    static let helpText = "Российские сайты, которые не открываются из-за рубежа (Госуслуги, банки, Ozon, ВК…), идут напрямую с вашего домашнего IP, остальное через VPN"
    @Environment(AppModel.self) var model
    var scale: CGFloat = 1

    var body: some View {
        let on = model.whitelistOn
        let k = 1 + (scale - 1) * 0.5
        HStack(spacing: 10) {
            Image(systemName: "checklist")
                .font(.system(size: 14 * k))
                .foregroundStyle(on ? Theme.accent : Theme.text2)
                .frame(width: 18 * k)
            Text(L("Белые списки").uppercased()).font(Theme.ui(11 * k, .bold)).tracking(1.1)
            Spacer()
            Toggle(L("Белые списки"), isOn: Binding(get: { on }, set: { model.setWhitelist($0) }))
                .labelsHidden()
                .toggleStyle(.switch).tint(Theme.accent).controlSize(.small)
        }
        .padding(.horizontal, 14 * k).frame(height: 46 * k)
        .frame(width: KillSwitchCard.width(scale: scale))
        .background(Theme.bg.opacity(0.35), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(on ? Theme.accent.opacity(0.35) : Theme.line, lineWidth: 1))
        .help(L(Self.helpText))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Белые списки"))
        .accessibilityValue(L(on ? "включены" : "выключены"))
        .accessibilityHint(L(Self.helpText))
    }
}

// MARK: - VPN list

/// The simple VPN screen: the auto group on top, then the servers by subscription. A click sends everything through the row.
private struct SimpleVPNCard: View {
    @Environment(AppModel.self) var model
    @Binding var adding: ExitDraft?
    @Binding var editingGroup: Bool
    @State private var deleting: ExitProfile?
    @State private var renaming: ExitProfile?
    @State private var newName = ""
    @State private var removingSub: SubscriptionInfo?

    var body: some View {
        let blocks = SimpleBlocks.make(model)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("VPN").font(Theme.ui(11, .semibold)).tracking(1.1)
                Spacer()
                Button(L("Добавить")) { model.trace("обычный режим: нажато «Добавить»"); adding = ExitDraft(mode: .subscription) }
                    .buttonStyle(PrimaryButtonStyle())
                    .tourAnchor("simple.add", onEdge: true)
            }
            .padding(.horizontal, 14)
            .frame(height: 54)
            Divider1()
            if blocks.isEmpty {
                Text(L("Добавьте VPN: ссылку на подписку, ссылку на сервер или прокси."))
                    .font(Theme.ui(12)).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        groupRow
                        ForEach(blocks) { b in
                            blockHeader(b)
                            ForEach(b.exits) { exitRow($0) }
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overviewSurface()
        .tourAnchor("simple.vpn", radius: Theme.cardRadius)
        .confirmationDialog(L("Удалить сервер?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(L("Удалить"), role: .destructive) {
                if let e = deleting { model.deleteExit(e.id, newDefault: .block) }
                deleting = nil
            }
        } message: {
            Text(L("Правила продвинутого режима, которые шли через этот сервер, будут заблокированы."))
        }
        .confirmationDialog(L("Убрать подписку «\(removingSub?.title ?? "")»?"),
                            isPresented: Binding(get: { removingSub != nil }, set: { if !$0 { removingSub = nil } })) {
            Button(L("Убрать"), role: .destructive) {
                if let s = removingSub { model.deleteSubscription(s.id) }
                removingSub = nil
            }
        } message: {
            Text(L("Серверы останутся в списке, но перестанут обновляться, и остаток трафика пропадёт."))
        }
        .alert(L("Переименовать сервер"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("Название"), text: $newName)
            Button(L("Сохранить")) {
                if let e = renaming { try? model.updateExit(e.id, name: newName, code: e.code, link: nil) }
                renaming = nil
            }
            Button(L("Отмена"), role: .cancel) {}
        }
    }

    /// A subscription's caption: its name, the traffic left and the end date (as on the VPN screen), and its actions.
    private func blockHeader(_ b: SimpleBlocks) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(b.title.uppercased())
                    .font(Theme.ui(9, .semibold)).tracking(1).foregroundStyle(Theme.text2)
                    .lineLimit(1)
                if let s = b.sub {
                    if s.lastError != nil {
                        Text(L("не обновилась")).font(Theme.ui(10.5)).foregroundStyle(Theme.danger).lineLimit(1)
                            .help(L(s.lastError ?? ""))
                    } else if !ExitsView.summary(s).isEmpty {
                        Text(ExitsView.summary(s)).font(Theme.ui(10.5, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 8)
            if let s = b.sub {
                if model.refreshingSubs.contains(s.id) {
                    ProgressView().controlSize(.mini).frame(width: EditGlyphButton.side, height: EditGlyphButton.side)
                } else {
                    MoreButton(help: "Действия с подпиской") {
                        Button(L("Обновить")) { model.refreshSubscription(s.id) }
                        Divider()
                        Button(L("Убрать подписку"), role: .destructive) { removingSub = s }
                    }
                }
            }
        }
        // Right edge on the rows' «…» column.
        .padding(.leading, 8).padding(.trailing, 8).padding(.top, 14).padding(.bottom, 4)
    }

    private var groupRow: some View {
        let g = model.simpleGroupExit
        let h = model.health[SimpleMode.groupID]
        let tone: Tone = g == nil ? .blocked : (h?.tone ?? .neutral)
        let current = g.flatMap { model.groupMember($0) }
        return SimpleRow(selected: model.simpleTarget == .group, action: { model.setSimpleTarget(.group) }) {
            GroupGlyph(size: 22)
            Text(L("Группа")).font(Theme.ui(12.5, model.simpleTarget == .group ? .semibold : .medium)).lineLimit(1)
            Spacer(minLength: 8)
            latency(g == nil ? nil : h)
            StatusDot(tone: tone)
            EditGlyphButton { editingGroup = true }
                .tourAnchor("simple.groupEdit", radius: 6)
        }
        .help(g == nil ? L("В группе нет серверов") : current.map { L("Сейчас: «\($0.shownName)»") } ?? L("Лучший рабочий сервер из группы"))
        .tourAnchor("simple.group", radius: Theme.controlRadius)
    }

    private func exitRow(_ e: ExitProfile) -> some View {
        let selected = model.simpleTarget == .exit(e.id)
        let h = model.health[e.id]
        return SimpleRow(selected: selected, action: { model.setSimpleTarget(.exit(e.id)) }) {
            ExitChip(exit: e, size: 22)
            Text(e.shownName).font(Theme.ui(12.5, selected ? .semibold : .medium)).lineLimit(1).truncationMode(.tail)
            if model.skipsCertCheck(e) {
                Image(systemName: "exclamationmark.shield").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.warning)
                    .help(L(InsecureCertNote.text))
                    .accessibilityLabel(L(InsecureCertNote.text))
            }
            Spacer(minLength: 8)
            if model.checking.contains(e.id) {
                ProgressView().controlSize(.mini).frame(width: 14, height: 14)
            } else {
                latency(h)
            }
            StatusDot(tone: h?.tone ?? .neutral)
            // As wide as the group row's edit button, so every dot lines up.
            MoreButton(help: "Действия с сервером") { actions(e) }
        }
        .help([h?.ip, h.map { L($0.label) }].compactMap { $0 }.joined(separator: " · "))
        .contextMenu { actions(e) }
    }

    /// The row's «…» menu and its right-click menu.
    @ViewBuilder private func actions(_ e: ExitProfile) -> some View {
        Button(L(model.engineRunning ? "Проверить" : "Пинг")) { model.checkExit(e.id) }
        Button(L("Переименовать")) { newName = e.name; renaming = e }
        Divider()
        Button(L("Удалить"), role: .destructive) { deleting = e }
    }

    private func latency(_ h: ExitHealth?) -> some View {
        Text(L(h?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—"))
            .font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2)
            .lineLimit(1).fixedSize()
    }
}

/// Servers (and proxies) by where they came from: each subscription, then those added by hand. Auto groups of the
/// advanced mode are left out: the simple mode has its own.
struct SimpleBlocks: Identifiable {
    let id: String
    let title: String
    let exits: [ExitProfile]
    var whitelist = false
    /// The subscription the servers came from (nil for those added by hand).
    var sub: SubscriptionInfo?

    @MainActor static func make(_ model: AppModel, serversOnly: Bool = false) -> [SimpleBlocks] {
        let list = model.orderedExits.filter { !$0.isGroup && (!serversOnly || $0.isServer) }
        let owner: [UUID: UUID] = Dictionary(list.compactMap { e in model.subscription(of: e).map { (e.id, $0.id) } }, uniquingKeysWith: { a, _ in a })
        var out = model.subscriptions.map { s in
            SimpleBlocks(id: "sub-" + s.id.uuidString, title: s.title, exits: list.filter { owner[$0.id] == s.id },
                         whitelist: SimpleMode.looksWhitelist(s.title), sub: s)
        }
        out.append(SimpleBlocks(id: "servers", title: L("Серверы"), exits: list.filter { owner[$0.id] == nil && $0.isServer }))
        out.append(SimpleBlocks(id: "proxy", title: L("Прокси"), exits: list.filter { owner[$0.id] == nil && $0.proxy != nil }))
        return out.filter { !$0.exits.isEmpty }
    }
}

/// A list row: the chosen one lit like the main exit in the menu bar, the others light up under the pointer.
private struct SimpleRow<Content: View>: View {
    var selected: Bool
    var action: () -> Void
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) { content }
            .padding(.horizontal, 8).frame(height: 36)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.accent.opacity(0.08))
                    RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1)
                } else if hover {
                    RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.field)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.15), value: hover)
            .animation(.spring(response: 0.3, dampingFraction: 0.9), value: selected)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, action)
    }
}

/// The auto group's round icon (two arrows chasing each other), violet as auto groups are on the VPN screen.
struct GroupGlyph: View {
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Theme.violet)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.violet.opacity(0.1)))
            .overlay(Circle().strokeBorder(Theme.violet.opacity(0.5), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// «…»: a row's or a caption's menu, as wide as `EditGlyphButton`, lit under the pointer.
private struct MoreButton<Items: View>: View {
    var help: String
    @ViewBuilder var items: Items
    @State private var hover = false

    var body: some View {
        Menu { items } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(hover ? Theme.accent : Theme.text2)
                .frame(width: EditGlyphButton.side, height: EditGlyphButton.side)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .help(L(help))
        .accessibilityLabel(L(help))
    }
}

/// Small plain «edit» glyph that lights up under the pointer.
private struct EditGlyphButton: View {
    static let side: CGFloat = 22
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover ? Theme.accent : Theme.text2)
                .frame(width: Self.side, height: Self.side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(L("Какие серверы входят в группу"))
        .accessibilityLabel(L("Какие серверы входят в группу"))
    }
}

// MARK: - Group members

/// Which servers the auto group may use. Whitelist servers are left out by default: they work only on Russian mobile networks.
struct GroupMembersSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<UUID> = []

    var body: some View {
        let blocks = SimpleBlocks.make(model, serversOnly: true)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Группа").uppercased()).font(Theme.display(20, .medium))
            Text(L("Группа сама выбирает самый быстрый рабочий сервер из отмеченных и переключается, если он перестал отвечать."))
                .font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                Text(L("Серверы из белых списков работают только в мобильных сетях России. Отметьте их, если пользуетесь таким интернетом."))
                    .font(Theme.ui(11)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.warning)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(blocks) { b in
                        Text(b.title.uppercased())
                            .font(Theme.ui(9, .semibold)).tracking(1)
                            .foregroundStyle(b.whitelist ? Theme.warning : Theme.text2)
                            .lineLimit(1)
                            .padding(.horizontal, 8).padding(.top, b.id == blocks.first?.id ? 2 : 12).padding(.bottom, 4)
                        ForEach(b.exits) { row($0) }
                    }
                }
            }
            .frame(maxHeight: 340)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("Отмена")) { dismiss() }.buttonStyle(OutlineButtonStyle())
                Button(L("Сохранить")) {
                    model.setSimpleGroupMembers(picked)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(picked.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .onAppear { picked = model.simpleGroupMembers }
    }

    private func row(_ e: ExitProfile) -> some View {
        let on = picked.contains(e.id)
        return Button {
            if on { picked.remove(e.id) } else { picked.insert(e.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13)).foregroundStyle(on ? Theme.accent : Theme.text2)
                    // Flush left, under the block's caps caption.
                    .frame(width: 16, alignment: .leading)
                ExitChip(exit: e, size: 22)
                Text(e.shownName).font(Theme.ui(12, .medium)).lineLimit(1)
                Spacer(minLength: 8)
                Text(L(model.health[e.id]?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—"))
                    .font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2).fixedSize()
            }
            .padding(.horizontal, 8).frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Tab bar

/// The simple mode's tab bar: «Home» and «Settings», drawn like the full tab bar (same height, tab width and lit edge),
/// with the same red alert in the corner.
struct SimpleTabBar: View {
    static let tabs: [Section] = [.overview, .system]
    /// One tab of the full bar at its widest (760 / 5), so the two tabs sit where a thumb expects them.
    static let tabWidth: CGFloat = 152

    @Environment(AppModel.self) var model
    @State private var troubleSince: Date?
    @Namespace private var indicator

    var body: some View {
        let issue = TabBarAlert.issue(model: model, troubleSince: troubleSince)
        GeometryReader { geo in
            let strip = Self.tabWidth * CGFloat(Self.tabs.count)
            ZStack(alignment: .leading) {
                TabBarBrand().padding(.leading, TabBarAlert.cornerInset)
                HStack(spacing: 0) {
                    ForEach(Self.tabs) { tab in
                        SimpleTabItem(tab: tab, active: model.section == tab || (tab == .system && model.section.isSettings),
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
                } else if UpdateCorner.shows(model.updater) {
                    TabBarUpdate()
                        .frame(width: max(0, (geo.size.width - strip) / 2 - 12), alignment: .trailing)
                        .padding(.trailing, TabBarAlert.cornerInset)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .frame(height: geo.size.height)
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: model.section)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: UpdateCorner.shows(model.updater))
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

    static func title(_ tab: Section) -> String {
        guard tab == .overview else { return tab.tabTitle }
        return Lang.isEN ? "Home" : (Lang.isZH ? "首页" : "Главная")
    }
    static func icon(_ tab: Section) -> String { tab == .overview ? "house" : tab.icon }
}

private struct SimpleTabItem: View {
    var tab: Section
    var active: Bool
    var alert = false
    var indicator: Namespace.ID
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: SimpleTabBar.icon(tab))
                    .font(.system(size: 17, weight: active ? .semibold : .regular))
                    .frame(height: 20)
                    .shadow(color: active ? Theme.accent.opacity(0.55) : .clear, radius: 6)
                    .overlay(alignment: .topTrailing) {
                        if alert { StatusDot(tone: .blocked).offset(x: 6, y: -2) }
                    }
                Text(SimpleTabBar.title(tab).uppercased()).font(Theme.ui(9.5, .semibold)).tracking(0.9)
            }
            .foregroundStyle(active ? Theme.accent : (hover ? Theme.text : Theme.text2))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if active { SimpleTabIndicator().matchedGeometryEffect(id: "simpleTabIndicator", in: indicator) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(SimpleTabBar.title(tab))
        .accessibilityValue(alert ? L("требует внимания") : "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The lit edge over the active tab, as in the full tab bar.
private struct SimpleTabIndicator: View {
    var body: some View {
        let fade = LinearGradient(stops: [.init(color: Theme.accent.opacity(0), location: 0),
                                          .init(color: Theme.accent, location: 0.5),
                                          .init(color: Theme.accent.opacity(0), location: 1)],
                                  startPoint: .leading, endPoint: .trailing)
        ZStack(alignment: .top) {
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
