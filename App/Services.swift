import Foundation
import AppKit
import IOKit
import Network

// MARK: - Installed apps

struct CatalogApp: Identifiable, Hashable {
    var id: String { url.path }
    var bundleID: String
    var name: String
    var url: URL
    /// Why per-app routing cannot work for this app, if it cannot.
    var unsupportedReason: String?
}

enum AppCatalog {
    static func scan() -> [CatalogApp] {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var seen = Set<String>()
        var result: [CatalogApp] = []
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            var candidates: [URL] = []
            for item in items {
                if item.pathExtension == "app" { candidates.append(item) }
                else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                        let inner = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                    candidates += inner.filter { $0.pathExtension == "app" }
                }
            }
            for url in candidates {
                guard let app = describe(url), !seen.contains(app.bundleID), app.bundleID != Bundle.main.bundleIdentifier else { continue }
                seen.insert(app.bundleID)
                result.append(app)
            }
        }
        result += tools().filter { !seen.contains($0.bundleID) }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Programs that are not app bundles but do their own networking, listed so they can get a route too. Their rule
    /// covers the whole folder: the Android emulator connects from qemu-system-* inside it.
    static func tools() -> [CatalogApp] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var sdks = [home + "/Library/Android/sdk", "/opt/homebrew/share/android-commandlinetools", "/usr/local/share/android-commandlinetools"]
        for key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
            if let v = ProcessInfo.processInfo.environment[key], !v.isEmpty { sdks.insert(v, at: 0) }
        }
        var out: [CatalogApp] = []
        for sdk in sdks {
            let dir = URL(fileURLWithPath: sdk).appendingPathComponent("emulator")
            guard fm.fileExists(atPath: dir.appendingPathComponent("emulator").path) else { continue }
            out.append(CatalogApp(bundleID: "com.google.android.emulator", name: "Android Emulator", url: dir.resolvingSymlinksInPath()))
            break
        }
        return out
    }

    static func describe(_ url: URL) -> CatalogApp? {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        var reason: String?
        if bundleID == "com.apple.Safari" {
            reason = "Safari ходит в сеть через общий системный процесс WebKit. Используйте правила по сайтам или другой браузер."
        }
        return CatalogApp(bundleID: bundleID, name: name, url: url, unsupportedReason: reason)
    }
}

// MARK: - Clash API of the running engine

struct EngineConnection: Decodable {
    struct Meta: Decodable {
        var network: String?
        var host: String?
        var destinationIP: String?
        var processPath: String?
    }
    var id: String
    var upload: UInt64
    var download: UInt64
    var chains: [String]
    var metadata: Meta
}

struct EngineSnapshot: Decodable {
    var uploadTotal: UInt64
    var downloadTotal: UInt64
    var connections: [EngineConnection]?
}

struct ClashAPI {
    var port: Int
    var secret: String

