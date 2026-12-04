import Foundation
import Observation

/// Whether an app shows web pages through WebKit. Such pages are loaded by macOS's own WebKit process
/// (com.apple.WebKit.Networking), not by the app: a per-app rule does not catch that traffic, which takes the
/// default route instead (Safari is the extreme case). Read from the main executable's Mach-O load commands,
/// once per app and off the main thread; views only read the cache.
@MainActor @Observable
final class WebKitCheck {
    static let shared = WebKitCheck()

    /// Bundle path → links WebKit.framework.
    private var results: [String: Bool] = [:]
    @ObservationIgnored private var pending = Set<String>()

    /// The cached answer; nil until the app has been read (that starts here, in the background).
    func linksWebKit(_ bundlePath: String) -> Bool? {
        if let r = results[bundlePath] { return r }
        if !pending.contains(bundlePath) {
            pending.insert(bundlePath)
            Task.detached(priority: .utility) {
                let r = Self.read(bundlePath)
                await MainActor.run {
                    self.pending.remove(bundlePath)
                    self.results[bundlePath] = r
                }
            }
        }
        return nil
    }

    /// After «Обновить список»: apps may have been updated, read them again when next asked.
    func forget() { results = [:] }

    // MARK: Mach-O

    nonisolated static func read(_ bundlePath: String) -> Bool {
        guard let exe = Bundle(path: bundlePath)?.executableURL, let fh = try? FileHandle(forReadingFrom: exe) else { return false }
        defer { try? fh.close() }
        guard let head = read(fh, at: 0, count: 8), head.count == 8 else { return false }
        let magicBE = head.be32(0)
        if magicBE == 0xCAFEBABE || magicBE == 0xCAFEBABF {
            // Universal binary: the slice of this Mac's architecture, else the first one.
            let wide = magicBE == 0xCAFEBABF
            let n = Int(min(head.be32(4), 16))
            let entry = wide ? 32 : 20
            guard let table = read(fh, at: 8, count: n * entry), table.count == n * entry else { return false }
            var offsets: [(cpu: UInt32, offset: UInt64)] = []
            for i in 0..<n {
                let b = i * entry
                let cpu = table.be32(b)
                let offset = wide ? table.be64(b + 8) : UInt64(table.be32(b + 8))
                offsets.append((cpu, offset))
            }
            #if arch(arm64)
            let mine: UInt32 = 0x0100000C
            #else
            let mine: UInt32 = 0x01000007
            #endif
            guard let slice = offsets.first(where: { $0.cpu == mine }) ?? offsets.first else { return false }
            return thin(fh, at: slice.offset)
        }
        return thin(fh, at: 0)
    }

    /// One Mach-O image at `base`: does a dylib load command name WebKit.framework?
    private nonisolated static func thin(_ fh: FileHandle, at base: UInt64) -> Bool {
        guard let h = read(fh, at: base, count: 32), h.count == 32 else { return false }
        let magic = h.le32(0)
        guard magic == 0xFEEDFACF || magic == 0xFEEDFACE else { return false }
        let headerSize: UInt64 = magic == 0xFEEDFACF ? 32 : 28
        let ncmds = Int(h.le32(16)), size = Int(h.le32(20))
        guard ncmds > 0, ncmds < 10_000, size > 0, size < 8 << 20,
              let cmds = read(fh, at: base + headerSize, count: size), cmds.count == size else { return false }
        // LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB, LC_LAZY_LOAD_DYLIB, LC_LOAD_UPWARD_DYLIB.
        let dylib: Set<UInt32> = [0xC, 0x8000_0018, 0x8000_001F, 0x20, 0x8000_0023]
        var at = 0
        for _ in 0..<ncmds {
            guard at + 12 <= size else { break }
            let cmd = cmds.le32(at), cmdSize = Int(cmds.le32(at + 4))
            guard cmdSize >= 8, at + cmdSize <= size else { break }
            if dylib.contains(cmd) {
                let nameOffset = Int(cmds.le32(at + 8))
                if nameOffset < cmdSize {
                    let bytes = cmds[(cmds.startIndex + at + nameOffset)..<(cmds.startIndex + at + cmdSize)]
                    let name = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
                    if name.contains("/WebKit.framework/") { return true }
                }
            }
            at += cmdSize
        }
        return false
    }

    private nonisolated static func read(_ fh: FileHandle, at offset: UInt64, count: Int) -> Data? {
        do {
            try fh.seek(toOffset: offset)
            return try fh.read(upToCount: count)
        } catch { return nil }
    }
}

private extension Data {
    func le32(_ i: Int) -> UInt32 {
        let b = startIndex + i
        return UInt32(self[b]) | UInt32(self[b + 1]) << 8 | UInt32(self[b + 2]) << 16 | UInt32(self[b + 3]) << 24
    }
    func be32(_ i: Int) -> UInt32 {
        let b = startIndex + i
        return UInt32(self[b]) << 24 | UInt32(self[b + 1]) << 16 | UInt32(self[b + 2]) << 8 | UInt32(self[b + 3])
    }
    func be64(_ i: Int) -> UInt64 { UInt64(be32(i)) << 32 | UInt64(be32(i + 4)) }
}
