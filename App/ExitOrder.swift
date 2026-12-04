import SwiftUI
import AppKit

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
        if pinnedExits.contains(id) { pinnedExits.remove(id); trace("сервер «\(name)» откреплён") }
        else { pinnedExits.insert(id); trace("сервер «\(name)» закреплён вверху") }
    }

    func setIcon(_ id: UUID, _ icon: String) {
        let old = exitIcons[id] ?? ""
        guard old != icon else { return }
        exitIcons[id] = icon.isEmpty ? nil : icon
        trace("значок сервера «\(exit(id)?.name ?? "?")»: \(icon.isEmpty ? "флаг/код" : icon)")
    }

    /// Exits that already got their default icon once: if the user then picks the flag, it is not put back.
    private static let defaultedKey = "exitIconsDefaulted"

    /// An auto group named "Telegram" with no icon of its own gets the Telegram mark, once.
    func applyDefaultIcon(_ e: ExitProfile) {
        guard e.isGroup, exitIcons[e.id] == nil,
              e.shownName.trimmingCharacters(in: .whitespaces).lowercased() == "telegram" else { return }
        var done = Set(UserDefaults.standard.stringArray(forKey: Self.defaultedKey) ?? [])
        guard done.insert(e.id.uuidString).inserted else { return }
        UserDefaults.standard.set(Array(done), forKey: Self.defaultedKey)
        setIcon(e.id, "telegram")
    }
}

/// Pictures an exit can wear instead of its flag or code.
enum ExitIconChoice: String, CaseIterable {
    case claude, telegram
    var title: String { self == .claude ? "Claude" : "Telegram" }
}

/// Exit icon: the chosen picture, otherwise the flag or code.
struct ExitChip: View {
    @Environment(AppModel.self) var model
    var exit: ExitProfile
    var size: CGFloat = 30

    var body: some View {
        let tone = model.health[exit.id]?.tone ?? .neutral
        Group {
            switch ExitIconChoice(rawValue: model.exitIcons[exit.id] ?? "") {
            case .claude:
                ClaudeMark()
                    .frame(width: size * 0.74, height: size * 0.74)
                    .frame(width: size, height: size)
                    .background(Circle().fill(tone.color.opacity(0.08)))
                    .overlay(Circle().strokeBorder(tone.color.opacity(0.5), lineWidth: 1))
            case .telegram:
                // The flat round mark fills the round chip better than the app's squircle icon.
                TelegramMark.drawn
                    .frame(width: size - 4, height: size - 4)
                    .frame(width: size, height: size)
                    .overlay(Circle().strokeBorder(tone.color.opacity(0.5), lineWidth: 1))
            case nil:
                CodeChip(code: exit.displayCode, tone: tone, size: size)
            }
        }
        .task(id: exit.name) { if exit.isGroup { model.applyDefaultIcon(exit) } }
    }
}

/// Telegram mark: the icon of the Telegram app installed on this Mac; without it, a drawn paper plane in a blue circle.
struct TelegramMark: View {
    static let blue = Color(red: 0x2A / 255, green: 0xAB / 255, blue: 0xEE / 255)
    static let blueDeep = Color(red: 0x22 / 255, green: 0x9E / 255, blue: 0xD9 / 255)

    static let appIcon: NSImage? = {
        let ws = NSWorkspace.shared
        for id in ["ru.keepcoder.Telegram", "org.telegram.desktop", "com.tdesktop.Telegram"] {
            if let url = ws.urlForApplication(withBundleIdentifier: id) { return ws.icon(forFile: url.path) }
        }
        return FileManager.default.fileExists(atPath: "/Applications/Telegram.app") ? ws.icon(forFile: "/Applications/Telegram.app") : nil
    }()

    var body: some View {
        if let icon = Self.appIcon {
            Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Self.drawn
        }
    }

    /// Vector fallback, also used where a flat mark reads better than the app icon.
    static var drawn: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let o = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
            ctx.fill(Path(ellipseIn: CGRect(origin: o, size: CGSize(width: s, height: s))),
                     with: .linearGradient(Gradient(colors: [blue, blueDeep]), startPoint: p(0.5, 0), endPoint: p(0.5, 1)))
            // Paper plane flying up and to the right, with the folded wing.
            var plane = Path()
            plane.move(to: p(0.215, 0.49))
            plane.addLine(to: p(0.735, 0.285))
            plane.addQuadCurve(to: p(0.765, 0.32), control: p(0.77, 0.27))
            plane.addLine(to: p(0.68, 0.71))
            plane.addQuadCurve(to: p(0.635, 0.725), control: p(0.665, 0.75))
            plane.addLine(to: p(0.505, 0.63))
            plane.addLine(to: p(0.44, 0.69))
            plane.addLine(to: p(0.445, 0.585))
            plane.addLine(to: p(0.655, 0.395))
            plane.addLine(to: p(0.395, 0.555))
            plane.addLine(to: p(0.225, 0.515))
            plane.addQuadCurve(to: p(0.215, 0.49), control: p(0.2, 0.505))
            plane.closeSubpath()
            ctx.fill(plane, with: .color(.white))
        }
    }
}

/// Claude mark: the icon of the Claude app installed on this Mac (exactly the real logo);
/// without the app, a drawn spark in Claude orange.
struct ClaudeMark: View {
    static let orange = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
    private static let lengths: [CGFloat] = [1.0, 0.78, 0.93, 0.72, 0.98, 0.83, 0.75, 0.95, 0.8, 0.9, 0.7, 0.87]

    static let appIcon: NSImage? = {
        let ws = NSWorkspace.shared
        let url = ws.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
            ?? (FileManager.default.fileExists(atPath: "/Applications/Claude.app") ? URL(fileURLWithPath: "/Applications/Claude.app") : nil)
        return url.map { ws.icon(forFile: $0.path) }
    }()

    var body: some View {
        if let icon = Self.appIcon {
            Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            drawn
        }
    }

    private var drawn: some View {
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
