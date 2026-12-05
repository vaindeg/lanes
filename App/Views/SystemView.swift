import SwiftUI
import AppKit
import ServiceManagement

/// «Настройки»: what an ordinary user needs on top, service details for debugging folded away at the bottom.
struct SystemView: View {
    @Environment(AppModel.self) var model
    @AppStorage(Lang.key) private var lang = "ru"
    @State private var directDNS = ""
    @State private var debugOpen = false
    /// The mode picked in the switch, waiting for the confirmation.
    @State private var pendingMode: AppMode?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Настройки")
            ScrollView {
                VStack(spacing: Theme.gap) {
                    // Language and mode side by side: equal widths, equal heights.
                    HStack(alignment: .top, spacing: Theme.gap) {
                        languageCard.tourAnchor("settings.language", radius: Theme.cardRadius)
                        modeCard.tourAnchor("settings.mode", radius: Theme.cardRadius)
                    }
                    vpnCard.tourAnchor("settings.vpn", radius: Theme.cardRadius)
                    UpdateSettingsCard()
                    LoginItemCard()
                    tourCard.tourAnchor("settings.tour", radius: Theme.cardRadius)
                    // Only with the service: before it there is no kill switch to lift.
                    if model.helperInstalled {
                        Card(title: "Если сеть пропала") {
                            note("Kill switch закрывает интернет всем приложениям, пока VPN выключен. Если приложение не открывается, эта команда в Терминале снимет блокировку:")
                            CommandRow(command: model.emergencyCommand)
                        }
                        .tourAnchor("settings.emergency", radius: Theme.cardRadius)
                    }
                    Card(title: "Удалить Lanes") {
                        note("Команда для Терминала: удаляет службу Lanes, снимает блокировку kill switch и возвращает DNS. Потом перетащите Lanes в Корзину; настройки останутся в ~/Library/Application Support/Lanes.")
                        CommandRow(command: model.uninstallCommand)
                    }
                    debugSection
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.bottom, Theme.gap)
            }
        }
        .onAppear { directDNS = model.plan.directDNS }
        .alert(L(pendingMode == .simple ? "Включить обычный режим?" : "Включить продвинутый режим?"),
               isPresented: Binding(get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } })) {
            Button(L("Включить")) { if let m = pendingMode { switchMode(m) } }
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(modeMessage(pendingMode ?? .simple))
        }
        .tourAnchor("page.system")
    }

    // MARK: Language

    private var languageCard: some View {
        // Bilingual title, so it can be found whatever language is on.
        // An empty 16-pt trailing keeps its title row as tall as the mode card's (which carries the «?»).
        switchCard("Язык · Language · 语言", trailing: AnyView(Color.clear.frame(width: 0, height: 16))) {
            segmented([("ru", "Русский"), ("en", "English"), ("zh", "中文")], selected: lang) { lang = $0 }
                .accessibilityLabel("Язык · Language · 语言")
        }
    }

    // MARK: Mode

    private var modeCard: some View {
        // The «?» for this screen's tour sits in the top row of Settings, at its right end.
        let help: AnyView = model.isSimple
            ? AnyView(SimpleTourHelpButton(scope: .settings).frame(height: 16))
            : AnyView(TourHelpButton(page: .system).frame(height: 16))
        return switchCard("Режим", trailing: help) {
            segmented([(AppMode.simple.rawValue, L("Обычный")), (AppMode.advanced.rawValue, L("Продвинутый"))],
                      selected: (model.appMode ?? .advanced).rawValue) { raw in
                guard let m = AppMode(rawValue: raw), m != (model.appMode ?? .advanced) else { return }
                pendingMode = m
            }
            .accessibilityLabel(L("Режим"))
        }
    }

    private func switchMode(_ m: AppMode) {
        // Neither tour may run over the other mode's screens.
        if TourCenter.shared.scope != nil { TourCenter.shared.finish() }
        SimpleTourCenter.shared.finish(completed: false)
        withAnimation(.smooth(duration: 0.45)) { _ = model.setAppMode(m) }
    }

    private func modeMessage(_ m: AppMode) -> String {
        var text = L("Ваши серверы, приложения и сайты сохранятся. В обычном режиме весь трафик идёт через выбранный VPN, правила для приложений и сайтов не действуют, но не удаляются.")
        if m == .advanced {
            text += "\n\n" + L("В продвинутом режиме белые списки настраиваются на экране Web: можно взять готовый пресет «Белые списки».")
        }
        return text
    }

    /// A card with a switch under its title. The title is a card title, so it starts where every other card's title
    /// starts (the card padding); only labels that sit right above a control line up with the control's text.
    private func switchCard<Control: View>(_ title: String, trailing: AnyView, @ViewBuilder control: () -> Control) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L(title).uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1).foregroundStyle(Theme.text)
                    Spacer()
                    trailing
                }
                control()
            }
        }
    }

    /// The language switch's look: options in a hairline box, the chosen one filled with the accent.
    /// 2 pt strip padding + (fieldInset − 2) = Theme.fieldInset: the first option's text starts under the card's title.
    private func segmented(_ options: [(String, String)], selected: String, pick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { code, name in
                Button { pick(code) } label: {
                    Text(name).font(Theme.ui(12, .semibold))
                        .foregroundStyle(selected == code ? Theme.onAccent : Theme.text2)
                        .padding(.horizontal, Theme.fieldInset - 2).frame(height: 28)
                        .background(selected == code ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == code ? .isSelected : [])
            }
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line, lineWidth: 1))
        .fixedSize()
    }

    // MARK: Tour

    private var tourCard: some View {
        Card(title: "Знакомство") {
            HStack(spacing: 10) {
                LanesMark(size: 22)
                note("Короткий тур по экранам: где что находится и зачем.")
                Spacer(minLength: 8)
                Button(L("Показать знакомство с Lanes")) {
                    if model.isSimple { SimpleTourCenter.shared.start(.hub) } else { Onboarding.restart() }
                }
                    .buttonStyle(OutlineButtonStyle())
            }
        }
    }

    // MARK: VPN

    private var status: (tone: Tone, text: String) {
        if !model.helperInstalled { return (.blocked, "Служба не установлена") }
        if model.helperStale { return (.blocked, "Служба не отвечает") }
        if model.helperOutdated { return (.checking, "Служба устарела — обновите её командой ниже") }
        if model.engineRunning { return (.ok, "Служба установлена · VPN работает") }
        if model.desired.engine { return (.blocked, "Служба установлена · VPN не отвечает") }
        return (.neutral, "Служба установлена · VPN выключен")
    }

    private var vpnCard: some View {
        Card(title: "VPN") {
            HStack(spacing: 8) {
                StatusDot(tone: status.tone)
                Text(L(status.text)).font(Theme.ui(12, .medium)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                // The status refreshes by itself every 2 s, so no "Обновить" here.
                Button(L("Перезапустить VPN")) { model.update("Настройки отправлены заново") }
                    .buttonStyle(OutlineButtonStyle()).disabled(!model.helperInstalled)
                    .help(L("Заново отправить настройки службе и перезапустить VPN (2–4 с без интернета)"))
            }
            if !model.helperInstalled || model.helperOutdated {
                HStack(alignment: .center, spacing: 12) {
                    if model.helperInstalled {
                        note("Служба устарела. Нажмите «Обновить службу» и введите пароль от Mac: его спрашивает macOS, Lanes его не видит.")
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            bullet("Установится фоновая служба Lanes: она включает VPN и kill switch.")
                            bullet("Пароль от Mac спросит macOS; при вводе его не видно. Lanes его не получает.")
                            bullet("macOS покажет уведомление «Добавлены фоновые объекты» — это она.")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer(minLength: 8)
                    Button {
                        model.installHelperWithPrompt()
                    } label: {
                        HStack(spacing: 6) {
                            if model.installingHelper { ProgressView().controlSize(.mini).tint(Theme.onAccent) }
                            Text(L(model.helperInstalled ? "Обновить службу" : "Установить службу"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.installingHelper)
                    .help(L(model.helperInstalled ? model.helperOutdatedText : "Установить системную службу Lanes"))
                }
                CapsLabel(text: "Или командой в Терминале", color: Theme.text2, size: 9)
                CommandRow(command: model.installCommand)
            }
        }
    }

    // MARK: Debugging

    private var debugSection: some View {
        VStack(spacing: Theme.gap) {
            Button { withAnimation(.easeInOut(duration: 0.18)) { debugOpen.toggle() } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.text2)
                        .rotationEffect(.degrees(debugOpen ? 90 : 0)).frame(width: 12)
                    Image(systemName: "ladybug").font(.system(size: 12)).foregroundStyle(Theme.text2)
                    Text(L("Для отладки").uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1)
                    Spacer()
                }
                .padding(.horizontal, 14).frame(height: 40)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(L(debugOpen ? "развёрнуто" : "свёрнуто"))
            .tourAnchor("settings.debug", radius: Theme.cardRadius)

            if debugOpen {
                Card(title: "Служба") {
                    VStack(spacing: 0) {
                        KeyValueRow(key: "Служба Lanes", value: L(model.helperInstalled ? "установлена" : "не установлена"))
                        KeyValueRow(key: "Движок", value: L(model.engineVersion.map { "работает · sing-box \($0)" } ?? (model.desired.engine ? "не отвечает" : "выключен")))
                        KeyValueRow(key: "Последний ответ службы", value: L(model.helperStatus?.message ?? "—"))
                        KeyValueRow(key: "Применено", value: L(model.helperStatus.map { "ревизия \($0.revision) из \(model.desired.revision)" } ?? "—"), divider: false)
                    }
                }
                Card(title: "DNS") {
                    note("Для приложений, идущих через сервер, адреса сайтов узнаёт сам VPS. Этот резолвер нужен только для трафика «напрямую» и для адресов самих VPS.")
                    HStack(alignment: .bottom) {
                        ThemedField(label: "DNS для «напрямую»", text: $directDNS, placeholder: "77.88.8.8")
                        Button(L("Сохранить")) {
                            model.setDirectDNS(directDNS.trimmingCharacters(in: .whitespaces))
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(IPv4(directDNS) == nil)
                    }
                }
                Card(title: "Журнал") {
                    SwitchRow(title: L("Подробный журнал"), note: L("Записывает в файл ваши действия в Lanes, ответы службы и куда движок отправил каждое соединение. Ссылки, ключи и пароли не пишутся."),
                              isOn: Binding(get: { model.verboseLog }, set: { model.verboseLog = $0 }))
                    note("Ещё пишутся: версии приложения, macOS и службы, состояние сети, ответы службы, подробности загрузки подписок и результаты проверок серверов. Без ссылок, ключей и паролей.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Text(model.logFilePath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(Theme.mono(10)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(L("Показать в Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.logFilePath)]) }
                            .buttonStyle(OutlineButtonStyle())
                    }
                    Divider1()
                    HStack {
                        note("События за этот запуск: что применилось, ответы службы, проверки серверов.")
                        Spacer()
                        Button(L("Открыть журнал")) { model.section = .log }
                            .buttonStyle(OutlineButtonStyle())
                    }
                }
            }
        }
    }

    private func note(_ s: String) -> some View {
        Text(L(s)).font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
    }

    /// A note line with the tour's accent dot in front.
    private func bullet(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Theme.accent).frame(width: 4, height: 4)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 3.5 }
            note(s)
        }
    }

    private func IPv4(_ s: String) -> String? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ".")
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return nil }
        return s
    }
}

