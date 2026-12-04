import SwiftUI

// Small controls shared by the app lists on «Обзор» and «Приложения»: a status filter and sortable column titles.

/// Which apps a list shows, by where they go.
enum StatusFilter: Hashable {
    case all
    /// No rule of its own: goes by the default route.
    case unset
    case direct
    case block
    case exit(UUID)

    /// `target` nil means the app has no rule.
    func matches(_ target: RouteTarget?) -> Bool {
        switch self {
        case .all: return true
        case .unset: return target == nil
        case .direct: return target == .direct
        case .block: return target == .block
        case .exit(let id): return target == .exit(id)
        }
    }

    @MainActor func label(_ model: AppModel) -> String {
        switch self {
        case .all: return L("Все")
        case .unset: return L("По умолчанию")
        case .direct: return L("Напрямую")
        case .block: return L("Блок")
        case .exit(let id): return model.exit(id)?.shownName ?? L("Удалённый сервер")
        }
    }
}

/// Caps column title with a funnel: opens a dark list of statuses (all, default, direct, block, each output).
struct StatusFilterMenu: View {
    @Environment(AppModel.self) var model
    @Binding var filter: StatusFilter
    /// Offer «По умолчанию» (apps without a rule); the overview lists only apps with a rule.
    var includeUnset = false
    /// Shown while the filter is «Все»; otherwise the chosen status is shown.
    var title = "Статус"
    var size: CGFloat = 9
    var maxWidth: CGFloat = 120
    @State private var open = false

    var body: some View {
        let active = filter != .all
        Button { open.toggle() } label: {
            HStack(spacing: 4) {
                // Only the icon while nothing is filtered; the chosen status once it is.
                if active {
                    Text(filter.label(model).uppercased())
                        .font(Theme.ui(size, .semibold)).tracking(1)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: maxWidth, alignment: .leading)
                }
                // macOS's filter glyph: the stepped lines in a circle (bare stepped lines mean «sort»).
                Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .font(.system(size: size + 1, weight: .semibold))
            }
            .foregroundStyle(active ? Theme.accent : (open ? Theme.text : Theme.text2))
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            StatusFilterList(filter: filter, includeUnset: includeUnset) { pick in
                open = false
                filter = pick
            }
            .environment(model)
        }
        .help(L("Показать только приложения с этим статусом"))
        .accessibilityLabel(L("Фильтр по статусу") + ": " + filter.label(model))
    }
}

private struct StatusFilterList: View {
    @Environment(AppModel.self) var model
    var filter: StatusFilter
    var includeUnset: Bool
    var onPick: (StatusFilter) -> Void
    @State private var hovered: StatusFilter?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(.all) { symbol("line.3.horizontal", Theme.text2) }
            if includeUnset { row(.unset) { symbol("arrow.turn.down.right", Theme.text2) } }
            row(.direct) { TargetGlyph(target: .direct, size: 20) }
            row(.block) { TargetGlyph(target: .block, size: 20) }
            if !model.plan.exits.isEmpty {
                Divider1().padding(.vertical, 4)
                CapsLabel(text: "Серверы", size: 9).padding(.horizontal, 8).padding(.bottom, 2)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.orderedExits) { e in
                            row(.exit(e.id)) { ExitChip(exit: e, size: 20) }
                        }
                    }
                }
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .frame(width: 240)
        .foregroundStyle(Theme.text)
        .background(Theme.panel)
        .presentationBackground(Theme.panel)
        .preferredColorScheme(.dark)
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 9, weight: .bold)).foregroundStyle(color).frame(width: 20, height: 20)
    }

    private func row<Icon: View>(_ f: StatusFilter, @ViewBuilder icon: () -> Icon) -> some View {
        let selected = filter == f
        return Button { onPick(f) } label: {
            HStack(spacing: 9) {
                icon()
                Text(f.label(model)).font(Theme.ui(12, .semibold)).lineLimit(1)
                    .foregroundStyle(f == .block ? Theme.danger : Theme.text)
                Spacer(minLength: 6)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, 8).frame(height: 30)
            .background(hovered == f ? Theme.field : (selected ? Theme.accent.opacity(0.06) : .clear),
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? f : (hovered == f ? nil : hovered) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Caps column title that sorts the list: a click picks this column, a second click flips the order.
/// Every sortable title carries the same stepped «pyramid» (wide line on top = largest first; flipped when ascending):
/// in accent on the active column, dimmed on the others, so the titles line up the same way whichever is active.
struct SortHeader: View {
    var title: String
    var active: Bool
    var ascending: Bool
    var size: CGFloat = 9
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 4) {
                Text(L(title).uppercased()).font(Theme.ui(size, .semibold)).tracking(1).lineLimit(1)
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: size, weight: .bold))
                    .scaleEffect(x: 1, y: active && ascending ? -1 : 1)
                    .opacity(active || hover ? 1 : 0.45)
            }
            .foregroundStyle(active ? Theme.accent : (hover ? Theme.text : Theme.text2))
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(L("Сортировать по этому столбцу; ещё раз — в обратном порядке"))
        .accessibilityLabel(L(title))
        .accessibilityValue(active ? L(ascending ? "по возрастанию" : "по убыванию") : "")
    }
}

/// Where something goes, as plain text (owner's rule: no boxed pills): a small glyph and the name.
/// Block in red, direct in grey, outputs in the normal text colour.
struct RouteLabel: View {
    @Environment(AppModel.self) var model
    var target: RouteTarget
    var glyph: CGFloat = 14
    /// Narrow columns: «Блок» instead of «Блокировать».
    var short = false

    var body: some View {
        HStack(spacing: 6) {
            TargetGlyph(target: target, size: glyph)
            Text(text).font(Theme.ui(12, .medium)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(target == .block ? Theme.danger : (target == .direct ? Theme.text2 : Theme.text))
        }
        .help(model.targetLabel(target))
    }

    /// Outputs by their shown name (no flags, no "Авто:" prefix).
    private var text: String {
        if case .exit(let id) = target, let e = model.exit(id) { return e.shownName }
        if short && target == .block { return L("Блок") }
        return model.targetLabel(target)
    }
}

/// `OutlineButtonStyle` at row size (26 pt high), for actions inside cards such as «Изменить».
struct CompactOutlineButtonStyle: ButtonStyle {
    var color: Color = Theme.text
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(10, .semibold)).tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 11).frame(height: 26)
            .background(configuration.isPressed ? Theme.field : Color.clear, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.lineStrong, lineWidth: 1))
    }
}
