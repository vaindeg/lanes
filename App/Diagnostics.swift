import Foundation
import Network
import SystemConfiguration
import Darwin

// Debug details for lanes.log: versions, network state, repeats folded. Log lines stay Russian (never localised).
// Nothing here may write links, keys, passwords, user ids or the Happ device id.

// MARK: - Where a change came from

/// Who switched the engine or the kill switch, for the log.
enum ChangeSource: String {
    case window = "из окна"
    case menuBar = "из меню в строке меню"
    case helper = "восстановлено из состояния службы"
    case launch = "при запуске"
}

// MARK: - Diagnostic writer

/// Writes "MARK text" lines into the log file. With `coalesce`, an identical line within 10 s of the last written
/// one is only counted; the count goes into the next written copy ("повторилось N раз") or is flushed later.
final class DiagLog: @unchecked Sendable {
    private let file: FileLog
    private let lock = NSLock()
    private var seen: [String: (written: Date, suppressed: Int, mark: String, text: String)] = [:]
    private let window: TimeInterval = 10

    init(_ file: FileLog) { self.file = file }

    func write(_ mark: String, _ text: String, coalesce: Bool = false) {
        guard coalesce else { file.write("\(mark) \(text)"); return }
        let key = mark + "\u{1}" + text
        let now = Date()
        lock.lock()
        if let s = seen[key], now.timeIntervalSince(s.written) < window {
            seen[key]?.suppressed = s.suppressed + 1
            lock.unlock()
            return
        }
        let before = seen[key]?.suppressed ?? 0
        seen[key] = (now, 0, mark, text)
        if seen.count > 300 { seen = seen.filter { now.timeIntervalSince($0.value.written) < window } }
        lock.unlock()
        file.write("\(mark) \(text)" + (before > 0 ? " (до этого повторилось ещё \(before) раз)" : ""))
    }

    /// Writes the counts of repeats that stopped (nothing new arrived after them). Call now and then.
    func flush() {
        let now = Date()
        lock.lock()
        let done = seen.filter { now.timeIntervalSince($0.value.written) >= window }
        for k in done.keys { seen[k] = nil }
        lock.unlock()
        for (_, s) in done where s.suppressed > 0 {
            file.write("\(s.mark) повторилось ещё \(s.suppressed) раз: \(s.text)")
        }
    }
}

// MARK: - App and system

enum SystemInfo {
    static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (сборка \(build))"
    }

    static var macOS: String { "macOS " + ProcessInfo.processInfo.operatingSystemVersionString }

    static var arch: String {
        #if arch(arm64)
        let a = "arm64"
        #else
        let a = "x86_64"
        #endif
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let rosetta = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1
        return rosetta ? "\(a) (под Rosetta на Apple Silicon)" : a
    }

    static var language: String {
        "интерфейс \(Lang.current), система \(Locale.preferredLanguages.first ?? "?")"
    }
}

// MARK: - Network

enum NetworkDiag {
    static func typeName(_ t: NWInterface.InterfaceType) -> String {
        switch t {
        case .wifi: return "Wi-Fi"
        case .wiredEthernet: return "провод"
        case .cellular: return "сотовая"
        case .loopback: return "loopback"
        case .other: return "другое"
        @unknown default: return "?"
        }
    }

    /// Changes only when something that matters changes (not on every path callback).
    static func pathKey(_ p: NWPath) -> String {
        "\(p.status)|" + p.availableInterfaces.map { "\($0.name):\($0.type)" }.joined(separator: ",")
            + "|\(p.supportsIPv4)\(p.supportsIPv6)\(p.supportsDNS)\(p.isExpensive)\(p.isConstrained)"
    }

    static func describe(_ p: NWPath) -> String {
        let status: String
        switch p.status {
        case .satisfied: status = "есть сеть"
        case .unsatisfied: status = "нет сети (\(p.unsatisfiedReason))"
        case .requiresConnection: status = "нужно подключение"
        @unknown default: status = "\(p.status)"
        }
        var names = Set<String>()
        let ifs = p.availableInterfaces.filter { names.insert($0.name).inserted }.map { "\($0.name) (\(typeName($0.type)))" }
        let uses = [NWInterface.InterfaceType.wifi, .wiredEthernet, .cellular, .other].filter(p.usesInterfaceType).map(typeName)
        func yn(_ b: Bool) -> String { b ? "да" : "нет" }
        return "\(status); интерфейсы: \(ifs.isEmpty ? "нет" : ifs.joined(separator: ", ")); идёт через: \(uses.isEmpty ? "—" : uses.joined(separator: ", "))"
            + "; IPv4 \(yn(p.supportsIPv4)), IPv6 \(yn(p.supportsIPv6)), DNS \(yn(p.supportsDNS))"
            + (p.isExpensive ? "; дорогая сеть" : "") + (p.isConstrained ? "; режим экономии трафика" : "")
    }

