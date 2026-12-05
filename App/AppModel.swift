import SwiftUI
import AppKit
import CryptoKit
import Network
@preconcurrency import UserNotifications

struct LogEvent: Identifiable {
    let id = UUID()
    var date = Date()
    var tone: Tone
    var text: String
}

struct TrafficPoint: Identifiable, Codable {
    var id: Date { date }
    var date: Date
    /// Bytes per second by outbound tag ("direct", "exit-…").
    var rates: [String: Double]
}

struct ExitHealth: Equatable {
    /// Real round trip through the exit (engine running).
    var delayMs: Int?
    var ip: String?
    var country: String?
    var checkedAt: Date?
    var failures = 0
    /// TCP connect time to the server itself (works with the engine off).
    var pingMs: Int?
    var pingedAt: Date?
    /// Auto groups: the member in use (engine running) or the fastest by ping (engine off).
    var current: UUID?
    /// A «Пинг» that could not run (UDP servers, a proxy behind another server): said instead of doing nothing.
    var pingNote: String?

    /// One missed check is a warning (the engine may be busy or restarting); red from the second in a row.
    var tone: Tone {
        if checkedAt != nil { return delayMs != nil ? .ok : (failures >= 2 ? .blocked : .checking) }
        if pingedAt != nil { return pingMs != nil ? .ok : .blocked }
        return .neutral
    }
    var label: String {
        if checkedAt != nil { return delayMs.map { "\($0) мс" } ?? (failures >= 2 ? "не отвечает" : "нет ответа, проверю ещё раз") }
        if pingedAt != nil { return pingMs.map { "пинг \($0) мс" } ?? "не отвечает" }
        if let pingNote { return pingNote }
        return "не проверен"
    }
    /// What goes in the "Задержка" column.
    var latencyText: String {
        if let d = delayMs { return "\(d) мс" }
        if let p = pingMs { return "\(p) мс (пинг)" }
        if pingNote != nil { return "TCP-пинг недоступен" }
        return "—"
    }
}

/// Screens. Five bottom tabs (the last is Settings); «Журнал» opens from Settings (debugging).
enum Section: String, CaseIterable, Identifiable {
    case overview, apps, sites, exits, log, system
    var id: String { rawValue }
    static let tabs: [Section] = [.overview, .apps, .sites, .exits, .system]
    /// Russian name, for the log file.
    var title: String {
        switch self {
        case .overview: return "Обзор"
        case .apps: return "Приложения"
        case .sites: return "Сайты"
        case .exits: return "Серверы"
        case .log: return "Журнал"
        case .system: return "Настройки"
        }
    }
    /// Tab bar label, in the interface language. English keeps the owner's short words ("Web", not "Websites").
    var tabTitle: String {
        let t: (ru: String, en: String, zh: String)
        switch self {
        case .overview: t = ("Обзор", "Dashboard", "概览")
        case .apps: t = ("Приложения", "Apps", "应用")
        case .sites: t = ("Сайты", "Web", "网站")
        case .exits: t = ("VPN", "VPN", "VPN")
        case .log: t = ("Журнал", "Log", "日志")
        case .system: t = ("Настройки", "Settings", "设置")
        }
        return Lang.isEN ? t.en : (Lang.isZH ? t.zh : t.ru)
    }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .apps: return "square.stack.3d.up"
        case .sites: return "globe"
        case .exits: return "server.rack"
        case .log: return "list.bullet.rectangle"
        case .system: return "gearshape"
        }
    }
    /// Settings and its journal: the Settings tab is lit.
    var isSettings: Bool { self == .system || self == .log }
}

/// What the user should believe about protection right now.
enum ProtectionState: Equatable {
    case working, applying, off, blockedByKillSwitch, failed(String), noHelper

    var title: String {
        switch self {
        case .working: return "РАБОТАЕТ"
        case .applying: return "ПРИМЕНЯЕТСЯ"
        case .off: return "ВЫКЛЮЧЕНА"
        case .blockedByKillSwitch: return "СЕТЬ ЗАКРЫТА"
        case .failed: return "СБОЙ"
        case .noHelper: return "НЕТ СЛУЖБЫ"
        }
    }
    var tone: Tone {
        switch self {
        case .working: return .ok
        case .applying: return .checking
        case .off, .noHelper: return .neutral
        case .blockedByKillSwitch, .failed: return .blocked
        }
    }
    var hint: String {
        switch self {
        case .working: return "Трафик идёт по правилам"
        case .applying: return "Служба применяет новые правила"
        case .off: return "Lanes не вмешивается в сеть"
        case .blockedByKillSwitch: return "Движок выключен, kill switch не пускает приложения в интернет"
        case .failed(let m): return m
        case .noHelper: return "Установите службу в Настройках"
        }
    }
}

/// A VPN subscription: where to fetch it and what the panel last said about the plan. App-only (never sent to root).
struct SubscriptionInfo: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: String
    var title: String
    var sameAsHapp = true
    var upload: Int64?
    var download: Int64?
    var total: Int64?
    var expire: Date?
    var updatedAt: Date?
    var lastError: String?
    /// Hashes (AppModel.serverHash) of the servers the panel listed last time: these exits are shown in this subscription's block.
    var servers: [String]?
    /// Hashes of servers this subscription listed before but no longer does, kept because something still uses them
    /// (a rule, the default route, an auto group or a proxy hop). Shown in this subscription's block as «нет в подписке».
    var retired: [String]?
    /// Last refresh attempt and failures in a row: a failing subscription is retried with back-off.
    var lastAttempt: Date?
    var failStreak: Int?
    /// How often the panel asks to be refreshed (`profile-update-interval`), nil for the default hour.
    var refreshEvery: TimeInterval?

    var used: Int64? {
        let u = Subscription.usedBytes(upload: upload, download: download)
        return u > 0 || total != nil ? u : nil
    }
    /// When the next automatic refresh is due: as the panel asks (15 min to 24 h, hourly by default),
    /// or 5/15/30/60 min after failures.
    var nextRefresh: Date {
        if let n = failStreak, n > 0 {
            let waits: [TimeInterval] = [300, 900, 1800, 3600]
            return (lastAttempt ?? .distantPast).addingTimeInterval(waits[min(n, waits.count) - 1])
        }
        return (updatedAt ?? .distantPast).addingTimeInterval(min(max(refreshEvery ?? 3600, 15 * 60), 24 * 3600))
    }
    var left: Int64? { guard let t = total, t > 0, let u = used else { return nil }; return max(0, t - u) }
    var host: String { URL(string: url)?.host ?? "подписка" }
}

extension SubscriptionInfo {
    /// Lenient: fields added later default, so an older subscriptions.json still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        url = try c.decode(String.self, forKey: .url)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? URL(string: url)?.host ?? "Подписка"
        sameAsHapp = try c.decodeIfPresent(Bool.self, forKey: .sameAsHapp) ?? true
        upload = try c.decodeIfPresent(Int64.self, forKey: .upload)
        download = try c.decodeIfPresent(Int64.self, forKey: .download)
        total = try c.decodeIfPresent(Int64.self, forKey: .total)
        expire = try c.decodeIfPresent(Date.self, forKey: .expire)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        servers = try c.decodeIfPresent([String].self, forKey: .servers)
        retired = try c.decodeIfPresent([String].self, forKey: .retired)
        lastAttempt = try c.decodeIfPresent(Date.self, forKey: .lastAttempt)
        failStreak = try c.decodeIfPresent(Int.self, forKey: .failStreak)
    }
}

struct PlanError: Error, LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

