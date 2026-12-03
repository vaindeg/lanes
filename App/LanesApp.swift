import SwiftUI
import AppKit

@main
struct LanesApp: App {
    @StateObject private var model: AppModel

    init() {
        Theme.registerBundledFonts()
        _model = StateObject(wrappedValue: AppModel())
    }

    var body: some Scene {
        Window("Lanes", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1180, minHeight: 760)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)

        MenuBarExtra {
            MenuBarView().environmentObject(model).preferredColorScheme(.dark)
        } label: {
            MenuBarLabel().environmentObject(model)
        }
        .menuBarExtraStyle(.window)
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: Theme.gap) {
            SidebarView().zIndex(1)   // above the overview's ambient glow, which may bleed this way
            Group {
                switch model.section {
                case .overview: OverviewView()
                case .apps: AppsView()
                case .sites: SitesView()
                case .exits: ExitsView()
                case .log: LogView()
                case .system: SystemView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Theme.gap)
        .padding(.top, 18)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .ignoresSafeArea()
    }
}

struct SidebarView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                    .shadow(color: Theme.accent.opacity(0.6), radius: 6)
                Text("LANES").font(Theme.display(22, .semibold)).tracking(2)
            }
            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 22)

            VStack(spacing: 2) {
                ForEach(Section.allCases) { section in
                    Button { model.section = section } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.icon).font(.system(size: 12)).frame(width: 16)
                            Text(section.title.uppercased()).font(Theme.ui(11, .semibold)).tracking(1)
                            Spacer()
                            if let n = badge(section), n > 0 {
                                Text("\(n)").font(Theme.display(11)).foregroundStyle(Theme.text2)
                            }
                            if section == .system && !model.helperInstalled {
                                StatusDot(tone: .blocked)
                            }
                        }
                        .foregroundStyle(model.section == section ? Theme.accent : Theme.text2)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(model.section == section ? Theme.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                        .overlay(alignment: .leading) {
                            if model.section == section {
                                Rectangle().fill(Theme.accent).frame(width: 2, height: 16).shadow(color: Theme.accent, radius: 4)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)

            SidebarAlert().padding(.horizontal, 10).padding(.top, 16)

            Spacer()
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func badge(_ s: Section) -> Int? {
        switch s {
        case .apps: return model.plan.apps.count
        case .sites: return model.plan.sites.count
        case .exits: return model.plan.exits.count
        default: return nil
        }
    }
}

/// Shown under the navigation only when something needs attention; opens «Система».
struct SidebarAlert: View {
    @EnvironmentObject var model: AppModel
    /// When the failure was first seen: short gaps (the engine is starting) are not worth an alert.
    @State private var troubleSince: Date?

    private var failure: String? {
        if case .failed(let message) = model.protection { return message }
        return nil
    }

    private struct Issue { var title: String; var detail: String?; var color: Color; var tooltip: String }

    private var issue: Issue? {
        if !model.helperInstalled {
            return Issue(title: "Служба не установлена · подключение не защищено", color: Theme.danger, tooltip: ProtectionState.noHelper.hint)
        }
        if let message = failure, let t = troubleSince, Date().timeIntervalSince(t) > 8 {
            if model.desired.engine && !model.engineRunning && message == "Движок не отвечает" {
                // pf still loaded means nothing leaks past the dead engine: "closed", not "unprotected".
                let sealed = model.helperStatus?.killSwitch == true
                return Issue(title: "Движок не отвечает" + (sealed ? " · интернет закрыт" : " · подключение не защищено"),
                             color: sealed ? Theme.warning : Theme.danger, tooltip: message)
            }
            return Issue(title: Self.short(message), color: Theme.danger, tooltip: message)
        }
        if model.helperOutdated {
            return Issue(title: "Подключение может быть не защищено", detail: "Обновите службу", color: Theme.danger, tooltip: model.helperOutdatedText)
        }
        return nil
    }

    /// First clause of a model message: "Трафик идёт мимо туннеля: другой VPN…" → "Трафик идёт мимо туннеля".
    static func short(_ message: String) -> String {
        let cut = [": ", ". "].compactMap { message.range(of: $0)?.lowerBound }.min()
        let head = cut.map { String(message[..<$0]) } ?? message
        return head.count > 70 ? String(head.prefix(68)) + "…" : head
    }

    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let issue {
                Button { model.section = .system } label: {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "exclamationmark.circle.fill").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(issue.color)
                            .shadow(color: issue.color.opacity(0.7), radius: 5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(issue.title).font(Theme.ui(11, .bold)).foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            if let detail = issue.detail {
                                Text(detail).font(Theme.ui(10, .medium)).foregroundStyle(issue.color)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(11)
                    .background(issue.color.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.controlRadius + 1))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius + 1).strokeBorder(issue.color.opacity(0.75), lineWidth: 1))
                    .shadow(color: issue.color.opacity(pulse ? 0.45 : 0.15), radius: pulse ? 12 : 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(issue.tooltip + "\nНажмите, чтобы открыть «Система».")
                .accessibilityLabel("Внимание: \(issue.title)\(issue.detail.map { ". \($0)" } ?? "")")
                .accessibilityHint("Открывает вкладку «Система»")
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulse = true }
                }
            }
        }
        .onChange(of: failure, initial: true) { _, f in troubleSince = f == nil ? nil : (troubleSince ?? Date()) }
    }
}

