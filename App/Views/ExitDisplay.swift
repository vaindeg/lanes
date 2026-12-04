import SwiftUI

// MARK: - Exit names next to a chip

extension ExitProfile {
    /// Name for places that already show the chip: flags dropped, and for auto groups the leading
    /// "Авто:" too. The stored name is untouched.
    var shownName: String {
        var n = name.withoutFlags
        if isGroup {
            for prefix in ["Авто:", "Авто -", "Авто —", "Авто"] where n.hasPrefix(prefix) {
                let rest = n.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { n = rest }
                break
            }
        }
        return n
    }
}

extension AppModel {
    /// `targetName` for the screen: «Напрямую» / «Блокировать» in the interface language, exit names as the user wrote them.
    func targetLabel(_ t: RouteTarget) -> String {
        if case .exit(let id) = t, exit(id) != nil { return targetName(t) }
        return L(targetName(t))
    }

    /// The member an auto group uses right now (nil until the model knows it).
    func groupMember(_ e: ExitProfile) -> ExitProfile? {
        guard e.isGroup, let id = health[e.id]?.current else { return nil }
        return exit(id)
    }

    /// Server line of a card or row: the server itself, or for an auto group the server of the member in use (empty until known).
    func serverLine(_ e: ExitProfile) -> String {
        guard e.isGroup else { return e.serverForDisplay }
        return groupMember(e)?.serverForDisplay ?? ""
    }
}


// MARK: - Section glyphs

/// Icon tile at the start of a section header. Subscriptions get a data-centre rack in violet
/// (the same tint as their usage strip); the provider's own logo is no longer fetched.
struct SectionGlyph: View {
    var symbol: String
    var tint: Color = Theme.text2
    var size: CGFloat = 26

    static let subscription = "server.rack"

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(shape.fill(tint.opacity(0.10)))
            .overlay(shape.strokeBorder(tint.opacity(0.35), lineWidth: 1))
            .accessibilityHidden(true)
    }
}
