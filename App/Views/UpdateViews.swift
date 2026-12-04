import SwiftUI
import AppKit

// MARK: - Update UI
//
// Three places: the tab bar's bottom-right corner (where the red alert lives; a problem always wins the corner),
// a card that slides in above the tab bar once per launch, and a line in Settings.

/// What the corner shows for an update, or nil when there is nothing to say.
@MainActor enum UpdateCorner {
    static func shows(_ u: Updater) -> Bool {
        switch u.phase {
        case .downloading, .installing: return true
        case .failed: return u.available != nil
        case .idle, .checking: return u.available != nil
        }
    }
}

/// Bottom-right corner of the tab bar: "LANES 0.6 IS OUT" with an "Update" button, then the progress.
struct TabBarUpdate: View {
    @Environment(AppModel.self) var model
    @State private var notesShown = false
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let u = model.updater
        // On a narrow window the text goes and the button stays, so nothing runs into the tabs.
        ViewThatFits(in: .horizontal) {
            content(u, text: true)
            content(u, text: false)
        }
        .frame(maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.2), value: u.phase)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func content(_ u: Updater, text: Bool) -> some View {
        HStack(spacing: 8) {
            if text {
            Button { notesShown.toggle() } label: {
                Text(line(u).uppercased())
                    .font(Theme.ui(10, .bold)).tracking(0.9)
                    .foregroundStyle(tone(u))
                    .shadow(color: tone(u).opacity(0.45), radius: 5)
                    .multilineTextAlignment(.trailing)
                    .lineSpacing(1)
                    .fixedSize()
                    .opacity(hover ? 0.8 : 1)
                    .contentTransition(.numericText())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help(L("Что нового"))
            .popover(isPresented: $notesShown, arrowEdge: .top) {
                UpdateCard(compact: false) { notesShown = false }
                    .environment(model)
                    .frame(width: 340)
                    .padding(16)
                    .background(Theme.panel)
                    .preferredColorScheme(.dark)
            }
            }

            switch u.phase {
            case .downloading(let p):
                UpdateRing(value: p).frame(width: 18, height: 18)
            case .installing:
                ProgressView().controlSize(.small).tint(Theme.accent)
            case .failed:
                Button(L("Повторить")) { Task { await u.install() } }
                    .buttonStyle(CornerPillStyle(color: Theme.warning))
            case .idle, .checking:
                Button(Updater.updateWord) { Task { await u.install() } }
                    .buttonStyle(CornerPillStyle(color: Theme.accent))
                    .help(text ? "" : line(u).replacingOccurrences(of: "\n", with: " "))
            }
        }
        .fixedSize()
    }

    /// Two short lines, broken where we choose: never in the middle of a word.
    private func line(_ u: Updater) -> String {
        switch u.phase {
        case .downloading(let p): return L("Скачивание") + " \(Int(p * 100))%"
        case .installing: return L("Установка…")
        case .failed: return L("Сбой\nобновления")
        case .idle, .checking: return L("Вышла новая\nверсия Lanes")
        }
    }

    private func tone(_ u: Updater) -> Color {
        if case .failed = u.phase { return Theme.warning }
        return Theme.accent
    }
}

/// Small outlined capsule in the tab bar corner.
private struct CornerPillStyle: ButtonStyle {
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(9.5, .bold)).tracking(0.9).textCase(.uppercase)
            .foregroundStyle(configuration.isPressed ? Theme.onAccent : color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).frame(height: 24)
            // The border is a filled ring (outer capsule, inner capsule 1 pt in): a stroked capsule renders with
            // stray ticks at its round ends.
            .background {
                ZStack {
                    Capsule().fill(color.opacity(0.7))
                    Capsule().fill(Theme.panel).padding(1)
                    Capsule().fill(configuration.isPressed ? color : color.opacity(0.1)).padding(1)
                }
            }
            .contentShape(Capsule())
    }
}

/// Thin ring that fills with the download.
private struct UpdateRing: View {
    var value: Double
    var body: some View {
        ZStack {
            Circle().stroke(Theme.accent.opacity(0.18), lineWidth: 2)
            Circle().trim(from: 0, to: max(0.02, value)).stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Theme.accent.opacity(0.6), radius: 3)
        }
        .animation(.linear(duration: 0.2), value: value)
    }
}

/// Version, what's new and the buttons: the slide-in notice and the corner's popover.
struct UpdateCard: View {
    @Environment(AppModel.self) var model
    var compact: Bool
    var dismiss: () -> Void

