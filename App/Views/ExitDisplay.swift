import SwiftUI

// MARK: - Exit names next to a chip

extension ExitProfile {
    /// Name for places that already show the chip: flags dropped, and for auto groups the leading
    /// "Авто:" too, since the «АВТО» badge says it. The stored name is untouched.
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
    /// Auto group: "сейчас Нидерланды 2 · из 3", or "авто из 3 серверов" until the model knows the member in use.
    func groupLine(_ e: ExitProfile) -> String {
        let count = e.group?.count ?? 0
        if let id = health[e.id]?.current, let m = exit(id) { return "сейчас \(m.shownName) · из \(count)" }
        return e.serverForDisplay
    }
}

/// Small «АВТО» mark for auto groups.
struct AutoBadge: View {
    var body: some View {
        Text("АВТО").font(Theme.ui(8, .bold)).tracking(0.8)
            .foregroundStyle(Theme.violet)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Theme.violet.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.violet.opacity(0.45), lineWidth: 1))
            .fixedSize()
            .accessibilityLabel("авто-группа")
    }
}

// MARK: - Subscription logo

/// The provider's own icon (fetched from the subscription host like site icons), otherwise a monogram tile.
/// Only the host is used, never the full subscription URL.
struct SubscriptionLogo: View {
    var sub: SubscriptionInfo
    var title: String
    var size: CGFloat = 30
    @ObservedObject private var cache = SiteIconCache.shared

    private var domains: [String] {
        guard let host = URL(string: sub.url)?.host, IPRange.normalize(host) == nil,
              let d = DomainName.normalize(host) else { return [] }
        let labels = d.split(separator: ".")
        // "sub.provider.com" → also try "provider.com".
        return labels.count > 2 ? [d, labels.dropFirst().joined(separator: ".")] : [d]
    }

    var body: some View {
        let domains = self.domains
        let icon = domains.first.flatMap { cache.icons[$0] }
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        ZStack {
            if let icon {
                let image = Image(nsImage: icon.image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                switch icon.style {
                case .fullBleed:
                    image.clipShape(shape).overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
                case .lightPlate:
                    image.padding(size * 0.16).background(shape.fill(Theme.text))
                case .darkPlate:
                    image.padding(size * 0.16).background(shape.fill(Theme.field))
                        .overlay(shape.strokeBorder(Theme.lineStrong, lineWidth: 1))
                }
            } else {
                shape.fill(LinearGradient(colors: [Theme.accent.opacity(0.32), Theme.violet.opacity(0.16)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(shape.strokeBorder(Theme.accent.opacity(0.6), lineWidth: 1))
                    .overlay(Text(monogram).font(Theme.display(size * 0.52, .semibold)).foregroundStyle(Theme.text)
                        .shadow(color: Theme.accent.opacity(0.5), radius: 4))
                    .shadow(color: Theme.accent.opacity(0.2), radius: 6)
            }
        }
        .frame(width: size, height: size)
        .task(id: domains) { if !domains.isEmpty { cache.request(domains) } }
        .accessibilityHidden(true)
    }

    private var monogram: String {
        title.first(where: \.isLetter).map { String($0).uppercased() } ?? "•"
    }
}
