import SwiftUI

/// First run, right after the splash: «Обычный» or «Продвинутый». Each card shows its mode's real main screen,
/// scaled down and inert. A click picks the mode (RootView fades the chooser out and the app in).
struct ModeChooser: View {
    @Environment(AppModel.self) var model
    var onChoose: (AppMode) -> Void
    @State private var hover: AppMode?

    private static let gap: CGFloat = 18
    private static let side: CGFloat = 36
    private static let cardPadding: CGFloat = 20
    private static let maxWidth: CGFloat = 1160

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - Self.side * 2, Self.maxWidth)
            let cardW = (width - Self.gap) / 2
            VStack(spacing: 0) {
                Text(L("Выберите режим").uppercased())
                    .font(Theme.display(24, .medium)).tracking(2)
                if !model.legacyNote.isEmpty {
                    // What the import from the earlier version did.
                    VStack(spacing: 4) {
                        ForEach(model.legacyNote, id: \.self) { line in
                            Text(L(line)).font(Theme.ui(12))
                                .foregroundStyle(line == model.legacyNote.first ? Theme.accent : Theme.text2)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: 640)
                    .padding(.top, 10)
                }
                HStack(alignment: .top, spacing: Self.gap) {
                    card(.simple, width: cardW)
                    card(.advanced, width: cardW)
                }
                // Both cards as tall as the taller one, so the previews line up.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 26)
                Text(L("Режим можно сменить в любой момент в настройках"))
                    .font(Theme.ui(12)).foregroundStyle(Theme.text2)
                    .padding(.top, 20)
                if let error = model.lastError {
                    Text(L(error)).font(Theme.ui(11)).foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center).frame(maxWidth: 600)
                        .padding(.top, 8)
                }
            }
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The heading's leading adds air above its caps: a few points up centre the visible group.
            .offset(y: -6)
        }
    }

    private func title(_ m: AppMode) -> String { m == .simple ? "Обычный" : "Продвинутый" }

    private func text(_ m: AppMode) -> String {
        m == .simple
            ? "Обычный VPN с бесплатными белыми списками и без утечек реального IP."
            : "Полный контроль: какой IP видит каждый сайт и приложение, весь трафик под контролем. Для опытных пользователей и строгой анонимности."
    }

    private func card(_ m: AppMode, width: CGFloat) -> some View {
        let lit = hover == m
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { onChoose(m) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(L(title(m)).uppercased())
                    .font(Theme.display(22, .medium)).tracking(1.5)
                    .foregroundStyle(lit ? Theme.accent : Theme.text)
                    .shadow(color: lit ? Theme.accent.opacity(0.45) : .clear, radius: 6)
                Text(L(text(m)))
                    .font(Theme.ui(12.5)).foregroundStyle(Theme.text.opacity(0.82))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                Spacer(minLength: 18)
                ModePreview(mode: m, width: width - Self.cardPadding * 2, lit: lit)
            }
            .padding(Self.cardPadding)
            .frame(width: width)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Theme.panel, in: shape)
            .overlay(shape.strokeBorder(lit ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: 1))
            .shadow(color: lit ? Theme.accent.opacity(0.16) : .clear, radius: 18)
            .contentShape(shape)
        }
        .buttonStyle(ChooserPressStyle())
        .onHover { on in
            withAnimation(.easeOut(duration: 0.2)) { hover = on ? m : (hover == m ? nil : hover) }
        }
        .accessibilityLabel(L(title(m)))
        .accessibilityHint(L(text(m)))
    }
}

/// A mode's main screen and tab bar as they look in a 1180-pt window, scaled to `width`. Inert: no clicks, no focus.
struct ModePreview: View {
    var mode: AppMode
    var width: CGFloat
    var lit = false
    /// The window's content below the title strip at the default size (1180 × 880).
    static let virtual = CGSize(width: 1180, height: 850)

    var body: some View {
        let s = width / Self.virtual.width
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 0) {
            Group {
                if mode == .simple { SimpleView() } else { OverviewView() }
            }
            .padding(Theme.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            if mode == .simple { SimpleTabBar() } else { TabBar() }
        }
        .frame(width: Self.virtual.width, height: Self.virtual.height)
        .background(Theme.bg)
        .scaleEffect(s, anchor: .topLeading)
        .frame(width: width, height: Self.virtual.height * s, alignment: .topLeading)
        .clipShape(shape)
        .overlay(shape.strokeBorder(lit ? Theme.accent.opacity(0.35) : Theme.line, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The card sinks a little while pressed.
private struct ChooserPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
