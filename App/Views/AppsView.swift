import SwiftUI

struct AppsView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var filter = 0

    var body: some View {
        let assigned = Set(model.plan.apps.map(\.bundlePath))
        let apps = model.catalog.filter { app in
            (query.isEmpty || app.name.localizedCaseInsensitiveContains(query) || app.bundleID.localizedCaseInsensitiveContains(query))
                && (filter == 0 || assigned.contains(app.url.path))
        }
        .sorted { (assigned.contains($0.url.path) ? 0 : 1, $0.name) < (assigned.contains($1.url.path) ? 0 : 1, $1.name) }
        // Routes whose app is no longer in /Applications.
        let orphans = model.plan.apps.filter { r in !model.catalog.contains { $0.url.path == r.bundlePath } }

        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Приложения",
                         trailing: AnyView(Button("Обновить список") { model.catalog = AppCatalog.scan() }.buttonStyle(OutlineButtonStyle())))
            HStack(spacing: Theme.gap) {
                ThemedField(label: "Поиск", text: $query, placeholder: "Название или bundle id").frame(maxWidth: 360)
                VStack(alignment: .leading, spacing: 5) {
                    CapsLabel(text: "Показать", size: 9)
                    Tabs(items: ["Все", "С правилом"], selection: $filter)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    CapsLabel(text: "Остальные приложения", size: 9)
                    TargetMenu(current: model.plan.defaultTarget) { if let t = $0 { model.setDefault(t) } }
                }
            }
            Card(padding: 0) {
                HStack {
                    CapsLabel(text: "Приложение", size: 9).frame(width: 300, alignment: .leading)
                    CapsLabel(text: "Выход", size: 9).frame(width: 230, alignment: .leading)
                    CapsLabel(text: "Сейчас", size: 9)
                    Spacer()
                }
                .padding(.horizontal, 14).frame(height: 32)
                .overlay(alignment: .bottom) { Divider1() }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(orphans) { r in
                            row(icon: r.bundlePath, name: r.displayName, sub: "Не найдено в /Applications", path: r.bundlePath, reason: nil,
                                current: r.target, onPick: { model.setRoute(r.id, to: $0) })
                        }
                        ForEach(apps) { app in
                            row(icon: app.url.path, name: app.name, sub: app.bundleID, path: app.url.path, reason: app.unsupportedReason,
                                current: model.route(for: app)?.target, onPick: { model.assign(app, to: $0) })
                        }
                        if apps.isEmpty && orphans.isEmpty { EmptyHint(text: "Ничего не найдено").padding(14) }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func row(icon: String, name: String, sub: String, path: String, reason: String?, current: RouteTarget?, onPick: @escaping (RouteTarget?) -> Void) -> some View {
        HStack(spacing: 10) {
            AppIcon(path: icon, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.ui(12, .semibold)).lineLimit(1)
                Text(reason ?? sub).font(reason == nil ? Theme.mono(10) : Theme.ui(10)).foregroundStyle(reason == nil ? Theme.text2 : Theme.warning).lineLimit(1)
            }
            .frame(width: 266, alignment: .leading)
            Group {
                if reason == nil {
                    TargetMenu(current: current, allowUnset: true, unsetLabel: "По умолчанию", onPick: onPick)
                } else {
                    Text("недоступно").font(Theme.ui(11)).foregroundStyle(Theme.axis)
                }
            }
            .frame(width: 230, alignment: .leading)
            if let rate = model.appRates[path], rate > 0 {
                Text((rate / 1024).formatted(.number.precision(.fractionLength(0))) + " КБ/с").font(Theme.display(12)).foregroundStyle(Theme.accent)
            } else {
                Text("—").font(Theme.display(12)).foregroundStyle(Theme.axis)
            }
            Spacer()
        }
        .padding(.horizontal, 14).frame(height: 46)
        .overlay(alignment: .bottom) { Divider1() }
    }
}