/// Compact kill switch for the menu bar popover: a label and a switch, details in the tooltip.
struct KillSwitchToggle: View {
    static let helpText = "Закрывает интернет, когда движок выключен. Пока движок включён, мимо него ничего не уходит и без этого переключателя."
    @EnvironmentObject var model: AppModel

    var body: some View {
        let on = model.desired.killSwitch
        HStack(spacing: 8) {
            Image(systemName: on ? "lock.shield.fill" : "lock.shield")
                .font(.system(size: 12)).foregroundStyle(on ? Theme.accent : Theme.text2)
            Text("KILL SWITCH").font(Theme.ui(10, .bold)).tracking(0.8)
            Spacer()
            Toggle("Kill switch", isOn: Binding(get: { on }, set: { model.setKillSwitch($0) }))
                .labelsHidden()
                .toggleStyle(.switch).tint(Theme.accent).controlSize(.mini)
                .disabled(!model.helperInstalled)
        }
        .help(Self.helpText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Kill switch")
        .accessibilityValue(on ? "включён" : "выключен")
    }
}

struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: {
                switch model.protection {
                case .working: return "shield.lefthalf.filled"
                case .blockedByKillSwitch: return "xmark.shield"
                case .failed: return "exclamationmark.shield"
                default: return "shield.slash"
                }
            }())
            if model.protectionOK { Text("\(model.plan.apps.count)") }
        }
        // Always on screen, so it notices protection turning on/off from anywhere.
        .tracksProtectionClock()
    }
}

struct MenuBarView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("LANES").font(Theme.display(16, .semibold)).tracking(1.5)
                Spacer()
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack(spacing: 4) {
                        Text("Открыть Lanes").font(Theme.ui(10, .semibold))
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(Theme.text2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Открыть окно Lanes")
            }
            PowerHero(size: 60, compact: true)
            ComponentStrip()
            HStack(spacing: 8) {
                stat("Приложений", "\(model.plan.apps.count)")
                stat("Трафик · час", OverviewView.bytes(Double(model.bytesLastHour)))
                stat("Соединений", "\(model.liveConnections)")
            }
            Divider1()
            ForEach(model.orderedExits) { e in
                let h = model.health[e.id]
                HStack(spacing: 8) {
                    ExitChip(exit: e, size: 22)
                    Text(e.shownName).font(Theme.ui(12, .medium)).lineLimit(1)
                    if e.isGroup { AutoBadge() }
                    Spacer()
                    Text(h?.ip ?? "—").font(Theme.mono(10)).foregroundStyle(Theme.text2)
                    StatusDot(tone: h?.tone ?? .neutral)
                }
            }
            if model.plan.exits.isEmpty {
                Text("Выходов пока нет").font(Theme.ui(11)).foregroundStyle(Theme.text2)
            }
            Divider1()
            KillSwitchToggle()
        }
        .padding(14)
        .frame(width: 340)
        .foregroundStyle(Theme.text)
        .background(Theme.bg)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            CapsLabel(text: label, size: 8)
            Text(value).font(Theme.display(17, .medium)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct AppIcon: View {
    var path: String
    var size: CGFloat = 22
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable().interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Picks a route target, shared by apps, sites and the default route:
/// a themed button (chip + name + chevron) that opens a dark list of exits.
struct TargetMenu: View {
    @EnvironmentObject var model: AppModel
    var current: RouteTarget?
    var allowUnset = false
    var unsetLabel = "По умолчанию"
    var onPick: (RouteTarget?) -> Void
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                if let current {
                    TargetGlyph(target: current, size: 18)
                    Text(model.targetName(current).withoutFlags).font(Theme.ui(11, .semibold))
                        .foregroundStyle(current == .block ? Theme.danger : Theme.text)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: 170, alignment: .leading)
                } else {
                    Text(unsetLabel).font(Theme.ui(11)).foregroundStyle(Theme.text2).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.text2)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.leading, current == nil ? 10 : 5).padding(.trailing, 10).frame(height: 28)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(open ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: $open, arrowEdge: .bottom) {
            TargetPickerList(current: current, allowUnset: allowUnset, unsetLabel: unsetLabel) { pick in
                open = false
                onPick(pick)
            }
            .environmentObject(model)
        }
        .accessibilityLabel("Выход: \(current.map { model.targetName($0) } ?? unsetLabel)")
        .accessibilityHint("Открывает список выходов")
    }
}

