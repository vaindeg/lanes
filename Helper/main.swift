import Foundation

// lanes-helper: runs as root from launchd when the app changes inbox/ and every 30 s as a watchdog.
//   lanes-helper apply          — read the request, rebuild config, (re)start engine, set pf and DNS
//   lanes-helper render <file>  — print the config for a request or plan (no root, for testing)
//   lanes-helper pfrules        — print the pf rules

let fm = FileManager.default
let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
}()
let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    e.dateEncodingStrategy = .iso8601
    return e
}()
let lastStatePath = HelperPaths.run + "/last-state.json"
/// Since when the engine is wanted but not running (kill switch off only), and whether the network was opened.
let engineDownPath = HelperPaths.run + "/engine-down"
let engineOpenPath = HelperPaths.run + "/engine-open"

@discardableResult
/// Runs a tool and waits at most `timeout` seconds: a stuck child (sing-box check reading a FIFO, a hung
/// networksetup) must never stop the helper from enforcing the kill switch on its next runs.
func run(_ path: String, _ args: [String], timeout: TimeInterval = 60) -> (code: Int32, output: String) {
    final class Box: @unchecked Sendable { var data = Data() }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    let exited = DispatchSemaphore(value: 0), read = DispatchSemaphore(value: 0), box = Box()
    p.terminationHandler = { _ in exited.signal() }
    do { try p.run() } catch { return (-1, "\(error)") }
    DispatchQueue.global().async { box.data = pipe.fileHandleForReading.readDataToEndOfFile(); read.signal() }
    if exited.wait(timeout: .now() + timeout) == .timedOut {
        p.terminate()
        if exited.wait(timeout: .now() + 2) == .timedOut { kill(p.processIdentifier, SIGKILL); _ = exited.wait(timeout: .now() + 2) }
        _ = read.wait(timeout: .now() + 1)
        return (-2, "\((path as NSString).lastPathComponent) не ответил за \(Int(timeout)) с")
    }
    _ = read.wait(timeout: .now() + 5)
    return (p.terminationStatus, String(decoding: box.data, as: UTF8.self))
}

func clip(_ s: String, _ n: Int = 400) -> String {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
    return t.count > n ? String(t.prefix(n)) + "…" : t
}

func log(_ s: String) {
    FileHandle.standardError.write(Data("\(ISO8601DateFormatter().string(from: Date())) \(clip(s, 600))\n".utf8))
}

/// Logs are root-owned and the user cannot delete them; keep them small.
func rotateLogs() {
    for path in HelperPaths.logs {
        if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? UInt64, size > 5_000_000 {
            truncate(path, 0)
        }
    }
}

func writeAtomically(_ data: Data, to path: String, mode: Int) throws {
    let tmp = path + ".tmp"
    _ = try? fm.removeItem(atPath: tmp)
    guard fm.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: mode]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    if rename(tmp, path) != 0 { throw CocoaError(.fileWriteUnknown) }
}

enum InboxError: Error, LocalizedError {
    case missing, unsafe(String), planUnreadable(DesiredState)
    var errorDescription: String? {
        switch self {
        case .missing: return "Приложение ещё не прислало настройки"
        case .unsafe(let why): return "Файл настроек отклонён: \(why)"
        case .planUnreadable: return "Служба не смогла прочитать правила (обновите службу); выключение работает"
        }
    }
}

/// Reads inbox/request.json without following links, only if it is a small regular file owned by the inbox owner.
func readRequest() throws -> HelperRequest {
    var dirInfo = stat()
    guard lstat(HelperPaths.inbox, &dirInfo) == 0, (dirInfo.st_mode & S_IFMT) == S_IFDIR else { throw InboxError.unsafe("нет папки inbox") }
    guard (dirInfo.st_mode & 0o022) == 0 else { throw InboxError.unsafe("папка inbox доступна на запись другим") }
    let fd = open(HelperPaths.request, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw errno == ENOENT ? InboxError.missing : InboxError.unsafe("не открывается (ссылка?)") }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw InboxError.unsafe("не обычный файл") }
    guard info.st_uid == dirInfo.st_uid else { throw InboxError.unsafe("чужой владелец") }
    guard info.st_size <= 1_000_000 else { throw InboxError.unsafe("слишком большой") }
    let data = FileHandle(fileDescriptor: fd, closeOnDealloc: false).readData(ofLength: Int(info.st_size))
    do { return try decoder.decode(HelperRequest.self, from: data) } catch {
        // A plan this helper can't read (newer app, bad entry) must not lock the user out of "off".
        if let wish = try? decoder.decode(HelperRequestState.self, from: data) { throw InboxError.planUnreadable(wish.state) }
        throw error
    }
}

