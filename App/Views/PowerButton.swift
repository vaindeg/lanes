import SwiftUI

// MARK: - Protection clock

/// Remembers when protection came up, so the timer survives tab switches and relaunches.
/// Attached to the always-present menu bar label (and the overview), so it tracks changes made anywhere.
struct ProtectionClock: ViewModifier {
    static let key = "protectionSince"
    @Environment(AppModel.self) var model
    @AppStorage(ProtectionClock.key) private var since: Double = 0

    func body(content: Content) -> some View {
        content
            .onChange(of: model.protection, initial: true) { _, _ in sync() }
            .onChange(of: model.desired.engine) { _, _ in sync() }
    }

    private func sync() {
        // Off by intent: reset. On: start counting at the first moment it really works,
        // and keep counting through rule changes and short hiccups.
        if !model.desired.engine { if since != 0 { since = 0 } }
        else if model.protectionOK && since == 0 { since = Date().timeIntervalSince1970 }
    }
}

extension View {
    func tracksProtectionClock() -> some View { modifier(ProtectionClock()) }
}

// MARK: - Power button

/// The hero of «Обзор»: status line, big round power button with a running timer, one line of context.
/// `compact` is the menu bar version: a small button with status and timer beside it.
struct PowerHero: View {
    @Environment(AppModel.self) var model
    @AppStorage(ProtectionClock.key) private var since: Double = 0
    var size: CGFloat = 164
    /// Text and spacing of the full layout grow with this (the overview fits the hero to its card); `size` is the button.
    var scale: CGFloat = 1
    var compact = false

    private enum Phase { case on, connecting, disconnecting, off, closed, failed, noHelper }

    private var phase: Phase {
        switch model.protection {
        case .working: return .on
        case .applying: return model.desired.engine ? .connecting : .disconnecting
        case .off: return .off
        case .blockedByKillSwitch: return .closed
        case .noHelper: return .noHelper
        case .failed:
            // Right after switching on (here, on another screen or in the menu bar) the engine needs a few seconds
            // before it answers.
            if since == 0, model.engineStarting { return .connecting }
            return .failed
        }
    }

    private var color: Color {
        switch phase {
        case .on: return Theme.accent
        case .connecting, .disconnecting: return Theme.gold
        case .closed: return Theme.warning
        case .failed: return Theme.danger
        case .off, .noHelper: return Theme.axis
        }
    }

    private var word: String { L(wordRU) }

    private var wordRU: String {
        switch phase {
        case .on: return "Подключено"
        case .connecting: return "Подключение…"
        case .disconnecting: return "Отключение…"
        case .off: return "Выключено"
        case .closed: return "Сеть закрыта"
        case .failed: return "Сбой"
        case .noHelper: return "Нет службы"
        }
    }

    private var hint: String {
        switch phase {
        case .connecting: return L("Служба запускает движок и применяет правила")
        case .disconnecting: return L("Служба останавливает движок")
        default: return L(model.protection.hint)
        }
    }

    private var timerSince: Double { phase == .on || (model.desired.engine && since > 0) ? since : 0 }

    var body: some View {
        if compact { compactBody } else { fullBody }
    }