    /// The system's current path (one callback of a fresh monitor), nil after 1.5 s.
    static func currentPath() async -> NWPath? {
        await withCheckedContinuation { (cont: CheckedContinuation<NWPath?, Never>) in
            let monitor = NWPathMonitor()
            let gate = Gate()
            monitor.pathUpdateHandler = { path in
                if gate.fire() { monitor.cancel(); cont.resume(returning: path) }
            }
            monitor.start(queue: .global(qos: .utility))
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if gate.fire() { monitor.cancel(); cont.resume(returning: nil) } }
        }
    }

    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func fire() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    struct Iface { var up = false; var running = false; var v4 = false; var v6 = false }

    /// Interfaces with their flags and address families (no addresses).
    static func interfaces() -> [String: Iface] {
        var out: [String: Iface] = [:]
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return out }
        defer { freeifaddrs(head) }
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cur {
            let name = String(cString: p.pointee.ifa_name)
            var i = out[name] ?? Iface()
            let flags = Int32(p.pointee.ifa_flags)
            i.up = i.up || flags & IFF_UP != 0
            i.running = i.running || flags & IFF_RUNNING != 0
            if let a = p.pointee.ifa_addr {
                if a.pointee.sa_family == UInt8(AF_INET) { i.v4 = true }
                if a.pointee.sa_family == UInt8(AF_INET6) { i.v6 = true }
            }
            out[name] = i
            cur = p.pointee.ifa_next
        }
        return out
    }

    private static func store() -> SCDynamicStore? { SCDynamicStoreCreate(nil, "Lanes" as CFString, nil, nil) }

    /// The interface macOS treats as primary for IPv4.
    static func primaryInterface() -> String? {
        guard let s = store(), let v = SCDynamicStoreCopyValue(s, "State:/Network/Global/IPv4" as CFString) as? [String: Any] else { return nil }
        return v["PrimaryInterface"] as? String
    }

    /// System resolver addresses (the global DNS setting), addresses only.
    static func dnsServers() -> [String] {
        guard let s = store(), let v = SCDynamicStoreCopyValue(s, "State:/Network/Global/DNS" as CFString) as? [String: Any] else { return [] }
        return v["ServerAddresses"] as? [String] ?? []
    }

    /// One TCP connect, 3 s, past other VPNs (see TCPPing): "1.1.1.1:443 23 мс" or with the reason.
    static func tcpLine(host: String, port: Int) async -> String {
        let r = await TCPPing.measure(host: host, port: port, timeout: 3)
        let target = host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
        if let ms = r.ms { return "\(target) \(ms) мс" }
        return "\(target) нет ответа (\(r.error ?? "?"))"
    }
}

// MARK: - Network change watcher

/// Calls back (on its own queue) about 2 s after the network path last changed. The first path is skipped:
/// the start-up snapshot covers it.
final class PathWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "app.lanes.pathwatch")
    private var pending: DispatchWorkItem?
    private var lastKey: String?
    private var lastMetered: Bool?

    /// `handler`: the network changed (debounced). `metered`: the path became expensive (hotspot) or constrained
    /// (Low Data Mode), or stopped being so; called with the first path too.
    func start(_ handler: @escaping @Sendable (String) -> Void, metered: (@Sendable (Bool) -> Void)? = nil) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let m = path.isExpensive || path.isConstrained
            if m != self.lastMetered { self.lastMetered = m; metered?(m) }
            let key = NetworkDiag.pathKey(path)
            guard let last = self.lastKey else { self.lastKey = key; return }
            guard key != last else { return }
            self.lastKey = key
            self.pending?.cancel()
            let summary = NetworkDiag.describe(path)
            let item = DispatchWorkItem { handler(summary) }
            self.pending = item
            self.queue.asyncAfter(deadline: .now() + 2, execute: item)
        }
        monitor.start(queue: queue)
    }

    func stop() { monitor.cancel() }
}