// MARK: Engine

func engineRunning() -> Bool {
    run("/bin/launchctl", ["print", "system/" + HelperPaths.engineLabel]).output.contains("state = running")
}

func waitForEngine(_ seconds: Double) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if engineRunning() { return true }
        usleep(250_000)
    }
    return engineRunning()
}

func lastEngineLog() -> String {
    guard let data = fm.contents(atPath: HelperPaths.logs[0]) else { return "" }
    let lines = String(decoding: data.suffix(4000), as: UTF8.self).split(separator: "\n")
    return lines.suffix(3).joined(separator: " | ")
}

func applyEngine(_ want: Bool, plan: RoutingPlan?) -> (ok: Bool, message: String) {
    let target = "system/" + HelperPaths.engineLabel
    guard want, let plan else {
        _ = try? fm.removeItem(atPath: HelperPaths.config)
        if engineRunning() { run("/bin/launchctl", ["kill", "SIGTERM", target]) }
        return (true, "Движок остановлен")
    }
    do {
        var config = try SingBoxConfig.build(plan.sanitizedForRoot())
        // warn, not info: info logs every connection with its site, a browsing history readable on disk.
        config["log"] = ["level": "warn", "timestamp": true]
        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        if fm.contents(atPath: HelperPaths.config) == data {
            if engineRunning() { return (true, "Движок работает") }
            run("/bin/launchctl", ["kickstart", target])
            return waitForEngine(4) ? (true, "Движок перезапущен") : (false, "Движок не запускается: \(lastEngineLog())")
        }
        let candidate = HelperPaths.run + "/config.next.json"
        try writeAtomically(data, to: candidate, mode: 0o600)
        let check = run(HelperPaths.singBox, ["check", "-c", candidate], timeout: 20)
        guard check.code == 0 else { return (false, "Конфиг отклонён движком: \(clip(check.output, 300))") }
        let wasRunning = engineRunning()
        guard rename(candidate, HelperPaths.config) == 0 else { return (false, "Не удалось записать конфиг") }
        // PathState starts a stopped engine as soon as config.json appears. Restart only one that was already
        // running: killing the fresh one mid-start left the TUN up with nothing behind it.
        run("/bin/launchctl", wasRunning ? ["kickstart", "-k", target] : ["kickstart", target])
        return waitForEngine(5) ? (true, "Конфиг применён") : (false, "Движок не запустился: \(lastEngineLog())")
    } catch {
        return (false, (error as? LocalizedError)?.errorDescription ?? "Не удалось собрать конфиг: \(error)")
    }
}

// MARK: pf

func pfEnabled() -> Bool { run("/sbin/pfctl", ["-s", "info"]).output.contains("Status: Enabled") }

/// The gid pf should let out: `_lanes` when it exists and the installed engine plist runs sing-box in it.
/// Anything else (an install from before the group, a half-done install) keeps the old `user 0` rule:
/// a group rule the engine doesn't run under would cut it off.
func engineGroupID() -> gid_t? {
    guard let gr = getgrnam(HelperPaths.engineGroup) else { return nil }
    let gid = gr.pointee.gr_gid
    guard gid != 0, let plist = NSDictionary(contentsOfFile: HelperPaths.enginePlist),
          plist["GroupName"] as? String == HelperPaths.engineGroup else { return nil }
    return gid
}