@MainActor
@Observable
final class AppModel {
    var section: Section = .overview {
        didSet { if section != oldValue { trace("открыта вкладка «\(section.title)»") } }
    }
    /// Writes engine routing decisions to the log file too (for testing).
    var verboseLog: Bool = UserDefaults.standard.object(forKey: "verboseLog") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(verboseLog, forKey: "verboseLog")
            trace("подробный журнал: \(verboseLog ? "вкл" : "выкл")")
            restartEngineLog()
            if verboseLog && !oldValue {
                writeSessionHeader("подробный журнал включён")
                logNetworkSnapshot("подробный журнал включён")
            }
        }
    }
    // Display-only settings for exit cards (never sent to the helper).
    var exitOrder: [UUID] = (UserDefaults.standard.stringArray(forKey: "exitOrder") ?? []).compactMap(UUID.init) {
        didSet { UserDefaults.standard.set(exitOrder.map(\.uuidString), forKey: "exitOrder") }
    }
    var pinnedExits: Set<UUID> = Set((UserDefaults.standard.stringArray(forKey: "pinnedExits") ?? []).compactMap(UUID.init)) {
        didSet { UserDefaults.standard.set(pinnedExits.map(\.uuidString), forKey: "pinnedExits") }
    }
    var exitIcons: [UUID: String] = Dictionary(
        ((UserDefaults.standard.dictionary(forKey: "exitIcons") as? [String: String]) ?? [:]).compactMap { k, v in UUID(uuidString: k).map { ($0, v) } },
        uniquingKeysWith: { a, _ in a }) {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: exitIcons.map { ($0.key.uuidString, $0.value) }), forKey: "exitIcons") }
    }
    private(set) var plan = RoutingPlan()
    private(set) var desired = DesiredState()
    var catalog: [CatalogApp] = []
    var helperInstalled = false
    var helperStatus: HelperStatus?
    var engineVersion: String?
    var health: [UUID: ExitHealth] = [:]
    var traffic: [TrafficPoint] = []
    var liveConnections = 0
    var appRates: [String: Double] = [:]
    /// Programs the engine saw going online that are neither in the app folders nor under a rule (command-line tools,
    /// interpreters, apps elsewhere on disk), by path, with when they were last seen. Listed in «Приложения».
    var seenPrograms: [String: Date] = [:]
    /// Through exits (direct excluded), bytes per second: what comes in and what goes out.
    var downRate: Double = 0
    var upRate: Double = 0
    /// Per connection at the previous poll: where it went and its byte counters, for rates and for closed-connection tails.
    private var lastConnInfo: [String: ConnSample] = [:]
    private var lastEngineTotals: (up: UInt64, down: UInt64)?
    private struct ConnSample { var tag: String; var app: String?; var up: UInt64; var down: UInt64; var rate: Double }
    var events: [LogEvent] = []
    private(set) var subscriptions: [SubscriptionInfo] = [] {
        // In the simple mode the auto group's default members depend on subscription names.
        didSet { resyncEffectivePlan() }
    }
    /// Settings of an earlier Lanes, offered once before the mode chooser. Nil: none, or the offer was answered.
    private(set) var legacy: LegacySettings?
    /// The first version's system extensions are still active (they may get in the way).
    private(set) var oldExtensions = false
    private(set) var legacyBusy = false
    /// What the import did, shown on the mode chooser (Russian lines, each through L()).
    private(set) var legacyNote: [String] = []
    /// «Обычный» or «Продвинутый»; nil until the user picks one (the mode chooser shows then).
    private(set) var appMode: AppMode? = UserDefaults.standard.string(forKey: AppMode.key).flatMap(AppMode.init(rawValue:))
    /// The simple mode's own settings (simple.json). They never change the stored plan.
    private(set) var simple = SimpleSettings()
    /// The plan last handed to the helper (or loaded at launch), to notice an effective plan that changed outside `update`.
    private var committedSent: RoutingPlan?
    private(set) var refreshingSubs = Set<UUID>()
    /// Subscription links being loaded right now. A second load of the same link waits its turn: otherwise both would
    /// miss each other in the list and the subscription would be added twice.
    @ObservationIgnored private var loadingSubURLs = Set<String>()
    var lastError: String?
    /// Settings on disk could not be read; saving and sending are blocked so nothing gets overwritten.
    var loadError: String?
    /// subscriptions.json could not be read; it is not overwritten.
    var subsLoadError: String?
    /// The helper stopped rewriting its status (it does every ≤30 s): nothing enforces the rules.
    private(set) var helperStale = false
    /// Engine on, but the internet route does not go through our TUN.
    private(set) var tunnelBypassed = false

    private let preview: Bool
    /// New versions from GitHub Releases (see Updater.swift).
    let updater: Updater
    private var pollTask: Task<Void, Never>?
    private var tick = 0
    /// The poll's clock, observed: views and states that depend on elapsed time (the apply grace, the alert delay,
    /// the «connecting» window) re-check on every poll. @Observable does not notify when a value is set to the same
    /// one, so without it nothing would redraw them while the rest of the state stands still.
    private(set) var now = Date()
    private var lastPoll: Date?
    private var sentAt: Date?
    /// When the helper last reported a new revision (the engine restarts then).
    private var appliedAt: Date?
    private var engineAnsweredAt: Date?
    private var versionMisses = 0
    private var wokeAt: Date?
    private var wakeObserver: NSObjectProtocol?
    private var staleNotified = false
    private var tunnelMisses = 0
    /// When the helper was first seen installed (no status at all for 30 s after that = not answering).
    private var helperFoundAt: Date?
    /// Bumped by every engine click: a pending "on" (waiting for the route check) is dropped by a later click.
    private var engineIntent = 0
    private var enginePendingOn = false
    /// Exits to check once the helper has applied `pendingRevision` and the engine answers again.
    private var pendingChecks = Set<UUID>()
    private var pendingRevision = 0
    private var pendingSince: Date?
    /// Helpers from this protocol version on rewrite status.json every ≤30 s.
    static let heartbeatVersion = 8
    private(set) var checking = Set<UUID>()
    private var engineLogTask: Task<Void, Never>?
    private let fileLog = FileLog(dir: AppModel.supportDir.appendingPathComponent("logs", isDirectory: true))
    /// Debug lines (session header, network, service, subscriptions, checks) with repeats folded.
    @ObservationIgnored private lazy var diag = DiagLog(fileLog)
    private var pathWatcher: PathWatcher?
    /// Verbose: the last apply request waiting for the helper's confirmation, to time it.
    private var confirmWait: (revision: Int, since: Date)?
    /// What the next send carries ("план" / "только состояние"), set by update().
    private var nextSendKind: String?
    private var resendCount = 0
    /// When the last full network snapshot was written (exit failures in a burst share one).
    private var lastNetSnapshot: Date?
    /// When the user last pressed the power button: an engine that does not answer yet is starting, not failed.
    private(set) var engineToggledAt: Date?
    /// The network is metered (Personal Hotspot, Low Data Mode): automatic exit checks pause.
    private(set) var meteredNetwork = false
    /// Automatic checks: exits in use on a short cycle that backs off while healthy, the rest rarely.
    @ObservationIgnored private var nextUsedCheck = Date.distantPast
    @ObservationIgnored private var nextIdleCheck = Date.distantPast
    @ObservationIgnored private var healthyRounds = 0
    /// plan.json named another app path than this launch (the app was moved or translocated).
    @ObservationIgnored private var clientPathMoved = false
    /// Subscriptions already reported as loaded with Lanes' own device id instead of Happ's (once per launch).
    @ObservationIgnored private var ownIDNoted = Set<UUID>()
    private var headerWritten = false
    var logFilePath: String { fileLog.url.path }

    static let supportDir: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Lanes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir
    }()
    private var planURL: URL { Self.supportDir.appendingPathComponent("plan.json") }
    private var stateURL: URL { Self.supportDir.appendingPathComponent("state.json") }
    private var subsURL: URL { Self.supportDir.appendingPathComponent("subscriptions.json") }
    private var simpleURL: URL { Self.supportDir.appendingPathComponent("simple.json") }
    /// The last hour of exit traffic (rates by outbound tag only), so the dashboard graph survives a relaunch.
    private var trafficURL: URL { Self.supportDir.appendingPathComponent("traffic.json") }
    private var trafficSavedAt = Date.distantPast

    init(preview: Bool = false) {
        self.preview = preview
        updater = Updater(preview: preview)
        guard !preview else { return }
        updater.helperInstalled = { [weak self] in self?.helperInstalled ?? false }
        updater.start()
        load()
        committedSent = sentPlan
        detectLegacy()
        refreshWhitelistGroup()
        catalog = AppCatalog.scan()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.wokeAt = Date() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveTraffic() }
        }
        refreshHelper()
        // The helper only lets the app path from the last plan use the probe ports: hand it this launch's path.
        if clientPathMoved, loadError == nil {
            trace("приложение запущено из другой папки (\(Bundle.main.bundlePath)): путь отправлен службе")
            update("Путь к приложению обновлён для службы")
        }
        SiteIconCache.shared.router = { [weak self] site in self?.iconRoute(for: site) ?? .none }
        diag.write("SYS", "при запуске: желаемое состояние из state.json — движок \(desired.engine ? "вкл" : "выкл"), kill switch \(desired.killSwitch ? "вкл" : "выкл"), ревизия \(desired.revision) (\(ChangeSource.launch.rawValue))")
        let watcher = PathWatcher()
        watcher.start({ [weak self] summary in
            Task { @MainActor in self?.networkChanged(summary) }
        }, metered: { [weak self] on in
            Task { @MainActor in self?.setMetered(on) }
        })
        pathWatcher = watcher
        log(.neutral, "Lanes запущен (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"), серверов: \(plan.exits.count), приложений: \(plan.apps.count), групп сайтов: \(plan.sites.count))")
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollOnce()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// A «Белые списки» group made from the preset by an earlier version gets the domains added to the list since
    /// (the user's own additions stay; nothing is removed). The simple mode reads the list directly.
    private func refreshWhitelistGroup() {
        let current = RussianWhitelist.domains
        let missing: (SiteRoute) -> [String] = { site in
            let have = Set(site.domains)
            return current.filter { !have.contains($0) }
        }
        guard plan.sites.contains(where: { $0.name == RussianWhitelist.groupName && !missing($0).isEmpty }) else { return }
        _ = update("Белые списки дополнены новыми сайтами", plan: { p in
            for i in p.sites.indices where p.sites[i].name == RussianWhitelist.groupName {
                let room = max(0, HelperLimits.domainsPerSite - p.sites[i].domains.count)
                p.sites[i].domains += missing(p.sites[i]).prefix(room)
            }
        })
    }

    // MARK: Earlier versions

    /// Only before the mode is picked, and only once.
    private func detectLegacy() {
        guard appMode == nil, !UserDefaults.standard.bool(forKey: LegacyImport.handledKey) else { return }
        if let f = LegacyImport.readFirstVersion(in: Self.supportDir), !f.profiles.isEmpty || !f.rules.isEmpty || f.unreadable > 0 {
            legacy = LegacySettings(source: .firstVersion, profiles: f.profiles, rules: f.rules, unreadable: f.unreadable)
            Task { oldExtensions = await Task.detached { LegacyImport.oldExtensionsActive() }.value }
        } else if loadError == nil, !plan.exits.isEmpty || !plan.apps.isEmpty || !plan.sites.isEmpty || !subscriptions.isEmpty {
            legacy = LegacySettings(source: .earlierVersion, exits: plan.exits.count, apps: plan.apps.count,
                                    sites: plan.sites.count, subscriptions: subscriptions.count)
        }
        if let l = legacy {
            diag.write("SYS", "найдены настройки прошлой версии (\(l.source == .firstVersion ? "первая версия" : "прошлая версия с движком"))")
        }
    }

    private func finishLegacy(_ note: [String]) {
        if !preview { UserDefaults.standard.set(true, forKey: LegacyImport.handledKey) }
        lastError = nil
        legacyNote = note
        legacy = nil
    }

    /// Earlier engine version: its settings are already loaded and simply stay.
    func keepEarlier() {
        guard legacy?.source == .earlierVersion else { return }
        log(.ok, "Настройки прошлой версии оставлены")
        finishLegacy([])
    }

    /// First version: the user said no. Its file stays aside, untouched.
    func skipFirstVersion() {
        guard legacy?.source == .firstVersion else { return }
        log(.neutral, "Настройки первой версии не перенесены")
        finishLegacy([])
    }

    /// Earlier engine version: start empty. A copy of the old files is kept first: nothing is deleted.
    func discardEarlier() {
        guard legacy?.source == .earlierVersion else { return }
        let fm = FileManager.default
        let backup = Self.supportDir.appendingPathComponent("previous-\(Int(Date().timeIntervalSince1970))", isDirectory: true)
        try? fm.createDirectory(at: backup, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for f in [planURL, subsURL, simpleURL] where fm.fileExists(atPath: f.path) {
            try? fm.copyItem(at: f, to: backup.appendingPathComponent(f.lastPathComponent))
        }
        var fresh = RoutingPlan()
        fresh.controllerPort = plan.controllerPort
        fresh.controllerSecret = plan.controllerSecret
        fresh.probeBasePort = plan.probeBasePort
        guard update("Настройки прошлой версии убраны (копия: \(backup.lastPathComponent))",
                     plan: { $0 = fresh }, simple: { $0 = SimpleSettings() }) else { return }
        subscriptions = []
        saveSubscriptions()
        health = [:]
        finishLegacy(["Начинаем с чистого листа. Копия прошлых настроек лежит в папке Lanes: \(backup.lastPathComponent)"])
    }

    /// First version: its HTTPS servers (passwords from the keychain) and the app rules that use them.
    func importFirstVersion() async {
        guard let l = legacy, l.source == .firstVersion, !legacyBusy else { return }
        legacyBusy = true
        defer { legacyBusy = false }
        var exits: [ExitProfile] = [], newID: [UUID: UUID] = [:], noPassword: [String] = []
        for p in l.transferable.prefix(max(0, RoutingPlan.maxExits - plan.exits.count)) where (1...65535).contains(p.port) {
            let id = p.id
            let user = p.username.trimmingCharacters(in: .whitespaces)
            // macOS asks once per server: the passwords belong to the old app.
            let pw = user.isEmpty ? nil : await Task.detached { LegacyImport.password(for: id) }.value
            if !user.isEmpty && pw == nil { noPassword.append(p.name) }
            let sni = p.tlsServerName.trimmingCharacters(in: .whitespaces)
            let pin = p.certPinSHA256?.trimmingCharacters(in: .whitespaces)
            let proxy = ProxyServer(kind: .http, host: p.serverIP, port: p.port,
                                    username: user.isEmpty ? nil : String(user.prefix(256)),
                                    password: pw.map { String($0.prefix(256)) },
                                    tlsServerName: ProxyServer.validServerName(sni) ? sni : p.serverIP,
                                    tlsPin: pin.flatMap { ProxyServer.validPin($0) ? $0 : nil })
            let trimmed = p.name.trimmingCharacters(in: .whitespaces)
            let name = String((trimmed.isEmpty ? p.serverIP : trimmed).prefix(60))
            let e = ExitProfile(name: name, code: Subscription.validCode(p.code, name: name), proxy: proxy)
            exits.append(e)
            newID[p.id] = e.id
        }
        let fm = FileManager.default
        var seen = Set(plan.apps.map(\.bundlePath))
        // Rules whose server does not move over (SOCKS5 over TLS, a bad port, no room) are named below, not lost silently.
        var droppedRules: [String] = []
        let apps: [AppRoute] = l.rules.compactMap { r in
            guard let old = r.profileID, let id = newID[old] else {
                if r.profileID != nil { droppedRules.append(r.displayName) }
                return nil
            }
            guard fm.fileExists(atPath: r.bundlePath), seen.insert(r.bundlePath).inserted else { return nil }
            return AppRoute(bundlePath: r.bundlePath, bundleID: r.bundleID, displayName: r.displayName, target: .exit(id))
        }
        var note: [String] = []
        if !exits.isEmpty || !apps.isEmpty {
            guard update("Перенесены настройки первой версии: серверов \(exits.count), приложений \(apps.count)",
                         plan: { $0.exits += exits; $0.apps += apps }) else { return }
            scheduleCheck(exits.map(\.id))
            note.append("Перенесено из первой версии: серверов — \(exits.count), приложений — \(apps.count).")
            note.append("Это HTTPS-прокси: они работают в продвинутом режиме.")
        } else {
            note.append("Из первой версии переносить нечего.")
        }
        let skipped = l.notTransferable.map(\.name)
        if !skipped.isEmpty {
            note.append("Не перенесены (SOCKS5 поверх TLS движок не поддерживает): \(skipped.joined(separator: ", "))")
        }
        if !noPassword.isEmpty {
            note.append("Без пароля (введите его в карточке сервера): \(noPassword.joined(separator: ", "))")
        }
        if !droppedRules.isEmpty {
            note.append("Правила приложений не перенесены (их серверы не перенесены): \(droppedRules.joined(separator: ", "))")
        }
        if l.unreadable > 0 {
            note.append("Не прочитаны (повреждены в старом файле), серверов: \(l.unreadable)")
        }
        for line in note { log(.ok, line) }
        finishLegacy(note)
    }

    /// For previews and screenshots only.
    func setPreview(legacy l: LegacySettings?, oldExtensions on: Bool = false, note: [String] = []) {
        guard preview else { return }
        legacy = l; oldExtensions = on; legacyNote = note
    }

    /// For previews and screenshots only.
    func setPreview(plan: RoutingPlan, desired: DesiredState) { self.plan = plan; self.desired = desired }

    /// For previews and screenshots only.
    func setPreview(mode: AppMode?, simple s: SimpleSettings) { guard preview else { return }; appMode = mode; simple = s }

    // MARK: Derived

    var engineRunning: Bool { engineVersion != nil }
    var api: ClashAPI { ClashAPI(port: plan.controllerPort, secret: plan.controllerSecret) }

    var protection: ProtectionState {
        if let loadError { return .failed(loadError) }
        guard helperInstalled else { return .noHelper }
        if helperStale { return .failed(Self.staleText) }
        if let s = helperStatus, !s.ok { return .failed(s.message) }
        if (helperStatus?.revision ?? -1) < desired.revision { return .applying }
        if desired.engine {
            if let s = helperStatus, s.engine, !s.killSwitch, !inApplyGrace {
                return .failed("Kill switch не загрузился — защита неполная: при сбое движка трафик может пойти мимо туннеля")
            }
            if tunnelBypassed { return .failed("Трафик идёт мимо туннеля: другой VPN или система перехватили маршрут. Выключите другие VPN и включите Lanes заново.") }
            if engineRunning { return .working }
            // The helper just restarted the engine for a new revision, or the user switched it on moments ago
            // (from any window or the menu bar): give it a moment instead of showing a failure.
            if inApplyGrace || engineStarting { return .applying }
            return .failed("Движок не отвечает")
        }
        return desired.killSwitch ? .blockedByKillSwitch : .off
    }
    var protectionOK: Bool { protection == .working }
    static let staleText = "Служба Lanes не отвечает — защита не действует"
    private var inApplyGrace: Bool { appliedAt.map { now.timeIntervalSince($0) < 10 } ?? false }
    /// The new revision is sent but not yet applied, or the engine is restarting for it.
    private var awaitingApply: Bool { (helperStatus?.revision ?? -1) < desired.revision || inApplyGrace }
    /// Installed helper is another version than this app expects (older helpers report none: 1).
    var helperOutdated: Bool { helperInstalled && helperStatus != nil && (helperStatus?.version ?? 1) != HelperStatus.currentVersion }
    var helperOutdatedText: String {
        "Служба другой версии, чем приложение. Выполните команду установки ещё раз, чтобы обновить её; настройки сохранятся."
    }

    /// Switched on moments ago (from any window or the menu bar): a silent engine is still starting.
    var engineStarting: Bool {
        desired.engine && (engineToggledAt.map { now.timeIntervalSince($0) < 15 } ?? false)
    }

    /// ok: works; idle: off on purpose or not checked yet (grey); fault: should work and does not (red).
    enum ComponentState { case ok, idle, fault }

    var componentFlags: [(String, ComponentState)] {
        let service: ComponentState = helperStale ? .fault : (helperInstalled ? .ok : .idle)
        let engine: ComponentState = engineRunning ? .ok
            : (desired.engine && helperInstalled && !engineStarting && !awaitingApply ? .fault : .idle)
        // pf is loaded whenever the engine runs or the kill switch is on; anything else is a choice, not a fault.
        let pfWanted = desired.engine || desired.killSwitch
        let pf: ComponentState = helperStatus?.killSwitch == true ? .ok
            : (pfWanted && helperInstalled && helperStatus != nil && !engineStarting && !awaitingApply ? .fault : .idle)
        // Only the servers traffic goes through count; a spare one that is down (or a group member the group
        // switched away from) is not a fault.
        let used = Self.exitsInUse(sentPlan, groupMembers: false).map { health[$0]?.tone ?? .neutral }
        let servers: ComponentState = used.contains(.blocked) ? .fault
            : (!used.isEmpty && used.allSatisfy { $0 == .ok } ? .ok : .idle)
        return [("Служба", service), ("Движок", engine), ("pf", pf), ("Серверы", servers)]
    }

    /// Stored exits, plus the simple mode's own auto group while the helper runs it (named in the interface
    /// language here; the helper keeps the Russian internal name).
    func exit(_ id: UUID) -> ExitProfile? {
        if let e = plan.exit(id) { return e }
        guard id == SimpleMode.groupID, var g = sentPlan.exit(id) else { return nil }
        g.name = L(SimpleMode.groupName)
        return g
    }

    /// Exits traffic goes through: the default, rule targets, proxy hops and, with `groupMembers`, the members of
    /// groups in use (their checks pick the group's server).
    static func exitsInUse(_ p: RoutingPlan, groupMembers: Bool = true) -> Set<UUID> {
        var used = Set<UUID>()
        func need(_ id: UUID) {
            guard let e = p.exit(id), used.insert(id).inserted else { return }
            if groupMembers { e.group?.forEach(need) }
            if let v = e.via { need(v) }
        }
        func target(_ t: RouteTarget) { if case .exit(let id) = t { need(id) } }
        target(p.defaultTarget)
        p.apps.forEach { target($0.target) }
        p.sites.forEach { target($0.target) }
        return used
    }

    func targetName(_ t: RouteTarget) -> String {
        switch t {
        case .direct: return "Напрямую"
        case .block: return "Блокировать"
        case .exit(let id): return exit(id)?.name ?? "Удалённый сервер"
        }
    }

    func targetTone(_ t: RouteTarget) -> Tone {
        switch t {
        case .direct: return .neutral
        case .block: return .blocked
        case .exit(let id): return health[id]?.tone ?? .neutral
        }
    }

    func route(for app: CatalogApp) -> AppRoute? { plan.apps.first { $0.bundlePath == app.url.path } }

    func outboundLabel(_ tag: String) -> String {
        if tag == "direct" { return "Напрямую" }
        return plan.exits.first { $0.tag == tag }?.displayCode.uppercased() ?? tag
    }

    // MARK: Persistence

    private func load() {
        let fm = FileManager.default
        // Raw subscription answers were once saved here for debugging; they hold credentials.
        try? fm.removeItem(at: Self.supportDir.appendingPathComponent("subscription-raw", isDirectory: true))
        if fm.fileExists(atPath: planURL.path) {
            do {
                let dec = JSONDecoder()
                let issues = DecodeIssues()
                dec.userInfo[DecodeIssues.key] = issues
                plan = try dec.decode(RoutingPlan.self, from: Data(contentsOf: planURL))
                for i in issues.items { log(.blocked, "Настройки: \(i)") }
                clientPathMoved = plan.probeClientPath != Bundle.main.bundlePath
            } catch {
                let backup = planURL.deletingLastPathComponent().appendingPathComponent("plan.bad-\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: planURL, to: backup)
                loadError = "Не удалось прочитать настройки (копия: \(backup.lastPathComponent)). Изменения не сохраняются, чтобы ничего не потерять."
                log(.blocked, loadError!)
            }
        }
        // The first Lanes kept its servers in state.json: move that file aside before anything writes state.json.
        LegacyImport.setAside(in: Self.supportDir)
        if let data = try? Data(contentsOf: stateURL), let s = try? JSONDecoder().decode(DesiredState.self, from: data) { desired = s }
        if let data = try? Data(contentsOf: simpleURL), let s = try? JSONDecoder().decode(SimpleSettings.self, from: data) { simple = s }
        if let data = try? Data(contentsOf: trafficURL), let t = try? JSONDecoder().decode([TrafficPoint].self, from: data) {
            let cutoff = Date().addingTimeInterval(-3600)
            traffic = t.filter { $0.date >= cutoff && $0.date <= Date() }.sorted { $0.date < $1.date }
        }
        if let data = try? Data(contentsOf: subsURL) {
            do { subscriptions = try JSONDecoder().decode([SubscriptionInfo].self, from: data) } catch {
                let backup = subsURL.deletingLastPathComponent().appendingPathComponent("subscriptions.bad-\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: subsURL, to: backup)
                subsLoadError = "Не удалось прочитать список подписок (копия: \(backup.lastPathComponent)). Подписки не сохраняются и не обновляются, чтобы ничего не потерять."
                log(.blocked, subsLoadError!)
            }
        }
        plan.probeClientPath = Bundle.main.bundlePath
        if loadError == nil, !plan.exits.isEmpty || !plan.apps.isEmpty || !plan.sites.isEmpty {
            do { _ = try SingBoxConfig.build(plan) } catch {
                log(.blocked, "В сохранённых настройках ошибка, служба их не примет: \((error as? LocalizedError)?.errorDescription ?? "\(error)"). Исправьте или удалите этот сервер/группу; выключить защиту можно и так.")
            }
        }
    }

    /// Writes 0600 from the start, then renames over the target.
    private func writePrivate(_ data: Data, to url: URL) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString.prefix(6))")
        guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        if rename(tmp.path, url.path) != 0 {
            try? FileManager.default.removeItem(at: tmp)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func log(_ tone: Tone, _ text: String) {
        events.insert(LogEvent(tone: tone, text: text), at: 0)
        if events.count > 500 { events.removeLast(events.count - 500) }
        guard !preview else { return }
        let mark: String
        switch tone { case .ok: mark = "OK "; case .blocked: mark = "ERR"; case .checking: mark = "..."; default: mark = "   " }
        fileLog.write("\(mark) \(text)")
    }

    /// File only: user actions and details that would clutter the on-screen journal. Never pass links or passwords.
    func trace(_ text: String) {
        guard !preview else { return }
        fileLog.write("UI  \(text)")
    }

    private func fail(_ text: String) {
        lastError = text
        log(.blocked, text)
    }

    // MARK: Apply

    /// Applies a change to a copy, validates it, then saves and hands it to the helper. The model only changes if valid.
    /// `simple` and `mode` change the simple mode's settings and the mode; the helper gets the effective plan (`sentPlan`).
    @discardableResult
    func update(_ reason: String, plan change: ((inout RoutingPlan) -> Void)? = nil, state stateChange: ((inout DesiredState) -> Void)? = nil,
                simple simpleChange: ((inout SimpleSettings) -> Void)? = nil, mode newMode: AppMode? = nil) -> Bool {
        if let loadError { fail(loadError); return false }
        var newPlan = plan
        change?(&newPlan)
        newPlan.probeClientPath = Bundle.main.bundlePath
        var newSimple = simple
        simpleChange?(&newSimple)
        let mode = newMode ?? appMode
        // State-only changes (on/off, kill switch) skip plan checks: an old plan that no longer validates
        // must never stop the user from turning protection off.
        let planChanged = newPlan != plan
        // What the helper gets: the stored plan in the advanced mode, the simple mode's plan built from it otherwise.
        let newSent = effectivePlan(newPlan, simple: newSimple, mode: mode)
        let sentChanged = newSent != (committedSent ?? sentPlan)
        // Fresh loopback ports alone (on every switch-on) are no reason to re-check an old plan: like a state-only
        // change they must never stop protection from coming on with a plan that ran before.
        let portsOnly = planChanged && Self.samePlanIgnoringPorts(newPlan, plan)
            && Self.samePlanIgnoringPorts(newSent, committedSent ?? sentPlan)
        func check(_ p: RoutingPlan) -> Bool {
            if helperInstalled, (helperStatus?.version ?? 1) < 3, p.exits.contains(where: { $0.proxy != nil || $0.isGroup }) {
                fail("Для прокси и авто-групп нужна новая версия службы. Выполните ещё раз команду установки из Настроек (её можно скопировать там же), потом повторите.")
                return false
            }
            // Helpers before v10 drop an HTTPS proxy's TLS: its login and password would cross the network in the clear.
            if helperInstalled, (helperStatus?.version ?? 1) < 10, p.exits.contains(where: { $0.proxy?.usesTLS == true }) {
                fail("Для HTTPS-прокси нужна новая версия службы. Выполните ещё раз команду установки из Настроек (её можно скопировать там же), потом повторите.")
                return false
            }
            // Helpers before v9 drop the `server` field and would run such exits as nothing.
            if helperInstalled, (helperStatus?.version ?? 1) < 9, p.exits.contains(where: { $0.server != nil }) {
                fail("Для серверов Hysteria2, Trojan, Shadowsocks и VMess нужна новая версия службы. Выполните ещё раз команду установки из Настроек (её можно скопировать там же), потом повторите.")
                return false
            }
            do { _ = try SingBoxConfig.build(p) } catch {
                fail((error as? LocalizedError)?.errorDescription ?? "\(error)")
                return false
            }
            return true
        }
        if planChanged, !portsOnly, !check(newPlan) { return false }
        if sentChanged, !portsOnly, newSent != newPlan || !planChanged, !check(newSent) { return false }
        var newState = desired
        stateChange?(&newState)
        newState.revision += 1
        // The helper truncates past its limits and ignores requests over 1 MB: refuse instead of sending.
        if planChanged || sentChanged, !portsOnly, let why = requestProblem(state: newState, plan: newSent) {
            fail(why)
            return false
        }
        if !preview {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try writePrivate(enc.encode(newPlan), to: planURL)
                try writePrivate(enc.encode(newState), to: stateURL)
                if newSimple != simple { try writePrivate(enc.encode(newSimple), to: simpleURL) }
            } catch {
                fail("Не удалось сохранить настройки: \(error.localizedDescription)")
                return false
            }
            if let newMode { UserDefaults.standard.set(newMode.rawValue, forKey: AppMode.key) }
        }
        plan = newPlan
        desired = newState
        simple = newSimple
        if let newMode { appMode = newMode }
        committedSent = newSent
        // Every send carries this launch's app path.
        clientPathMoved = false
        if portsOnly { ExitProbe.forgetSessions() }
        lastError = nil
        log(.ok, reason)
        nextSendKind = portsOnly ? "новые порты управления и проверки, \(newState.engine ? "движок вкл" : "движок выкл")"
            : planChanged ? "изменён план (серверы, правила или DNS)"
            : sentChanged ? "изменён план обычного режима (режим, VPN, белые списки или группа)"
            : "только состояние: движок \(newState.engine ? "вкл" : "выкл"), kill switch \(newState.killSwitch ? "вкл" : "выкл")"
        send()
        nextSendKind = nil
        return true
    }

    static func samePlanIgnoringPorts(_ a: RoutingPlan, _ b: RoutingPlan) -> Bool {
        var a = a
        a.controllerPort = b.controllerPort
        a.probeBasePort = b.probeBasePort
        return a == b
    }

    /// New random loopback ports for the controller and the probes, so pages scanning 127.0.0.1 can't tell the same
    /// person across sessions by them. Ports something already listens on are skipped (a bind test, no traffic).
    nonisolated static func freshPorts(old: (controller: Int, probeBase: Int)) -> (controller: Int, probeBase: Int) {
        func free(_ port: Int) -> Bool {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = in_port_t(UInt16(port).bigEndian)
            addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            return withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
            }
        }
        var controller = old.controller, probeBase = old.probeBase
        for _ in 0..<20 {
            let p = Int.random(in: 20000...29999)
            if p != old.controller, free(p) { controller = p; break }
        }
        // Room for the most exits a plan can have: exits added while running take the next ports.
        for _ in 0..<20 {
            let p = Int.random(in: 30000...39000)
            if p != old.probeBase, (p..<(p + RoutingPlan.maxExits)).allSatisfy(free) { probeBase = p; break }
        }
        return (controller, probeBase)
    }

    /// The interface the internet route (to 1.1.1.1) uses now. Runs a process: call off the main actor.
    nonisolated static func routeInterface() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/sbin/route")
        p.arguments = ["-n", "get", "1.1.1.1"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let line = text.split(separator: "\n").first(where: { $0.contains("interface:") }) else { return nil }
        let name = line.split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return name.isEmpty ? nil : name
    }

    /// Off the main actor.
    nonisolated static func routeInterfaceAsync() async -> String? {
        await Task.detached(priority: .userInitiated) { AppModel.routeInterface() }.value
    }

    private func encodeRequest(state: DesiredState, plan: RoutingPlan) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(HelperRequest(state: state, plan: AppCompanions.expand(plan)))
    }

    /// Why the helper would not take this request whole, nil when it fits.
    private func requestProblem(state: DesiredState, plan: RoutingPlan) -> String? {
        if let why = HelperLimits.violation(AppCompanions.expand(plan)) { return why }
        guard let data = try? encodeRequest(state: state, plan: plan) else { return nil }
        return HelperLimits.violation(requestBytes: data.count)
    }

    /// Hands the current plan and state to the helper (one file, one trigger).
    /// Never when plan.json failed to load: the plan in memory is then a blank default.
    func send() {
        guard helperInstalled, !preview, loadError == nil else { return }
        do {
            let data = try encodeRequest(state: desired, plan: sentPlan)
            if let why = HelperLimits.violation(requestBytes: data.count) { fail(why); return }
            try writePrivate(data, to: URL(fileURLWithPath: HelperPaths.request))
            sentAt = Date()
            let kind = nextSendKind
            nextSendKind = nil
            if kind != nil || confirmWait?.revision != desired.revision {
                confirmWait = (desired.revision, Date())
                resendCount = 0
                if verboseLog { diag.write("SVC", "запрос службе: ревизия \(desired.revision), \(kind ?? "служба отстала, отправлено то, что сохранено"), \(data.count) байт") }
            } else if let wait = confirmWait {
                resendCount += 1
                if verboseLog && (resendCount == 1 || resendCount % 6 == 0) {
                    diag.write("SVC", "служба за \(Int(Date().timeIntervalSince(wait.since))) с не применила ревизию \(wait.revision) — запрос отправлен снова (\(resendCount)-й раз)")
                }
            }
        } catch { fail("Служба не принимает настройки: \(error.localizedDescription)") }
    }

    func setEngine(_ on: Bool, from source: ChangeSource) {
        engineIntent += 1
        let token = engineIntent
        // A click while "on" is still being checked cancels it (the button still shows "off" meanwhile).
        if enginePendingOn {
            enginePendingOn = false
            trace("включение движка отменено повторным нажатием (\(source.rawValue))")
            return
        }
        guard desired.engine != on else { trace("движок: уже \(on ? "вкл" : "выкл"), нажатие без изменений (\(source.rawValue))"); return }
        trace("движок: \(on ? "включить" : "выключить") (\(source.rawValue))")
        engineToggledAt = Date()
        guard on else { update("Движок выключается", state: { $0.engine = false }); return }
        // Nothing to send traffic to: switching on would only cut the Mac off the internet.
        if plan.exits.isEmpty {
            fail("Нет ни одного сервера: включать нечего. Добавьте подписку или сервер на экране VPN, потом включите защиту.")
            engineToggledAt = nil
            return
        }
        enginePendingOn = true
        let old = (controller: plan.controllerPort, probeBase: plan.probeBasePort)
        Task {
            async let route = Self.routeInterfaceAsync()
            async let fresh = Task.detached(priority: .userInitiated) { AppModel.freshPorts(old: old) }.value
            let (other, ports) = await (route, fresh)
            guard token == engineIntent, enginePendingOn else { return }
            enginePendingOn = false
            guard !desired.engine else { return }
            if let other, other.hasPrefix("utun"), other != plan.tunName {
                fail("Сейчас работает другой VPN (интерфейс \(other), скорее всего Happ). Выключите его и включите Lanes снова: два VPN сразу ломают друг другу соединение.")
                engineToggledAt = nil
                return
            }
            engineToggledAt = Date()
            update("Движок включается", plan: { $0.controllerPort = ports.controller; $0.probeBasePort = ports.probeBase },
                   state: { $0.engine = true })
        }
    }

    func setKillSwitch(_ on: Bool, from source: ChangeSource) {
        guard desired.killSwitch != on else { trace("kill switch: уже \(on ? "вкл" : "выкл"), без изменений (\(source.rawValue))"); return }
        trace("kill switch: \(on ? "включить" : "выключить") (\(source.rawValue))")
        update(on ? "Kill switch включается" : "Kill switch снимается", state: { $0.killSwitch = on })
    }

    // MARK: Exits

    func addExit(link raw: String, name: String, code: String) throws {
        let link = try ShareLink.parse(raw)
        if let same = plan.exits.first(where: { $0.share.map(Self.serverKey) == Self.serverKey(link) }) {
            throw PlanError(message: "Этот сервер уже есть в списке: «\(same.name)»")
        }
        guard plan.exits.count < RoutingPlan.maxExits else { throw PlanError(message: "Не больше \(RoutingPlan.maxExits) серверов") }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? link.name : name.trimmingCharacters(in: .whitespaces)
        let exit = ExitProfile(name: String(finalName.prefix(60)), code: Subscription.validCode(code, name: finalName), share: link)
        guard update("Добавлен сервер «\(exit.name)»", plan: { $0.exits.append(exit) }) else { throw PlanError(message: lastError ?? "Ошибка") }
        // Added by hand again: subscription refreshes may bring it back from now on.
        var ignored = ignoredServers
        ignored.subtract(link.ignoreHashes)
        ignoredServers = ignored
        scheduleCheck([exit.id])
    }

    func addProxyExit(_ proxy: ProxyServer, name: String, code: String, via: UUID?) throws {
        guard plan.exits.count < RoutingPlan.maxExits else { throw PlanError(message: "Не больше \(RoutingPlan.maxExits) серверов") }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? proxy.host : name.trimmingCharacters(in: .whitespaces)
        let exit = ExitProfile(name: String(finalName.prefix(60)), code: Subscription.validCode(code, name: finalName), proxy: proxy, via: via)
        let how = via.flatMap { self.exit($0)?.name }.map { " через «\($0)»" } ?? " напрямую"
        guard update("Добавлен прокси «\(exit.name)» (\(proxy.kindTitle), \(proxy.username == nil ? "без логина" : "с логином"))\(how)",
                     plan: { $0.exits.append(exit) }) else { throw PlanError(message: lastError ?? "Ошибка") }
        scheduleCheck([exit.id])
    }

    func addGroupExit(name: String, code: String, members: [UUID]) throws {
        guard plan.exits.count < RoutingPlan.maxExits else { throw PlanError(message: "Не больше \(RoutingPlan.maxExits) серверов") }
        guard members.count >= 2 else { throw PlanError(message: "Выберите хотя бы два сервера: иначе переключаться не на что") }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? L("Авто") : name.trimmingCharacters(in: .whitespaces)
        // Not "au": that would show the Australian flag.
        let rawCode = code.trimmingCharacters(in: .whitespaces).isEmpty ? L("авт") : code
        let g = ExitProfile(name: String(finalName.prefix(60)), code: Subscription.validCode(rawCode, name: finalName), group: members)
        let names = members.compactMap { exit($0)?.name }.joined(separator: ", ")
        guard update("Добавлена авто-группа «\(g.name)»: \(names)", plan: { $0.exits.append(g) }) else { throw PlanError(message: lastError ?? "Ошибка") }
        scheduleCheck([g.id])
    }

    func updateGroup(_ id: UUID, name: String, code: String, members: [UUID]) throws {
        guard members.count >= 2 else { throw PlanError(message: "Выберите хотя бы два сервера") }
        let ok = update("Авто-группа «\(name)» изменена", plan: { p in
            guard let i = p.exits.firstIndex(where: { $0.id == id }) else { return }
            p.exits[i].group = members
            p.exits[i].name = String(name.prefix(60))
            p.exits[i].code = Subscription.validCode(code, name: name)
        })
        guard ok else { throw PlanError(message: lastError ?? "Ошибка") }
        health[id] = nil
        scheduleCheck([id])
    }

    /// `link`: new server link (vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess://, wireguard://), empty keeps the old one. `proxy`: new proxy settings for a proxy exit.
    func updateExit(_ id: UUID, name: String, code: String, link raw: String?, proxy: ProxyServer? = nil, via: UUID? = nil) throws {
        guard let old = exit(id) else { return }
        let newLink = try raw.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : try ShareLink.parse($0) }
        let ok = update("Сервер «\(name)» изменён", plan: { p in
            guard let i = p.exits.firstIndex(where: { $0.id == id }) else { return }
            if let newLink { p.exits[i].setShare(newLink) }
            if let proxy { p.exits[i].proxy = proxy; p.exits[i].link = nil; p.exits[i].server = nil; p.exits[i].via = via }
            // A cleared name keeps the old one instead of saving an empty row.
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? old.name : name
            p.exits[i].name = String(name.prefix(60))
            p.exits[i].code = Subscription.validCode(code, name: name)
        })
        guard ok else { throw PlanError(message: lastError ?? "Ошибка") }
        if exit(id)?.connectionKey != old.connectionKey { health[id] = nil }
        scheduleCheck([id])
    }

    private func saveSubscriptions() {
        guard !preview, subsLoadError == nil else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? writePrivate(enc.encode(subscriptions), to: subsURL)
    }

    /// The subscription whose last listing contains this exit's server (or that dropped it while it is still used), if any.
    func subscription(of exit: ExitProfile) -> SubscriptionInfo? {
        guard let l = exit.share else { return nil }
        let hs = Set(l.keyHashes)
        return subscriptions.first { !hs.isDisjoint(with: $0.servers ?? []) }
            ?? subscriptions.first { !hs.isDisjoint(with: $0.retired ?? []) }
    }

    /// The subscription no longer lists this server; it stays only because something uses it.
    func isRetired(_ exit: ExitProfile) -> Bool {
        guard let l = exit.share else { return false }
        let hs = Set(l.keyHashes)
        if subscriptions.contains(where: { !hs.isDisjoint(with: $0.servers ?? []) }) { return false }
        return subscriptions.contains { !hs.isDisjoint(with: $0.retired ?? []) }
    }

    /// Something points at this exit: an app or site rule, the default route, an auto group or a proxy hop.
    func exitInUse(_ id: UUID, in p: RoutingPlan? = nil) -> Bool {
        let p = p ?? plan
        let t = RouteTarget.exit(id)
        // The simple mode's «весь трафик → X» counts too: a subscription refresh must not drop the server it uses.
        return p.defaultTarget == t || simple.target == .exit(id) || p.apps.contains { $0.target == t } || p.sites.contains { $0.target == t }
            || p.exits.contains { ($0.group ?? []).contains(id) || $0.via == id }
    }

    /// For previews and screenshots only.
    func setPreview(subscriptions subs: [SubscriptionInfo]) { guard preview else { return }; subscriptions = subs }

    func deleteSubscription(_ id: UUID) {
        guard let s = subscriptions.first(where: { $0.id == id }) else { return }
        subscriptions.removeAll { $0.id == id }
        saveSubscriptions()
        log(.neutral, "Подписка «\(s.title)» убрана (серверы остались в списке)")
    }

    func refreshSubscription(_ id: UUID, quiet: Bool = false) {
        guard let s = subscriptions.first(where: { $0.id == id }), !refreshingSubs.contains(id) else { return }
        if !quiet { trace("нажато «Обновить» у подписки «\(s.title)»") }
        Task { _ = try? await importSubscription(s.url, sameAsHapp: s.sameAsHapp, quiet: quiet) }
    }

    /// Hourly: traffic left, expiry and new servers.
    private func refreshStaleSubscriptions() {
        for s in subscriptions where Date() >= s.nextRefresh {
            refreshSubscription(s.id, quiet: true)
        }
    }

    /// Loads a subscription, remembers it (traffic, expiry) and adds every server not already in the list.
    /// A server whose keys changed but whose name and address match an exit of this subscription updates that exit
    /// in place, so rules pointing at it keep working.
    func importSubscription(_ urlText: String, sameAsHapp: Bool = true, quiet: Bool = false) async throws -> String {
        if let loadError { throw PlanError(message: loadError) }
        if let subsLoadError { throw PlanError(message: subsLoadError) }
        let urlString = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https", url.host != nil else {
            throw PlanError(message: "Это не адрес подписки: он должен начинаться с https://")
        }
        guard !loadingSubURLs.contains(urlString) else {
            throw PlanError(message: "Эта подписка уже загружается, подождите несколько секунд")
        }
        loadingSubURLs.insert(urlString)
        defer { loadingSubURLs.remove(urlString) }
        let existed = subscriptions.first { $0.url == urlString }
        var sub = existed ?? SubscriptionInfo(url: urlString, title: url.host ?? "Подписка", sameAsHapp: sameAsHapp)
        sub.sameAsHapp = sameAsHapp
        refreshingSubs.insert(sub.id)
        defer { refreshingSubs.remove(sub.id) }
        trace("загрузка подписки с \(url.host ?? "?"), идентификатор устройства: \(sameAsHapp ? "как у Happ" : "свой")")
        let result: Subscription.Result
        let meta: SubscriptionFetcher.Meta
        let diag: DiagLog = self.diag
        var note: (@Sendable (String, String) -> Void)?
        if !preview { note = { (mark: String, text: String) in diag.write(mark, text) } }
        let verbose = verboseLog && !preview
        do {
            (result, meta) = try await SubscriptionFetcher.fetch(url, sameAsHapp: sameAsHapp, verbose: verbose, log: note)
        } catch {
            let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            var streak = 1
            if var cur = subscriptions.first(where: { $0.id == sub.id }) {
                streak = (cur.failStreak ?? 0) + 1
                cur.lastError = text
                cur.lastAttempt = Date()
                cur.failStreak = streak
                upsert(cur)
            }
            // Background retries log once per failure streak, not every attempt.
            if !quiet || streak == 1 { log(quiet ? .neutral : .blocked, "Подписка не загрузилась: \(text)") }
            else { trace("подписка не загрузилась (\(streak)-й раз подряд): \(text)") }
            throw error
        }
        // Removed by the user while it loaded: forget the answer.
        if existed != nil, !subscriptions.contains(where: { $0.id == sub.id }) {
            trace("подписка «\(sub.title)» убрана во время загрузки, ответ не применён")
            throw PlanError(message: "Подписка убрана, пока загружалась")
        }
        sub.title = meta.title ?? sub.title
        if meta.ownDeviceID, ownIDNoted.insert(sub.id).inserted {
            log(.neutral, "Подписка «\(sub.title)»: Happ не найден на этом Mac, Lanes представился своим идентификатором устройства")
        }
        sub.upload = meta.upload; sub.download = meta.download; sub.total = meta.total; sub.expire = meta.expire
        sub.updatedAt = Date()
        sub.lastAttempt = Date()
        trace("подписка «\(sub.title)»: использовано \(sub.used.map(Self.gb) ?? "?") из \(sub.total.map { $0 > 0 ? Self.gb($0) : "∞ (без лимита)" } ?? "?"), до \(sub.expire.map { $0.formatted(date: .numeric, time: .omitted) } ?? "?")")

        for s in result.skipped { trace("подписка: пропущен \(s)") }
        guard !result.entries.isEmpty else {
            // Keep the last listing: an empty answer must not orphan the exits shown under this subscription.
            let why = result.problem ?? ("В подписке нет серверов, которые умеет Lanes." + (result.skips.isEmpty ? "" : " Пропущено \(result.skips.count): \(result.skipSummary)"))
            sub.lastError = why
            sub.failStreak = (sub.failStreak ?? 0) + 1
            if existed != nil { upsert(sub) }
            if !quiet || sub.failStreak == 1 { log(quiet ? .neutral : .blocked, "Подписка «\(sub.title)»: \(why)") }
            throw PlanError(message: why)
        }
        sub.lastError = nil
        sub.failStreak = nil
        sub.refreshEvery = result.updateInterval
        // Saved only once the exits are in the plan (below), so a refused update leaves the old listing.
        sub.servers = result.entries.map(Self.serverHash)
        // Hashes of exits that belong to other subscriptions: never taken over by this one.
        let others = subscriptions.filter { $0.id != sub.id }.reduce(into: Set<String>()) { $0.formUnion($1.servers ?? []) }

        let key = Self.serverKey
        let existing = Set(plan.exits.compactMap { $0.share.map(key) })
        let listed = Set(result.entries.map(key))
        let ignored = ignoredServers
        // Deleted servers stay deleted when the panel rotates their address, SNI or short id (see ShareLink.ignoreHashes).
        func isIgnored(_ l: ShareLink) -> Bool { !ignored.isDisjoint(with: l.ignoreHashes) }
        // Exits of this subscription whose server is no longer listed as is: candidates for an in-place update.
        // A new subscription has none (it must not take over manual exits or another account's). Only an existing one
        // saved before listings were kept (servers == nil) falls back to any exit no other subscription owns.
        // Servers it dropped earlier but that were kept because something used them count as its own too.
        let oldServers = existed?.servers.map { Set($0).union(existed?.retired ?? []) }
        let migrating = existed != nil && existed?.servers == nil
        var stale = plan.exits.filter { e in
            guard let l = e.share, !listed.contains(key(l)) else { return false }
            let hs = l.keyHashes
            if let old = oldServers { return !old.isDisjoint(with: hs) }
            return migrating && others.isDisjoint(with: hs)
        }
        var fresh: [ExitProfile] = []
        var changed: [(id: UUID, link: ShareLink)] = []
        var seen = Set<String>()
        var dup = 0, skippedDeleted = 0, overLimit = 0
        for l in result.entries {
            let k = key(l)
            guard seen.insert(k).inserted, !existing.contains(k) else { dup += 1; continue }
            if isIgnored(l) { skippedDeleted += 1; continue }
            // Same server with a rotated address, SNI or short id updates in place instead of becoming a new exit.
            if let i = Subscription.matchIndex(l, in: stale.map(\.share)) {
                changed.append((stale[i].id, l))
                stale.remove(at: i)
                continue
            }
            guard plan.exits.count + fresh.count < RoutingPlan.maxExits else { overLimit += 1; continue }
            let name = String(l.name.prefix(60))
            fresh.append(ExitProfile(name: name, code: Subscription.guessCode(name), share: l))
        }
        // What is left of `stale` was in this subscription's previous listing and is gone now (not updated in place).
        // Unused ones are removed; used ones stay, shown in this block as «нет в подписке». Exits from before listings
        // were kept (migrating) cannot be attributed and are left alone.
        let dropped = oldServers == nil ? [] : stale.filter { e in
            guard let l = e.share else { return false }
            return others.isDisjoint(with: l.keyHashes)
        }
        let removed = dropped.filter { !exitInUse($0.id) }
        let kept = dropped.filter { exitInUse($0.id) }
        let retired = kept.compactMap { $0.share.map(Self.serverHash) }
        sub.retired = retired.isEmpty ? nil : retired
        // Built from parts so the on-screen copy (the return value) can be translated piece by piece; the log stays Russian.
        var parts = ["Найдено серверов: \(result.entries.count)", "добавлено: \(fresh.count)"]
        if !changed.isEmpty { parts.append("обновлено: \(changed.count)") }
        if !removed.isEmpty { parts.append("удалено (нет в подписке): \(removed.count)") }
        if !kept.isEmpty { parts.append("нет в подписке, но используются: \(kept.count)") }
        if dup > 0 { parts.append("уже были: \(dup)") }
        if overLimit > 0 { parts.append("не поместилось (не больше \(RoutingPlan.maxExits) серверов): \(overLimit)") }
        if skippedDeleted > 0 { parts.append("удалённых вами: \(skippedDeleted)") }
        let skipped = result.skips.isEmpty ? "" : ". Пропущено \(result.skips.count): \(result.skipSummary)"
        let summary = parts.joined(separator: ", ") + skipped
        let shown = parts.map(L).joined(separator: ", ") + L(skipped)
        let removedIDs = Set(removed.map(\.id))
        if !fresh.isEmpty || !changed.isEmpty || !removed.isEmpty {
            let names = (fresh.map(\.name) + changed.compactMap { exit($0.id)?.name }).joined(separator: ", ")
            guard update("Подписка «\(sub.title)»: " + summary + (names.isEmpty ? "" : " (" + names + ")"), plan: { p in
                for c in changed { if let i = p.exits.firstIndex(where: { $0.id == c.id }) { p.exits[i].setShare(c.link) } }
                p.exits.removeAll { removedIDs.contains($0.id) }
                p.exits += fresh
            }) else {
                // Keep the previous listing; record why for an existing subscription.
                if var cur = subscriptions.first(where: { $0.id == sub.id }) {
                    cur.lastError = lastError
                    upsert(cur)
                }
                throw PlanError(message: lastError ?? "Ошибка")
            }
            upsert(sub)
            changed.forEach { health[$0.id] = nil }
            for e in removed {
                health[e.id] = nil
                log(.neutral, "Подписка «\(sub.title)»: удалён сервер «\(e.name)»: его больше нет в подписке")
            }
            if !fresh.isEmpty || !changed.isEmpty { scheduleCheck(fresh.map(\.id) + changed.map(\.id)) }
        } else if !quiet {
            log(.neutral, "Подписка «\(sub.title)»: " + summary)
        }
        if fresh.isEmpty && changed.isEmpty && removed.isEmpty { upsert(sub) }
        if overLimit > 0 && fresh.isEmpty && changed.isEmpty { log(.blocked, "Подписка «\(sub.title)»: не поместилось серверов: \(overLimit) (в списке уже \(RoutingPlan.maxExits), это предел)") }
        return shown
    }

    private func upsert(_ s: SubscriptionInfo) {
        if let i = subscriptions.firstIndex(where: { $0.id == s.id }) { subscriptions[i] = s } else { subscriptions.append(s) }
        saveSubscriptions()
    }

    /// Same server = same address, user, keys and transport (the panel may rename it).
    static func serverKey(_ l: ShareLink) -> String { l.key }

    /// Servers the user deleted: subscription refreshes do not bring them back. Stored as hashes (keys hold the user id).
    private static let ignoredKey = "ignoredServers"
    static func serverHash(_ l: ShareLink) -> String { Subscription.sha256Hex(serverKey(l)) }
    /// Hash under the older key (no transport), as stored before it changed.
    static func legacyServerHash(_ l: ShareLink) -> String { Subscription.sha256Hex(l.legacyKey) }
    private var ignoredServers: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.ignoredKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.ignoredKey) }
    }

    static func gb(_ bytes: Int64) -> String {
        let g = Double(bytes) / 1_073_741_824
        return g >= 100 ? String(format: "%.0f ГБ", g) : g >= 1 ? String(format: "%.1f ГБ", g) : String(format: "%.0f МБ", g * 1024)
    }

    /// Rules that pointed at the removed exit are blocked, never silently sent direct.
    /// `newDefault` is used when the removed exit was the default route.
    func deleteExit(_ id: UUID, newDefault: RouteTarget = .direct) {
        guard let e = exit(id) else { return }
        // Groups lose this member; a group left with nothing goes too.
        // Proxies reached through anything removed go too: sending them direct would change what the network sees.
        var gone: Set<UUID> = [id]
        for g in plan.exits where g.isGroup && (g.group ?? []).allSatisfy({ gone.contains($0) }) { gone.insert(g.id) }
        for x in plan.exits where x.via.map(gone.contains) == true { gone.insert(x.id) }
        func dead(_ t: RouteTarget) -> Bool { if case .exit(let x) = t { return gone.contains(x) }; return false }
        let moved = plan.apps.filter { dead($0.target) }.count + plan.sites.filter { dead($0.target) }.count
        var text = "Сервер «\(e.name)» удалён"
        if gone.count > 1 { text += " вместе с зависящими от него (\(gone.count - 1): прокси через него или опустевшие авто-группы)" }
        if moved > 0 { text += ", правил переведено в «Блокировать»: \(moved)" }
        let ok = update(text, plan: { p in
            p.exits.removeAll { gone.contains($0.id) }
            for i in p.exits.indices where p.exits[i].isGroup { p.exits[i].group?.removeAll { gone.contains($0) } }
            for i in p.apps.indices where dead(p.apps[i].target) { p.apps[i].target = .block }
            for i in p.sites.indices where dead(p.sites[i].target) { p.sites[i].target = .block }
            if dead(p.defaultTarget) { p.defaultTarget = newDefault }
        }, simple: { s in
            // The simple mode falls back to its auto group.
            if case .exit(let x) = s.target, gone.contains(x) { s.target = .group }
            s.included.subtract(gone); s.excluded.subtract(gone)
        })
        if ok {
            gone.forEach { health[$0] = nil }
            if let l = e.share { ignoredServers.formUnion(l.ignoreHashes) }
        }
    }

    func checkExit(_ id: UUID) {
        guard let e = exit(id), !checking.contains(id) else { return }
        guard engineRunning else { pingExit(e); return }
        checking.insert(id)
        let api = self.api
        // By id: `exit(_:)` renames the simple mode's group for the screen, so it is not equal to the sent one.
        let port = sentPlan.exit(id).flatMap { sentPlan.probePort(for: $0) }
        Task {
            async let d = api.delayResult(tag: e.tag)
            async let p: (result: ExitProbe.Result?, error: String?) = port == nil ? (nil, nil) : ExitProbe.checkResult(port: port!)
            async let n: String? = e.isGroup ? api.current(tag: e.tag) : nil
            let (delayAnswer, probeAnswer, nowTag) = await (d, p, n)
            let delay = delayAnswer.ms, probe = probeAnswer.result
            checking.remove(id)
            // Ignore results for an exit that was removed or relinked meanwhile.
            guard let current = exit(id), current.connectionKey == e.connectionKey else { return }
            var h = health[id] ?? ExitHealth()
            let wasOK = h.delayMs != nil
            h.delayMs = delay
            h.checkedAt = Date()
            h.ip = probe?.ip
            h.country = probe?.country
            h.failures = delay == nil ? h.failures + 1 : 0
            h.pingNote = nil
            // An exit traffic goes through stopped answering: the automatic cycle looks again soon.
            if delay == nil, Self.exitsInUse(sentPlan, groupMembers: false).contains(id) {
                healthyRounds = 0
                nextUsedCheck = min(nextUsedCheck, Date().addingTimeInterval(30))
            }
            if e.isGroup {
                let member = nowTag.flatMap { t in plan.exits.first { $0.tag == t } }
                if let member, h.current != member.id, h.current != nil { log(.neutral, "Авто-группа «\(e.name)» переключилась на «\(member.name)»") }
                h.current = member?.id
            }
            health[id] = h
            // One miss can be the engine restarting or a busy check: look again soon, report from the second.
            if delay == nil && h.failures == 1 {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(5))
                    self?.checkExit(id)
                }
            }
            if delay == nil && h.failures == 2 {
                log(.blocked, "Сервер «\(e.name)» не отвечает")
                logNetworkSnapshot("сервер «\(e.name)» перестал отвечать", exit: current)
            }
            if let delay, !wasOK { log(.ok, "Сервер «\(e.name)»: \(delay) мс, IP \(probe?.ip ?? "?") \(probe?.country ?? "")") }
            if verboseLog {
                let result = delay.map { "\($0) мс" } ?? "нет ответа — \(delayAnswer.error ?? "?")"
                let ip = probe.map { "IP \($0.ip) \($0.country)" } ?? (port == nil ? "IP не проверяется" : "IP не определён — \(probeAnswer.error ?? "?")")
                let member = e.isGroup ? ", сейчас «\(h.current.flatMap { exit($0)?.name } ?? "?")»" : ""
                diag.write("CHK", "«\(e.name)» (\(exitKindLabel(current)), \(current.serverForDisplay)\(member)): \(result); \(ip); подряд без ответа: \(h.failures)")
            } else {
                trace("проверка «\(e.name)»: задержка \(delay.map { "\($0) мс" } ?? "нет ответа"), IP \(probe?.ip ?? "—") \(probe?.country ?? "")")
            }
        }
    }

    /// Every exit, on demand («Проверить все»). Spread out, so a big list does not fire every check at once.
    func checkAll() { checkSpread(sentPlan.exits.map(\.id)) }

    private func checkSpread(_ ids: [UUID]) {
        for (i, id) in ids.enumerated() {
            if i == 0 { checkExit(id); continue }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300 * i))
                self?.checkExit(id)
            }
        }
    }

    /// Each check sends a little traffic through the exit, so the automatic ones are rationed: exits in use every
    /// 30 s while one is failing or not yet confirmed, then 2 min, then 5 min while healthy; the others every 10 min.
    /// Paused on a metered network (the user can still check by hand).
    private func autoCheckIfDue() {
        guard !awaitingApply, pendingChecks.isEmpty, !meteredNetwork, !preview else { return }
        let t = Date()
        let sp = sentPlan
        let used = Self.exitsInUse(sp)
        if t >= nextUsedCheck {
            let ids = sp.exits.map(\.id).filter(used.contains)
            // Judged by the exits traffic takes: a dead member the group already switched away from is not urgent.
            let unsure = Self.exitsInUse(sp, groupMembers: false).contains { health[$0]?.delayMs == nil }
            healthyRounds = unsure ? 0 : healthyRounds + 1
            nextUsedCheck = t.addingTimeInterval(unsure ? 30 : healthyRounds <= 2 ? 120 : 300)
            checkSpread(ids)
        }
        if t >= nextIdleCheck {
            nextIdleCheck = t.addingTimeInterval(600)
            checkSpread(sp.exits.map(\.id).filter { !used.contains($0) })
        }
    }

    /// Engine (re)started or the network changed: exits in use soon, the rest a minute later.
    private func resetAutoChecks(usedIn seconds: TimeInterval, idleIn idle: TimeInterval? = nil) {
        healthyRounds = 0
        nextUsedCheck = Date().addingTimeInterval(seconds)
        if let idle { nextIdleCheck = Date().addingTimeInterval(idle) }
    }

    func setMetered(_ on: Bool) {
        guard on != meteredNetwork else { return }
        meteredNetwork = on
        trace(on ? "сеть с лимитом трафика (точка доступа или экономия данных): автоматические проверки серверов приостановлены"
                 : "сеть без лимита трафика: автоматические проверки серверов возобновлены")
        if !on { resetAutoChecks(usedIn: 5) }
    }

    /// Checks these exits once the helper has applied the revision just sent and the engine answers again
    /// (checking during the restart reports working exits as dead).
    func scheduleCheck(_ ids: [UUID]) {
        guard helperInstalled, desired.engine, !preview else { ids.forEach(checkExit); return }
        pendingChecks.formUnion(ids)
        pendingRevision = max(pendingRevision, desired.revision)
        if pendingSince == nil { pendingSince = Date() }
        flushPendingChecks()
    }

    private func flushPendingChecks() {
        guard !pendingChecks.isEmpty else { return }
        let timedOut = Date().timeIntervalSince(pendingSince ?? Date()) > 60
        if !timedOut {
            guard let s = helperStatus, s.revision >= pendingRevision else { return }
            if desired.engine {
                guard engineRunning, let answered = engineAnsweredAt, let applied = appliedAt, answered > applied else { return }
            }
        }
        let ids = pendingChecks
        pendingChecks = []
        pendingSince = nil
        ids.forEach(checkExit)
    }

    /// Where a TCP ping should go: the server itself, the members of a group, or for a proxy reached through
    /// another exit that exit's server (pinging such a proxy straight would show it to the ISP).
    private func pingTargets(_ e: ExitProfile, depth: Int = 0) -> [(id: UUID, host: String, port: Int)] {
        guard depth < 3 else { return [] }
        if let members = e.group, !members.isEmpty {
            // Hysteria2 runs over UDP: a TCP connect to it says nothing.
            return members.compactMap { m in exit(m)?.share.flatMap { $0.isUDP ? nil : (m, $0.host, $0.port) } }
        }
        if let l = e.share { return l.isUDP ? [] : [(e.id, l.host, l.port)] }
        if e.proxy != nil, let v = e.via { return exit(v).map { pingTargets($0, depth: depth + 1) } ?? [] }
        if let p = e.proxy { return [(e.id, p.host, p.port)] }
        return []
    }

    /// Engine off: time a TCP connect to the server, straight out of the network card (past other VPNs).
    private func pingExit(_ e: ExitProfile) {
        let viaName = e.proxy != nil ? e.via.flatMap { exit($0)?.name } : nil
        if e.isGroup || (e.proxy != nil && e.via != nil) {
            let targets = pingTargets(e)
            guard !targets.isEmpty else {
                pingUnavailable(e, e.isGroup ? "TCP-пинг недоступен: серверы группы работают по UDP. Задержку покажет проверка при включённом движке."
                                : "TCP-пинг недоступен: прокси за другим сервером, а тот работает по UDP. Задержку покажет проверка при включённом движке.")
                return
            }
            checking.insert(e.id)
            Task {
                var best: (UUID, Int)?
                await withTaskGroup(of: (UUID, Int?).self) { tg in
                    for t in targets { tg.addTask { (t.id, await TCPPing.measure(host: t.host, port: t.port).ms) } }
                    for await (m, ms) in tg { if let ms, ms < (best?.1 ?? .max) { best = (m, ms) } }
                }
                checking.remove(e.id)
                guard let current = exit(e.id), current.connectionKey == e.connectionKey else { return }
                var h = health[e.id] ?? ExitHealth()
                h.pingMs = best?.1; h.pingedAt = Date(); h.pingNote = nil
                if e.isGroup {
                    h.current = best?.0
                    trace("пинг авто-группы «\(e.name)»: лучший \(best.flatMap { exit($0.0)?.name } ?? "нет ответа") \(best.map { "\($0.1) мс" } ?? "")")
                } else {
                    trace("пинг «\(e.name)»: сам прокси напрямую не проверяется, задержка до «\(viaName ?? "?")»: \(best.map { "\($0.1) мс" } ?? "нет ответа")")
                }
                health[e.id] = h
            }
            return
        }
        let host: String, port: Int
        if let l = e.share {
            if l.isUDP {
                trace("пинг «\(e.name)»: \(l.protocolLine.components(separatedBy: " · ")[0]) работает по UDP, TCP-пинг к нему ничего не скажет")
                pingUnavailable(e, "TCP-пинг недоступен: сервер работает по UDP. Задержку покажет проверка при включённом движке.")
                return
            }
            host = l.host; port = l.port
        }
        else if let p = e.proxy { host = p.host; port = p.port }
        else { return }
        checking.insert(e.id)
        Task {
            let r = await TCPPing.measure(host: host, port: port)
            checking.remove(e.id)
            guard let current = exit(e.id), current.connectionKey == e.connectionKey else { return }
            var h = health[e.id] ?? ExitHealth()
            h.pingMs = r.ms
            h.pingNote = nil
            h.pingedAt = Date()
            health[e.id] = h
            trace("пинг «\(e.name)»: \(r.ms.map { "\($0) мс" } ?? "нет ответа")\(r.direct ? "" : " (через системный маршрут)")\(r.error.map { ", \($0)" } ?? "")")
        }
    }

    /// «Пинг» cannot measure this exit: say so on its card (tooltip, latency column) and in the journal.
    private func pingUnavailable(_ e: ExitProfile, _ why: String) {
        var h = health[e.id] ?? ExitHealth()
        h.pingNote = why
        health[e.id] = h
        trace("пинг «\(e.name)»: \(why)")
        log(.neutral, "Пинг «\(e.name)»: \(why)")
    }

    // MARK: Apps

    func assign(_ app: CatalogApp, to target: RouteTarget?) {
        if let target {
            update("\(app.name) → \(targetName(target))", plan: { p in
                if let i = p.apps.firstIndex(where: { $0.bundlePath == app.url.path }) { p.apps[i].target = target }
                else { p.apps.append(AppRoute(bundlePath: app.url.path, bundleID: app.bundleID, displayName: app.name, target: target)) }
            })
        } else {
            update("\(app.name): по умолчанию (\(targetName(plan.defaultTarget)))", plan: { $0.apps.removeAll { $0.bundlePath == app.url.path } })
        }
    }

    func setRoute(_ routeID: UUID, to target: RouteTarget?) {
        guard let r = plan.apps.first(where: { $0.id == routeID }) else { return }
        if let target {
            update("\(r.displayName) → \(targetName(target))", plan: { p in
                if let i = p.apps.firstIndex(where: { $0.id == routeID }) { p.apps[i].target = target }
            })
        } else {
            update("Правило для \(r.displayName) удалено", plan: { $0.apps.removeAll { $0.id == routeID } })
        }
    }

    func setDefault(_ target: RouteTarget) {
        update("Остальные приложения → \(targetName(target))", plan: { $0.defaultTarget = target })
    }

    func setDirectDNS(_ ip: String) {
        update("DNS для прямого трафика: \(ip)", plan: { $0.directDNS = ip })
    }

    // MARK: Sites

    @discardableResult
    func saveSite(_ site: SiteRoute) -> Bool {
        for d in site.domains {
            if case .failure(let p) = SiteEntry.check(d) { fail(p.message); return false }
        }
        return update("Сайты «\(site.name)» → \(targetName(site.target))", plan: { p in
            if let i = p.sites.firstIndex(where: { $0.id == site.id }) { p.sites[i] = site } else { p.sites.append(site) }
        })
    }

    func deleteSite(_ id: UUID) {
        guard let s = plan.sites.first(where: { $0.id == id }) else { return }
        update("Группа сайтов «\(s.name)» удалена", plan: { $0.sites.removeAll { $0.id == id } })
    }

    func moveSite(_ id: UUID, up: Bool) {
        update("Порядок групп сайтов изменён", plan: { p in
            guard let i = p.sites.firstIndex(where: { $0.id == id }) else { return }
            let j = up ? i - 1 : i + 1
            if p.sites.indices.contains(j) { p.sites.swapAt(i, j) }
        })
    }

    // MARK: Helper / engine status

    func refreshHelper() {
        let fm = FileManager.default
        let wasInstalled = helperInstalled
        helperInstalled = fm.fileExists(atPath: "/Library/LaunchDaemons/\(HelperPaths.helperLabel).plist")
            && fm.isWritableFile(atPath: HelperPaths.inbox)
        if helperInstalled && !wasInstalled && !preview { log(.ok, "Служба найдена"); helperFoundAt = Date() }
        if !helperInstalled { helperFoundAt = nil }
        if let data = fm.contents(atPath: HelperPaths.status) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            if let s = try? dec.decode(HelperStatus.self, from: data), s != helperStatus {
                let old = helperStatus
                helperStatus = s
                if old?.revision != s.revision { appliedAt = Date() }
                if verboseLog, !preview, let d = Self.statusDiff(old, s) { diag.write("SVC", "статус службы: \(d)") }
                if let wait = confirmWait, s.revision >= wait.revision {
                    if verboseLog, !preview {
                        diag.write("SVC", String(format: "служба применила ревизию %d за %.1f с: %@", s.revision, Date().timeIntervalSince(wait.since), s.ok ? "успешно" : "ошибка «\(s.message)»"))
                    }
                    confirmWait = nil
                }
                // The status is rewritten every ≤30 s as a heartbeat: log only what changed.
                if old == nil || old!.revision != s.revision || old!.ok != s.ok || old!.message != s.message
                    || old!.engine != s.engine || old!.killSwitch != s.killSwitch {
                    log(s.ok ? .ok : .blocked, "Служба: \(s.message)")
                    if !s.ok { lastError = s.message }
                }
            }
        }
        adoptHelperState()
        updateHeartbeat()
        // The helper missed our change (asleep, reinstalled, file lost): send again.
        if helperInstalled, (helperStatus?.revision ?? -1) < desired.revision,
           sentAt.map({ Date().timeIntervalSince($0) > 10 }) ?? true {
            send()
        }
        flushPendingChecks()
    }

    /// The helper is ahead of us (the emergency script writes a revision from the clock, or state.json was lost):
    /// take its engine and kill switch as the truth instead of sending our older wish again.
    private func adoptHelperState() {
        guard !preview, let s = helperStatus, s.revision > desired.revision else { return }
        let emergency = s.revision >= 1_000_000_000
        // What the helper enforces, not what it observes (pf is loaded whenever the engine runs; mid-restart the
        // engine looks off). Older helpers report no `requested`: fall back to the observed values.
        let wish = s.requested ?? DesiredState(engine: s.engine, killSwitch: s.killSwitch, revision: s.revision)
        let before = desired
        // Its engine and kill switch are the truth, but its plan may be one this app no longer has (settings folder
        // reset: new controller port and secret). One revision past it, so the current plan goes out with its wish.
        let resend = loadError == nil && helperInstalled
        desired = DesiredState(engine: wish.engine, killSwitch: wish.killSwitch, revision: s.revision + (resend ? 1 : 0))
        func onOff(_ b: Bool) -> String { b ? "вкл" : "выкл" }
        trace("состояние у службы новее (ревизия \(before.revision) → \(s.revision)\(s.requested == nil ? ", служба старая: взято наблюдаемое" : "")): "
              + "движок \(onOff(before.engine)) → \(onOff(wish.engine)), kill switch \(onOff(before.killSwitch)) → \(onOff(wish.killSwitch)) (\(ChangeSource.helper.rawValue))")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try writePrivate(enc.encode(desired), to: stateURL) } catch { log(.blocked, "Не удалось сохранить состояние: \(error.localizedDescription)") }
        log(.neutral, emergency ? "Защита выключена аварийным скриптом" : "Состояние взято у службы (ревизия \(s.revision))")
        guard resend else { return }
        committedSent = sentPlan
        nextSendKind = "план приложения после состояния службы (ревизия \(s.revision) → \(desired.revision))"
        send()
        nextSendKind = nil
    }

    /// Heartbeat: a helper that stopped rewriting its status is not enforcing anything.
    private func updateHeartbeat() {
        let now = Date()
        var stale = false
        let justWoke = wokeAt.map { now.timeIntervalSince($0) < 60 } ?? false
        if helperInstalled, !preview, let s = helperStatus, (s.version ?? 1) >= Self.heartbeatVersion {
            stale = !justWoke && now.timeIntervalSince(s.date) > 90
        } else if helperInstalled, !preview, helperStatus == nil, let found = helperFoundAt {
            // Installed but no readable status at all.
            stale = !justWoke && now.timeIntervalSince(found) > 30
        }
        guard stale != helperStale else { return }
        helperStale = stale
        if stale {
            log(.blocked, Self.staleText)
            if !staleNotified { staleNotified = true; notifyUser(title: L("Lanes: защита не действует"), body: L("Служба Lanes не отвечает. Трафик может идти мимо правил. Откройте Lanes, раздел «Настройки».")) }
        } else {
            staleNotified = false
            log(.ok, "Служба Lanes снова отвечает")
        }
    }

    /// Asks for permission the first time it is needed.
    private func notifyUser(title: String, body: String) {
        guard !preview, Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "lanes-\(UUID().uuidString)", content: content, trigger: nil))
        }
    }

    /// Engine on and running: the route to the internet must use our TUN. Two misses in a row (~1 min) = failed.
    private func checkTunnelRoute() async {
        guard desired.engine, helperStatus?.engine == true, engineRunning, !helperStale, !awaitingApply, !preview else {
            tunnelMisses = 0
            setTunnelBypassed(false, iface: nil)
            return
        }
        guard let iface = await Self.routeInterfaceAsync(), desired.engine else { return }
        if iface == HelperPaths.tunName {
            tunnelMisses = 0
            setTunnelBypassed(false, iface: iface)
        } else {
            tunnelMisses += 1
            trace("маршрут в интернет идёт через \(iface), а не через \(HelperPaths.tunName) (\(tunnelMisses) раз подряд)")
            if tunnelMisses >= 2 { setTunnelBypassed(true, iface: iface) }
        }
    }

    private func setTunnelBypassed(_ on: Bool, iface: String?) {
        guard on != tunnelBypassed else { return }
        tunnelBypassed = on
        if on {
            log(.blocked, "Трафик идёт мимо туннеля (через \(iface ?? "?"))")
            notifyUser(title: L("Lanes: трафик идёт мимо туннеля"), body: L("Маршрут в интернет идёт через \(iface ?? "другой интерфейс"), а не через Lanes. Выключите другие VPN."))
        } else {
            log(.ok, "Трафик снова идёт через туннель")
        }
    }

    /// Scripts ship inside the app bundle, so the command works wherever the app lives.
    private func script(_ name: String) -> String {
        (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Daemon/\(name)").path
    }
    /// Recovery scripts: the root-owned copy (works after the app is deleted, cannot be swapped by the user),
    /// the bundle copy only if that one is missing.
    private func recoveryScript(_ name: String, rootCopy: String) -> String {
        FileManager.default.fileExists(atPath: rootCopy) ? rootCopy : script(name)
    }
    var installCommand: String { "sudo " + Self.shellQuoted(script("install.sh")) }
    var emergencyCommand: String { "sudo " + Self.shellQuoted(recoveryScript("emergency-off.sh", rootCopy: HelperPaths.emergencyOff)) }
    var uninstallCommand: String { "sudo " + Self.shellQuoted(recoveryScript("uninstall.sh", rootCopy: HelperPaths.uninstall)) }
    /// Single quotes: the shell expands nothing inside them (`$`, backticks, `"` in a folder name stay literal).
    /// Installs or updates the service through the macOS password prompt, without the Terminal.
    private(set) var installingHelper = false
    func installHelperWithPrompt() {
        guard !installingHelper else { return }
        installingHelper = true
        let script = Self.shellQuoted(script("install.sh"))
        Task {
            defer { installingHelper = false }
            do {
                try await Updater.runAsAdmin(script, prompt: L("Lanes устанавливает системную службу. Введите пароль администратора."))
                log(.ok, "Служба установлена")
                refreshHelper()
            } catch Updater.UpdateError.cancelled {
            } catch {
                lastError = L("Служба не установлена") + ": " + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    static func shellQuoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func pollOnce() async {
        tick += 1
        now = Date()
        refreshHelper()
        if tick % 30 == 1 { refreshStaleSubscriptions() }
        let api = self.api
        let wasRunning = engineVersion != nil
        // Ask only when the engine should answer (or just did). With it off, the controller port is free and anything
        // could listen there: the request carries the secret, so it is not sent to whoever took the port.
        let (version, versionError): (String?, String?) = desired.engine || wasRunning ? await api.versionResult() : (nil, nil)
        // Only when the engine should answer: with it off, no answer is expected.
        if version == nil, verboseLog, desired.engine || wasRunning {
            diag.write("API", "движок не ответил на /version: \(versionError ?? "?")", coalesce: true)
        }
        // One missed answer is not a stopped engine (busy, restarting): down after 3 in a row.
        if let version {
            versionMisses = 0
            engineAnsweredAt = Date()
            if engineVersion != version { engineVersion = version }
        } else {
            versionMisses += 1
            if versionMisses >= 3 || !wasRunning { engineVersion = nil }
        }
        flushPendingChecks()
        if !headerWritten {
            headerWritten = true
            writeSessionHeader("запуск")
            logNetworkSnapshot("запуск")
        }
        if tick % 15 == 3 { diag.flush() }
        if tick % 15 == 7 { await checkTunnelRoute() }
        if let version, !wasRunning {
            log(.ok, "Движок работает (sing-box \(version))")
            resetAutoChecks(usedIn: 0, idleIn: 60)
            restartEngineLog()
        }
        if engineVersion == nil && wasRunning {
            log(desired.engine ? .blocked : .neutral, "Движок остановлен")
            engineLogTask?.cancel(); engineLogTask = nil
            // Results through the exit are stale now; TCP pings stay.
            for id in health.keys { health[id]?.delayMs = nil; health[id]?.checkedAt = nil; health[id]?.ip = nil; health[id]?.country = nil; health[id]?.failures = 0 }
            lastConnInfo = [:]
            lastEngineTotals = nil
            lastPoll = nil
        }
        guard version != nil else { recordTraffic([:], apps: [:], count: 0); downRate = 0; upRate = 0; return }
        let (snap, connError) = await api.connectionsResult()
        if let snap { absorb(snap) }
        else if verboseLog { diag.write("API", "движок не отдал список соединений: \(connError ?? "?")", coalesce: true) }
        autoCheckIfDue()
    }

    /// Copies the engine's own log (which connection went where, dial errors) into the log file.
    private func restartEngineLog() {
        engineLogTask?.cancel()
        engineLogTask = nil
        guard engineRunning, !preview else { return }
        let api = self.api
        let level = verboseLog ? "info" : "warning"
        let verbose = verboseLog
        let log = fileLog
        let diag = self.diag
        engineLogTask = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                do {
                    for try await line in api.logLines(level: level) {
                        if Task.isCancelled { break }
                        log.write("ENG \(line)")
                    }
                    if verbose, !Task.isCancelled { diag.write("API", "поток журнала движка закрылся, переподключение через 3 с", coalesce: true) }
                } catch {
                    if verbose, !Task.isCancelled { diag.write("API", "поток журнала движка оборвался: \(ClashAPI.describe(error)), переподключение через 3 с", coalesce: true) }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// Rates per exit, per app and overall from the engine's connection list.
    /// Live connections count their byte delta; new ones count everything since they opened (they opened after the last poll);
    /// connections that closed between polls left bytes we can't see per connection, so the engine's global counters give
    /// that remainder, which is shared among the closed connections by their last rate.
    private func absorb(_ snap: EngineSnapshot) {
        let now = Date()
        let dt = lastPoll.map { now.timeIntervalSince($0) } ?? 0
        lastPoll = now
        let conns = snap.connections ?? []
        var byOutbound: [String: Double] = [:]
        var byApp: [String: Double] = [:]
        var down = 0.0, up = 0.0                  // exit traffic only (direct excluded), bytes/s
        var seenUp: UInt64 = 0, seenDown: UInt64 = 0
        var info: [String: ConnSample] = [:]
        let measuring = dt > 0.5 && lastEngineTotals != nil

        let catalogPaths = catalog.map(\.url.path)
        let own = Bundle.main.bundlePath
        func appFor(_ path: String?) -> String? {
            guard let path else { return nil }
            if let r = plan.apps.first(where: { path == $0.bundlePath || path.hasPrefix($0.bundlePath + "/") }) { return r.bundlePath }
            if let c = catalogPaths.first(where: { path.hasPrefix($0 + "/") }) { return c }
            // Anything else: the app bundle it lives in, or the program file itself.
            if path.hasPrefix(own + "/") { return nil }
            let key = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path
            seenPrograms[key] = Date()
            return key
        }
        func add(tag: String, app: String?, du: UInt64, dd: UInt64) {
            let rate = Double(du &+ dd) / dt
            byOutbound[tag, default: 0] += rate
            if let app { byApp[app, default: 0] += rate }
            if tag != "direct" { up += Double(du) / dt; down += Double(dd) / dt }
        }

        for c in conns {
            let tag = c.chains.first ?? "direct"
            let app = lastConnInfo[c.id]?.app ?? appFor(c.metadata.processPath)
            var du: UInt64 = 0, dd: UInt64 = 0
            if let last = lastConnInfo[c.id] {
                du = c.upload >= last.up ? c.upload - last.up : 0
                dd = c.download >= last.down ? c.download - last.down : 0
            } else if lastPoll != nil {
                du = c.upload; dd = c.download
            }
            seenUp &+= du; seenDown &+= dd
            if measuring { add(tag: tag, app: app, du: du, dd: dd) }
            info[c.id] = ConnSample(tag: tag, app: app, up: c.upload, down: c.download, rate: dt > 0 ? Double(du &+ dd) / dt : 0)
        }

        // Tails of connections that closed since the last poll.
        if measuring, let lastTotals = lastEngineTotals {
            let totalUp = snap.uploadTotal >= lastTotals.up ? snap.uploadTotal - lastTotals.up : 0
            let totalDown = snap.downloadTotal >= lastTotals.down ? snap.downloadTotal - lastTotals.down : 0
            let restUp = totalUp > seenUp ? totalUp - seenUp : 0
            let restDown = totalDown > seenDown ? totalDown - seenDown : 0
            let closed = lastConnInfo.filter { info[$0.key] == nil }.map(\.value)
            if restUp + restDown > 0, !closed.isEmpty {
                let weights = closed.map { max($0.rate, 1) }
                let sum = weights.reduce(0, +)
                for (c, w) in zip(closed, weights) {
                    let share = w / sum
                    add(tag: c.tag, app: c.app, du: UInt64(Double(restUp) * share), dd: UInt64(Double(restDown) * share))
                }
            }
        }

        lastConnInfo = info
        lastEngineTotals = (snap.uploadTotal, snap.downloadTotal)
        if measuring { downRate = down; upRate = up }
        recordTraffic(measuring ? byOutbound : [:], apps: measuring ? byApp : [:], count: conns.count)
    }

    private func recordTraffic(_ rates: [String: Double], apps: [String: Double], count: Int) {
        traffic.append(TrafficPoint(date: Date(), rates: rates))
        let cutoff = Date().addingTimeInterval(-3600)
        if let first = traffic.firstIndex(where: { $0.date >= cutoff }), first > 0 { traffic.removeFirst(first) }
        if Date().timeIntervalSince(trafficSavedAt) >= 30 { saveTraffic() }
        appRates = apps
        liveConnections = count
    }

    func saveTraffic() {
        guard !preview, let data = try? JSONEncoder().encode(traffic) else { return }
        trafficSavedAt = Date()
        try? writePrivate(data, to: trafficURL)
    }

    /// Exit traffic only (direct excluded) unless a tag is given.
    func series(_ tag: String?, last seconds: TimeInterval) -> [Double] {
        let cutoff = Date().addingTimeInterval(-seconds)
        return traffic.filter { $0.date >= cutoff }.map { p in
            tag.map { p.rates[$0] ?? 0 } ?? p.rates.filter { $0.key != "direct" }.values.reduce(0, +)
        }
    }

    var bytesLastHour: UInt64 {
        var sum = 0.0
        for (a, b) in zip(traffic, traffic.dropFirst()) {
            sum += b.rates.filter { $0.key != "direct" }.values.reduce(0, +) * b.date.timeIntervalSince(a.date)
        }
        guard sum.isFinite, sum > 0 else { return 0 }
        return sum >= Double(UInt64.max) ? UInt64.max : UInt64(sum)
    }
}

// MARK: - Debug log (session header, network snapshots, service status)

extension AppModel {
    /// "VLESS · Reality", "SOCKS5-прокси через «NL»", "авто-группа из 3".
    static func exitKindText(_ e: ExitProfile, via: String?) -> String {
        if e.isGroup { return "авто-группа из \(e.group?.count ?? 0)" }
        if e.proxy != nil, let via { return e.protocolLine + " через «\(via)»" }
        return e.protocolLine
    }

    func exitKindLabel(_ e: ExitProfile) -> String { Self.exitKindText(e, via: e.via.flatMap { exit($0)?.name }) }

    /// Short, written even with the detailed log off: versions, helper, engine, plan counts, state.
    func writeSessionHeader(_ reason: String) {
        guard !preview else { return }
        diag.write("SYS", "==== \(reason): Lanes \(SystemInfo.appVersion), \(SystemInfo.macOS), \(SystemInfo.arch), язык: \(SystemInfo.language)")
        let helper: String
        if !helperInstalled {
            helper = "не установлена"
        } else if let s = helperStatus {
            let age = Int(Date().timeIntervalSince(s.date))
            helper = "установлена, протокол v\(s.version ?? 1) (приложение ждёт v\(HelperStatus.currentVersion)), ревизия \(s.revision) из \(desired.revision), "
                + (s.ok ? "ok" : "ошибка «\(s.message)»") + ", движок \(s.engine ? "запущен" : "остановлен"), pf \(s.killSwitch ? "загружен" : "не загружен")"
                + ", статус обновлён \(age) с назад" + (helperStale ? ", НЕ ОТВЕЧАЕТ" : "")
        } else {
            helper = "установлена, статуса нет"
        }
        let engine = engineVersion.map { "sing-box \($0), отвечает" } ?? "не отвечает"
        diag.write("SYS", "служба: \(helper); движок: \(engine)")
        var kinds: [String: Int] = [:]
        for e in plan.exits {
            if let l = e.share {
                switch l { case .vless: kinds["VLESS", default: 0] += 1; case .server(let x): kinds[x.kind.title, default: 0] += 1 }
            } else if e.proxy != nil { kinds["прокси", default: 0] += 1 }
            else if e.isGroup { kinds["авто-групп", default: 0] += 1 }
        }
        let order = ["VLESS"] + ServerLink.Kind.allCases.map(\.title) + ["прокси", "авто-групп"]
        let fromSubs = plan.exits.filter { subscription(of: $0) != nil }.count
        let target: String
        switch plan.defaultTarget { case .exit: target = "сервер"; case .direct: target = "напрямую"; case .block: target = "блокировать" }
        diag.write("SYS", "план: серверов \(plan.exits.count) (" + order.map { "\($0) \(kinds[$0] ?? 0)" }.joined(separator: ", ")
                   + "; из подписок \(fromSubs)), подписок \(subscriptions.count), приложений \(plan.apps.count), групп сайтов \(plan.sites.count), остальные приложения: \(target)")
        diag.write("SYS", "состояние: движок \(desired.engine ? "вкл" : "выкл"), kill switch \(desired.killSwitch ? "вкл" : "выкл") (желаемое, ревизия \(desired.revision)); защита: \(protection.title); подробный журнал: \(verboseLog ? "вкл" : "выкл")")
    }

    func networkChanged(_ summary: String) {
        guard !preview else { return }
        // New network, new path to the exits: look at the ones in use soon instead of waiting out a healthy back-off.
        resetAutoChecks(usedIn: 5)
        guard verboseLog else { return }
        diag.write("NET", "сеть изменилась: \(summary)")
        logNetworkSnapshot("сеть изменилась", pathKnown: true)
    }

    /// Verbose only: the network as it is now, to tell "no internet at all" from "only the exit is down".
    /// With `exit`, also a direct TCP connect to that exit's server. Exit failures in a burst share one full snapshot.
    func logNetworkSnapshot(_ reason: String, exit: ExitProfile? = nil, pathKnown: Bool = false) {
        guard verboseLog, !preview else { return }
        let now = Date()
        let full = exit == nil || lastNetSnapshot.map { now.timeIntervalSince($0) > 20 } ?? true
        if full { lastNetSnapshot = now }
        let diag = self.diag
        let tun = HelperPaths.tunName
        let api: ClashAPI? = engineRunning ? self.api : nil
        var exitTargets: [(name: String, host: String, port: Int)] = []
        var exitNote: String?
        if let exit {
            exitTargets = pingTargets(exit).map { (self.exit($0.id)?.name ?? exit.name, $0.host, $0.port) }
            if exitTargets.isEmpty {
                exitNote = exit.share?.isUDP == true ? "Сервер работает по UDP, TCP-проверка к нему ничего не скажет"
                    : "TCP-проверять некого (UDP-серверы или прокси за другим сервером)"
            }
        }
        let exitName = exit?.name
        // While pf is loaded the kill switch drops this app's own direct connections, so direct probes would only ever time out.
        let pfLoaded = helperStatus?.killSwitch == true
        let pfNote = "не проверялось: kill switch закрывает прямые подключения приложений, смотрите строку «движок, выход direct»"
        Task.detached(priority: .utility) {
            var lines: [String] = ["снимок сети: \(reason)"]
            if full {
                async let pathAnswer: NWPath? = pathKnown ? nil : NetworkDiag.currentPath()
                async let probes = withTaskGroup(of: (Int, String).self) { g -> [String] in
                    for (i, t) in (pfLoaded ? [(String, Int)]() : [("1.1.1.1", 443), ("8.8.8.8", 443), ("ya.ru", 443)]).enumerated() {
                        g.addTask { (i, await NetworkDiag.tcpLine(host: t.0, port: t.1)) }
                    }
                    var out: [(Int, String)] = []
                    for await r in g { out.append(r) }
                    return out.sorted { $0.0 < $1.0 }.map(\.1)
                }
                async let direct: (ms: Int?, error: String?)? = api == nil ? nil : api!.delayResult(tag: "direct")
                let physical = await TCPPing.physicalInterface()?.name
                let route = AppModel.routeInterface()
                let primary = NetworkDiag.primaryInterface()
                let ifs = NetworkDiag.interfaces()
                let dns = NetworkDiag.dnsServers()
                if let p = await pathAnswer { lines.append("путь: " + NetworkDiag.describe(p)) }
                let utuns = ifs.filter { $0.key.hasPrefix("utun") && $0.value.up }.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                    .map { $0.key + ($0.key == tun ? " (Lanes)" : "") + ($0.value.v4 ? " (IPv4)" : "") }
                let otherVPN = ifs.contains { $0.key.hasPrefix("utun") && $0.key != tun && $0.value.up && $0.value.v4 }
                    || (route.map { $0.hasPrefix("utun") && $0 != tun } ?? false)
                lines.append("основной интерфейс: \(primary ?? "нет"); маршрут к 1.1.1.1: \(route ?? "нет"); Wi-Fi/провод для проверок: \(physical ?? "нет")")
                lines.append("utun подняты: \(utuns.isEmpty ? "нет" : utuns.joined(separator: ", ")); другой VPN: \(otherVPN ? "похоже, да" : "нет")")
                lines.append("DNS системы: \(dns.isEmpty ? "не заданы" : dns.joined(separator: ", "))")
                let probeLines = await probes
                lines.append("интернет напрямую, мимо VPN: " + (pfLoaded ? pfNote : probeLines.joined(separator: ", ")))
                if let d = await direct {
                    lines.append("движок, выход direct: " + (d.ms.map { "\($0) мс" } ?? "нет ответа — \(d.error ?? "?")"))
                } else {
                    lines.append("движок, выход direct: не проверялся (движок не отвечает)")
                }
            }
            if let exitName {
                if let exitNote { lines.append("сервер «\(exitName)»: \(exitNote)") }
                for t in exitTargets {
                    let r = pfLoaded ? pfNote : await NetworkDiag.tcpLine(host: t.host, port: t.port)
                    lines.append("сервер «\(t.name)» напрямую, мимо VPN: \(r)")
                }
            }
            for l in lines { diag.write("NET", l) }
        }
    }

    /// What changed in status.json, ignoring the heartbeat date; nil when nothing meaningful did.
    static func statusDiff(_ old: HelperStatus?, _ s: HelperStatus) -> String? {
        func yn(_ b: Bool) -> String { b ? "да" : "нет" }
        func req(_ r: DesiredState?) -> String { r.map { "движок \(yn($0.engine)), kill switch \(yn($0.killSwitch)), ревизия \($0.revision)" } ?? "нет" }
        guard let o = old else {
            return "первый: ревизия \(s.revision), ok \(yn(s.ok)), движок \(yn(s.engine)), pf \(yn(s.killSwitch)), протокол v\(s.version ?? 1), запрошено: \(req(s.requested)), «\(s.message)»"
        }
        var d: [String] = []
        if o.revision != s.revision { d.append("ревизия \(o.revision) → \(s.revision)") }
        if o.ok != s.ok { d.append("ok \(yn(o.ok)) → \(yn(s.ok))") }
        if o.engine != s.engine { d.append("движок \(yn(o.engine)) → \(yn(s.engine))") }
        if o.killSwitch != s.killSwitch { d.append("pf \(yn(o.killSwitch)) → \(yn(s.killSwitch))") }
        if o.version != s.version { d.append("протокол v\(o.version ?? 1) → v\(s.version ?? 1)") }
        if o.requested != s.requested { d.append("запрошено: \(req(o.requested)) → \(req(s.requested))") }
        if o.message != s.message { d.append("сообщение «\(s.message)»") }
        return d.isEmpty ? nil : d.joined(separator: "; ")
    }
}

// MARK: - Simple and advanced modes

/// «Обычный»: one VPN for all traffic, whitelists, an auto group. «Продвинутый»: the full app (rules per app and site).
/// Both keep the same stored plan; only what is sent to the helper differs (`AppModel.sentPlan`).
enum AppMode: String, CaseIterable {
    case simple, advanced
    static let key = "appMode"
}

/// Where the simple mode sends everything: one exit, or its own auto group.
enum SimpleTarget: Codable, Hashable {
    case group
    case exit(UUID)
}

/// The simple mode's settings (simple.json). Group membership is stored as changes to the default rule
/// (every server except whitelist servers), so servers added later follow that rule.
struct SimpleSettings: Codable, Equatable {
    var target: SimpleTarget = .group
    var whitelistOn = true
    /// Servers the user put into the group although the default rule leaves them out.
    var included: Set<UUID> = []
    /// Servers the user took out of the group although the default rule puts them in.
    var excluded: Set<UUID> = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        target = (try? c.decodeIfPresent(SimpleTarget.self, forKey: .target)) ?? .group
        whitelistOn = try c.decodeIfPresent(Bool.self, forKey: .whitelistOn) ?? true
        included = try c.decodeIfPresent(Set<UUID>.self, forKey: .included) ?? []
        excluded = try c.decodeIfPresent(Set<UUID>.self, forKey: .excluded) ?? []
    }
}

/// The plan the helper runs in the simple mode, built from the stored plan without changing it.
enum SimpleMode {
    /// The simple mode's auto group, added to the sent plan only (never stored).
    static let groupID = UUID(uuidString: "51A3D1E0-6A0E-4C1A-9F7E-00000000A770")!
    /// The whitelist site group of the sent plan. Fixed, so the same settings always give the same plan.
    static let whitelistSiteID = UUID(uuidString: "51A3D1E0-6A0E-4C1A-9F7E-0000000057E5")!
    /// The internal name the helper gets; screens show `L(groupName)`.
    static let groupName = "Группа"
    /// Lanes' own app rule when nothing else can carry traffic. Fixed, so the same settings always give the same plan.
    static let lanesAppID = UUID(uuidString: "51A3D1E0-6A0E-4C1A-9F7E-0000000A1A9E")!

    /// Same exits (plus the auto group when it is the target), no app rules, the whitelist sent direct when on,
    /// everything else to the target. No server for the group: the first proxy. No usable target at all: blocked,
    /// never the home IP, except Lanes itself, which goes direct so it can still load and refresh subscriptions.
    static func effective(_ stored: RoutingPlan, target: SimpleTarget, whitelistOn: Bool, members: [UUID]) -> RoutingPlan {
        var p = stored
        p.apps = []
        p.sites = whitelistOn
            ? [SiteRoute(id: whitelistSiteID, name: RussianWhitelist.groupName, domains: RussianWhitelist.domains, target: .direct)]
            : []
        var route = RouteTarget.block
        if case .exit(let id) = target, stored.exit(id) != nil {
            route = .exit(id)
        } else if !members.isEmpty {
            p.exits.append(ExitProfile(id: groupID, name: groupName, code: "", group: members))
            route = .exit(groupID)
        } else if let proxy = stored.exits.first(where: { $0.proxy != nil }) {
            route = .exit(proxy.id)
        }
        p.defaultTarget = route
        if route == .block, let me = stored.probeClientPath, !me.isEmpty {
            p.apps = [AppRoute(id: lanesAppID, bundlePath: me, bundleID: Bundle.main.bundleIdentifier ?? "app.lanes",
                               displayName: "Lanes", target: .direct)]
        }
        // Over the exit limit with the group added: leave out, from the end, exits nothing here goes through.
        if p.exits.count > RoutingPlan.maxExits {
            var keep = Set<UUID>()
            func need(_ id: UUID) {
                guard keep.insert(id).inserted, let e = p.exit(id) else { return }
                e.group?.forEach(need)
                if let v = e.via { need(v) }
            }
            if case .exit(let id) = route { need(id) }
            var i = p.exits.count - 1
            while p.exits.count > RoutingPlan.maxExits, i >= 0 {
                let id = p.exits[i].id
                if !keep.contains(id), !p.exits.contains(where: { $0.via == id || ($0.group ?? []).contains(id) }) { p.exits.remove(at: i) }
                i -= 1
            }
        }
        // Still over (every server is in the group, the group makes one more): the group leaves out its last
        // servers instead of the whole plan failing in the engine.
        if p.exits.count > RoutingPlan.maxExits, let g = p.exits.firstIndex(where: { $0.id == groupID }) {
            var members = p.exits[g].group ?? []
            while p.exits.count > RoutingPlan.maxExits, members.count > 1 {
                let id = members.removeLast()
                p.exits[g].group = members
                if !p.exits.contains(where: { $0.via == id || ($0.group ?? []).contains(id) }) { p.exits.removeAll { $0.id == id } }
            }
        }
        return p
    }

    /// Servers of «белые списки» subscriptions work only inside Russian mobile networks.
    static func looksWhitelist(_ text: String) -> Bool {
        let t = text.lowercased().replacingOccurrences(of: "ё", with: "е")
        return t.range(of: #"бел[а-я]*[\s\-_]*спис"#, options: .regularExpression) != nil
            || t.range(of: #"white[\s\-_]*list"#, options: .regularExpression) != nil
    }
}

extension AppModel {
    /// The plan as the helper gets it (the stored plan in the advanced mode or before a mode is chosen).
    var sentPlan: RoutingPlan { effectivePlan(plan, simple: simple, mode: appMode) }

    func effectivePlan(_ p: RoutingPlan, simple s: SimpleSettings, mode: AppMode?) -> RoutingPlan {
        guard mode == .simple else { return p }
        return SimpleMode.effective(p, target: s.target, whitelistOn: s.whitelistOn, members: groupMembers(in: p, s))
    }

    var isSimple: Bool { appMode == .simple }
    var whitelistOn: Bool { simple.whitelistOn }

    /// The simple mode's choice, with a removed exit read as the group.
    var simpleTarget: SimpleTarget {
        if case .exit(let id) = simple.target, plan.exit(id) != nil { return simple.target }
        return .group
    }

    /// Where traffic without a rule goes in the running mode (the menu bar's main exit).
    var effectiveDefaultTarget: RouteTarget { sentPlan.defaultTarget }

    /// Servers of the simple mode's auto group, in plan order.
    var simpleGroupMembers: Set<UUID> { Set(groupMembers(in: plan, simple)) }

    /// The simple mode's auto group as it would run (nil without members). Health is kept under `SimpleMode.groupID`.
    var simpleGroupExit: ExitProfile? {
        let m = groupMembers(in: plan, simple)
        return m.isEmpty ? nil : ExitProfile(id: SimpleMode.groupID, name: L(SimpleMode.groupName), code: "", group: m)
    }

    /// A server of a whitelist subscription (by the subscription's or the server's own name).
    func isWhitelistServer(_ e: ExitProfile) -> Bool {
        SimpleMode.looksWhitelist(e.name) || subscription(of: e).map { SimpleMode.looksWhitelist($0.title) } == true
    }

    private func groupMembers(in p: RoutingPlan, _ s: SimpleSettings) -> [UUID] {
        p.exits.filter { e in
            e.isServer && (s.included.contains(e.id) || (!s.excluded.contains(e.id) && !isWhitelistServer(e)))
        }.map(\.id)
    }

    /// Switches the mode. The stored plan stays as it is; the helper gets the other mode's plan.
    @discardableResult
    func setAppMode(_ m: AppMode) -> Bool {
        guard m != appMode else { return true }
        trace("режим: \(m == .simple ? "обычный" : "продвинутый")")
        if loadError != nil {
            // Nothing is sent while the settings failed to load; still let the user leave the chooser.
            if !preview { UserDefaults.standard.set(m.rawValue, forKey: AppMode.key) }
            appMode = m
            return true
        }
        let ok = update(m == .simple ? "Включён обычный режим" : "Включён продвинутый режим", mode: m)
        if ok, m == .simple { scheduleCheck([SimpleMode.groupID]) }
        return ok
    }

    func setSimpleTarget(_ t: SimpleTarget) {
        guard t != simpleTarget || t != simple.target else { return }
        let name: String
        switch t {
        case .group: name = L(SimpleMode.groupName)
        case .exit(let id): name = exit(id)?.name ?? "?"
        }
        update("Весь трафик → \(name)", simple: { $0.target = t })
    }

    func setWhitelist(_ on: Bool) {
        guard on != simple.whitelistOn else { return }
        update(on ? "Белые списки включены" : "Белые списки выключены", simple: { $0.whitelistOn = on })
    }

    /// Stores the choice as changes to the default rule.
    func setSimpleGroupMembers(_ ids: Set<UUID>) {
        var inc = Set<UUID>(), exc = Set<UUID>()
        for e in plan.exits where e.isServer {
            let byDefault = !isWhitelistServer(e)
            if ids.contains(e.id) && !byDefault { inc.insert(e.id) }
            if !ids.contains(e.id) && byDefault { exc.insert(e.id) }
        }
        guard inc != simple.included || exc != simple.excluded else { return }
        let names = plan.exits.filter { ids.contains($0.id) }.map(\.name).joined(separator: ", ")
        guard update("Группа обычного режима: \(names)", simple: { $0.included = inc; $0.excluded = exc }) else { return }
        health[SimpleMode.groupID] = nil
        if isSimple { scheduleCheck([SimpleMode.groupID]) }
    }

    /// How a site group's icon may be fetched: the way its own traffic goes. Through an exit only via that exit's
    /// loopback probe port while the engine runs (never from the home IP); direct groups directly; blocked ones not at all.
    func iconRoute(for site: SiteRoute) -> SiteIconRoute {
        let sp = sentPlan
        // A saved group routes as sent; an unsaved one (editor) by its own pick; the simple mode sends it with the rest.
        let target = sp.sites.first { $0.id == site.id }?.target ?? (isSimple ? sp.defaultTarget : site.target)
        switch target {
        case .direct: return .direct
        case .block: return .none
        case .exit(let id):
            // Not `awaitingApply`: it reads the poll clock and would redraw every icon every poll.
            guard engineRunning, (helperStatus?.revision ?? -1) >= desired.revision,
                  let e = sp.exit(id), let port = sp.probePort(for: e) else { return .none }
            return .socks(port)
        }
    }

    /// The effective plan changed without `update` (a subscription got its name): hand the new one to the helper.
    func resyncEffectivePlan() {
        guard let committed = committedSent, loadError == nil, appMode == .simple, sentPlan != committed else { return }
        update("Обычный режим: состав группы обновлён")
    }
}
