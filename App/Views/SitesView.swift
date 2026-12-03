import SwiftUI

struct SitesView: View {
    @EnvironmentObject var model: AppModel
    @State private var editing: SiteRoute?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ScreenHeader(title: "Сайты",
                         trailing: AnyView(Button("Новая группа") { editing = SiteRoute(name: "", domains: [], target: model.plan.exits.first.map { .exit($0.id) } ?? .direct) }
                            .buttonStyle(PrimaryButtonStyle())))
            Card(title: "Быстро добавить") {
                FlowLayout(spacing: 8) {
                    ForEach(SitePresets.all, id: \.name) { preset in
                        let exists = model.plan.sites.contains { $0.name == preset.name }
                        Button(preset.name) {
                            let target: RouteTarget = ["Госуслуги", "Банки РФ", "Маркетплейсы РФ", "Яндекс Диск"].contains(preset.name)
                                ? .direct : (model.plan.exits.first.map { .exit($0.id) } ?? .direct)
                            editing = SiteRoute(name: preset.name, domains: preset.domains, target: target)
                        }
                        .buttonStyle(OutlineButtonStyle(color: exists ? Theme.axis : Theme.text))
                        .disabled(exists)
                    }
                }
            }
            if model.plan.sites.isEmpty {
                Card { EmptyHint(text: "Групп пока нет. Например: YouTube → нужный выход, Госуслуги → напрямую с вашего IP.") }
            }
            ScrollView {
                VStack(spacing: Theme.gap) {
                    ForEach(Array(model.plan.sites.enumerated()), id: \.element.id) { i, site in
                        SiteCard(site: site, index: i, count: model.plan.sites.count, onEdit: { editing = site })
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .sheet(item: $editing) { site in
            SiteEditor(site: site).environmentObject(model)
        }
    }
}

struct SiteCard: View {
    @EnvironmentObject var model: AppModel
    var site: SiteRoute
    var index: Int
    var count: Int
    var onEdit: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SiteIcon(site: site, size: 30)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(site.name.uppercased()).font(Theme.ui(12, .bold)).tracking(0.8).lineLimit(1)
                    Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(Theme.text2)
                    TargetMenu(current: site.target) { t in
                        guard let t else { return }
                        var s = site; s.target = t; model.saveSite(s)
                    }
                    Spacer(minLength: 0)
                }
                domainLine
                if !site.onlyApps.isEmpty {
                    HStack(spacing: 8) {
                        CapsLabel(text: "Только в", size: 9).fixedSize()
                        ForEach(site.onlyApps, id: \.self) { path in
                            HStack(spacing: 4) {
                                AppIcon(path: path, size: 14)
                                Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                                    .font(Theme.ui(10, .medium)).lineLimit(1)
                            }
                        }
                    }
                    .help("Правило работает только в этих программах, в остальных сайты идут по их собственному правилу.")
                }
            }
            .layoutPriority(1)
            HStack(spacing: 6) {
                Button { model.moveSite(site.id, up: true) } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0).accessibilityLabel("Поднять выше").help("Поднять выше")
                Button { model.moveSite(site.id, up: false) } label: { Image(systemName: "chevron.down") }
                    .disabled(index == count - 1).accessibilityLabel("Опустить ниже").help("Опустить ниже")
                Button("Изменить", action: onEdit)
            }
            .buttonStyle(OutlineButtonStyle())
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.line, lineWidth: 1))
    }

    /// "gosuslugi.ru и ещё 3"; the full list lives in the editor.
    private var domainLine: some View {
        let first = site.domains.first ?? "—"
        let more = max(site.domains.count - 1, 0)
        return (Text(first).font(Theme.mono(10))
                + Text(more > 0 ? "  и ещё \(more)" : "").font(Theme.ui(10)))
            .foregroundStyle(Theme.text2)
            .lineLimit(1).truncationMode(.tail)
            .help(site.domains.joined(separator: "\n"))
    }
}

struct SiteEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var site: SiteRoute
    @State private var domainsText = ""
    @State private var everywhere = true

    init(site: SiteRoute) {
        _site = State(initialValue: site)
        _domainsText = State(initialValue: site.domains.joined(separator: "\n"))
        _everywhere = State(initialValue: site.onlyApps.isEmpty)
    }

    private var parsed: [String] {
        domainsText.split(whereSeparator: { $0 == "\n" || $0 == "," || $0 == " " }).map(String.init)
    }
    private var invalid: [String] { parsed.filter { SiteEntry.parse($0) == nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.plan.sites.contains { $0.id == site.id } ? "ГРУППА САЙТОВ" : "НОВАЯ ГРУППА САЙТОВ").font(Theme.display(20, .medium))
            ThemedField(label: "Название", text: $site.name, placeholder: "YouTube")
            VStack(alignment: .leading, spacing: 5) {
                CapsLabel(text: "Домены — по одному в строке, поддомены входят сами", size: 9)
                TextEditor(text: $domainsText)
                    .font(Theme.mono(12)).scrollContentBackground(.hidden)
                    .padding(6).frame(height: 140)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
                if !invalid.isEmpty {
                    // The model's own reason per entry: not an address, a whole zone, a range too wide.
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(invalid.prefix(3).enumerated()), id: \.offset) { _, entry in
                            if case .failure(let problem) = SiteEntry.check(entry) {
                                Text(problem.message).font(Theme.ui(10)).foregroundStyle(Theme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if invalid.count > 3 {
                            Text("и ещё \(invalid.count - 3)").font(Theme.ui(10)).foregroundStyle(Theme.danger)
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                CapsLabel(text: "Куда", size: 9)
                TargetMenu(current: site.target) { if let t = $0 { site.target = t } }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $everywhere) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Для любой программы").font(Theme.ui(12))
                        Text(everywhere ? "Эти сайты пойдут так, какая бы программа их ни открыла: браузер, Telegram, любая другая."
                                        : "Правило сработает только когда сайт открывает выбранная программа, например только Chrome. В остальных программах сайт пойдёт по их собственному правилу.")
                            .font(Theme.ui(10)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    }
                }.toggleStyle(.switch).tint(Theme.accent)
                if !everywhere {
                    Text("Только в этих приложениях:").font(Theme.ui(11)).foregroundStyle(Theme.text2)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(model.catalog.filter { $0.unsupportedReason == nil }) { app in
                                let on = site.onlyApps.contains(app.url.path)
                                Button {
                                    if on { site.onlyApps.removeAll { $0 == app.url.path } } else { site.onlyApps.append(app.url.path) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Theme.text2)
                                        AppIcon(path: app.url.path, size: 16)
                                        Text(app.name).font(Theme.ui(11))
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 150)
                }
            }
            HStack {
                if model.plan.sites.contains(where: { $0.id == site.id }) {
                    Button("Удалить") { model.deleteSite(site.id); dismiss() }.buttonStyle(OutlineButtonStyle(color: Theme.danger))
                }
                Spacer()
                Button("Отмена") { dismiss() }.buttonStyle(OutlineButtonStyle())
                Button("Сохранить") {
                    site.domains = parsed
                    if everywhere { site.onlyApps = [] }
                    if site.name.trimmingCharacters(in: .whitespaces).isEmpty { site.name = parsed.first ?? "Сайты" }
                    if model.saveSite(site) { dismiss() }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(parsed.isEmpty || !invalid.isEmpty || (!everywhere && site.onlyApps.isEmpty))
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
    }
}