func applyPF(_ want: Bool) -> (ok: Bool, message: String) {
    let pfctl = "/sbin/pfctl"
    guard want else {
        run(pfctl, ["-a", HelperPaths.pfAnchor, "-F", "all"])
        if let token = fm.contents(atPath: HelperPaths.pfToken).map({ String(decoding: $0, as: UTF8.self) }), !token.isEmpty {
            run(pfctl, ["-X", token.trimmingCharacters(in: .whitespacesAndNewlines)])
        }
        _ = try? fm.removeItem(atPath: HelperPaths.pfToken)
        return (true, "Блокировка pf снята")
    }
    do { try writeAtomically(Data(KillSwitchRules.text(engineGroup: engineGroupID()).utf8), to: HelperPaths.pfRules, mode: 0o600) }
    catch {
        // Disk full: the rules file from the last run is identical text, so loading it still protects.
        guard fm.fileExists(atPath: HelperPaths.pfRules) else { return (false, "Не удалось записать правила pf") }
    }
    // Our anchor only works while the main ruleset still calls com.apple/* (another firewall may have replaced it).
    if !run(pfctl, ["-sr"]).output.contains("anchor \"com.apple/*\"") {
        log("pf: main ruleset lost the com.apple anchor, reloading /etc/pf.conf")
        run(pfctl, ["-f", "/etc/pf.conf"])
    }
    let load = run(pfctl, ["-a", HelperPaths.pfAnchor, "-f", HelperPaths.pfRules])
    guard load.code == 0 else { return (false, "pfctl отклонил правила: \(clip(load.output, 200))") }
    // Hold our own enable reference: if another app releases its token or pf is disabled, we take a new one.
    let token = fm.contents(atPath: HelperPaths.pfToken).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    let refs = run(pfctl, ["-s", "References"]).output
    let held = !token.isEmpty && refs.range(of: "\\b\(token)\\b", options: .regularExpression) != nil
    if !held || !pfEnabled() {
        let out = run(pfctl, ["-E"]).output
        if let r = out.range(of: #"Token : (\d+)"#, options: .regularExpression) {
            let t = out[r].split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if !token.isEmpty && token != t { run(pfctl, ["-X", token]) }
            try? writeAtomically(Data(t.utf8), to: HelperPaths.pfToken, mode: 0o600)
        }
    }
    guard pfEnabled() else { return (false, "pf не включился") }
    let loaded = run(pfctl, ["-a", HelperPaths.pfAnchor, "-sr"]).output
    return loaded.contains("block drop out quick all") ? (true, "pf защищает трафик") : (false, "правила pf не загрузились")
}

// MARK: System DNS

func networkServices() -> [String] {
    run("/usr/sbin/networksetup", ["-listallnetworkservices"]).output
        .split(separator: "\n").dropFirst().map(String.init).filter { !$0.hasPrefix("*") && !$0.isEmpty }
}

func flushDNS() {
    run("/usr/bin/dscacheutil", ["-flushcache"])
    run("/usr/bin/killall", ["-HUP", "mDNSResponder"])
}

