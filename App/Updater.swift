import AppKit
import CryptoKit
import Foundation
import Observation

// MARK: - Updates from GitHub Releases
//
// Lanes asks GitHub for the latest release of its repository at launch, every few hours, and when the menu or a
// window opens or the Mac wakes, if the last check is over half an hour old. A release carries
// Lanes-<version>.zip (Lanes.app, maybe inside a folder) and Lanes-<version>.zip.sig: the zip's Ed25519 signature
// made with the owner's key (Tools/release-key.swift). An update is installed only when that signature checks
// against the public key below and the app inside is Lanes of exactly the announced, newer version: a hijacked
// GitHub account or a swapped download cannot push anything else to users.
//
// Installing: the new app replaces this one in place (or through the macOS admin prompt when the folder is not the
// user's). When the bundled service or engine differ from the installed ones, the service is reinstalled in the same
// step (one admin prompt). Then Lanes relaunches. Nothing is sent to GitHub but an ordinary request for the release.

@MainActor @Observable
final class Updater {
    struct Release: Equatable {
        var version: String
        var notes: String
        var zip: URL
        var signature: URL
        var size: Int
        /// The notes carry a «[critical]» line: a security or must-have fix, shown louder and never snoozed.
        var critical = false
    }

    enum Phase: Equatable {
        case idle
        case checking
        case downloading(Double)
        case installing
        case failed(String)
    }

    static let repository = "vaindeg/lanes-zero-leak-router"
    /// Ed25519 public key of the release signer (raw 32 bytes, base64).
    nonisolated static let publicKey = "F7YpCDf1LvYnLfGGl75U2CW3gzlqv72PIFP4kHYlW6Q="
    static let checkEvery: TimeInterval = 6 * 3600
    /// Opening the menu or a window, or waking the Mac, checks again once the last check is this old.
    static let staleAfter: TimeInterval = 30 * 60
    private static let snoozeKey = "updateSnoozed"      // "<version>|<unix time>"
    private static let feedKey = "updateFeed"           // test override of the release URL (signature still required)
    static let justUpdatedKey = "updateJustInstalled"   // the version installed by the last update, shown once
    private static let seenKey = "whatsNewSeen"         // the last version whose «what's new» the user has seen

    private(set) var available: Release?
    private(set) var phase: Phase = .idle
    private(set) var lastCheck: Date?
    /// Set after a manual check that found nothing newer, for the Settings line.
    private(set) var upToDate = false
    /// Hides the pop-up notice (not the corner) until the next launch or a day later.
    private(set) var snoozed = false
    /// The version just installed by an update, for a one-time "updated" notice.
    var justUpdated: String?
    /// This version, when its «what's new» is still to be shown: after any update, by the button or by hand (a new
    /// Lanes.dmg over the old one). Cleared once the user has read it.
    private(set) var whatsNew: String?

    /// Whether the root service is installed: decides if the update also reinstalls it.
    var helperInstalled: () -> Bool = { false }

