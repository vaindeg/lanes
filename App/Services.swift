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
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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

    func version() async -> String? {
        guard let (data, resp) = try? await session.data(for: request("/version")),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let v = obj["version"] as? String, v.hasPrefix("sing-box") else { return nil }
        // Another Clash-style client on this port is not our engine.
        let trimmed = v.dropFirst("sing-box".count).trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "?" : trimmed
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

    func connections() async -> EngineSnapshot? {
        guard let (data, resp) = try? await session.data(for: request("/connections")),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(EngineSnapshot.self, from: data)
    }

    /// Round trip through the exit in ms, nil when it did not answer.
    /// Which member an auto group uses right now (its outbound tag).
    func current(tag: String) async -> String? {
        guard let (data, resp) = try? await session.data(for: request("/proxies/\(tag)")),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["now"] as? String
    }

    func delay(tag: String) async -> Int? {
        let url = "https://www.gstatic.com/generate_204".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        await Self.delayLimiter.acquire()
        let answer = try? await Self.delaySession.data(for: request("/proxies/\(tag)/delay?timeout=5000&url=\(url)"))
        await Self.delayLimiter.release()
        guard let (data, resp) = answer,
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["delay"] as? Int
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

    static func check(port: Int) async -> Result? {
        let s = await session(port)
        guard let (data, resp) = try? await s.data(from: URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        var fields: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let kv = line.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { fields[String(kv[0])] = String(kv[1]) }
        }
        guard let ip = fields["ip"] else { return nil }
        return Result(ip: ip, country: fields["loc"] ?? "??")
    }
}

// MARK: - Presets

enum SitePresets {
    static let all: [(name: String, domains: [String])] = [
        ("YouTube", ["youtube.com", "youtu.be", "googlevideo.com", "ytimg.com", "ggpht.com", "youtube-nocookie.com", "youtubei.googleapis.com"]),
        ("Госуслуги", ["gosuslugi.ru", "госуслуги.рф", "gu-st.ru", "esia.gosuslugi.ru"]),
        ("Банки РФ", ["sberbank.ru", "online.sberbank.ru", "tbank.ru", "tinkoff.ru", "vtb.ru", "alfabank.ru", "gazprombank.ru"]),
        ("Маркетплейсы РФ", ["ozon.ru", "wildberries.ru", "wb.ru", "avito.ru", "market.yandex.ru"]),
        ("ChatGPT", ["chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com"]),
        // Claude apps, Claude Code from any folder, the web version.
        ("Claude", ["claude.ai", "claude.com", "anthropic.com", "claudeusercontent.com"]),
        ("Instagram", ["instagram.com", "cdninstagram.com", "facebook.com", "fbcdn.net"]),
        ("Яндекс Диск", ["disk.yandex.ru", "disk.yandex.com", "disk.360.yandex.ru", "yadi.sk", "downloader.disk.yandex.ru", "cloud-api.yandex.net", "storage.yandex.net"]),
        ("Google Диск", ["drive.google.com", "docs.google.com", "drive.usercontent.google.com", "drive-thirdparty.googleusercontent.com"]),
        ("ElevenLabs", ["elevenlabs.io"]),
        ("Telegram Web", ["web.telegram.org", "telegram.org", "t.me", "telegram.me", "telesco.pe", "cdn-telegram.org"]),
        ("Higgsfield", ["higgsfield.ai"]),
    ]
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

    /// Happ's device ID on this Mac, so Lanes counts as the same device instead of taking another slot.
    static func happHWID() -> String? {
        guard let data = try? Data(contentsOf: happPrefs),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let id = plist["hwid"] as? String, !id.isEmpty, id.count <= 128 else { return nil }
        return id
    }

    static let maxBody = 5_000_000

    static let happIDMissing = "Включено «Считаться тем же устройством, что Happ», но Lanes не смог прочитать идентификатор устройства у Happ. Откройте Happ и обновите в нём подписку, либо выключите этот переключатель (тогда Lanes займёт отдельное место среди устройств)."

    /// What the panel says about the plan, from response headers.
    struct Meta {
        var title: String?
        var upload: Int64?
        var download: Int64?
        var total: Int64?
        var expire: Date?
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

    static func fetch(_ url: URL, sameAsHapp: Bool = true) async throws -> (Subscription.Result, Meta) {
        // Same HWID as Happ, or say why not: silently sending another id would take a second device slot.
        let hwid: String
        if sameAsHapp {
            guard let h = happHWID() else { throw FetchError(errorDescription: happIDMissing) }
            hwid = h
        } else {
            hwid = hardwareID
        }
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60
        let session = URLSession(configuration: c)
        defer { session.finishTasksAndInvalidate() }
        var r = URLRequest(url: url)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        // Remnawave/Marzban-style panels with a device limit want these, like Happ and v2rayN send them.
        // As Happ, the panel sends the full Xray settings it gives Happ (chains, fragmentation); as v2rayN only
        // plain links, which some servers do not accept on their own.
        r.setValue(sameAsHapp ? "Happ/5.3.0" : "v2rayN/7.10 Lanes/0.3", forHTTPHeaderField: "User-Agent")
        r.setValue(hwid, forHTTPHeaderField: "x-hwid")
        r.setValue("macOS", forHTTPHeaderField: "x-device-os")
        r.setValue("\(os.majorVersion).\(os.minorVersion)", forHTTPHeaderField: "x-ver-os")
        r.setValue("Mac Lanes", forHTTPHeaderField: "x-device-model")
        let tooBig = FetchError(errorDescription: "Сервер подписки прислал слишком большой ответ (больше 5 МБ). Это не похоже на подписку.")
        var data = Data()
        let resp: URLResponse
        do {
            let (bytes, response) = try await session.bytes(for: r)
            resp = response
            if response.expectedContentLength > Int64(maxBody) { throw tooBig }
            if (response as? HTTPURLResponse)?.statusCode == 200 {
                data.reserveCapacity(Int(max(0, min(response.expectedContentLength, Int64(maxBody)))))
                for try await b in bytes {
                    data.append(b)
                    if data.count > maxBody { throw tooBig }
                }
            }
        } catch let e as URLError {
            switch e.code {
            case .timedOut:
                throw FetchError(errorDescription: "Сервер подписки не ответил. Проверьте интернет или файрвол.")
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                throw FetchError(errorDescription: "Нет связи с сервером подписки (\(e.localizedDescription)). Проверьте интернет и файрвол.")
            default:
                throw FetchError(errorDescription: "Подписка не загрузилась: \(e.localizedDescription)")
            }
        }
        guard let http = resp as? HTTPURLResponse else { throw FetchError(errorDescription: "Сервер подписки не ответил") }
        guard http.statusCode == 200 else { throw FetchError(errorDescription: "Сервер подписки ответил кодом \(http.statusCode)") }
        var result = Subscription.parse(data)
        func header(_ k: String) -> String? { http.value(forHTTPHeaderField: k)?.lowercased() }
        if result.links.isEmpty {
            if header("x-hwid-max-devices-reached") == "true" || result.notices.joined().lowercased().contains("лимит") {
                throw FetchError(errorDescription: "VPN-сервис ответил: «превышено число устройств». \(sameAsHapp ? "Lanes уже представился тем же устройством, что Happ на этом Mac, значит, сам Happ здесь не числится среди устройств. Обновите подписку в Happ (это зарегистрирует Mac) или удалите другое устройство в боте." : "Lanes для него отдельное устройство. Включите «Считаться тем же устройством, что Happ» или удалите одно устройство в боте VPN-сервиса.") Через минуту загрузите подписку снова.")
            }
            if !result.notices.isEmpty {
                throw FetchError(errorDescription: "Сервер подписки вместо серверов прислал сообщение: «\(result.notices.joined(separator: " "))»")
            }
            if let p = result.problem { throw FetchError(errorDescription: p) }
        }
        result.notices = result.notices.filter { !$0.isEmpty }
        return (result, meta(http))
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
