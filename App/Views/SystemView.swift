import SwiftUI
import AppKit

struct SystemView: View {
    @EnvironmentObject var model: AppModel
    @State private var directDNS = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Система")
            HStack(alignment: .top, spacing: Theme.gap) {
                VStack(spacing: Theme.gap) {
                    Card(title: "Служба") {
                        VStack(spacing: 0) {
                            KeyValueRow(key: "Служба Lanes", value: model.helperInstalled ? "установлена" : "не установлена")
                            KeyValueRow(key: "Движок", value: model.engineVersion.map { "работает · sing-box \($0)" } ?? (model.desired.engine ? "не отвечает" : "выключен"))
                            KeyValueRow(key: "Последний ответ службы", value: model.helperStatus?.message ?? "—")
                            KeyValueRow(key: "Применено", value: model.helperStatus.map { "ревизия \($0.revision) из \(model.desired.revision)" } ?? "—")
                        }
                        if !model.helperInstalled {
                            Text("Установите службу: скопируйте команду, вставьте в Терминал и введите пароль от Mac. Пароль спрашивает macOS, Lanes его не видит.")
                                .font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                            CommandRow(command: model.installCommand)
                        } else if model.helperOutdated {
                            CapsLabel(text: "Команда установки / обновления", color: Theme.warning, size: 9)
                                .help(model.helperOutdatedText)
                            CommandRow(command: model.installCommand)
                        }
                        // The status refreshes by itself every 2 s, so no "Обновить" here.
                        HStack {
                            Button("Перезапустить VPN") { model.update("Настройки отправлены заново") }
                                .buttonStyle(OutlineButtonStyle()).disabled(!model.helperInstalled)
                                .help("Заново отправить настройки службе и перезапустить VPN (2–4 с без интернета)")
                        }
                    }
                    Card(title: "Если сеть пропала") {
                        Text("Kill switch закрывает интернет всем приложениям, пока движок не работает. Если приложение не открывается, эта команда снимет блокировку:")
                            .font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                        CommandRow(command: model.emergencyCommand)
                        CapsLabel(text: "Удалить Lanes", size: 9).padding(.top, 4)
                        CommandRow(command: model.uninstallCommand)
                    }
                }
                VStack(spacing: Theme.gap) {
                    Card(title: "DNS") {
                        Text("Для приложений с выходом адреса сайтов узнаёт сам VPS. Этот резолвер нужен только для трафика «напрямую» и для адресов самих VPS.")
                            .font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                        HStack(alignment: .bottom) {
                            ThemedField(label: "DNS для «напрямую»", text: $directDNS, placeholder: "77.88.8.8")
                            Button("Сохранить") {
                                model.setDirectDNS(directDNS.trimmingCharacters(in: .whitespaces))
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(IPv4(directDNS) == nil)
                        }
                    }
                    Card(title: "Журнал для отладки") {
                        SwitchRow(title: "Подробный журнал", note: "Записывает в файл ваши действия в Lanes, ответы службы и куда движок отправил каждое соединение. Ссылки, ключи и пароли не пишутся.",
                                  isOn: $model.verboseLog)
                        HStack {
                            Text(model.logFilePath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(Theme.mono(10)).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.logFilePath)]) }
                                .buttonStyle(OutlineButtonStyle())
                        }
                    }
                    Card(title: "Маскировка") {
                        VStack(alignment: .leading, spacing: 6) {
                            hint("Часовой пояс и язык системы должны совпадать со страной выхода, через который вы заходите на чувствительные сайты.")
                            hint("IP дата-центра определяется по базам. Для сайтов со строгим антифродом нужен VPS с «жилым» IP.")
                            hint("Не включайте одновременно TUN-режим в Happ или другом VPN-клиенте.")
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .onAppear { directDNS = model.plan.directDNS }
    }

    private func hint(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(Theme.accent).frame(width: 4, height: 4).padding(.top, 5)
            Text(s).font(Theme.ui(11)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func IPv4(_ s: String) -> String? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ".")
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return nil }
        return s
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
    @EnvironmentObject var model: AppModel
    var command: String
    @State private var copied = false
    var body: some View {
        HStack(spacing: 8) {
            Text(command).font(Theme.mono(10)).foregroundStyle(Theme.text).lineLimit(2).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
            Button(copied ? "Скопировано" : "Копировать") {
                model.copy(command)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }
}

struct LogView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Журнал")
            Card(padding: 0) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.events) { e in
                            HStack(spacing: 12) {
                                Text(e.date, format: .dateTime.hour().minute().second()).font(Theme.mono(11)).foregroundStyle(Theme.text2)
                                    .frame(width: 70, alignment: .leading)
                                StatusDot(tone: e.tone)
                                Text(e.text).font(Theme.ui(12)).lineLimit(2)
                                Spacer()
                            }
                            .padding(.horizontal, 14).frame(minHeight: 32)
                            .overlay(alignment: .bottom) { Divider1() }
                        }
                        if model.events.isEmpty { EmptyHint(text: "Событий пока нет").padding(14) }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}