    private var loop: Task<Void, Never>?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// "Update" as a verb for a new version. The table's «Обновить» means "Refresh" elsewhere in the app.
    static var updateWord: String { Lang.isEN ? "Update" : (Lang.isZH ? "更新" : "Обновить") }

    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    init(preview: Bool = false) {
        guard !preview else { return }
        let d = UserDefaults.standard
        justUpdated = d.string(forKey: Self.justUpdatedKey)
        if justUpdated != nil { d.removeObject(forKey: Self.justUpdatedKey) }
        // A first install has nothing to compare with: it only remembers the version.
        let seen = d.string(forKey: Self.seenKey)
        if seen == nil && justUpdated == nil { d.set(Self.current, forKey: Self.seenKey) }
        if justUpdated != nil || seen.map({ Self.isNewer(Self.current, than: $0) }) == true { whatsNew = Self.current }
        try? FileManager.default.removeItem(at: Self.workDir)
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            while !Task.isCancelled {
                await self?.check(manual: false)
                try? await Task.sleep(for: .seconds(Self.checkEvery))
            }
        }
        // A new version shows soon after it is out: when the user opens the menu bar menu or the window (any Lanes
        // window becoming key) and when the Mac wakes (after a pause, so the network is back first).
        let app = NotificationCenter.default
        observers.append((app, app.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfStale() }
        }))
        let ws = NSWorkspace.shared.notificationCenter
        observers.append((ws, ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                self?.checkIfStale()
            }
        }))
    }

    /// Checks unless the last check is recent. Before the first check at launch there is nothing to do: it is coming.
    func checkIfStale() {
        guard let last = lastCheck, Date().timeIntervalSince(last) >= Self.staleAfter else { return }
        Task { await check(manual: false) }
    }

    /// The user has read «what's new»: not shown again for this version.
    func whatsNewSeen() {
        whatsNew = nil
        UserDefaults.standard.set(Self.current, forKey: Self.seenKey)
    }

    /// This version's notes, put into the app by Tools/release.sh: readable offline, after any kind of update.
    static var bundledNotes: String {
        if let previewNotes { return notes(previewNotes) }
        guard let url = Bundle.main.url(forResource: "WhatsNew", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return notes(text)
    }

    static func isCritical(_ body: String) -> Bool {
        body.components(separatedBy: .newlines).contains { $0.trimmingCharacters(in: .whitespaces).lowercased() == "[critical]" }
    }

    func setPreview(_ release: Release?, phase: Phase = .idle, whatsNew: String? = nil) {
        available = release
        self.phase = phase
        self.whatsNew = whatsNew
    }

    /// Screenshots and previews: notes to show instead of the bundled ones.
    static var previewNotes: String?

    // MARK: Check

    func check(manual: Bool) async {
        if case .downloading = phase { return }
        if phase == .installing || phase == .checking { return }
        phase = .checking
        upToDate = false
        defer { if phase == .checking { phase = .idle } }
        do {
            let found = try await Self.fetchLatest()
            lastCheck = Date()
            if let r = found, Self.isNewer(r.version, than: Self.current) {
                if available?.version != r.version { snoozed = !r.critical && Self.isSnoozed(r.version) }
                available = r
            } else {
                available = nil
                upToDate = manual
            }
        } catch {
            lastCheck = Date()
            if manual { phase = .failed(L("Не удалось проверить обновления") + ": " + error.localizedDescription) }
        }
    }

    /// "Позже": the notice goes away for a day; the corner keeps the quiet reminder.
    func snooze() {
        guard let v = available?.version, available?.critical != true else { return }
        snoozed = true
        UserDefaults.standard.set("\(v)|\(Int(Date().timeIntervalSince1970))", forKey: Self.snoozeKey)
    }

    private static func isSnoozed(_ version: String) -> Bool {
        guard let s = UserDefaults.standard.string(forKey: snoozeKey) else { return false }
        let parts = s.split(separator: "|")
        guard parts.count == 2, String(parts[0]) == version, let t = Double(parts[1]) else { return false }
        return Date().timeIntervalSince1970 - t < 24 * 3600
    }

    /// The release notes in the interface language: a body may hold "[ru]", "[en]", "[zh]" sections.
    static func notes(_ body: String) -> String {
        var sections: [String: [String]] = [:]
        var current = "all"
        for line in body.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces).lowercased()
            if ["[ru]", "[en]", "[zh]"].contains(t) { current = String(t.dropFirst().dropLast()); continue }
            if t == "[critical]" { continue }
            sections[current, default: []].append(line)
        }
        let pick = sections[Lang.current] ?? sections["ru"] ?? sections["all"] ?? []
        // Plain text: markdown bullets become "•", headings and emphasis marks go.
        let lines = pick.map { raw -> String in
            var l = raw.trimmingCharacters(in: .whitespaces)
            while l.hasPrefix("#") { l.removeFirst() }
            if l.hasPrefix("- ") || l.hasPrefix("* ") { l = "• " + l.dropFirst(2) }
            return l.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(1200))
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private static var feedURL: URL {
        if let s = UserDefaults.standard.string(forKey: feedKey), let u = URL(string: s) { return u }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    private static func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpAdditionalHeaders = ["User-Agent": "Lanes/\(current)", "Accept": "application/vnd.github+json"]
        return URLSession(configuration: c)
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable { var name: String; var browser_download_url: URL; var size: Int }
        var tag_name: String
        var body: String?
        var draft: Bool?
        var prerelease: Bool?
        var assets: [Asset]
    }

    /// The latest published release, or nil when there is none (also when the repository is not public yet).
    static func fetchLatest() async throws -> Release? {
        let (data, response) = try await session().data(from: feedURL)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 200
        if code == 404 { return nil }
        guard code == 200 else { throw UpdateError.http(code) }
        let r = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard r.draft != true, r.prerelease != true else { return nil }
        let version = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
        guard version.allSatisfy({ $0.isNumber || $0 == "." }), !version.isEmpty else { return nil }
        let name = "Lanes-\(version).zip"
        guard let zip = r.assets.first(where: { $0.name == name }),
              let sig = r.assets.first(where: { $0.name == name + ".sig" }) else { return nil }
        return Release(version: version, notes: r.body ?? "", zip: zip.browser_download_url,
                       signature: sig.browser_download_url, size: zip.size, critical: isCritical(r.body ?? ""))
    }

    // MARK: Install

    enum UpdateError: LocalizedError {
        case http(Int), tooBig, badSignature, badBundle, translocated, cancelled, failed(String)
        var errorDescription: String? {
            switch self {
            case .http(let c): return L("сервер ответил \(c)")
            case .tooBig: return L("файл обновления слишком большой")
            case .badSignature: return L("подпись обновления не прошла проверку, оно не установлено")
            case .badBundle: return L("в архиве нет подходящего Lanes")
            case .translocated: return L("сначала перенесите Lanes в папку «Программы»")
            case .cancelled: return L("отменено")
            case .failed(let m): return L(m)  // a tool's last output line, or the exit code
            }
        }
    }

    static var workDir: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("app.lanes.update", isDirectory: true)
    }

    func install() async {
        guard let r = available else { return }
        if case .downloading = phase { return }
        if phase == .installing { return }
        phase = .downloading(0)
        do {
            let app = try await prepare(r)
            phase = .installing
            try await replace(with: app, helper: helperInstalled())
            UserDefaults.standard.set(r.version, forKey: Self.justUpdatedKey)
            Self.relaunch()
        } catch {
            let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            phase = .failed(L("Обновление не установлено") + ": " + text)
        }
    }

    /// Downloads, checks the signature and unpacks: the verified Lanes.app, ready to move into place.
    private func prepare(_ r: Release) async throws -> URL {
        guard r.size < 300_000_000 else { throw UpdateError.tooBig }
        let fm = FileManager.default
        let dir = Self.workDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let zipURL = dir.appendingPathComponent("update.zip")

        let (sigData, sigResponse) = try await Self.session().data(from: r.signature)
        guard (sigResponse as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { throw UpdateError.http((sigResponse as? HTTPURLResponse)?.statusCode ?? 0) }
        try await Download.file(r.zip, to: zipURL) { [weak self] p in
            Task { @MainActor in if case .downloading = self?.phase { self?.phase = .downloading(p) } }
        }

        let zipData = try Data(contentsOf: zipURL, options: .mappedIfSafe)
        guard Self.verify(zipData, signature: sigData) else { throw UpdateError.badSignature }

        let out = dir.appendingPathComponent("unpacked", isDirectory: true)
        try await Self.run("/usr/bin/ditto", ["-x", "-k", zipURL.path, out.path])
        guard let app = Self.findApp(in: out) else { throw UpdateError.badBundle }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == r.version,
              let exe = info?["CFBundleExecutable"] as? String,
              fm.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/\(exe)").path) else { throw UpdateError.badBundle }
        _ = try? await Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return app
    }

    /// Ed25519 over the whole zip. The .sig asset is the base64 signature (whitespace ignored).
    nonisolated static func verify(_ data: Data, signature: Data, publicKey: String = Updater.publicKey) -> Bool {
        let text = String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sig = Data(base64Encoded: text), let raw = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        return key.isValidSignature(sig, for: data)
    }

    /// Lanes.app at the top of the archive or one folder down ("Lanes 0.6/Lanes.app"); never a link.
    nonisolated static func findApp(in dir: URL) -> URL? {
        let fm = FileManager.default
        var candidates = [dir.appendingPathComponent("Lanes.app")]
        for sub in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where !sub.lastPathComponent.hasPrefix("__MACOSX") {
            candidates.append(sub.appendingPathComponent("Lanes.app"))
        }
        return candidates.first { url in
            var isDir: ObjCBool = false
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
                && attrs?[.type] as? FileAttributeType != .typeSymbolicLink
        }
    }

    /// The service needs reinstalling when the new bundle's service or engine differ from the installed ones.
    nonisolated static func serviceChanged(in app: URL) -> Bool {
        let pairs = [("lanes-helper", HelperPaths.root + "/bin/lanes-helper"), ("sing-box", HelperPaths.singBox)]
        return pairs.contains { name, installed in
            let new = FileManager.default.contents(atPath: app.appendingPathComponent("Contents/Resources/bin/\(name)").path)
            let old = FileManager.default.contents(atPath: installed)
            guard let new, let old else { return true }
            return SHA256.hash(data: new) != SHA256.hash(data: old)
        }
    }

    private func replace(with new: URL, helper: Bool) async throws {
        let target = Bundle.main.bundleURL
        guard !target.path.contains("/AppTranslocation/") else { throw UpdateError.translocated }
        let fm = FileManager.default
        let needService = helper && Self.serviceChanged(in: new)
        let q = AppModel.shellQuoted
        let installScript = target.appendingPathComponent("Contents/Resources/Daemon/install.sh").path

        if fm.isWritableFile(atPath: target.deletingLastPathComponent().path), fm.isWritableFile(atPath: target.path) {
            // Ours to replace: move the old copy aside, the new one in, and back on failure.
            let old = Self.workDir.appendingPathComponent("previous-\(UUID().uuidString).app")
            try fm.moveItem(at: target, to: old)
            do { try fm.moveItem(at: new, to: target) } catch {
                try? fm.moveItem(at: old, to: target)
                throw error
            }
            if needService {
                // The app is already new; if the password is not given the old service keeps working and the
                // usual "update the service" alert takes over after the relaunch.
                _ = try? await Self.runAsAdmin(q(installScript), prompt: L("Lanes обновляет системную службу. Введите пароль администратора."))
            }
        } else {
            var script = "set -e; T=\(q(target.path)); O=\"$T.lanes-old\"; rm -rf \"$O\"; OWN=$(stat -f %u:%g \"$T\"); "
                + "mv \"$T\" \"$O\"; if ! /usr/bin/ditto \(q(new.path)) \"$T\"; then rm -rf \"$T\"; mv \"$O\" \"$T\"; exit 1; fi; "
                + "chown -R \"$OWN\" \"$T\"; rm -rf \"$O\""
            if needService { script += "; \(q(installScript))" }
            try await Self.runAsAdmin(script, prompt: L("Lanes устанавливает обновление. Введите пароль администратора."))
        }
    }

    /// Runs a shell command as root through the macOS password prompt (the password never reaches Lanes).
    @discardableResult
    nonisolated static func runAsAdmin(_ shell: String, prompt: String) async throws -> String {
        let args = ["-e", "on run argv", "-e", "do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges",
                    "-e", "end run", shell, prompt]
        do { return try await run("/usr/bin/osascript", args) } catch UpdateError.failed(let m) {
            if m.contains("-128") { throw UpdateError.cancelled }
            throw UpdateError.failed(m)
        }
    }

    @discardableResult
    nonisolated static func run(_ path: String, _ args: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = out
            p.terminationHandler = { p in
                let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                if p.terminationStatus == 0 { cont.resume(returning: text) } else {
                    let last = text.split(separator: "\n").last.map(String.init) ?? "код \(p.terminationStatus)"
                    cont.resume(throwing: UpdateError.failed(String(last.prefix(300))))
                }
            }
            do { try p.run() } catch { cont.resume(throwing: error) }
        }
    }

    /// A small shell waits for this process to end, then opens the new app.
    private static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; sleep 0.3; /usr/bin/open \"$2\"",
                       "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? p.run()
        NSApplication.shared.terminate(nil)
    }
}

/// A download to a file with progress reports.
private final class Download: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var moveError: Error?

    private init(_ destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    static func file(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let d = Download(destination, progress: progress)
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "Lanes/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")"]
        c.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: c, delegate: d, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            d.continuation = cont
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                    totalBytesWritten written: Int64, totalBytesExpectedToWrite total: Int64) {
        if total > 0 { progress(min(1, Double(written) / Double(total))) }
        if written > 300_000_000 { downloadTask.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode, code != 200 {
            moveError = Updater.UpdateError.http(code)
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch { moveError = error }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let e = error ?? moveError { continuation?.resume(throwing: e) } else { continuation?.resume() }
        continuation = nil
    }
}