/// Flag chip for an exit, a small round icon for «напрямую» / «блокировать».
struct TargetGlyph: View {
    @EnvironmentObject var model: AppModel
    var target: RouteTarget
    var size: CGFloat = 18

    var body: some View {
        switch target {
        case .exit(let id):
            if let e = model.exit(id) { ExitChip(exit: e, size: size) } else { symbol("questionmark", Theme.axis) }
        case .direct: symbol("house.fill", Theme.text2)
        case .block: symbol("nosign", Theme.danger)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(Circle().fill(color.opacity(0.1)))
            .overlay(Circle().strokeBorder(color.opacity(0.45), lineWidth: 1))
    }
}

/// The dark list inside the picker popover.
private struct TargetPickerList: View {
    @EnvironmentObject var model: AppModel
    var current: RouteTarget?
    var allowUnset: Bool
    var unsetLabel: String
    var onPick: (RouteTarget?) -> Void
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if allowUnset {
                row(key: "unset", selected: current == nil, action: { onPick(nil) }) {
                    Image(systemName: "arrow.turn.down.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text2)
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(unsetLabel).font(Theme.ui(12, .semibold))
                        Text(model.targetName(model.plan.defaultTarget).withoutFlags).font(Theme.ui(10)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                }
                Divider1()
            }
            if !model.plan.exits.isEmpty {
                CapsLabel(text: "Выходы", size: 9).padding(.horizontal, 8)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.orderedExits) { e in
                            let h = model.health[e.id]
                            row(key: e.id.uuidString, selected: current == .exit(e.id), action: { onPick(.exit(e.id)) }) {
                                ExitChip(exit: e, size: 22)
                                Text(e.shownName).font(Theme.ui(12, .semibold)).lineLimit(1)
                                if e.isGroup { AutoBadge() }
                                Spacer(minLength: 8)
                                StatusDot(tone: h?.tone ?? .neutral, glow: false)
                                Text(h?.latencyText.replacingOccurrences(of: " (пинг)", with: "") ?? "—")
                                    .font(Theme.display(11)).monospacedDigit().foregroundStyle(Theme.text2)
                                    .frame(minWidth: 40, alignment: .trailing)
                            }
                        }
                    }
                }
                .frame(maxHeight: 300)
                .fixedSize(horizontal: false, vertical: true)
                Divider1()
            }
            HStack(spacing: 8) {
                special(.direct, "Напрямую", Theme.text2, help: "Без выхода, с домашнего IP")
                special(.block, "Блокировать", Theme.danger, help: "Не пускать в интернет")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
        }
        .padding(10)
        .frame(width: 300)
        .foregroundStyle(Theme.text)
        .background(Theme.panel)
        .presentationBackground(Theme.panel)
        .preferredColorScheme(.dark)
    }

    private func row<Content: View>(key: String, selected: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                content()
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0).frame(width: 12)
            }
            .padding(.horizontal, 8).frame(height: 34)
            .background(hovered == key ? Theme.field : (selected ? Theme.accent.opacity(0.06) : .clear),
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .onHover { hovered = $0 ? key : (hovered == key ? nil : hovered) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func special(_ target: RouteTarget, _ title: String, _ color: Color, help: String) -> some View {
        let selected = current == target
        return Button { onPick(target) } label: {
            HStack(spacing: 5) {
                if selected { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
                Text(title.uppercased()).font(Theme.ui(10, .semibold)).tracking(0.6)
            }
            .foregroundStyle(color)
            .padding(.horizontal, 10).frame(height: 24)
            .background(color.opacity(selected ? 0.16 : (hovered == title ? 0.1 : 0.05)), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(selected ? 0.7 : 0.35), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? title : (hovered == title ? nil : hovered) }
        .help(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