/// «Запуск»: Lanes opens with the Mac, quietly, in the menu bar.
struct LoginItemCard: View {
    @Environment(AppModel.self) var model
    @State private var on = LoginItem.enabled
    @State private var needsApproval = LoginItem.needsApproval

    var body: some View {
        Card(title: "Запуск") {
            SwitchRow(title: L("Открывать вместе с Mac"),
                      note: L("При входе в систему Lanes тихо запускается в строке меню, без окна и без значка в Dock. Окно открывается из строки меню."),
                      isOn: Binding(get: { on || needsApproval }, set: { set($0) }))
            if needsApproval {
                HStack(spacing: 10) {
                    Text(L("macOS ждёт вашего разрешения: Системные настройки → Основные → Объекты входа."))
                        .font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(L("Открыть Объекты входа")) { SMAppService.openSystemSettingsLoginItems() }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
        }
        .onAppear(perform: refresh)
        // The user may allow or remove Lanes in System Settings meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        on = LoginItem.enabled
        needsApproval = LoginItem.needsApproval
    }

    private func set(_ value: Bool) {
        if !LoginItem.set(value) {
            model.lastError = L(value ? "Не получилось включить запуск вместе с Mac" : "Не получилось выключить запуск вместе с Mac")
        }
        refresh()
    }
}

struct SwitchRow: View {
    var title: String
    var note: String
    @Binding var isOn: Bool
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased()).font(Theme.ui(11, .bold)).tracking(0.8)
                Text(note).font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(title, isOn: $isOn).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                .accessibilityHint(note)
        }
    }
}

