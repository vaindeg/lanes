import SwiftUI
import AppKit

/// First run after an earlier Lanes: what it left on this Mac, and whether to bring it over. Shown before the mode chooser.
struct LegacyImportView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        if let l = model.legacy {
            VStack(spacing: 0) {
                Text(L("Настройки прошлой версии").uppercased())
                    .font(Theme.display(24, .medium)).tracking(2)
                Text(L(l.source == .firstVersion
                       ? "На этом Mac стояла первая версия Lanes. Её серверы и правила для приложений можно перенести сюда."
                       : "Lanes нашёл серверы и правила, оставшиеся от прошлой версии на этом Mac. Их можно оставить или начать с чистого листа."))
                    .font(Theme.ui(12.5)).foregroundStyle(Theme.text.opacity(0.82))
                    .multilineTextAlignment(.center).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)

                card(l).padding(.top, 22)

                VStack(alignment: .leading, spacing: 10) {
                    if l.source == .firstVersion, !l.transferable.isEmpty {
                        note("key.fill", Theme.text2, "macOS спросит пароль от связки ключей: в ней первая версия хранила пароли серверов. Нажмите «Разрешить».")
                    }
                    if l.source == .earlierVersion {
                        note("doc.on.doc", Theme.text2, "Если начать с чистого листа, копия старых настроек всё равно останется в папке Lanes.")
                    }
                    if model.oldExtensions { extensionsWarning }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 16)

                HStack(spacing: 10) {
                    if l.source == .firstVersion {
                        Button(L("Не переносить")) { withAnimation(.easeInOut(duration: 0.3)) { model.skipFirstVersion() } }
                            .buttonStyle(OutlineButtonStyle())
                            .disabled(model.legacyBusy)
                        Button {
                            Task { await model.importFirstVersion() }
                        } label: {
                            HStack(spacing: 6) {
                                if model.legacyBusy { ProgressView().controlSize(.mini).tint(Theme.onAccent) }
                                Text(L("Перенести"))
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        // Nothing to bring over: only «Не переносить» makes sense.
                        .disabled(model.legacyBusy || (l.transferable.isEmpty && l.transferableRules.isEmpty))
                    } else {
                        Button(L("Начать с чистого листа")) { withAnimation(.easeInOut(duration: 0.3)) { model.discardEarlier() } }
                            .buttonStyle(OutlineButtonStyle())
                        Button(L("Оставить")) { withAnimation(.easeInOut(duration: 0.3)) { model.keepEarlier() } }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
                .padding(.top, 24)

                if let error = model.lastError {
                    Text(L(error)).font(Theme.ui(11)).foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
            }
            .frame(width: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: -6)
        }
    }

    private struct Row: Identifiable {
        var id: String
        var key: String
        var value: String
        var tone: Color = Theme.text
    }

    private func rows(_ l: LegacySettings) -> [Row] {
        switch l.source {
        case .firstVersion:
            var r = l.profiles.enumerated().map { i, p in
                Row(id: "p\(i)", key: p.name,
                    value: L(p.isHTTPS ? "HTTPS-прокси · перенесётся" : "SOCKS5 поверх TLS · не поддерживается"),
                    tone: p.isHTTPS ? Theme.text : Theme.text2)
            }
            r.append(Row(id: "apps", key: L("Приложения с правилами"), value: "\(l.transferableRules.count)"))
            return r
        case .earlierVersion:
            return [Row(id: "e", key: L("Серверы"), value: "\(l.exits)"),
                    Row(id: "a", key: L("Приложения"), value: "\(l.apps)"),
                    Row(id: "s", key: L("Группы сайтов"), value: "\(l.sites)"),
                    Row(id: "u", key: L("Подписки"), value: "\(l.subscriptions)")]
                .filter { $0.value != "0" }
        }
    }

    private func card(_ l: LegacySettings) -> some View {
        let items = rows(l)
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(items) { r in
                HStack(spacing: 12) {
                    Text(verbatim: r.key).font(Theme.ui(12)).foregroundStyle(Theme.text2)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 12)
                    Text(verbatim: r.value).font(Theme.ui(12, .medium)).foregroundStyle(r.tone).lineLimit(1)
                }
                .padding(.horizontal, 16).frame(height: 36)
                // Dividers between rows only, never under the last one.
                .overlay(alignment: .bottom) {
                    if r.id != items.last?.id { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 16) }
                }
            }
        }
        .background(Theme.panel, in: shape)
        .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
    }

    private func note(_ icon: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(color).frame(width: 14)
            Text(L(text)).font(Theme.ui(11.5)).foregroundStyle(Theme.text2)
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var extensionsWarning: some View {
        VStack(alignment: .leading, spacing: 8) {
            note("exclamationmark.triangle.fill", Theme.warning,
                 "Старая версия оставила в системе свои сетевые расширения. Они могут мешать: в Системных настройках выключите расширения Lanes (Основные → Объекты входа и расширения → Сетевые расширения), а в разделе Сеть → Фильтры удалите фильтр Lanes.")
            Button(L("Открыть настройки расширений")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(OutlineButtonStyle(color: Theme.warning))
            .padding(.leading, 22)
        }
    }
}
