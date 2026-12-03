import SwiftUI
import AppKit
import CryptoKit
@preconcurrency import UserNotifications

struct LogEvent: Identifiable {
    let id = UUID()
    var date = Date()
    var tone: Tone
    var text: String
}

struct TrafficPoint: Identifiable {
    let id = UUID()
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

    /// One missed check is a warning (the engine may be busy or restarting); red from the second in a row.
    var tone: Tone {
        if checkedAt != nil { return delayMs != nil ? .ok : (failures >= 2 ? .blocked : .checking) }
        if pingedAt != nil { return pingMs != nil ? .ok : .blocked }
        return .neutral
    }
    var label: String {
        if checkedAt != nil { return delayMs.map { "\($0) мс" } ?? (failures >= 2 ? "не отвечает" : "нет ответа, проверю ещё раз") }
        if pingedAt != nil { return pingMs.map { "пинг \($0) мс" } ?? "не отвечает" }
        return "не проверен"
    }
    /// What goes in the "Задержка" column.
    var latencyText: String {
        if let d = delayMs { return "\(d) мс" }
        if let p = pingMs { return "\(p) мс (пинг)" }
        return "—"
    }
}

enum Section: String, CaseIterable, Identifiable {
    case overview, apps, sites, exits, log, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return "Обзор"
        case .apps: return "Приложения"
        case .sites: return "Сайты"
        case .exits: return "Выходы"
        case .log: return "Журнал"
        case .system: return "Система"
        }
    }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .apps: return "app.badge"
        case .sites: return "globe"
        case .exits: return "server.rack"
        case .log: return "list.bullet.rectangle"
        case .system: return "gearshape"
        }
    }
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
        case .noHelper: return "Установите службу на вкладке «Система»"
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
    /// Last refresh attempt and failures in a row: a failing subscription is retried with back-off.
    var lastAttempt: Date?
    var failStreak: Int?

    var used: Int64? {
        let u = Subscription.usedBytes(upload: upload, download: download)
        return u > 0 || total != nil ? u : nil
    }
    /// When the next automatic refresh is due: hourly, or 5/15/30/60 min after failures.
    var nextRefresh: Date {
        if let n = failStreak, n > 0 {
            let waits: [TimeInterval] = [300, 900, 1800, 3600]
            return (lastAttempt ?? .distantPast).addingTimeInterval(waits[min(n, waits.count) - 1])
        }
        return (updatedAt ?? .distantPast).addingTimeInterval(3600)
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
        lastAttempt = try c.decodeIfPresent(Date.self, forKey: .lastAttempt)
        failStreak = try c.decodeIfPresent(Int.self, forKey: .failStreak)
    }
}

