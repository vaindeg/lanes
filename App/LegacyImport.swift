import Foundation
import Security

// MARK: - Settings of an earlier Lanes
//
// Two kinds of earlier Lanes may have run on this Mac:
// • the first version (system extensions, no engine). It kept its servers and app rules in
//   ~/Library/Application Support/Lanes/state.json and the server passwords in the login keychain
//   (service "app.lanes.profile"). This version uses state.json for on/off state, so the old file is
//   moved aside at launch before anything can write over it.
// • earlier engine versions: same files as now (plan.json…), loaded as they are; they had no mode chooser.
// Nothing is sent anywhere: the import only reads local files and the keychain.

/// What was found, offered once on the first launch of this version (before the mode chooser).
struct LegacySettings: Equatable {
    enum Source: Equatable { case firstVersion, earlierVersion }
    var source: Source
    /// First version: its servers and app rules.
    var profiles: [LegacyProfile] = []
    var rules: [LegacyRule] = []
    /// Earlier engine versions: what is already loaded.
    var exits = 0, apps = 0, sites = 0, subscriptions = 0

    /// First version: HTTPS proxies move over; SOCKS5 over TLS has no counterpart in the engine.
    var transferable: [LegacyProfile] { profiles.filter(\.isHTTPS) }
    var notTransferable: [LegacyProfile] { profiles.filter { !$0.isHTTPS } }
    /// App rules that point at a server that moves over.
    var transferableRules: [LegacyRule] {
        let ids = Set(transferable.map(\.id))
        return rules.filter { $0.profileID.map(ids.contains) ?? false }
    }
}

struct LegacyProfile: Decodable, Equatable {
    var id: UUID
    var name: String
    var code: String
    var transport: String
    var serverIP: String
    var port: Int
    var tlsServerName: String
    var certPinSHA256: String?
    var username: String

    var isHTTPS: Bool { transport == "httpsConnect" }

    enum CodingKeys: String, CodingKey { case id, name, code, transport, serverIP, port, tlsServerName, certPinSHA256, username }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? "Сервер"
        code = (try? c.decode(String.self, forKey: .code)) ?? ""
        transport = (try? c.decode(String.self, forKey: .transport)) ?? ""
        serverIP = try c.decode(String.self, forKey: .serverIP)
        port = try c.decode(Int.self, forKey: .port)
        tlsServerName = (try? c.decode(String.self, forKey: .tlsServerName)) ?? ""
        certPinSHA256 = try? c.decodeIfPresent(String.self, forKey: .certPinSHA256)
        username = (try? c.decode(String.self, forKey: .username)) ?? ""
    }
}

struct LegacyRule: Decodable, Equatable {
    var bundleID: String
    var bundlePath: String
    var displayName: String
    var profileID: UUID?

    enum CodingKeys: String, CodingKey { case bundleID, bundlePath, displayName, profileID }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = (try? c.decode(String.self, forKey: .bundleID)) ?? ""
        bundlePath = try c.decode(String.self, forKey: .bundlePath)
        displayName = (try? c.decode(String.self, forKey: .displayName))
            ?? URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
        profileID = try? c.decodeIfPresent(UUID.self, forKey: .profileID)
    }
}

enum LegacyImport {
    /// Where the first version's state.json is kept once moved aside.
    static let firstVersionFile = "first-version-state.json"
    /// Set once the offer was answered, so it never comes back.
    static let handledKey = "legacyImportHandled"

    private struct FirstVersionState: Decodable {
        var profiles: [LegacyProfile]
        var rules: [LegacyRule]?
    }

    /// The first version's state.json, moved out of the way of this version's state.json. Safe to call every launch.
    static func setAside(in dir: URL) {
        let fm = FileManager.default
        let state = dir.appendingPathComponent("state.json")
        guard let data = try? Data(contentsOf: state), (try? JSONDecoder().decode(FirstVersionState.self, from: data)) != nil else { return }
        var target = dir.appendingPathComponent(firstVersionFile)
        if fm.fileExists(atPath: target.path) {
            target = dir.appendingPathComponent("first-version-state-\(Int(Date().timeIntervalSince1970)).json")
        }
        try? fm.moveItem(at: state, to: target)
    }

    static func readFirstVersion(in dir: URL) -> (profiles: [LegacyProfile], rules: [LegacyRule])? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(firstVersionFile)),
              let s = try? JSONDecoder().decode(FirstVersionState.self, from: data) else { return nil }
        return (s.profiles, s.rules ?? [])
    }

    /// A first-version server password. macOS asks the user first: the item belongs to the old app.
    static func password(for id: UUID) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "app.lanes.profile",
                                    kSecAttrAccount as String: id.uuidString,
                                    kSecReturnData as String: true]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The first version's system extensions (proxy and content filter) still active. Its filter may block
    /// the apps it protected once the old proxy is gone, so the user is asked to remove them.
    static func oldExtensionsActive() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/systemextensionsctl")
        p.arguments = ["list"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "\n").contains { line in
            let l = line.lowercased()
            return (l.contains(".lanes.proxy") || l.contains(".lanes.guard")) && l.contains("activated enabled")
        }
    }
}