    /// One session for the app's lifetime; a new one per call leaks.
    private static let shared: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        c.timeoutIntervalForRequest = 8
        return URLSession(configuration: c)
    }()
    private var session: URLSession { Self.shared }

    /// Delay checks wait up to 5 s each: their own session, so they never queue behind version/connections polls.
    private static let delaySession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        c.timeoutIntervalForRequest = 12
        c.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: c)
    }()
    /// At most 4 delay checks at once: each opens a connection through an exit.
    private static let delayLimiter = AsyncLimiter(4)

    private func request(_ path: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        r.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        return r
    }

    func version() async -> String? { await versionResult().version }

    /// Short text for a failed API call, for the log ("-1001 The request timed out.", "HTTP 401").
    static func describe(_ error: Error) -> String {
        if let u = error as? URLError { return "\(u.code.rawValue) \(u.localizedDescription)" }
        let ns = error as NSError
        return "\(ns.domain) \(ns.code) \(ns.localizedDescription)"
    }

    /// The version, or why there is none.
    func versionResult() async -> (version: String?, error: String?) {
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: request("/version")) } catch { return (nil, Self.describe(error)) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { return (nil, "HTTP \(code)") }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let v = obj["version"] as? String else { return (nil, "ответ без версии") }
        // Another Clash-style client on this port is not our engine.
        guard v.hasPrefix("sing-box") else { return (nil, "на порту отвечает не sing-box") }
        let trimmed = v.dropFirst("sing-box".count).trimmingCharacters(in: .whitespaces)
        return (trimmed.isEmpty ? "?" : trimmed, nil)
    }

    /// The engine's log as it happens (sing-box streams one JSON object per line on /logs).
    func logLines(level: String) -> AsyncThrowingStream<String, Error> {
        var r = request("/logs?level=\(level)")
        r.timeoutInterval = 24 * 3600
        let req = r
        return AsyncThrowingStream { cont in
            let task = Task {
                do {
                    let c = URLSessionConfiguration.ephemeral
                    c.connectionProxyDictionary = [:]
                    c.timeoutIntervalForRequest = 24 * 3600
                    let session = URLSession(configuration: c)
                    defer { session.invalidateAndCancel() }
                    let (bytes, resp) = try await session.bytes(for: req)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                    for try await line in bytes.lines {
                        if let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                           let payload = obj["payload"] as? String {
                            cont.yield("\((obj["type"] as? String ?? "").prefix(4)) \(payload)")
                        }
                    }
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    func connections() async -> EngineSnapshot? { await connectionsResult().snapshot }

    func connectionsResult() async -> (snapshot: EngineSnapshot?, error: String?) {
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: request("/connections")) } catch { return (nil, Self.describe(error)) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { return (nil, "HTTP \(code)") }
        do { return (try JSONDecoder().decode(EngineSnapshot.self, from: data), nil) } catch { return (nil, "ответ не разобран: \(error.localizedDescription)") }
    }

    /// Round trip through the exit in ms, nil when it did not answer.
    /// Which member an auto group uses right now (its outbound tag).
    func current(tag: String) async -> String? {
        guard let (data, resp) = try? await session.data(for: request("/proxies/\(tag)")),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["now"] as? String
    }

    func delay(tag: String) async -> Int? { await delayResult(tag: tag).ms }

    /// Round trip through this outbound, or the engine's own error text ("dial tcp …: i/o timeout").
    func delayResult(tag: String) async -> (ms: Int?, error: String?) {
        let url = "https://www.gstatic.com/generate_204".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        await Self.delayLimiter.acquire()
        let answer: Result<(Data, URLResponse), Error>
        do { answer = .success(try await Self.delaySession.data(for: request("/proxies/\(tag)/delay?timeout=5000&url=\(url)"))) }
        catch { answer = .failure(error) }
        await Self.delayLimiter.release()
        switch answer {
        case .failure(let e): return (nil, "запрос к движку: " + Self.describe(e))
        case .success(let (data, resp)):
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if code == 200, let d = obj?["delay"] as? Int { return (d, nil) }
            let message = (obj?["message"] as? String).map { String($0.prefix(300)) } ?? "без текста"
            return (nil, "HTTP \(code): \(message)")
        }
    }
}

/// Counting semaphore for async code.
actor AsyncLimiter {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }
    func acquire() async {
        if free > 0 { free -= 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    func release() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}

/// Asks Cloudflare which IP and country a given exit shows, through that exit's loopback SOCKS port.
enum ExitProbe {
    struct Result: Equatable { var ip: String; var country: String }

    @MainActor private static var sessions: [Int: URLSession] = [:]

    /// The probe ports moved (new ports on every switch-on): drop sessions bound to the old ones.
    @MainActor static func forgetSessions() {
        sessions.values.forEach { $0.invalidateAndCancel() }
        sessions = [:]
    }

    @MainActor private static func session(_ port: Int) -> URLSession {
        if let s = sessions[port] { return s }
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [
            kCFNetworkProxiesSOCKSEnable as String: true,
            kCFNetworkProxiesSOCKSProxy as String: "127.0.0.1",
            kCFNetworkProxiesSOCKSPort as String: port,
        ]
        c.timeoutIntervalForRequest = 10
        let s = URLSession(configuration: c)
        sessions[port] = s
        return s
    }

    static func check(port: Int) async -> Result? { await checkResult(port: port).result }

    /// The IP and country, or why they are unknown.
    static func checkResult(port: Int) async -> (result: Result?, error: String?) {
        let s = await session(port)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await s.data(from: URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!) } catch { return (nil, ClashAPI.describe(error)) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { return (nil, "HTTP \(code)") }
        var fields: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let kv = line.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { fields[String(kv[0])] = String(kv[1]) }
        }
        guard let ip = fields["ip"] else { return (nil, "в ответе нет IP") }
        return (Result(ip: ip, country: fields["loc"] ?? "??"), nil)
    }
}

// MARK: - Presets

enum SitePresets {
    /// The owner's order: the everyday foreign services first, «Белые списки» last.
    static let all: [(name: String, domains: [String])] = [
        ("Telegram Web", ["web.telegram.org", "telegram.org", "t.me", "telegram.me", "telesco.pe", "cdn-telegram.org"]),
        ("Instagram", ["instagram.com", "cdninstagram.com", "facebook.com", "fbcdn.net"]),
        ("YouTube", ["youtube.com", "youtu.be", "googlevideo.com", "ytimg.com", "ggpht.com", "youtube-nocookie.com", "youtubei.googleapis.com"]),
        ("Higgsfield", ["higgsfield.ai"]),
        ("Google Диск", ["drive.google.com", "docs.google.com", "drive.usercontent.google.com", "drive-thirdparty.googleusercontent.com"]),
        ("ChatGPT", ["chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com"]),
        ("ElevenLabs", ["elevenlabs.io"]),
        // Claude apps, Claude Code from any folder, the web version.
        ("Claude", ["claude.ai", "claude.com", "anthropic.com", "claudeusercontent.com"]),
        // Stripe: the dashboard, checkout and payment pages, its scripts and card fields, and Link.
        ("Stripe", ["stripe.com", "stripe.network", "stripecdn.com", "link.com"]),
        // Russian sites that refuse foreign and VPN IPs: banks, state services, marketplaces, VK... (see RussianWhitelist).
        // It replaces the former «Госуслуги», «Банки РФ», «Маркетплейсы РФ» and «Яндекс Диск» presets: a Russian
        // service goes into RussianWhitelist, not into a preset of its own.
        (RussianWhitelist.groupName, RussianWhitelist.domains),
    ]

    /// Presets that open with «Напрямую» picked: Russian services that want the home IP. The rest open with the
    /// first output.
    static let direct: Set<String> = [RussianWhitelist.groupName]

    /// Presets that open with the first auto group picked, when there is one: payments want a working, steady exit.
    static let viaGroup: Set<String> = ["Stripe"]
}


// MARK: - Subscriptions

enum SubscriptionFetcher {
    struct FetchError: LocalizedError {
        var errorDescription: String?
    }

    /// This Mac's own device id for panels: a salted hash of the hardware UUID (stable per Mac, the raw UUID never
    /// leaves it). A random id already handed out earlier (hardware UUID unreadable back then) stays as it was.
    static var hardwareID: String {
        let key = "fallbackHWID"
        if let v = UserDefaults.standard.string(forKey: key) { return v }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        if let v = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String, !v.isEmpty {
            return Subscription.deviceID(platformUUID: v)
        }
        let v = UUID().uuidString
        UserDefaults.standard.set(v, forKey: key)
        return v
    }

    /// Where Happ keeps the device ID it sends to subscription servers.
    static let happPrefs = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.su.ffg.happ/Library/Preferences/group.su.ffg.happ.plist")

    static var happInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Applications/Happ.app") || FileManager.default.fileExists(atPath: happPrefs.path)
    }

    /// Why Happ's device ID could not be read. For the log: never carries the id itself.
    enum HappIDFailure: Error {
        case notInstalled
        case fileMissing
        case readFailed(NSError)
        case parseFailed(NSError)
        case notDictionary
        case keyMissing
        case notText
        case empty
        case tooLong(Int)

        /// macOS refused the read (privacy protection of other apps' data), as opposed to a missing file or key.
        var isPermission: Bool {
            guard case .readFailed(let e) = self else { return false }
            return HappIDFailure.permissionDenied(e)
        }

        static func permissionDenied(_ e: NSError) -> Bool {
            if e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoPermissionError { return true }
            if e.domain == NSPOSIXErrorDomain && (e.code == Int(EPERM) || e.code == Int(EACCES)) { return true }
            if let u = e.userInfo[NSUnderlyingErrorKey] as? NSError { return permissionDenied(u) }
            return false
        }

        static func codes(_ e: NSError) -> String {
            var s = "\(e.domain) \(e.code)"
            if let u = e.userInfo[NSUnderlyingErrorKey] as? NSError { s += ", внутри \(u.domain) \(u.code)" }
            return s
        }

        var logText: String {
            switch self {
            case .notInstalled: return "Happ не установлен (нет Happ.app в Программах и нет файла его настроек)"
            case .fileMissing: return "Happ установлен, но файла его настроек нет (Happ ни разу не запускали или он хранит настройки в другом месте)"
            case .readFailed(let e):
                return "файл настроек Happ не прочитан: \(HappIDFailure.codes(e)) «\(e.localizedDescription)»"
                    + (isPermission ? " — macOS не дала доступ к данным Happ (защита данных других приложений)" : "")
            case .parseFailed(let e): return "файл настроек Happ прочитан, но не разобран как plist: \(HappIDFailure.codes(e))"
            case .notDictionary: return "файл настроек Happ разобран, но это не словарь"
            case .keyMissing: return "в настройках Happ нет ключа hwid (обновите подписку в самом Happ)"
            case .notText: return "ключ hwid в настройках Happ есть, но это не строка"
            case .empty: return "ключ hwid в настройках Happ пустой"
            case .tooLong(let n): return "ключ hwid в настройках Happ слишком длинный (\(n) символов, допустимо до 128)"
            }
        }
    }

    static var happAppInstalled: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Applications/Happ.app") || fm.fileExists(atPath: fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Happ.app").path)
    }

    /// Happ's device ID on this Mac, or exactly why it could not be read.
    static func readHappHWID() -> Result<String, HappIDFailure> {
        let data: Data
        do { data = try Data(contentsOf: happPrefs) } catch {
            let e = error as NSError
            let missing = (e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError)
                || (e.domain == NSPOSIXErrorDomain && e.code == Int(ENOENT))
                || ((e.userInfo[NSUnderlyingErrorKey] as? NSError).map { $0.domain == NSPOSIXErrorDomain && $0.code == Int(ENOENT) } ?? false)
            if missing { return .failure(happAppInstalled ? .fileMissing : .notInstalled) }
            return .failure(.readFailed(e))
        }
        let obj: Any
        do { obj = try PropertyListSerialization.propertyList(from: data, format: nil) } catch { return .failure(.parseFailed(error as NSError)) }
        guard let plist = obj as? [String: Any] else { return .failure(.notDictionary) }
        guard let raw = plist["hwid"] else { return .failure(.keyMissing) }
        guard let id = raw as? String else { return .failure(.notText) }
        guard !id.isEmpty else { return .failure(.empty) }
        guard id.count <= 128 else { return .failure(.tooLong(id.count)) }
        return .success(id)
    }

    /// Happ's device ID on this Mac, so Lanes counts as the same device instead of taking another slot.
    static func happHWID() -> String? { try? readHappHWID().get() }

    static let maxBody = 5_000_000

    static let happIDMissing = "Включено «Считаться тем же устройством, что Happ», но Lanes не смог прочитать идентификатор устройства у Happ. Откройте Happ и обновите в нём подписку, либо выключите этот переключатель (тогда Lanes займёт отдельное место среди устройств)."
    static let happIDDenied = "Включено «Считаться тем же устройством, что Happ», но macOS не дала Lanes прочитать настройки Happ. Разрешите Lanes доступ к данным других приложений, когда macOS спросит (или в Системных настройках → Конфиденциальность и безопасность), либо выключите этот переключатель (тогда Lanes займёт отдельное место среди устройств)."

    /// Header names worth noting in the log (values are not written, except short yes/no or numbers of x-hwid-*).
    static let notedHeaders: Set<String> = ["profile-title", "subscription-userinfo", "profile-update-interval", "profile-web-page-url",
                                            "support-url", "announce", "announce-url", "routing", "content-disposition", "hide-settings"]

    /// "base64-список", "Xray JSON (3 конфигов)"… from the same checks Subscription.parse makes.
    static func formatName(_ data: Data) -> String {
        let text = Subscription.stripBOM(String(decoding: data, as: UTF8.self)).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "пустой ответ" }
        if text.hasPrefix("{") || text.hasPrefix("["), let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) {
            let n = (json as? [Any])?.count ?? 1
            return "Xray JSON (конфигов: \(n))"
        }
        if let decoded = Subscription.decodeBase64(text), decoded.contains("://") { return "base64-список" }
        if text.contains("://") { return "обычный список ссылок" }
        if let p = Subscription.bodyProblem(text) { return p == Subscription.htmlProblem ? "веб-страница (HTML)" : p == Subscription.clashProblem ? "Clash YAML" : "другое" }
        return "другое (не список и не JSON)"
    }

    /// Servers by protocol: "VLESS 5, Trojan 1".
    static func protocolCounts(_ entries: [ShareLink]) -> String {
        var counts: [String: Int] = [:], order: [String] = []
        for e in entries {
            let k: String
            switch e { case .vless: k = "VLESS"; case .server(let s): k = s.kind.title }
            if counts[k] == nil { order.append(k) }
            counts[k, default: 0] += 1
        }
        return order.isEmpty ? "0" : order.map { "\($0) \(counts[$0]!)" }.joined(separator: ", ")
    }

    /// What the panel says about the plan, from response headers.
    struct Meta {
        var title: String?
        var upload: Int64?
        var download: Int64?
        var total: Int64?
        var expire: Date?
        /// "Same device as Happ" was asked for, but Happ is gone: Lanes' own device id was sent.
        var ownDeviceID = false
    }

    static func meta(_ http: HTTPURLResponse) -> Meta {
        var m = Meta()
        if var t = http.value(forHTTPHeaderField: "profile-title") {
            if t.lowercased().hasPrefix("base64:") {
                t = Subscription.decodeBase64(String(t.dropFirst(7))) ?? ""
            }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { m.title = String(t.prefix(60)) }
        }
        if let info = http.value(forHTTPHeaderField: "subscription-userinfo") {
            let u = Subscription.parseUserInfo(info)
            m.upload = u.upload; m.download = u.download; m.total = u.total; m.expire = u.expire
        }
        return m
    }

    /// `log(mark, text)` gets the Happ id lines always (when `sameAsHapp`) and, with `verbose`, the HTTP and parsing
    /// details. Host only: never the URL, the body or the id.
    static func fetch(_ url: URL, sameAsHapp: Bool = true, verbose: Bool = false,
                      log: (@Sendable (String, String) -> Void)? = nil) async throws -> (Subscription.Result, Meta) {
        let host = url.host ?? "?"
        let started = Date()
        func took() -> String { String(format: "%.2f с", Date().timeIntervalSince(started)) }
        func sub(_ text: String) { if verbose { log?("SUB", "подписка с \(host): " + text) } }
        // Same HWID as Happ, or say why not: silently sending another id would take a second device slot.
        let hwid: String
        var ownID = false
        if sameAsHapp {
            switch readHappHWID() {
            case .success(let h):
                log?("HAP", "идентификатор устройства Happ прочитан (длина \(h.count))")
                hwid = h
            case .failure(let why) where !happAppInstalled:
                // Happ was removed: its id is gone for good, so waiting for it would fail forever. Lanes' own id
                // takes one device slot, as Happ's did.
                if ownIDLogged.claim() { log?("HAP", "Happ не установлен (\(why.logText)): подписка загружается со своим идентификатором Lanes") }
                hwid = hardwareID
                ownID = true
            case .failure(let why):
                log?("HAP", "идентификатор устройства Happ не прочитан: \(why.logText)")
                throw FetchError(errorDescription: why.isPermission ? happIDDenied : happIDMissing)
            }
        } else {
            hwid = hardwareID
        }
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60
        let session = URLSession(configuration: c)
        defer { session.finishTasksAndInvalidate() }
        let guardHeaders = DeviceHeaderGuard(host: url.host ?? "")
        var r = URLRequest(url: url)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        // Remnawave/Marzban-style panels with a device limit want these, like Happ and v2rayN send them.
        // As Happ, the panel sends the full Xray settings it gives Happ (chains, fragmentation); as v2rayN only
        // plain links, which some servers do not accept on their own.
        r.setValue(sameAsHapp ? "Happ/5.3.0" : "v2rayN/7.10 Lanes/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1")", forHTTPHeaderField: "User-Agent")
        r.setValue(hwid, forHTTPHeaderField: "x-hwid")
        r.setValue("macOS", forHTTPHeaderField: "x-device-os")
        r.setValue("\(os.majorVersion).\(os.minorVersion)", forHTTPHeaderField: "x-ver-os")
        r.setValue("Mac Lanes", forHTTPHeaderField: "x-device-model")
        let tooBig = FetchError(errorDescription: "Сервер подписки прислал слишком большой ответ (больше 5 МБ). Это не похоже на подписку.")
        var data = Data()
        let resp: URLResponse
        do {
            let (bytes, response) = try await session.bytes(for: r, delegate: guardHeaders)
            resp = response
            if response.expectedContentLength > Int64(maxBody) { sub("ответ больше 5 МБ, загрузка прервана через \(took())"); throw tooBig }
            if (response as? HTTPURLResponse)?.statusCode == 200 {
                data.reserveCapacity(Int(max(0, min(response.expectedContentLength, Int64(maxBody)))))
                for try await b in bytes {
                    data.append(b)
                    if data.count > maxBody { sub("ответ больше 5 МБ, загрузка прервана через \(took())"); throw tooBig }
                }
            }
        } catch let e as URLError {
            sub("ошибка сети \(e.code.rawValue) «\(e.localizedDescription)» через \(took())")
            switch e.code {
            case .timedOut:
                throw FetchError(errorDescription: "Сервер подписки не ответил. Проверьте интернет или файрвол.")
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                throw FetchError(errorDescription: "Нет связи с сервером подписки (\(e.localizedDescription)). Проверьте интернет и файрвол.")
            default:
                throw FetchError(errorDescription: "Подписка не загрузилась: \(e.localizedDescription)")
            }
        }
        guard let http = resp as? HTTPURLResponse else { sub("ответ не HTTP, через \(took())"); throw FetchError(errorDescription: "Сервер подписки не ответил") }
        if verbose {
            let type = http.value(forHTTPHeaderField: "Content-Type").map { String($0.prefix(80)) } ?? "не указан"
            let size = http.statusCode == 200 ? "\(data.count) байт" : "тело не читалось (заявлено \(http.expectedContentLength) байт)"
            sub("HTTP \(http.statusCode), Content-Type: \(type), \(size), \(took()), представился как \(sameAsHapp ? "Happ" : "v2rayN")")
            var names: [String] = []
            for case let key as String in http.allHeaderFields.keys {
                let k = key.lowercased()
                if k.hasPrefix("x-hwid") {
                    // Short flags and numbers only ("true", "3"); anything longer is named, not shown.
                    let v = (http.allHeaderFields[key] as? String ?? "").trimmingCharacters(in: .whitespaces)
                    let short = v.count <= 6 && v.allSatisfy { $0.isNumber || $0.isLetter }
                    names.append(short ? "\(k)=\(v)" : k)
                } else if notedHeaders.contains(k) || k.hasPrefix("profile-") || k.hasPrefix("subscription-") {
                    names.append(k)
                }
            }
            sub("заголовки: \(names.isEmpty ? "нет особых" : names.sorted().joined(separator: ", "))")
        }
        guard http.statusCode == 200 else { throw FetchError(errorDescription: "Сервер подписки ответил кодом \(http.statusCode)") }
        var result = Subscription.parse(data, headers: http.allHeaderFields)
        if verbose {
            var line = "формат: \(formatName(data)); серверов: \(protocolCounts(result.entries))"
            line += result.skips.isEmpty ? "; пропущено: 0" : "; пропущено \(result.skips.count): \(result.skipSummary)"
            if !result.notices.isEmpty { line += "; сообщений панели вместо серверов: \(result.notices.count)" }
            if result.problem != nil && result.entries.isEmpty { line += "; ответ не похож на подписку" }
            sub(line)
        }
        func header(_ k: String) -> String? { http.value(forHTTPHeaderField: k)?.lowercased() }
        if result.entries.isEmpty {
            if header("x-hwid-max-devices-reached") == "true" || result.notices.joined().lowercased().contains("лимит") {
                throw FetchError(errorDescription: "VPN-сервис ответил: «превышено число устройств». \(sameAsHapp ? "Lanes уже представился тем же устройством, что Happ на этом Mac, значит, сам Happ здесь не числится среди устройств. Обновите подписку в Happ (это зарегистрирует Mac) или удалите другое устройство в боте." : "Lanes для него отдельное устройство. Включите «Считаться тем же устройством, что Happ» или удалите одно устройство в боте VPN-сервиса.") Через минуту загрузите подписку снова.")
            }
            if !result.notices.isEmpty {
                throw FetchError(errorDescription: "Сервер подписки вместо серверов прислал сообщение: «\(result.notices.joined(separator: " "))»")
            }
            if let p = result.problem { throw FetchError(errorDescription: p) }
        }
        result.notices = result.notices.filter { !$0.isEmpty }
        var m = meta(http)
        m.ownDeviceID = ownID
        return (result, m)
    }

    /// The fallback to Lanes' own id is logged once per launch, not on every hourly refresh.
    private static let ownIDLogged = Once()
}