struct PlanError: Error, LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var section: Section = .overview {
        didSet { if section != oldValue { trace("открыта вкладка «\(section.title)»") } }
    }
    /// Writes engine routing decisions to the log file too (for testing).
    @Published var verboseLog: Bool = UserDefaults.standard.object(forKey: "verboseLog") as? Bool ?? false {
        didSet { UserDefaults.standard.set(verboseLog, forKey: "verboseLog"); trace("подробный журнал: \(verboseLog ? "вкл" : "выкл")"); restartEngineLog() }
    }
    // Display-only settings for exit cards (never sent to the helper).
    @Published var exitOrder: [UUID] = (UserDefaults.standard.stringArray(forKey: "exitOrder") ?? []).compactMap(UUID.init) {
        didSet { UserDefaults.standard.set(exitOrder.map(\.uuidString), forKey: "exitOrder") }
    }
    @Published var pinnedExits: Set<UUID> = Set((UserDefaults.standard.stringArray(forKey: "pinnedExits") ?? []).compactMap(UUID.init)) {
        didSet { UserDefaults.standard.set(pinnedExits.map(\.uuidString), forKey: "pinnedExits") }
    }
    @Published var exitIcons: [UUID: String] = Dictionary(
        ((UserDefaults.standard.dictionary(forKey: "exitIcons") as? [String: String]) ?? [:]).compactMap { k, v in UUID(uuidString: k).map { ($0, v) } },
        uniquingKeysWith: { a, _ in a }) {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: exitIcons.map { ($0.key.uuidString, $0.value) }), forKey: "exitIcons") }
    }
    @Published private(set) var plan = RoutingPlan()
    @Published private(set) var desired = DesiredState()
    @Published var catalog: [CatalogApp] = []
    @Published var helperInstalled = false
    @Published var helperStatus: HelperStatus?
    @Published var engineVersion: String?
    @Published var health: [UUID: ExitHealth] = [:]
    @Published var traffic: [TrafficPoint] = []
    @Published var liveConnections = 0
    @Published var appRates: [String: Double] = [:]
    /// Through exits (direct excluded), bytes per second: what comes in and what goes out.
    @Published var downRate: Double = 0
    @Published var upRate: Double = 0
    private var lastUpDown: [String: (up: UInt64, down: UInt64)] = [:]
    @Published var events: [LogEvent] = []
    @Published private(set) var subscriptions: [SubscriptionInfo] = []
    @Published private(set) var refreshingSubs = Set<UUID>()
    @Published var lastError: String?
    /// Settings on disk could not be read; saving and sending are blocked so nothing gets overwritten.
    @Published var loadError: String?
    /// subscriptions.json could not be read; it is not overwritten.
    @Published var subsLoadError: String?
    /// The helper stopped rewriting its status (it does every ≤30 s): nothing enforces the rules.
    @Published private(set) var helperStale = false
    /// Engine on, but the internet route does not go through our TUN.
    @Published private(set) var tunnelBypassed = false

    private let preview: Bool
    private var pollTask: Task<Void, Never>?
    private var tick = 0
    private var lastConn: [String: UInt64] = [:]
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
    @Published private(set) var checking = Set<UUID>()
    private var engineLogTask: Task<Void, Never>?
    private let fileLog = FileLog(dir: AppModel.supportDir.appendingPathComponent("logs", isDirectory: true))
    var logFilePath: String { fileLog.url.path }

    static let supportDir: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Lanes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir
    }()
    private var planURL: URL { Self.supportDir.appendingPathComponent("plan.json") }
    private var stateURL: URL { Self.supportDir.appendingPathComponent("state.json") }
    private var subsURL: URL { Self.supportDir.appendingPathComponent("subscriptions.json") }

    init(preview: Bool = false) {
        self.preview = preview
        guard !preview else { return }
        load()
        catalog = AppCatalog.scan()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.wokeAt = Date() }
        }
        refreshHelper()
        log(.neutral, "Lanes запущен (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"), выходов: \(plan.exits.count), приложений: \(plan.apps.count), групп сайтов: \(plan.sites.count))")
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollOnce()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// For previews and screenshots only.
    func setPreview(plan: RoutingPlan, desired: DesiredState) { self.plan = plan; self.desired = desired }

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
            // The helper just restarted the engine for a new revision: give it a moment.
            if inApplyGrace { return .applying }
            return .failed("Движок не отвечает")
        }
        return desired.killSwitch ? .blockedByKillSwitch : .off
    }
    var protectionOK: Bool { protection == .working }
    static let staleText = "Служба Lanes не отвечает — защита не действует"
    private var inApplyGrace: Bool { appliedAt.map { Date().timeIntervalSince($0) < 10 } ?? false }
    /// The new revision is sent but not yet applied, or the engine is restarting for it.
    private var awaitingApply: Bool { (helperStatus?.revision ?? -1) < desired.revision || inApplyGrace }
    /// Installed helper is another version than this app expects (older helpers report none: 1).
    var helperOutdated: Bool { helperInstalled && helperStatus != nil && (helperStatus?.version ?? 1) != HelperStatus.currentVersion }
    var helperOutdatedText: String {
        "Служба другой версии, чем приложение. Выполните команду установки ещё раз, чтобы обновить её; настройки сохранятся."
    }

    var componentFlags: [(String, Bool)] {
        [("Служба", helperInstalled && !helperStale),
         ("Движок", engineRunning),
         ("pf", helperStatus?.killSwitch == true),
         ("Выходы", !plan.exits.isEmpty && plan.exits.allSatisfy { health[$0.id]?.tone == .ok })]
    }

    func exit(_ id: UUID) -> ExitProfile? { plan.exit(id) }

    func targetName(_ t: RouteTarget) -> String {
        switch t {
        case .direct: return "Напрямую"
        case .block: return "Блокировать"
        case .exit(let id): return exit(id)?.name ?? "Удалённый выход"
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
            } catch {
                let backup = planURL.deletingLastPathComponent().appendingPathComponent("plan.bad-\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: planURL, to: backup)
                loadError = "Не удалось прочитать настройки (копия: \(backup.lastPathComponent)). Изменения не сохраняются, чтобы ничего не потерять."
                log(.blocked, loadError!)
            }
        }
        if let data = try? Data(contentsOf: stateURL), let s = try? JSONDecoder().decode(DesiredState.self, from: data) { desired = s }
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
                log(.blocked, "В сохранённых настройках ошибка, служба их не примет: \((error as? LocalizedError)?.errorDescription ?? "\(error)"). Исправьте или удалите этот выход/группу; выключить защиту можно и так.")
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
    @discardableResult
    func update(_ reason: String, plan change: ((inout RoutingPlan) -> Void)? = nil, state stateChange: ((inout DesiredState) -> Void)? = nil) -> Bool {
        if let loadError { fail(loadError); return false }
        var newPlan = plan
        change?(&newPlan)
        newPlan.probeClientPath = Bundle.main.bundlePath
        // State-only changes (on/off, kill switch) skip plan checks: an old plan that no longer validates
        // must never stop the user from turning protection off.
        let planChanged = newPlan != plan
        if planChanged {
            if helperInstalled, (helperStatus?.version ?? 1) < 3, newPlan.exits.contains(where: { $0.proxy != nil || $0.isGroup }) {
                fail("Для прокси и авто-групп нужна новая версия службы. Выполните ещё раз команду установки со вкладки «Система» (её можно скопировать там же), потом повторите.")
                return false
            }
            do { _ = try SingBoxConfig.build(newPlan) } catch {
                fail((error as? LocalizedError)?.errorDescription ?? "\(error)")
                return false
            }
        }
        var newState = desired
        stateChange?(&newState)
        newState.revision += 1
        // The helper truncates past its limits and ignores requests over 1 MB: refuse instead of sending.
        if planChanged, let why = requestProblem(state: newState, plan: newPlan) {
            fail(why)
            return false
        }
        if !preview {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try writePrivate(enc.encode(newPlan), to: planURL)
                try writePrivate(enc.encode(newState), to: stateURL)
            } catch {
                fail("Не удалось сохранить настройки: \(error.localizedDescription)")
                return false
            }
        }
        plan = newPlan
        desired = newState
        lastError = nil
        log(.ok, reason)
        send()
        return true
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
            let data = try encodeRequest(state: desired, plan: plan)
            if let why = HelperLimits.violation(requestBytes: data.count) { fail(why); return }
            try writePrivate(data, to: URL(fileURLWithPath: HelperPaths.request))
            sentAt = Date()
        } catch { fail("Служба не принимает настройки: \(error.localizedDescription)") }
    }

    func setEngine(_ on: Bool) {
        engineIntent += 1
        let token = engineIntent
        // A click while "on" is still being checked cancels it (the button still shows "off" meanwhile).
        if enginePendingOn {
            enginePendingOn = false
            trace("включение движка отменено повторным нажатием")
            return
        }
        guard desired.engine != on else { return }
        guard on else { update("Движок выключается", state: { $0.engine = false }); return }
        enginePendingOn = true
        Task {
            let other = await Self.routeInterfaceAsync()
            guard token == engineIntent, enginePendingOn else { return }
            enginePendingOn = false
            guard !desired.engine else { return }
            if let other, other.hasPrefix("utun"), other != plan.tunName {
                fail("Сейчас работает другой VPN (интерфейс \(other), скорее всего Happ). Выключите его и включите Lanes снова: два VPN сразу ломают друг другу соединение.")
                return
            }
            update("Движок включается", state: { $0.engine = true })
        }
    }

    func setKillSwitch(_ on: Bool) {
        guard desired.killSwitch != on else { return }
        update(on ? "Kill switch включается" : "Kill switch снимается", state: { $0.killSwitch = on })
    }

    // MARK: Exits

    func addExit(link raw: String, name: String, code: String) throws {
        let link = try VLESSLink.parse(raw)
        if let same = plan.exits.first(where: { $0.link.map(Self.serverKey) == Self.serverKey(link) }) {
            throw PlanError(message: "Этот сервер уже есть в списке: «\(same.name)»")
        }
        guard plan.exits.count < RoutingPlan.maxExits else { throw PlanError(message: "Не больше \(RoutingPlan.maxExits) выходов") }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? link.name : name.trimmingCharacters(in: .whitespaces)
        let exit = ExitProfile(name: String(finalName.prefix(60)), code: Subscription.validCode(code, name: finalName), link: link)
        guard update("Добавлен выход «\(exit.name)»", plan: { $0.exits.append(exit) }) else { throw PlanError(message: lastError ?? "Ошибка") }
        // Added by hand again: subscription refreshes may bring it back from now on.
        var ignored = ignoredServers
        ignored.remove(Self.serverHash(link)); ignored.remove(Self.legacyServerHash(link))
        ignoredServers = ignored
        scheduleCheck([exit.id])
    }

    func addProxyExit(_ proxy: ProxyServer, name: String, code: String, via: UUID?) throws {
        guard plan.exits.count < RoutingPlan.maxExits else { throw PlanError(message: "Не больше \(RoutingPlan.maxExits) выходов") }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? proxy.host : name.trimmingCharacters(in: .whitespaces)
        let exit = ExitProfile(name: String(finalName.prefix(60)), code: Subscription.validCode(code, name: finalName), proxy: proxy, via: via)
        let how = via.flatMap { self.exit($0)?.name }.map { " через «\($0)»" } ?? " напрямую"
        guard update("Добавлен прокси «\(exit.name)» (\(proxy.kind == .http ? "HTTP" : "SOCKS5"), \(proxy.username == nil ? "без логина" : "с логином"))\(how)",
                     plan: { $0.exits.append(exit) }) else { throw PlanError(message: lastError ?? "Ошибка") }
        scheduleCheck([exit.id])
    }

    func addGroupExit(name: String, code: String, members: [UUID]) throws {
        guard plan.exits.count < RoutingPlan.maxExits else { throw PlanError(message: "Не больше \(RoutingPlan.maxExits) выходов") }
        guard members.count >= 2 else { throw PlanError(message: "Выберите хотя бы два сервера: иначе переключаться не на что") }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Авто" : name.trimmingCharacters(in: .whitespaces)
        let rawCode = code.trimmingCharacters(in: .whitespaces).isEmpty ? "au" : code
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

    /// `link`: new vless:// link, empty keeps the old one. `proxy`: new proxy settings for a proxy exit.
    func updateExit(_ id: UUID, name: String, code: String, link raw: String?, proxy: ProxyServer? = nil, via: UUID? = nil) throws {
        guard let old = exit(id) else { return }
        let newLink = try raw.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : try VLESSLink.parse($0) }
        let ok = update("Выход «\(name)» изменён", plan: { p in
            guard let i = p.exits.firstIndex(where: { $0.id == id }) else { return }
            if let newLink { p.exits[i].link = newLink; p.exits[i].proxy = nil; p.exits[i].via = nil }
            if let proxy { p.exits[i].proxy = proxy; p.exits[i].link = nil; p.exits[i].via = via }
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

    /// The subscription whose last listing contains this exit's server, if any.
    func subscription(of exit: ExitProfile) -> SubscriptionInfo? {
        guard let l = exit.link else { return nil }
        let h = Self.serverHash(l), old = Self.legacyServerHash(l)
        return subscriptions.first { $0.servers?.contains(h) == true || $0.servers?.contains(old) == true }
    }

    func deleteSubscription(_ id: UUID) {
        guard let s = subscriptions.first(where: { $0.id == id }) else { return }
        subscriptions.removeAll { $0.id == id }
        saveSubscriptions()
        log(.neutral, "Подписка «\(s.title)» убрана (серверы остались в списке выходов)")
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
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else {
            throw PlanError(message: "Это не адрес подписки: он должен начинаться с https://")
        }
        let existed = subscriptions.first { $0.url == urlString }
        var sub = existed ?? SubscriptionInfo(url: urlString, title: url.host ?? "Подписка", sameAsHapp: sameAsHapp)
        sub.sameAsHapp = sameAsHapp
        refreshingSubs.insert(sub.id)
        defer { refreshingSubs.remove(sub.id) }
        trace("загрузка подписки с \(url.host ?? "?"), идентификатор устройства: \(sameAsHapp ? "как у Happ" : "свой")")
        let result: Subscription.Result
        let meta: SubscriptionFetcher.Meta
        do { (result, meta) = try await SubscriptionFetcher.fetch(url, sameAsHapp: sameAsHapp) } catch {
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
        sub.upload = meta.upload; sub.download = meta.download; sub.total = meta.total; sub.expire = meta.expire
        sub.updatedAt = Date()
        sub.lastAttempt = Date()
        trace("подписка «\(sub.title)»: использовано \(sub.used.map(Self.gb) ?? "?") из \(sub.total.map(Self.gb) ?? "?"), до \(sub.expire.map { $0.formatted(date: .numeric, time: .omitted) } ?? "?")")

        for s in result.skipped { trace("подписка: пропущен \(s)") }
        guard !result.links.isEmpty else {
            // Keep the last listing: an empty answer must not orphan the exits shown under this subscription.
            let why = result.problem ?? ("В подписке нет серверов VLESS, которые умеет Lanes." + (result.skipped.first.map { " Например: \($0)" } ?? ""))
            sub.lastError = why
            sub.failStreak = (sub.failStreak ?? 0) + 1
            if existed != nil { upsert(sub) }
            if !quiet || sub.failStreak == 1 { log(quiet ? .neutral : .blocked, "Подписка «\(sub.title)»: \(why)") }
            throw PlanError(message: why)
        }
        sub.lastError = nil
        sub.failStreak = nil
        // Saved only once the exits are in the plan (below), so a refused update leaves the old listing.
        sub.servers = result.links.map(Self.serverHash)
        // Hashes of exits that belong to other subscriptions: never taken over by this one.
        let others = subscriptions.filter { $0.id != sub.id }.reduce(into: Set<String>()) { $0.formUnion($1.servers ?? []) }

        let key = Self.serverKey
        let existing = Set(plan.exits.compactMap { $0.link.map(key) })
        let listed = Set(result.links.map(key))
        let ignored = ignoredServers
        func isIgnored(_ l: VLESSLink) -> Bool { ignored.contains(Self.serverHash(l)) || ignored.contains(Self.legacyServerHash(l)) }
        // Exits of this subscription whose server is no longer listed as is: candidates for an in-place update.
        // A new subscription has none (it must not take over manual exits or another account's). Only an existing one
        // saved before listings were kept (servers == nil) falls back to any exit no other subscription owns.
        let oldServers = existed?.servers.map(Set.init)
        let migrating = existed != nil && existed?.servers == nil
        var stale = plan.exits.filter { e in
            guard let l = e.link, !listed.contains(key(l)) else { return false }
            let h = Self.serverHash(l), legacy = Self.legacyServerHash(l)
            if let old = oldServers { return old.contains(h) || old.contains(legacy) }
            return migrating && !others.contains(h) && !others.contains(legacy)
        }
        var fresh: [ExitProfile] = []
        var changed: [(id: UUID, link: VLESSLink)] = []
        var seen = Set<String>()
        var dup = 0, skippedDeleted = 0, overLimit = 0
        for l in result.links {
            let k = key(l)
            guard seen.insert(k).inserted, !existing.contains(k) else { dup += 1; continue }
            if isIgnored(l) { skippedDeleted += 1; continue }
            if let i = stale.firstIndex(where: { $0.link?.name == l.name && $0.link?.host == l.host }) {
                changed.append((stale[i].id, l))
                stale.remove(at: i)
                continue
            }
            guard plan.exits.count + fresh.count < RoutingPlan.maxExits else { overLimit += 1; continue }
            let name = String(l.name.prefix(60))
            fresh.append(ExitProfile(name: name, code: Subscription.guessCode(name), link: l))
        }
        var summary = "Найдено серверов: \(result.links.count), добавлено: \(fresh.count)"
        if !changed.isEmpty { summary += ", обновлено: \(changed.count)" }
        if dup > 0 { summary += ", уже были: \(dup)" }
        if overLimit > 0 { summary += ", не поместилось (не больше \(RoutingPlan.maxExits) выходов): \(overLimit)" }
        if skippedDeleted > 0 { summary += ", удалённых вами: \(skippedDeleted)" }
        if !result.skipped.isEmpty { summary += ", пропущено: \(result.skipped.count)" }
        if !fresh.isEmpty || !changed.isEmpty {
            let names = (fresh.map(\.name) + changed.compactMap { exit($0.id)?.name }).joined(separator: ", ")
            guard update("Подписка «\(sub.title)»: " + summary + " (" + names + ")", plan: { p in
                for c in changed { if let i = p.exits.firstIndex(where: { $0.id == c.id }) { p.exits[i].link = c.link } }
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
            scheduleCheck(fresh.map(\.id) + changed.map(\.id))
        } else if !quiet {
            log(.neutral, "Подписка «\(sub.title)»: " + summary)
        }
        if fresh.isEmpty && changed.isEmpty { upsert(sub) }
        if overLimit > 0 && fresh.isEmpty && changed.isEmpty { log(.blocked, "Подписка «\(sub.title)»: \(overLimit) серверов не поместилось, выходов уже \(RoutingPlan.maxExits)") }
        return summary
    }

    private func upsert(_ s: SubscriptionInfo) {
        if let i = subscriptions.firstIndex(where: { $0.id == s.id }) { subscriptions[i] = s } else { subscriptions.append(s) }
        saveSubscriptions()
    }

    /// Same server = same address, user, keys and transport (the panel may rename it).
    static func serverKey(_ l: VLESSLink) -> String { Subscription.serverKey(l) }

    /// Servers the user deleted: subscription refreshes do not bring them back. Stored as hashes (keys hold the user id).
    private static let ignoredKey = "ignoredServers"
    static func serverHash(_ l: VLESSLink) -> String { Subscription.sha256Hex(serverKey(l)) }
    /// Hash under the older key (no transport), as stored before it changed.
    static func legacyServerHash(_ l: VLESSLink) -> String { Subscription.sha256Hex(Subscription.legacyServerKey(l)) }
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
        var text = "Выход «\(e.name)» удалён"
        if gone.count > 1 { text += " вместе с зависящими от него (\(gone.count - 1): прокси через него или опустевшие авто-группы)" }
        if moved > 0 { text += ", \(moved) правил переведено в «Блокировать»" }
        let ok = update(text, plan: { p in
            p.exits.removeAll { gone.contains($0.id) }
            for i in p.exits.indices where p.exits[i].isGroup { p.exits[i].group?.removeAll { gone.contains($0) } }
            for i in p.apps.indices where dead(p.apps[i].target) { p.apps[i].target = .block }
            for i in p.sites.indices where dead(p.sites[i].target) { p.sites[i].target = .block }
            if dead(p.defaultTarget) { p.defaultTarget = newDefault }
        })
        if ok {
            gone.forEach { health[$0] = nil }
            if let l = e.link { ignoredServers.insert(Self.serverHash(l)) }
        }
    }

    func checkExit(_ id: UUID) {
        guard let e = exit(id), !checking.contains(id) else { return }
        guard engineRunning else { pingExit(e); return }
        checking.insert(id)
        let api = self.api
        let port = plan.probePort(for: e)
        Task {
            async let d = api.delay(tag: e.tag)
            async let p: ExitProbe.Result? = port == nil ? nil : ExitProbe.check(port: port!)
            async let n: String? = e.isGroup ? api.current(tag: e.tag) : nil
            let (delay, probe, nowTag) = await (d, p, n)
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
            if delay == nil && h.failures == 2 { log(.blocked, "Выход «\(e.name)» не отвечает") }
            if let delay, !wasOK { log(.ok, "Выход «\(e.name)»: \(delay) мс, IP \(probe?.ip ?? "?") \(probe?.country ?? "")") }
            trace("проверка «\(e.name)»: задержка \(delay.map { "\($0) мс" } ?? "нет ответа"), IP \(probe?.ip ?? "—") \(probe?.country ?? "")")
        }
    }

    /// Spread out, so a big list does not fire every check at once.
    func checkAll() {
        for (i, e) in plan.exits.enumerated() {
            if i == 0 { checkExit(e.id); continue }
            let id = e.id
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300 * i))
                self?.checkExit(id)
            }
        }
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
            return members.compactMap { m in exit(m)?.link.map { (m, $0.host, $0.port) } }
        }
        if let l = e.link { return [(e.id, l.host, l.port)] }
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
                trace("пинг «\(e.name)»: прокси за другим выходом напрямую не проверяется, а до того выхода пинговать нечего")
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
                h.pingMs = best?.1; h.pingedAt = Date()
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
        if let l = e.link { host = l.host; port = l.port }
        else if let p = e.proxy { host = p.host; port = p.port }
        else { return }
        checking.insert(e.id)
        Task {
            let r = await TCPPing.measure(host: host, port: port)
            checking.remove(e.id)
            guard let current = exit(e.id), current.connectionKey == e.connectionKey else { return }
            var h = health[e.id] ?? ExitHealth()
            h.pingMs = r.ms
            h.pingedAt = Date()
            health[e.id] = h
            trace("пинг «\(e.name)»: \(r.ms.map { "\($0) мс" } ?? "нет ответа")\(r.direct ? "" : " (через системный маршрут)")\(r.error.map { ", \($0)" } ?? "")")
        }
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
        desired = DesiredState(engine: wish.engine, killSwitch: wish.killSwitch, revision: s.revision)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try writePrivate(enc.encode(desired), to: stateURL) } catch { log(.blocked, "Не удалось сохранить состояние: \(error.localizedDescription)") }
        log(.neutral, emergency ? "Защита выключена аварийным скриптом" : "Состояние взято у службы (ревизия \(s.revision))")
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
            if !staleNotified { staleNotified = true; notifyUser(title: "Lanes: защита не действует", body: "Служба Lanes не отвечает. Трафик может идти мимо правил. Откройте Lanes, вкладка «Система».") }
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
            notifyUser(title: "Lanes: трафик идёт мимо туннеля", body: "Маршрут в интернет идёт через \(iface ?? "другой интерфейс"), а не через Lanes. Выключите другие VPN.")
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
    var installCommand: String { "sudo \"\(script("install.sh"))\"" }
    var emergencyCommand: String { "sudo \"\(recoveryScript("emergency-off.sh", rootCopy: HelperPaths.emergencyOff))\"" }
    var uninstallCommand: String { "sudo \"\(recoveryScript("uninstall.sh", rootCopy: HelperPaths.uninstall))\"" }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func pollOnce() async {
        tick += 1
        refreshHelper()
        if tick % 30 == 1 { refreshStaleSubscriptions() }
        let api = self.api
        let version = await api.version()
        let wasRunning = engineVersion != nil
        // One missed answer is not a stopped engine (busy, restarting): down after 3 in a row.
        if let version {
            versionMisses = 0
            engineAnsweredAt = Date()
            engineVersion = version
        } else {
            versionMisses += 1
            if versionMisses >= 3 || !wasRunning { engineVersion = nil }
        }
        flushPendingChecks()
        if tick % 15 == 7 { await checkTunnelRoute() }
        if let version, !wasRunning { log(.ok, "Движок работает (sing-box \(version))"); checkAll(); restartEngineLog() }
        if engineVersion == nil && wasRunning {
            log(desired.engine ? .blocked : .neutral, "Движок остановлен")
            engineLogTask?.cancel(); engineLogTask = nil
            // Results through the exit are stale now; TCP pings stay.
            for id in health.keys { health[id]?.delayMs = nil; health[id]?.checkedAt = nil; health[id]?.ip = nil; health[id]?.country = nil; health[id]?.failures = 0 }
            lastConn = [:]
            lastUpDown = [:]
            lastPoll = nil
        }
        guard version != nil else { recordTraffic([:], apps: [:], count: 0); downRate = 0; upRate = 0; return }
        if let snap = await api.connections() { absorb(snap) }
        if tick % 15 == 0 && !awaitingApply && pendingChecks.isEmpty { checkAll() }
    }

    /// Copies the engine's own log (which connection went where, dial errors) into the log file.
    private func restartEngineLog() {
        engineLogTask?.cancel()
        engineLogTask = nil
        guard engineRunning, !preview else { return }
        let api = self.api
        let level = verboseLog ? "info" : "warning"
        let log = fileLog
        engineLogTask = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                do {
                    for try await line in api.logLines(level: level) {
                        if Task.isCancelled { break }
                        log.write("ENG \(line)")
                    }
                } catch {}
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func absorb(_ snap: EngineSnapshot) {
        let now = Date()
        let dt = lastPoll.map { now.timeIntervalSince($0) } ?? 0
        lastPoll = now
        var current: [String: UInt64] = [:]
        var byOutbound: [String: Double] = [:]
        var byApp: [String: Double] = [:]
        let conns = snap.connections ?? []
        var down = 0.0, up = 0.0
        var currentUpDown: [String: (up: UInt64, down: UInt64)] = [:]
        for c in conns {
            currentUpDown[c.id] = (c.upload, c.download)
            if dt > 0.5, let last = lastUpDown[c.id], (c.chains.first ?? "direct") != "direct" {
                if c.download >= last.down { down += Double(c.download - last.down) / dt }
                if c.upload >= last.up { up += Double(c.upload - last.up) / dt }
            }
            let total = c.upload &+ c.download
            current[c.id] = total
            guard dt > 0.5, let last = lastConn[c.id] else { continue }
            let delta = total >= last ? Double(total - last) / dt : 0
            let tag = c.chains.first ?? "direct"
            byOutbound[tag, default: 0] += delta
            if let path = c.metadata.processPath, let app = plan.apps.first(where: { path.hasPrefix($0.bundlePath + "/") }) {
                byApp[app.bundlePath, default: 0] += delta
            }
        }
        lastConn = current
        lastUpDown = currentUpDown
        if dt > 0.5 { downRate = down; upRate = up }
        recordTraffic(byOutbound, apps: byApp, count: conns.count)
    }

    private func recordTraffic(_ rates: [String: Double], apps: [String: Double], count: Int) {
        traffic.append(TrafficPoint(date: Date(), rates: rates))
        let cutoff = Date().addingTimeInterval(-3600)
        if let first = traffic.firstIndex(where: { $0.date >= cutoff }), first > 0 { traffic.removeFirst(first) }
        appRates = apps
        liveConnections = count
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