struct CommandRow: View {
    @Environment(AppModel.self) var model
    var command: String
    @State private var copied = false
    var body: some View {
        HStack(spacing: 8) {
            // The whole command, wrapped and selectable: the user may want to read what runs with sudo.
            Text(command).font(Theme.mono(10)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
            Button(L(copied ? "Скопировано" : "Копировать")) {
                model.copy(command)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }
}

struct LogView: View {
    @Environment(AppModel.self) var model
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Журнал", trailing: AnyView(
                Button { model.section = .system } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold))
                        Text(L("Настройки"))
                    }
                }
                .buttonStyle(OutlineButtonStyle())
                .help(L("Назад к настройкам"))))
            Card(padding: 0) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.events) { e in
                            let text = L(e.text)
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(e.date, format: .dateTime.hour().minute().second().locale(Lang.locale)).font(Theme.mono(11)).foregroundStyle(Theme.text2)
                                    .frame(width: 70, alignment: .leading)
                                StatusDot(tone: e.tone)
                                // The whole line, wrapped and selectable, so an error can be read and copied.
                                Text(text).font(Theme.ui(12))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                    .help(text)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 32)
                            // Between rows only, never under the last one.
                            .overlay(alignment: .bottom) { if e.id != model.events.last?.id { Divider1() } }
                        }
                        if model.events.isEmpty { EmptyHint(text: "Событий пока нет").padding(14) }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}
