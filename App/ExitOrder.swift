import SwiftUI

/// Order, pins and icons of exit cards. Kept in the app only: changing them never restarts the engine.
extension AppModel {
    /// Pinned exits first, then the rest, each in the order the user dragged them into.
    var orderedExits: [ExitProfile] {
        let rank = Dictionary(exitOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let sorted = plan.exits.enumerated().sorted { a, b in
            let ra = rank[a.element.id] ?? Int.max, rb = rank[b.element.id] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
        return sorted.filter { pinnedExits.contains($0.id) } + sorted.filter { !pinnedExits.contains($0.id) }
    }

    /// Puts `id` where `target` is. Dropping onto a pinned card pins it, onto an unpinned one unpins it.
    func moveExit(_ id: UUID, onto target: UUID) {
        guard id != target else { return }
        var list = orderedExits.map(\.id)
        guard let from = list.firstIndex(of: id), let to = list.firstIndex(of: target) else { return }
        list.remove(at: from)
        list.insert(id, at: to)
        if pinnedExits.contains(target) { pinnedExits.insert(id) } else { pinnedExits.remove(id) }
        exitOrder = list
    }

    func togglePin(_ id: UUID) {
        let name = exit(id)?.name ?? "?"
        if pinnedExits.contains(id) { pinnedExits.remove(id); trace("выход «\(name)» откреплён") }
        else { pinnedExits.insert(id); trace("выход «\(name)» закреплён вверху") }
    }

    func setIcon(_ id: UUID, _ icon: String) {
        let old = exitIcons[id] ?? ""
        guard old != icon else { return }
        exitIcons[id] = icon.isEmpty ? nil : icon
        trace("значок выхода «\(exit(id)?.name ?? "?")»: \(icon.isEmpty ? "флаг/код" : icon)")
    }
}

/// Exit icon: the chosen picture, otherwise the flag or code.
struct ExitChip: View {
    @EnvironmentObject var model: AppModel
    var exit: ExitProfile
    var size: CGFloat = 30

    var body: some View {
        let tone = model.health[exit.id]?.tone ?? .neutral
        if model.exitIcons[exit.id] == "claude" {
            ClaudeMark()
                .frame(width: size * 0.58, height: size * 0.58)
                .frame(width: size, height: size)
                .background(Circle().fill(tone.color.opacity(0.08)))
                .overlay(Circle().strokeBorder(tone.color.opacity(0.5), lineWidth: 1))
        } else {
            CodeChip(code: exit.displayCode, tone: tone, size: size)
        }
    }
}

/// Claude-style spark: tapered rays of uneven length in Claude orange, drawn in code.
struct ClaudeMark: View {
    static let orange = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
    private static let lengths: [CGFloat] = [1.0, 0.78, 0.93, 0.72, 0.98, 0.83, 0.75, 0.95, 0.8, 0.9, 0.7, 0.87]

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var path = Path()
            for (i, len) in Self.lengths.enumerated() {
                let a = CGFloat(i) / CGFloat(Self.lengths.count) * 2 * .pi - .pi / 2 + (i % 2 == 0 ? 0.04 : -0.05)
                let dir = CGPoint(x: cos(a), y: sin(a)), perp = CGPoint(x: -sin(a), y: cos(a))
                let base = r * 0.13, tipW = r * 0.075, L = r * len - tipW
                let tip = CGPoint(x: c.x + dir.x * L, y: c.y + dir.y * L)
                path.move(to: CGPoint(x: c.x + perp.x * base, y: c.y + perp.y * base))
                path.addLine(to: CGPoint(x: tip.x + perp.x * tipW, y: tip.y + perp.y * tipW))
                path.addArc(center: tip, radius: tipW, startAngle: .radians(Double(a) + .pi / 2),
                            endAngle: .radians(Double(a) - .pi / 2), clockwise: true)
                path.addLine(to: CGPoint(x: c.x - perp.x * base, y: c.y - perp.y * base))
                path.closeSubpath()
            }
            path.addEllipse(in: CGRect(x: c.x - r * 0.2, y: c.y - r * 0.2, width: r * 0.4, height: r * 0.4))
            ctx.fill(path, with: .color(Self.orange))
        }
    }
}

/// Live reordering while a card is dragged over another one.
struct ExitDropDelegate: DropDelegate {
    let target: UUID
    @Binding var dragging: UUID?
    let model: AppModel

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target else { return }
        withAnimation(.easeInOut(duration: 0.18)) { model.moveExit(d, onto: target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        if let d = dragging, let pos = model.orderedExits.firstIndex(where: { $0.id == d }) {
            model.trace("выход «\(model.exit(d)?.name ?? "?")» перемещён на место \(pos + 1)")
        }
        dragging = nil
        return true
    }
}

/// Lays chips out in rows, each as wide as its text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let w = rows.map { $0.last.map { $0.x + $0.size.width } ?? 0 }.max() ?? 0
        let h = rows.last.flatMap { row in row.map { $0.y + $0.size.height }.max() } ?? 0
        return CGSize(width: proposal.width ?? w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var i = 0
        for row in arrange(width: bounds.width, subviews: subviews) {
            for item in row {
                subviews[i].place(at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + item.y), proposal: ProposedViewSize(item.size))
                i += 1
            }
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [[(x: CGFloat, y: CGFloat, size: CGSize)]] {
        var rows: [[(x: CGFloat, y: CGFloat, size: CGSize)]] = [[]]
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                rows.append([]); x = 0; y += rowH + spacing; rowH = 0
            }
            rows[rows.count - 1].append((x, y, size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
        return rows
    }
}
