import SwiftUI

struct SitesView: View {
    @Environment(AppModel.self) var model
    @State private var editing: SiteRoute?

    /// From this width on, the group cards go in two columns.
    static let twoColumnWidth: CGFloat = 900

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            // Shows only when there is an error to report.
            ScreenHeader(title: "Сайты")
            HStack(alignment: .top, spacing: Theme.gap) {
                SiteQuickAdd().tourAnchor("web.quickAdd", onEdge: true)
                Spacer(minLength: 0)
                Button(L("Новая группа")) { editing = SiteRoute(name: "", domains: [], target: model.plan.exits.first.map { .exit($0.id) } ?? .direct) }
                    .buttonStyle(PrimaryButtonStyle())
                    .tourAnchor("web.newGroup", onEdge: true)
                TourHelpButton(page: .sites).frame(height: 30)
            }
            // Only presets that are not added yet; the card disappears once all of them are.
            let available = SitePresetFilter.available(in: model.plan.sites)
            if !available.isEmpty {
                Card(title: "Быстро добавить") {
                    FlowLayout(spacing: 8) {
                        ForEach(available, id: \.name) { preset in
                            Button(L(preset.name)) {
                                let group = SitePresets.viaGroup.contains(preset.name)
                                    ? model.orderedExits.first(where: \.isGroup) : nil
                                let target: RouteTarget = SitePresets.direct.contains(preset.name)
                                    ? .direct : ((group ?? model.plan.exits.first).map { .exit($0.id) } ?? .direct)
                                editing = SiteRoute(name: preset.name, domains: preset.domains, target: target)
                            }
                            .buttonStyle(OutlineButtonStyle(color: Theme.text))
                        }
                    }
                }
                .tourAnchor("web.presets", radius: Theme.cardRadius)
            }
            if model.plan.sites.isEmpty {
                Card { EmptyHint(text: "Групп пока нет. Например: YouTube → нужный сервер, ваш банк → напрямую с вашего IP.") }
            }
            GeometryReader { geo in
                let columns = geo.size.width >= Self.twoColumnWidth ? 2 : 1
                let sites = model.plan.sites
                ScrollView {
                    // Grid, not LazyVGrid: cards in one row share its height.
                    Grid(horizontalSpacing: Theme.gap, verticalSpacing: Theme.gap) {
                        ForEach(Array(stride(from: 0, to: sites.count, by: columns)), id: \.self) { start in
                            GridRow {
                                ForEach(start..<min(start + columns, sites.count), id: \.self) { i in
                                    SiteCard(site: sites[i], onEdit: { editing = sites[i] })
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .tourAnchor("web.card", radius: Theme.cardRadius)
                                }
                                if start + columns > sites.count {
                                    ForEach(sites.count..<(start + columns), id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { site in
            SiteEditor(site: site).environment(model)
        }
        .tourAnchor("page.sites")
    }
}

/// The same address must not be in two groups, or twice in one (owner's rule). Compared after the editor's own
/// normalisation (`SiteEntry`), so "https://www.x.com/…", "*.x.com" and "x.com" are one address.
enum SiteDuplicates {
    /// The first group other than `except` that already has this address.
    static func owner(of entry: SiteEntry, in sites: [SiteRoute], except: UUID? = nil) -> SiteRoute? {
        sites.first { $0.id != except && $0.domains.contains { SiteEntry.parse($0) == entry } }
    }

    /// Comparable key of an entry (`SiteEntry` itself is not Hashable).
    static func key(_ e: SiteEntry) -> String {
        switch e {
        case .domain(let d): return "d:" + d
        case .cidr(let c): return "c:" + c
        }
    }

    static func otherCard(_ name: String) -> String { "Этот адрес уже указан в карточке «\(name)»" }
    static let sameCard = "Этот адрес уже есть в этой карточке"
}

/// Presets as they can still be added. Addresses another group already has are left out, or the editor would
/// refuse to save the preset (owner's rule above): someone with an old «Госуслуги» or «Банки РФ» group still gets
/// «Белые списки (Россия)» without gosuslugi.ru, sberbank.ru... A preset with nothing left is not offered.
enum SitePresetFilter {
    static func available(in sites: [SiteRoute]) -> [(name: String, domains: [String])] {
        let taken = Set(sites.flatMap(\.domains).compactMap(DomainName.normalize))
        return SitePresets.all.compactMap { preset in
            guard !sites.contains(where: { $0.name == preset.name }) else { return nil }
            let left = preset.domains.filter { DomainName.normalize($0).map { !taken.contains($0) } ?? true }
            return left.isEmpty ? nil : (preset.name, left)
        }
    }
}

/// Top row of «Сайты»: paste an address or a link, pick a group or a route, add.
struct SiteQuickAdd: View {
    @Environment(AppModel.self) var model
    @State private var text = ""
    @State private var dest: SiteDestination?
    @State private var error: String?
    @State private var success: String?
    @State private var successID = UUID()
    @FocusState private var focused: Bool

    /// Space between the bar's edge, its parts and the divider.
    static let pad: CGFloat = 10
    /// Gap around the add button inside the bar (top, bottom, right).
    static let inset: CGFloat = 3

    var body: some View {
        let current = resolvedDest
        VStack(alignment: .leading, spacing: 5) {
            // One field-style bar: [globe, address | КУДА, destination, ДОБАВИТЬ]. Height 30 like the buttons beside it;
            // the add button sits inside with a 3 pt inset on top, bottom and right, so its corners follow the bar's.
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: "globe").font(.system(size: 11)).foregroundStyle(Theme.text2)
                    TextField(L("Сайт: домен или ссылка"), text: $text)
                        .textFieldStyle(.plain).font(Theme.ui(12)).foregroundStyle(Theme.text)
                        .focused($focused)
                        .onSubmit(add)
                }
                .padding(.leading, Self.pad).padding(.trailing, Self.pad)
                .frame(minWidth: 150, idealWidth: 260, maxWidth: 280, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                Rectangle().fill(Theme.lineStrong).frame(width: 1, height: 16)
                // The picker pads its glyph by 5 pt: 2 + 5 gives the same ~7 pt gap as the arrow on the cards.
                HStack(spacing: 2) {
                    CapsLabel(text: "Куда", size: 9).fixedSize()
                    SiteDestinationMenu(current: current, embedded: true) { dest = $0; error = nil }
                }
                .padding(.leading, Self.pad)
                .tourAnchor("web.dest")
                Button(L("Добавить"), action: add)
                    .buttonStyle(QuickAddButtonStyle())
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    // The chevron's 8 pt trailing pad + 1 ≈ the 10 pt gaps at the bar's left edge and after the divider.
                    .padding(.leading, 1).padding(.trailing, Self.inset)
            }
            .frame(height: 30)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius)
                .strokeBorder(error != nil ? Theme.danger.opacity(0.7) : (focused ? Theme.accent.opacity(0.6) : Theme.line), lineWidth: 1))
            if let error {
                Text(L(error)).font(Theme.ui(10)).foregroundStyle(Theme.danger).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            } else if let success {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 10))
                    Text(L(success)).font(Theme.ui(10, .medium)).lineLimit(1).truncationMode(.middle)
                }
                .foregroundStyle(Theme.accent)
                .transition(.opacity)
            }
        }
        .onChange(of: text) { _, _ in error = nil }
    }

    /// The picked destination while it still exists; otherwise the first output (or direct), like «Новая группа».
    private var resolvedDest: SiteDestination {
        switch dest {
        case .group(let id) where model.plan.sites.contains(where: { $0.id == id }): return .group(id)
        case .target(.exit(let id)) where model.exit(id) != nil: return .target(.exit(id))
        case .target(.direct): return .target(.direct)
        case .target(.block): return .target(.block)
        default: return .target(model.plan.exits.first.map { .exit($0.id) } ?? .direct)
        }
    }

    private func add() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        let entry: SiteEntry
        switch SiteEntry.check(input) {
        case .failure(let problem): error = problem.message; success = nil; return
        case .success(let e): entry = e
        }
        // Stored as the editor would read it back: "https://www.tbank.ru/x" → "tbank.ru".
        let value: String
        switch entry {
        case .domain(let d): value = d
        case .cidr(let c): value = c.hasSuffix("/32") || c.hasSuffix("/128") ? String(c[..<c.lastIndex(of: "/")!]) : c
        }
        if let owner = SiteDuplicates.owner(of: entry, in: model.plan.sites) {
            error = SiteDuplicates.otherCard(owner.name); success = nil; return
        }
        let ok: Bool, message: String
        switch resolvedDest {
        case .group(let id):
            guard var site = model.plan.sites.first(where: { $0.id == id }) else { return }
            site.domains.append(value)
            ok = model.saveSite(site)
            message = "\(value) добавлен в «\(site.name)»"
        case .target(let target):
            ok = model.saveSite(SiteRoute(name: value, domains: [value], target: target))
            message = "Новая группа «\(value)» → \(model.targetName(target))"
        }
        guard ok else { error = model.lastError ?? "Не удалось сохранить"; success = nil; return }
        text = ""
        error = nil
        withAnimation(.easeOut(duration: 0.2)) { success = message }
        let id = UUID(); successID = id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if successID == id { withAnimation(.easeOut(duration: 0.3)) { success = nil } }
        }
    }
}