/// True the first time only; thread-safe.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}

/// URLSession carries custom headers over redirects. The device id and its companions go only to the host the user
/// added; a redirect elsewhere loses them (same-host redirects keep them), and one away from HTTPS is not followed.
final class DeviceHeaderGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let deviceHeaders = ["x-hwid", "x-device-os", "x-ver-os", "x-device-model"]
    let host: String
    init(host: String) { self.host = host.lowercased() }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.redirected(request, from: host))
    }

    /// What may follow a redirect: nil when it leaves HTTPS, the request without device headers when it leaves the host.
    static func redirected(_ request: URLRequest, from host: String) -> URLRequest? {
        guard request.url?.scheme?.lowercased() == "https" else { return nil }
        var r = request
        if r.url?.host?.lowercased() != host {
            for h in deviceHeaders { r.setValue(nil, forHTTPHeaderField: h) }
        }
        return r
    }
}

// MARK: - Log file

/// Append-only log in ~/Library/Application Support/Lanes/logs, readable only by this user. Rotates at 5 MB.
/// One handle stays open (O_APPEND) instead of reopening the file for every line.
final class FileLog: @unchecked Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "app.lanes.filelog")
    private var handle: FileHandle?
    private var size: UInt64 = 0
    private var writes = 0
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    init(dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        url = dir.appendingPathComponent("lanes.log")
    }

    func write(_ text: String) {
        let line = Data("\(stamp.string(from: Date())) \(text.replacingOccurrences(of: "\n", with: " "))\n".utf8)
        queue.async { [self] in
            writes += 1
            // Reopen now and then in case the file was deleted or moved meanwhile.
            if writes % 200 == 0, handle != nil, !FileManager.default.fileExists(atPath: url.path) { close() }
            if handle == nil { open() }
            if size > 5_000_000 { rotate(); open() }
            guard let h = handle else { return }
            do { try h.write(contentsOf: line); size += UInt64(line.count) } catch { close() }
        }
    }

    private func open() {
        let fd = Darwin.open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        size = (try? h.seekToEnd()) ?? 0
        handle = h
    }

    private func close() {
        try? handle?.close()
        handle = nil
    }

    private func rotate() {
        close()
        let fm = FileManager.default
        let old = url.deletingPathExtension().appendingPathExtension("1.log")
        try? fm.removeItem(at: old)
        try? fm.moveItem(at: url, to: old)
        size = 0
    }
}