    private var compactBody: some View {
        HStack(spacing: 14) {
            powerButton
            VStack(alignment: .leading, spacing: 3) {
                Text(word.uppercased()).font(Theme.display(18, .medium)).tracking(1).foregroundStyle(color)
                    .shadow(color: phase == .on ? color.opacity(0.5) : .clear, radius: 6)
                    .accessibilityLabel(L("Статус") + ": " + word.lowercased())
                TimerText(since: timerSince, active: phase == .on)
                if phase == .failed || phase == .closed || phase == .noHelper {
                    Text(hint).font(Theme.ui(10)).foregroundStyle(phase == .noHelper ? Theme.warning : color)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .help(L(model.protection.hint))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var powerButton: some View {
        Button {
            model.setEngine(!model.desired.engine, from: compact ? .menuBar : .window)
        } label: {
            face
        }
        .buttonStyle(PowerPressStyle())
        .disabled(!model.helperInstalled)
        .help(L(model.desired.engine ? "Выключить движок" : "Включить движок"))
        .accessibilityLabel(L(model.desired.engine ? "Выключить защиту" : "Включить защиту"))
        .accessibilityValue(phase == .on && since > 0 ? "\(word), \(Self.elapsed(Date().timeIntervalSince1970 - since))" : word)
    }

    private var fullBody: some View {
        VStack(spacing: 18 * scale) {
            HStack(spacing: 8 * scale) {
                Text(L("Статус").uppercased() + ":").font(Theme.display(18 * scale, .regular)).tracking(1).foregroundStyle(Theme.text2)
                Text(word.uppercased()).font(Theme.display(18 * scale, .medium)).tracking(1).foregroundStyle(color)
                    .shadow(color: phase == .on ? color.opacity(0.5) : .clear, radius: 6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L("Статус") + ": " + word.lowercased())

            powerButton

            VStack(spacing: 8) {
                if model.helperInstalled {
                    // Only reasons are worth a line; "connected"/"off" speak for themselves.
                    if phase == .failed || phase == .closed {
                        Text(hint)
                            .font(Theme.ui(11 * min(scale, 1.2)))
                            .foregroundStyle(color)
                            .multilineTextAlignment(.center).lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 360)
                    }
                } else {
                    Button { model.section = .system } label: {
                        HStack(spacing: 5) {
                            Text(L("Установите службу в Настройках"))
                            Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold))
                        }
                        .font(Theme.ui(11 * min(scale, 1.2), .semibold)).foregroundStyle(Theme.warning)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var face: some View {
        let ring = size + (compact ? 12 : 22)
        return ZStack {
            // Soft halo behind the button.
            if phase != .off && phase != .noHelper {
                Circle()
                    .fill(RadialGradient(colors: [color.opacity(phase == .on ? 0.22 : 0.12), .clear],
                                         center: .center, startRadius: size * 0.42, endRadius: size * 0.82))
                    .frame(width: size * 1.7, height: size * 1.7)
                    .allowsHitTesting(false)
            }
            // Track.
            Circle().stroke(Theme.lineStrong, lineWidth: 3).frame(width: ring, height: ring)
            // State ring.
            switch phase {
            case .on: GlowRing(color: color, diameter: ring)
            case .connecting, .disconnecting: SpinRing(color: color, diameter: ring)
            case .closed, .failed:
                Circle().stroke(color.opacity(0.85), lineWidth: 3).frame(width: ring, height: ring)
                    .shadow(color: color.opacity(0.5), radius: 8)
            case .off, .noHelper: EmptyView()
            }
            // Face.
            Circle()
                .fill(LinearGradient(colors: [Theme.field, Theme.bg], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(phase == .on ? color.opacity(0.35) : Theme.line, lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
                .frame(width: size, height: size)
            VStack(spacing: 10) {
                Image(systemName: "power")
                    .font(.system(size: size * 0.27, weight: .medium))
                    .foregroundStyle(phase == .off || phase == .noHelper ? Theme.text2 : color)
                    .shadow(color: phase == .on ? color.opacity(0.7) : .clear, radius: 10)
                if !compact { TimerText(since: timerSince, active: phase == .on, size: 15 * scale) }
            }
            // Icon and timer together sit exactly on the button's centre (owner: no downward nudge).
        }
        .frame(width: size * 1.25, height: size * 1.25)
        .contentShape(Circle())
        .opacity(model.helperInstalled ? 1 : 0.55)
    }

    static func elapsed(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}

private struct TimerText: View {
    var since: Double
    var active: Bool
    var size: CGFloat = 15
    var body: some View {
        if since > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                text(PowerHero.elapsed(ctx.date.timeIntervalSince1970 - since))
            }
        } else {
            text("00:00:00")
        }
    }
    private func text(_ s: String) -> some View {
        Text(s).font(Theme.display(size, .regular)).monospacedDigit().tracking(1)
            .foregroundStyle(active ? Theme.text : Theme.text2.opacity(0.6))
    }
}

/// Connected: a mint ring that breathes slowly.
private struct GlowRing: View {
    var color: Color
    var diameter: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.screenActive) private var active

    var body: some View {
        ZStack {
            BreathingGlow(color: NSColor(color), diameter: diameter, breathing: active && !reduceMotion)
                .frame(width: diameter + BreathingGlow.margin * 2, height: diameter + BreathingGlow.margin * 2)
                .allowsHitTesting(false)
            Circle().stroke(color, lineWidth: 3).frame(width: diameter, height: diameter)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// The ring's soft glow, breathing in Core Animation. The same breathing done as a SwiftUI `repeatForever` redrew
/// the whole window every frame (45–55 % CPU, and it kept going on the hidden dashboard); here the render server
/// runs it and the app does nothing between frames. Stops while the screen is hidden.
private struct BreathingGlow: NSViewRepresentable {
    static let margin: CGFloat = 30
    var color: NSColor
    var diameter: CGFloat
    var breathing: Bool

    final class GlowView: NSView {
        let ring = CAShapeLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = false
            ring.fillColor = nil
            ring.lineWidth = 3
            ring.shadowOffset = .zero
            ring.shadowRadius = 14
            ring.shadowOpacity = 0.9
            layer?.addSublayer(ring)
        }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> GlowView { GlowView() }

    func updateNSView(_ v: GlowView, context: Context) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let m = Self.margin
        v.ring.frame = CGRect(x: 0, y: 0, width: diameter + m * 2, height: diameter + m * 2)
        v.ring.path = CGPath(ellipseIn: CGRect(x: m, y: m, width: diameter, height: diameter), transform: nil)
        v.ring.strokeColor = color.cgColor
        v.ring.shadowColor = color.cgColor
        CATransaction.commit()

        let running = v.ring.animation(forKey: "breathe") != nil
        if breathing && !running {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.5
            fade.toValue = 1.0
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1.0
            grow.toValue = 1.02
            let group = CAAnimationGroup()
            group.animations = [fade, grow]
            group.duration = 2.6
            group.autoreverses = true
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            v.ring.opacity = 0.75
            v.ring.add(group, forKey: "breathe")
        } else if !breathing && running {
            v.ring.removeAnimation(forKey: "breathe")
            v.ring.opacity = 0.75
        } else if !breathing {
            v.ring.opacity = 0.75
        }
    }
}

/// Connecting: an arc running round the track.
private struct SpinRing: View {
    var color: Color
    var diameter: CGFloat
    @State private var turn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().trim(from: 0, to: 0.28)
            .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: diameter, height: diameter)
            .shadow(color: color.opacity(0.6), radius: 6)
            .rotationEffect(.degrees(turn ? 270 : -90))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { turn = true }
            }
    }
}

private struct PowerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Kill switch

/// Mini card under the power button.
struct KillSwitchCard: View {
    @Environment(AppModel.self) var model
    /// Follows the power button's scale on the overview, but grows only half as fast, so the row stays a row.
    var scale: CGFloat = 1

    static func width(scale: CGFloat) -> CGFloat { 300 * (1 + (scale - 1) * 0.5) }

    var body: some View {
        let on = model.desired.killSwitch
        let k = 1 + (scale - 1) * 0.5
        HStack(spacing: 10) {
            Image(systemName: on ? "lock.shield.fill" : "lock.shield")
                .font(.system(size: 14 * k))
                .foregroundStyle(on ? Theme.accent : Theme.text2)
                .frame(width: 18 * k)
            Text(L("KILL SWITCH")).font(Theme.ui(11 * k, .bold)).tracking(1.1)
            Spacer()
            Toggle("Kill switch", isOn: Binding(get: { on }, set: { model.setKillSwitch($0, from: .window) }))
                .labelsHidden()
                .toggleStyle(.switch).tint(Theme.accent).controlSize(.small)
                .disabled(!model.helperInstalled)
        }
        .padding(.horizontal, 14 * k).frame(height: 46 * k)
        .frame(width: Self.width(scale: scale))
        .background(Theme.bg.opacity(0.35), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(on ? Theme.accent.opacity(0.35) : Theme.line, lineWidth: 1))
        .help(L(KillSwitchToggle.helpText))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Kill switch")
        .accessibilityValue(L(on ? "включён" : "выключен"))
    }
}

// MARK: - Components

/// СЛУЖБА / ДВИЖОК / PF / ВЫХОДЫ: a bar and a label each.
struct ComponentStrip: View {
    @Environment(AppModel.self) var model

    /// Display name and tooltip per flag of `model.componentFlags` (keyed by the model's own name).
    /// The captions stay English in Russian too; they and the tooltips go through `L` (Chinese has its own words).
    /// Grey when off on purpose or not checked yet; red only when something that should work does not.
    private static let names: [String: (String, String)] = [
        "Служба": ("SERVICE", "Служба Lanes с правами администратора"),
        "Движок": ("VPN", "Туннель sing-box"),
        "pf": ("KILL SWITCH", "Без туннеля в интернет не выйти"),
        "Серверы": ("SERVERS", "Сколько серверов отвечает"),
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(model.componentFlags, id: \.0) { flag in
                let (labelRU, helpRU) = Self.names[flag.0] ?? (flag.0.uppercased(), flag.0)
                let label = L(labelRU)
                let help = L(helpRU)
                let ok = flag.1 == .ok, fault = flag.1 == .fault
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(ok ? Theme.accent : fault ? Theme.danger : Theme.lineStrong)
                        .frame(height: 4)
                        .shadow(color: ok ? Theme.accent.opacity(0.5) : .clear, radius: 3)
                    // Fixed width: the cell never gets narrower than its label, so "KILL SWITCH" stays on one line.
                    Text(label).font(Theme.ui(9, .semibold)).tracking(0.6)
                        .foregroundStyle(fault ? Theme.danger : Theme.text2)
                        .lineLimit(1).fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .help(help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(label): " + L(ok ? "в порядке" : fault ? "не работает" : "выключено или ещё не проверено"))
                .accessibilityHint(help)
            }
        }
    }
}