    var body: some View {
        let u = model.updater
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 22)).foregroundStyle(Theme.accent)
                    .shadow(color: Theme.accent.opacity(0.5), radius: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Вышла Lanes \(u.available?.version ?? "")"))
                        .font(Theme.ui(13, .semibold)).foregroundStyle(Theme.text)
                    Text(L("У вас \(Updater.current)"))
                        .font(Theme.ui(11)).foregroundStyle(Theme.text2)
                }
                Spacer(minLength: 0)
            }
            let notes = Updater.notes(u.available?.notes ?? "")
            if !notes.isEmpty {
                ScrollView {
                    Text(verbatim: notes)
                        .font(Theme.ui(11.5)).foregroundStyle(Theme.text.opacity(0.85))
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: compact ? 96 : 220)
                .fixedSize(horizontal: false, vertical: true)
            }
            if case .failed(let message) = u.phase {
                Text(verbatim: message).font(Theme.ui(11)).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(L("Lanes скачает новую версию с GitHub, проверит подпись разработчика и перезапустится. Если обновилась служба, macOS попросит пароль."))
                .font(Theme.ui(10.5)).foregroundStyle(Theme.text2).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(L("Позже")) { u.snooze(); dismiss() }
                    .buttonStyle(OutlineButtonStyle())
                Button {
                    Task { await u.install() }
                } label: {
                    HStack(spacing: 6) {
                        if busy(u) { ProgressView().controlSize(.mini).tint(Theme.onAccent) }
                        Text(busy(u) ? L("Обновление…") : Updater.updateWord)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy(u))
            }
        }
    }

    private func busy(_ u: Updater) -> Bool {
        switch u.phase {
        case .downloading, .installing: return true
        default: return false
        }
    }
}

/// Slides in above the tab bar's right corner when a new version is found (once per launch, or a day after «Позже»).
struct UpdateNotice: View {
    @Environment(AppModel.self) var model
    @State private var closed = false

    var body: some View {
        let u = model.updater
        let show = u.available != nil && !u.snoozed && !closed && model.appMode != nil
        ZStack(alignment: .bottomTrailing) {
            if show {
                UpdateCard(compact: true) { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { closed = true } }
                    .padding(16)
                    .frame(width: 340)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius + 2))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius + 2).strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
                    .shadow(color: Theme.accent.opacity(0.12), radius: 30)
                    .overlay(alignment: .topTrailing) {
                        Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { closed = true } } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text2)
                                .frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(6)
                        .accessibilityLabel(L("Закрыть"))
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.trailing, Theme.gap + 6)
        .padding(.bottom, TourTabBarLayout.height + 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .animation(.spring(response: 0.5, dampingFraction: 0.88), value: show)
    }
}

/// One-time note after the app was updated: slides in, stays a few seconds, goes.
struct UpdatedNotice: View {
    @Environment(AppModel.self) var model
    @State private var visible = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if visible, let v = model.updater.justUpdated {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Theme.accent)
                    Text(L("Lanes обновлён до \(v)")).font(Theme.ui(12, .semibold)).foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 16).frame(height: 44)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius + 2))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius + 2).strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 20, y: 6)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.trailing, Theme.gap + 6)
        .padding(.bottom, TourTabBarLayout.height + 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(false)
        .task {
            guard model.updater.justUpdated != nil else { return }
            try? await Task.sleep(for: .seconds(3.2))   // after the splash
            withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { visible = true }
            try? await Task.sleep(for: .seconds(5))
            withAnimation(.easeInOut(duration: 0.4)) { visible = false }
            model.updater.justUpdated = nil
        }
    }
}

/// Settings: the version and a manual check.
struct UpdateSettingsCard: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let u = model.updater
        Card(title: "Обновления") {
            HStack(spacing: 8) {
                StatusDot(tone: u.available != nil ? .checking : .ok)
                Text(status(u)).font(Theme.ui(12, .medium)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if u.available != nil {
                    Button(Updater.updateWord) { Task { await u.install() } }
                        .buttonStyle(PrimaryButtonStyle()).disabled(busy(u))
                } else {
                    Button {
                        Task { await u.check(manual: true) }
                    } label: {
                        HStack(spacing: 6) {
                            if u.phase == .checking { ProgressView().controlSize(.mini) }
                            Text(L("Проверить"))
                        }
                    }
                    .buttonStyle(OutlineButtonStyle()).disabled(u.phase == .checking)
                }
            }
            if case .failed(let message) = u.phase {
                Text(verbatim: message).font(Theme.ui(11)).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(L("Lanes сам проверяет GitHub раз в несколько часов и ставит только версии, подписанные разработчиком."))
                .font(Theme.ui(11)).foregroundStyle(Theme.text2).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func status(_ u: Updater) -> String {
        if let r = u.available { return L("Версия \(Updater.current) · вышла \(r.version)") }
        if u.phase == .checking { return L("Версия \(Updater.current) · проверяю…") }
        if u.upToDate { return L("Версия \(Updater.current) · это последняя") }
        return L("Версия \(Updater.current)")
    }

    private func busy(_ u: Updater) -> Bool {
        switch u.phase {
        case .downloading, .installing: return true
        default: return false
        }
    }
}