/// Points every network service at the TUN resolver; remembers the originals once.
func setSystemDNS() {
    let services = networkServices()
    var changed = false
    var backup = fm.contents(atPath: HelperPaths.dnsBackup).map { String(decoding: $0, as: UTF8.self) } ?? ""
    let backedUp = Set(backup.split(separator: "\n").compactMap { $0.split(separator: "\t").first.map(String.init) })
    for svc in services {
        let current = run("/usr/sbin/networksetup", ["-getdnsservers", svc]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        if current == SingBoxConfig.tunDNS { continue }
        if !backedUp.contains(svc) {
            // An older version's tunnel address (still set right after an upgrade) is saved as "Empty", never as itself.
            backup += "\(svc)\t\(SystemDNS.backupValue(current))\n"
            // The backup goes to disk before the service changes: a helper killed mid-loop must not leave DNS
            // pointing into the tunnel with nothing to restore. If it cannot be written, leave this service alone.
            do { try writeAtomically(Data(backup.utf8), to: HelperPaths.dnsBackup, mode: 0o600) } catch { continue }
        }
        run("/usr/sbin/networksetup", ["-setdnsservers", svc, SingBoxConfig.tunDNS])
        changed = true
    }
    if changed { flushDNS() }
}

func restoreSystemDNS() {
    // Any service still pointing into the (stopped) tunnel without a backup line goes back to automatic DNS.
    // Older versions' tunnel addresses count too: an upgrade may leave one behind.
    let saved = fm.contents(atPath: HelperPaths.dnsBackup).map { String(decoding: $0, as: UTF8.self) } ?? ""
    let backedUp = Set(saved.split(separator: "\n").compactMap { $0.split(separator: "\t").first.map(String.init) })
    var reset = false
    for svc in networkServices() where !backedUp.contains(svc) {
        let current = run("/usr/sbin/networksetup", ["-getdnsservers", svc]).output
        if SystemDNS.pointsIntoTunnel(current) { run("/usr/sbin/networksetup", ["-setdnsservers", svc, "Empty"]); reset = true }
    }
    guard let data = fm.contents(atPath: HelperPaths.dnsBackup) else { if reset { flushDNS() }; return }
    var failed = ""
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
        let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { continue }
        let r = run("/usr/sbin/networksetup", ["-setdnsservers", parts[0]] + SystemDNS.restoreArguments(parts[1]))
        // A service that was removed meanwhile is gone for good; anything else is retried next run.
        if r.code != 0 && !r.output.contains("not a recognized network service") { failed += line + "\n" }
    }
    if failed.isEmpty { _ = try? fm.removeItem(atPath: HelperPaths.dnsBackup) }
    else { try? writeAtomically(Data(failed.utf8), to: HelperPaths.dnsBackup, mode: 0o600) }
    flushDNS()
}

// MARK: Apply