// MARK: - TCP ping

enum TCPPing {
    struct Result { var ms: Int?; var direct: Bool; var error: String? }

    /// Connect time in ms, bound to Wi-Fi/Ethernet so another VPN's tunnel cannot answer for the server
    /// (VPN tunnels accept the handshake locally and report ~1 ms).
    static func measure(host: String, port: Int, timeout: TimeInterval = 5) async -> Result {
        if let iface = await physicalInterface() {
            let ms = await once(host: host, port: port, timeout: timeout, interface: iface)
            return Result(ms: ms, direct: true, error: ms == nil ? "сервер не принял TCP-подключение за \(Int(timeout)) с" : nil)
        }
        let ms = await once(host: host, port: port, timeout: timeout, interface: nil)
        return Result(ms: ms, direct: false, error: ms == nil ? "нет ответа" : nil)
    }

    /// The Wi-Fi or Ethernet interface that has a route out, if any (asked per type: with another VPN up,
    /// a general monitor reports the tunnel as the only usable path).
    static func physicalInterface() async -> NWInterface? {
        for type in [NWInterface.InterfaceType.wiredEthernet, .wifi] {
            if let i = await interface(of: type) { return i }
        }
        return nil
    }

    private static func interface(of type: NWInterface.InterfaceType) async -> NWInterface? {
        await withCheckedContinuation { (cont: CheckedContinuation<NWInterface?, Never>) in
            let monitor = NWPathMonitor(requiredInterfaceType: type)
            let once = Once()
            monitor.pathUpdateHandler = { path in
                if once.fire() {
                    monitor.cancel()
                    cont.resume(returning: path.status == .satisfied ? path.availableInterfaces.first { $0.type == type } : nil)
                }
            }
            monitor.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if once.fire() { monitor.cancel(); cont.resume(returning: nil) } }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func fire() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    private static func once(host: String, port: Int, timeout: TimeInterval, interface: NWInterface?) async -> Int? {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return nil }
        let params = NWParameters.tcp
        if let interface { params.requiredInterface = interface }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: p, using: params)
        let start = DispatchTime.now()
        let gate = Once()
        return await withCheckedContinuation { (cont: CheckedContinuation<Int?, Never>) in
            @Sendable func finish(_ v: Int?) {
                guard gate.fire() else { return }
                conn.cancel()
                cont.resume(returning: v)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))
                case .failed, .cancelled, .waiting: finish(nil)
                default: break
                }
            }
            conn.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(nil) }
        }
    }
}
