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
                    .buttonStyle(SmallButtonStyle(color: Theme.warning))
            case .idle, .checking:
                Button(Updater.updateWord) { Task { await u.install() } }
                    .buttonStyle(SmallButtonStyle(color: Theme.accent))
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

/// The small outlined button of every update place (tab bar corner, notices, menu bar), cut like the menu's CHECK
/// button: radius 5, faint fill, thin border.
struct SmallButtonStyle: ButtonStyle {
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(9, .semibold)).tracking(1).textCase(.uppercase)
            .foregroundStyle(configuration.isPressed ? Theme.onAccent : color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(height: 22)
            .background(configuration.isPressed ? color : color.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(0.35), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 5))
    }
}

/// Thin ring that fills with the download.
struct UpdateRing: View {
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L("Вышла Lanes \(u.available?.version ?? "")"))
                    .font(Theme.ui(13, .semibold)).foregroundStyle(Theme.text)
                if u.available?.critical == true { CriticalTag() }
                Spacer(minLength: 0)
            }
            let notes = Updater.notes(u.available?.notes ?? "")
            if !notes.isEmpty {
                ScrollView {
                    Text(verbatim: notes)
                        .font(Theme.ui(11.5)).foregroundStyle(Theme.text2)
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: compact ? 110 : 220)
                .fixedSize(horizontal: false, vertical: true)
            }
            if case .failed(let message) = u.phase {
                Text(verbatim: message).font(Theme.ui(11)).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                Spacer(minLength: 0)
                Button { u.snooze(); dismiss() } label: {
                    Text(L("Позже")).font(Theme.ui(9, .semibold)).tracking(1).textCase(.uppercase)
                        .foregroundStyle(Theme.text2).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    Task { await u.install() }
                } label: {
                    HStack(spacing: 5) {
                        if busy(u) {
                            ProgressView().controlSize(.mini).tint(Theme.accent).frame(width: 11, height: 11)
                        } else {
                            Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                        }
                        Text(busy(u) ? L("Обновление…") : Updater.updateWord)
                    }
                }
                .buttonStyle(SmallButtonStyle(color: u.available?.critical == true ? Theme.warning : Theme.accent))
                .disabled(busy(u))
                .help(L("Lanes скачает новую версию с GitHub, проверит подпись разработчика и перезапустится. Если обновилась служба, macOS попросит пароль."))
            }
            .padding(.top, 2)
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
                    .quietPanel()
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

/// After any update (the button or a new Lanes.dmg by hand): what changed in this version. Stays until read.
/// Without notes in the app (a build from source) it is a short «updated» line that goes by itself.
struct UpdatedNotice: View {
    @Environment(AppModel.self) var model
    @State private var visible = false

    var body: some View {
        let notes = Updater.bundledNotes
        ZStack(alignment: .bottomTrailing) {
            if visible, let v = model.updater.whatsNew {
                Group {
                    if notes.isEmpty { short(v) } else { card(v, notes) }
                }
                .quietPanel()
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.trailing, Theme.gap + 6)
        .padding(.bottom, TourTabBarLayout.height + 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .task {
            guard model.updater.whatsNew != nil else { return }
            try? await Task.sleep(for: .seconds(3.2))   // after the splash
            withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { visible = true }
            guard notes.isEmpty else { return }
            try? await Task.sleep(for: .seconds(5))
            close()
        }
    }

    private func short(_ v: String) -> some View {
        Text(L("Lanes обновлён до \(v)")).font(Theme.ui(12, .semibold)).foregroundStyle(Theme.text)
            .padding(.horizontal, 16).frame(height: 42)
            .allowsHitTesting(false)
    }

    private func card(_ v: String, _ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Lanes обновлён до \(v)")).font(Theme.ui(13, .semibold)).foregroundStyle(Theme.text)
            ScrollView {
                Text(verbatim: notes)
                    .font(Theme.ui(11.5)).foregroundStyle(Theme.text2)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer(minLength: 0)
                Button(L("Понятно")) { close() }.buttonStyle(SmallButtonStyle(color: Theme.accent))
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: 340)
    }

    private func close() {
        withAnimation(.easeInOut(duration: 0.3)) { visible = false }
        model.updater.whatsNewSeen()
    }
}

/// The menu bar's corner, right of the status: one small button cut like CHECK, orange for a critical update.
struct MenuUpdateBadge: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let u = model.updater
        if let r = u.available {
            let tint: Color = { if case .failed = u.phase { return Theme.warning }; return r.critical ? Theme.warning : Theme.accent }()
            Button {
                switch u.phase {
                case .downloading, .installing: break
                default: Task { await u.install() }
                }
            } label: {
                HStack(spacing: 5) {
                    switch u.phase {
                    case .downloading(let p):
                        UpdateRing(value: p).frame(width: 11, height: 11)
                        Text(verbatim: "\(Int(p * 100))%").monospacedDigit()
                    case .installing:
                        ProgressView().controlSize(.mini).tint(tint).frame(width: 11, height: 11)
                        Text(L("Установка…"))
                    case .failed:
                        Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .bold))
                        Text(L("Повторить"))
                    case .idle, .checking:
                        Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                        Text(Updater.updateWord)
                    }
                }
                .font(Theme.ui(9, .semibold)).tracking(1).textCase(.uppercase)
                .foregroundStyle(tint)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 8).frame(height: 22)
                .background(tint.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(tint.opacity(0.35), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            // The version and what is new sit in the tooltip: the button stays short beside the status word.
            .help("Lanes \(r.version)" + (Updater.notes(r.notes).isEmpty ? "" : "\n\n" + Updater.notes(r.notes)))
            .transition(.opacity)
        }
    }
}

/// «Важное» next to a critical version.
struct CriticalTag: View {
    var body: some View {
        Text(L("Важное")).font(Theme.ui(9, .semibold)).tracking(1).textCase(.uppercase).foregroundStyle(Theme.warning)
            .padding(.horizontal, 6).frame(height: 18)
            .background(Theme.warning.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.warning.opacity(0.35), lineWidth: 1))
    }
}

extension View {
    /// A floating card: the panel, a hairline and one soft shadow.
    func quietPanel() -> some View {
        background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius + 2))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius + 2).strokeBorder(Theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 20, y: 6)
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