func apply() {
    rotateLogs()
    var state: DesiredState
    var plan: RoutingPlan?
    var notes: [String] = []
    var ok = true
    do {
        let req = try readRequest()
        state = req.state
        plan = req.plan
        try? writeAtomically(encoder.encode(state), to: lastStatePath, mode: 0o600)
    } catch InboxError.planUnreadable(let wish) {
        // The wish is readable, the plan isn't: honour on/off, keep the engine on its last good config.
        state = wish
        ok = false
        notes.append(InboxError.planUnreadable(wish).errorDescription ?? "")
        try? writeAtomically(encoder.encode(state), to: lastStatePath, mode: 0o600)
        if state.engine && fm.fileExists(atPath: HelperPaths.config) {
            if !engineRunning() { run("/bin/launchctl", ["kickstart", "system/" + HelperPaths.engineLabel]) }
        } else if state.engine {
            state.engine = false
        }
    } catch {
        // Keep enforcing whatever was applied last; never fail open because the request vanished.
        state = fm.contents(atPath: lastStatePath).flatMap { try? decoder.decode(DesiredState.self, from: $0) } ?? DesiredState()
        if case InboxError.missing = error {} else { ok = false; notes.append((error as? LocalizedError)?.errorDescription ?? "\(error)") }
        if state.engine, let data = fm.contents(atPath: HelperPaths.config), !data.isEmpty {
            // Engine stays on the last good config.
            if !engineRunning() { run("/bin/launchctl", ["kickstart", "system/" + HelperPaths.engineLabel]) }
        } else if state.engine {
            state.engine = false
        }
    }

    // pf is on whenever the engine runs (macOS has no strict routing) and, with kill switch, also when it does not.
    // Exception: kill switch off and an engine that stays down (rejected config, crash loop). Then the user's
    // choice wins and the Mac goes online directly until the engine works again; a short restart stays blocked.
    let wantPF = state.engine || state.killSwitch
    let mayOpen = state.engine && !state.killSwitch
    let wasOpen = mayOpen && fm.fileExists(atPath: engineOpenPath)
    var pfOn = false
    if wantPF && !wasOpen {
        let r = applyPF(true); pfOn = r.ok
        if !r.ok { ok = false; notes.append(r.message) }
    }
    if plan != nil || !state.engine || wasOpen {
        // (with an unreadable plan and the engine wanted on, the running engine is left alone above)
        let r = applyEngine(state.engine, plan: plan)
        if !r.ok { ok = false }
        notes.append(r.message)
    }
    var openNow = false
    if mayOpen && !engineRunning() {
        let since = (try? fm.attributesOfItem(atPath: engineDownPath)[.creationDate] as? Date) ?? nil
        if since == nil { try? writeAtomically(Data(), to: engineDownPath, mode: 0o600) }
        openNow = since.map { Date().timeIntervalSince($0) >= 25 } ?? false
    } else {
        _ = try? fm.removeItem(atPath: engineDownPath)
        _ = try? fm.removeItem(atPath: engineOpenPath)
    }
    if openNow {
        if !fm.fileExists(atPath: engineOpenPath) {
            log("engine down for 25 s with kill switch off: network opened directly")
            try? writeAtomically(Data(), to: engineOpenPath, mode: 0o600)
        }
        ok = false
        notes.append("Движок не работает, kill switch выключен: интернет идёт напрямую, без VPN")
        restoreSystemDNS()
        _ = applyPF(false); pfOn = false
    } else {
        if wasOpen && wantPF {
            // The engine is back: close the network again.
            let r = applyPF(true); pfOn = r.ok
            if !r.ok { ok = false; notes.append(r.message) }
        }
        // DNS goes back only when the engine is off on purpose. During a crash pf blocks the router's DNS anyway,
        // and restoring it would leave the Mac without DNS for up to 30 s after launchd restarts the engine.
        if state.engine { if engineRunning() { setSystemDNS() } } else { restoreSystemDNS() }
        if !wantPF { _ = applyPF(false) }
    }

    let status = HelperStatus(revision: state.revision, ok: ok, message: clip(notes.joined(separator: "; ")),
                              engine: state.engine && engineRunning(), killSwitch: pfOn, date: Date(), requested: state)
    // status.json is rewritten every run: its date is the heartbeat the app checks. The log stays quiet unless something changed.
    let previous = fm.contents(atPath: HelperPaths.status).flatMap { try? decoder.decode(HelperStatus.self, from: $0) }
    if previous.map({ ($0.revision, $0.ok, $0.message, $0.engine, $0.killSwitch, $0.version) != (status.revision, status.ok, status.message, status.engine, status.killSwitch, status.version) }) ?? true {
        log("apply r\(state.revision): \(status.ok ? "ok" : "FAIL") \(status.message)")
    }
    if let data = try? encoder.encode(status) { try? writeAtomically(data, to: HelperPaths.status, mode: 0o644) }

    // Right after boot com.apple.pfctl may reload pf behind us; check again a few times instead of waiting 30 s.
    if wantPF && !openNow && ProcessInfo.processInfo.systemUptime < 300 {
        for delay in [3.0, 8.0] {
            Thread.sleep(forTimeInterval: delay)
            if !run("/sbin/pfctl", ["-a", HelperPaths.pfAnchor, "-sr"]).output.contains("block drop out quick all") || !pfEnabled() {
                log("pf: rules missing after boot, reloading")
                _ = applyPF(true)
            }
        }
    }
}

umask(0o077)
let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "apply":
    guard getuid() == 0 else { log("apply needs root"); exit(1) }
    apply()
case "render" where args.count > 2:
    do {
        let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
        // A request must decode in full: never fall back to an empty plan.
        let isRequest = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["plan"] != nil
        let plan = isRequest ? try decoder.decode(HelperRequest.self, from: data).plan : try decoder.decode(RoutingPlan.self, from: data)
        FileHandle.standardOutput.write(try SingBoxConfig.json(plan.sanitizedForRoot()))
    } catch { log("\(error)"); exit(1) }
case "pfrules":
    print(KillSwitchRules.text(engineGroup: engineGroupID()), terminator: "")
default:
    print("usage: lanes-helper apply | render <request.json|plan.json> | pfrules")
    exit(2)
}