/// «Добавить» inside the quick-add bar: a filled accent segment 24 pt high (30 minus the 3 pt inset on each side),
/// its radius the bar's minus the inset so the corners run parallel.
struct QuickAddButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(10, .bold)).tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(isEnabled ? Theme.accent : Theme.text2.opacity(0.6))
            .lineLimit(1).fixedSize()
            // Tracking adds 0.9 pt after the last letter: the trailing pad gives it back so the word sits centred.
            .padding(.leading, 10).padding(.trailing, 9.1).frame(height: 30 - 2 * SiteQuickAdd.inset)
            .background(Theme.accent.opacity(!isEnabled ? 0.05 : configuration.isPressed ? 0.22 : 0.13),
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius - SiteQuickAdd.inset))
            .contentShape(Rectangle())
    }
}

/// Where the quick add puts an address: into an existing group, or a new group with this route.
enum SiteDestination: Hashable {
    case group(UUID)
    case target(RouteTarget)
}

/// Themed picker for `SiteDestination`: groups first, then direct / block / each output for a new group.
struct SiteDestinationMenu: View {
    @Environment(AppModel.self) var model
    var current: SiteDestination
    /// Inside the quick-add bar: 24 pt high so it clears the bar's border, a hover tint that shows on the field.
    var embedded = false
    var onPick: (SiteDestination) -> Void
    @State private var open = false
    @State private var hover = false
    @State private var hovered: SiteDestination?

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                label(current)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.text2)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.leading, 5).padding(.trailing, 8).frame(height: embedded ? 30 - 2 * SiteQuickAdd.inset : 30)
            // Inline look: no box at rest, a faint field only on hover or while the list is open.
            .background(open || hover ? (embedded ? Theme.lineStrong.opacity(0.6) : Theme.field) : .clear,
                        in: RoundedRectangle(cornerRadius: embedded ? Theme.controlRadius - SiteQuickAdd.inset : Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
        .popover(isPresented: $open, arrowEdge: .bottom) { list }
        .help(L("В существующую группу или новой группой с этим маршрутом"))
        .accessibilityLabel(L("Куда") + ": " + name(current))
    }

    private func name(_ d: SiteDestination) -> String {
        switch d {
        case .group(let id): return L(model.plan.sites.first { $0.id == id }?.name ?? "")
        case .target(let t): return L("Новая группа") + " → " + model.targetLabel(t).withoutFlags
        }
    }

    @ViewBuilder private func label(_ d: SiteDestination) -> some View {
        switch d {
        case .group(let id):
            if let site = model.plan.sites.first(where: { $0.id == id }) {
                SiteIcon(site: site, size: 20)
                Text(L(site.name)).font(Theme.ui(11, .semibold)).lineLimit(1).truncationMode(.tail).frame(maxWidth: 150, alignment: .leading)
            }
        case .target(let t):
            TargetGlyph(target: t, size: 20)
            Text(model.targetLabel(t).withoutFlags).font(Theme.ui(11, .semibold))
                .foregroundStyle(t == .block ? Theme.danger : Theme.text)
                .lineLimit(1).truncationMode(.tail).frame(maxWidth: 150, alignment: .leading)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if !model.plan.sites.isEmpty {
                        CapsLabel(text: "В группу", size: 9).padding(.horizontal, 8).padding(.vertical, 3)
                        ForEach(model.plan.sites) { site in
                            row(.group(site.id)) {
                                SiteIcon(site: site, size: 22)
                                Text(L(site.name)).font(Theme.ui(12, .semibold)).lineLimit(1)
                                Spacer(minLength: 8)
                                TargetGlyph(target: site.target, size: 16).help(model.targetLabel(site.target))
                            }
                        }
                        Divider1().padding(.vertical, 4)
                    }
                    CapsLabel(text: "Новой группой", size: 9).padding(.horizontal, 8).padding(.vertical, 3)
                    ForEach(model.orderedExits) { e in
                        row(.target(.exit(e.id))) {
                            ExitChip(exit: e, size: 22)
                            Text(e.shownName).font(Theme.ui(12, .semibold)).lineLimit(1)
                            Spacer(minLength: 8)
                        }
                    }
                    row(.target(.direct)) {
                        TargetGlyph(target: .direct, size: 22)
                        Text(L("Напрямую")).font(Theme.ui(12, .semibold))
                        Spacer(minLength: 8)
                    }
                    row(.target(.block)) {
                        TargetGlyph(target: .block, size: 22)
                        Text(L("Блокировать")).font(Theme.ui(12, .semibold)).foregroundStyle(Theme.danger)
                        Spacer(minLength: 8)
                    }
                }
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(width: 290)
        .foregroundStyle(Theme.text)
        .background(Theme.panel)
        .presentationBackground(Theme.panel)
        .preferredColorScheme(.dark)
    }

    private func row<Content: View>(_ d: SiteDestination, @ViewBuilder content: () -> Content) -> some View {
        let selected = current == d
        return Button { open = false; onPick(d) } label: {
            HStack(spacing: 10) {
                content()
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0).frame(width: 12)
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(hovered == d ? Theme.field : (selected ? Theme.accent.opacity(0.06) : .clear),
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? d : (hovered == d ? nil : hovered) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SiteCard: View {
    @Environment(AppModel.self) var model
    var site: SiteRoute
    var onEdit: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SiteIcon(site: site, size: 30)
            VStack(alignment: .leading, spacing: 5) {
                // NAME → [glyph Target ⌄] with equal visible gaps on both sides of the arrow (about 7 pt). The name's
                // tracking adds ~0.8 pt after its last letter, and the inline picker pads its glyph by 6 pt, so the
                // spacings below are what is left of the 7 pt on each side.
                HStack(spacing: 0) {
                    Text(L(site.name).uppercased()).font(Theme.ui(12, .bold)).tracking(0.8).lineLimit(1).truncationMode(.tail)
                        .help(L(site.name))
                    Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(Theme.text2)
                        .padding(.leading, 6)
                    TargetMenu(current: site.target, maxLabelWidth: 130, style: .inline) { t in
                        guard let t else { return }
                        var s = site; s.target = t; model.saveSite(s)
                    }
                    .padding(.leading, 1)
                    .tourAnchor("web.route")
                    Spacer(minLength: 0)
                }
                domainLine
                if !site.onlyApps.isEmpty {
                    HStack(spacing: 8) {
                        CapsLabel(text: "Только в", size: 9).fixedSize()
                        ForEach(site.onlyApps, id: \.self) { path in
                            HStack(spacing: 4) {
                                AppIcon(path: path, size: 14)
                                Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                                    .font(Theme.ui(10, .medium)).lineLimit(1)
                            }
                        }
                    }
                    .help(L("Правило работает только в этих программах, в остальных сайты идут по их собственному правилу."))
                }
            }
            .layoutPriority(1)
            Button(L("Изменить"), action: onEdit)
                .buttonStyle(CompactOutlineButtonStyle())
                .tourAnchor("web.edit", onEdge: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }

    /// "gosuslugi.ru и ещё 3"; the full list lives in the editor.
    private var domainLine: some View {
        let first = site.domains.first ?? "—"
        let more = max(site.domains.count - 1, 0)
        return (Text(first).font(Theme.mono(10))
                + Text(more > 0 ? "  " + L("и ещё \(more)") : "").font(Theme.ui(10)))
            .foregroundStyle(Theme.text2)
            .lineLimit(1).truncationMode(.tail)
            .help(tooltip)
    }

    /// Up to 20 addresses; a long group such as «Белые списки» (150+) ends with the count of the rest.
    private var tooltip: String {
        let shown = site.domains.prefix(20).joined(separator: "\n")
        return site.domains.count > 20 ? shown + "\n" + L("и ещё \(site.domains.count - 20)") : shown
    }
}

struct SiteEditor: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) private var dismiss
    @State var site: SiteRoute
    @State private var domainsText = ""
    @State private var everywhere = true
    @State private var confirmDelete = false
    @FocusState private var domainsFocused: Bool

    init(site: SiteRoute) {
        _site = State(initialValue: site)
        _domainsText = State(initialValue: site.domains.joined(separator: "\n"))
        _everywhere = State(initialValue: site.onlyApps.isEmpty)
        _original = State(initialValue: site.domains.compactMap(SiteEntry.parse).map(SiteDuplicates.key))
    }

    private var parsed: [String] {
        domainsText.split(whereSeparator: { $0 == "\n" || $0 == "," || $0 == " " }).map(String.init)
    }
    private var invalid: [String] { parsed.filter { SiteEntry.parse($0) == nil } }

    /// Addresses the group had when the editor opened: duplicates already stored are left alone (owner's rule
    /// covers what is entered now).
    @State private var original: [String] = []

    /// Newly entered addresses that are already in another card, or twice in this one: "entry — reason".
    private var duplicates: [String] {
        var seen: [String: Int] = [:]
        var allowed: [String: Int] = [:]
        for k in original { allowed[k, default: 0] += 1 }
        var out: [String] = []
        for raw in parsed {
            guard let e = SiteEntry.parse(raw) else { continue }
            let k = SiteDuplicates.key(e)
            seen[k, default: 0] += 1
            if seen[k]! > max(1, allowed[k] ?? 0) {
                out.append(raw + " — " + L(SiteDuplicates.sameCard))
            } else if allowed[k] == nil, let owner = SiteDuplicates.owner(of: e, in: model.plan.sites, except: site.id) {
                out.append(raw + " — " + L(SiteDuplicates.otherCard(owner.name)))
            }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L(model.plan.sites.contains { $0.id == site.id } ? "Группа сайтов" : "Новая группа сайтов").uppercased()).font(Theme.display(20, .medium))
            ThemedField(label: "Название", text: $site.name, placeholder: "YouTube")
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    CapsLabel(text: "Домены — по одному в строке, поддомены входят сами", size: 9)
                    Spacer(minLength: 0)
                    // A long list (a preset such as «Белые списки») scrolls in the box; the count says how long it is.
                    if parsed.count >= 10 { CapsLabel(text: "\(parsed.count)", size: 9).monospacedDigit() }
                }
                // Label and the lines under the box start at the box edge (owner's rule).
                // A click anywhere in the box (its padding, the empty lines below the text) puts the cursor here;
                // before, it could leave the typing in «Название».
                TextEditor(text: $domainsText)
                    .font(Theme.mono(12)).scrollContentBackground(.hidden)
                    .focused($domainsFocused)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // The text view adds 5 pt of its own: the text starts at Theme.fieldInset, under the label.
                    .padding(.horizontal, Theme.fieldInset - 5).padding(.vertical, 6).frame(height: 140)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius)
                        .strokeBorder(domainsFocused ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .simultaneousGesture(TapGesture().onEnded { domainsFocused = true })
                if !invalid.isEmpty {
                    // The model's own reason per entry: not an address, a whole zone, a range too wide.
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(invalid.prefix(3).enumerated()), id: \.offset) { _, entry in
                            if case .failure(let problem) = SiteEntry.check(entry) {
                                Text(L(problem.message)).font(Theme.ui(10)).foregroundStyle(Theme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if invalid.count > 3 {
                            Text(L("и ещё \(invalid.count - 3)")).font(Theme.ui(10)).foregroundStyle(Theme.danger)
                        }
                    }
                }
                let dups = duplicates
                if !dups.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(dups.prefix(3).enumerated()), id: \.offset) { _, line in
                            Text(line).font(Theme.ui(10)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
                        }
                        if dups.count > 3 {
                            Text(L("и ещё \(dups.count - 3)")).font(Theme.ui(10)).foregroundStyle(Theme.danger)
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                CapsLabel(text: "Куда", size: 9)
                TargetMenu(current: site.target) { if let t = $0 { site.target = t } }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $everywhere) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Для любой программы")).font(Theme.ui(12))
                        Text(L(everywhere ? "Эти сайты пойдут так, какая бы программа их ни открыла: браузер, Telegram, любая другая."
                                          : "Правило сработает только когда сайт открывает выбранная программа, например только Chrome. В остальных программах сайт пойдёт по их собственному правилу."))
                            .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    }
                }.toggleStyle(.switch).tint(Theme.accent)
                if !everywhere {
                    Text(L("Только в этих приложениях:")).font(Theme.ui(11)).foregroundStyle(Theme.text2)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(model.catalog.filter { $0.unsupportedReason == nil }) { app in
                                let on = site.onlyApps.contains(app.url.path)
                                Button {
                                    if on { site.onlyApps.removeAll { $0 == app.url.path } } else { site.onlyApps.append(app.url.path) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Theme.text2)
                                        AppIcon(path: app.url.path, size: 16)
                                        Text(app.name).font(Theme.ui(11))
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 150)
                }
            }
            HStack {
                if model.plan.sites.contains(where: { $0.id == site.id }) {
                    // Asks first, like deleting a server: the rule and its domains are gone for good.
                    Button(L("Удалить")) { confirmDelete = true }.buttonStyle(OutlineButtonStyle(color: Theme.danger))
                        .confirmationDialog(L("Удалить группу сайтов?"), isPresented: $confirmDelete) {
                            Button(L("Удалить"), role: .destructive) { model.deleteSite(site.id); dismiss() }
                        } message: {
                            Text(L("Правило и список доменов удалятся. Эти сайты пойдут по правилу своей программы."))
                        }
                }
                Spacer()
                Button(L("Отмена")) { dismiss() }.buttonStyle(OutlineButtonStyle())
                Button(L("Сохранить")) {
                    site.domains = parsed
                    if everywhere { site.onlyApps = [] }
                    if site.name.trimmingCharacters(in: .whitespaces).isEmpty { site.name = parsed.first ?? "Сайты" }
                    if model.saveSite(site) { dismiss() }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(parsed.isEmpty || !invalid.isEmpty || !duplicates.isEmpty || (!everywhere && site.onlyApps.isEmpty))
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
    }
}
