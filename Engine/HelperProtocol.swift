import Foundation

/// Files shared by the app (writes `inbox/request.json`) and the root helper (writes `status/status.json`).
///
/// The app never hands root a ready config. It drops the routing plan (links, app paths, domains);
/// the helper rebuilds the config itself with fixed paths, so nothing the user process writes
/// can make root touch arbitrary files.
enum HelperPaths {
    static let root = "/Library/Application Support/Lanes"
    static let inbox = root + "/inbox"
    static let run = root + "/run"
    static let statusDir = root + "/status"
    static let singBox = root + "/bin/sing-box"
    static let request = inbox + "/request.json"
    static let config = run + "/config.json"
    static let status = statusDir + "/status.json"
    static let cache = run + "/cache.db"
    static let pfRules = run + "/pf.conf"
    static let pfToken = run + "/pf.token"
    static let dnsBackup = run + "/dns-backup.tsv"
    static let pfAnchor = "com.apple/250.Lanes"
    static let engineLabel = "app.lanes.engine"
    static let helperLabel = "app.lanes.helper"
    static let tunName = "utun199"
    static let logs = ["/Library/Logs/Lanes/engine.log", "/Library/Logs/Lanes/helper.log"]
    /// Root-owned copies of the recovery scripts: they keep working after Lanes.app is deleted.
    static let emergencyOff = root + "/bin/emergency-off.sh"
    static let uninstall = root + "/bin/uninstall.sh"
}

/// What the user wants: engine on/off, kill switch on/off.
struct DesiredState: Codable, Equatable {
    var engine = false
    var killSwitch = false
    var revision = 0

    init(engine: Bool = false, killSwitch: Bool = false, revision: Int = 0) {
        self.engine = engine; self.killSwitch = killSwitch; self.revision = revision
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        engine = try c.decodeIfPresent(Bool.self, forKey: .engine) ?? false
        killSwitch = try c.decodeIfPresent(Bool.self, forKey: .killSwitch) ?? false
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
    }
}

/// One file, so the helper never sees a new plan with an old state or the other way round.
struct HelperRequest: Codable {
    var state: DesiredState
    var plan: RoutingPlan
}

/// Just the wish from a request whose plan the helper can't decode: an "off" must still work.
struct HelperRequestState: Decodable {
    var state: DesiredState
}

/// What the helper last did.
struct HelperStatus: Codable, Equatable {
    var revision: Int
    var ok: Bool
    var message: String
    var engine: Bool
    /// The pf anchor is loaded (always while the engine runs, and while the engine is off with kill switch on).
    var killSwitch: Bool
    var date: Date
    /// Protocol version of the installed helper. Missing in helpers before proxy exits (treated as 1).
    var version: Int? = HelperStatus.currentVersion
    /// The state the helper is enforcing (engine/kill switch as requested), unlike `engine`/`killSwitch` above,
    /// which are what it observes. The app adopts this one. Missing in helpers before this field.
    var requested: DesiredState? = nil

    static let currentVersion = 10
}

extension RoutingPlan {
    enum SanitizeError: Error, LocalizedError, Equatable {
        case weakSecret
        case badExit(String)
        var errorDescription: String? {
            switch self {
            case .weakSecret: return "Секрет управления слишком короткий: переустановите настройки из приложения"
            case .badExit(let n): return "Сервер «\(n)» содержит недопустимые данные и не применён: удалите и добавьте его заново"
            }
        }
    }

    /// Forces every field that names a path or an interface and caps sizes, whatever the app sent.
    func sanitizedForRoot() throws -> RoutingPlan {
        var p = self
        p.cachePath = HelperPaths.cache
        p.tunName = HelperPaths.tunName
        guard p.controllerSecret.count >= 32 else { throw SanitizeError.weakSecret }
        if !(1024...60000).contains(p.controllerPort) { p.controllerPort = 29090 }
        if !(1024...60000).contains(p.probeBasePort) { p.probeBasePort = 37890 }
        var seen = Set<UUID>()
        p.exits = Array(p.exits.filter { seen.insert($0.id).inserted }.prefix(RoutingPlan.maxExits))
        p.apps = Array(p.apps.prefix(HelperLimits.apps))
        p.sites = Array(p.sites.prefix(HelperLimits.sites)).map { s in
            var s = s
            s.name = String(s.name.prefix(80))
            s.domains = Array(s.domains.prefix(HelperLimits.domainsPerSite)).map { String($0.prefix(300)) }
            s.onlyApps = Array(s.onlyApps.prefix(HelperLimits.onlyApps))
            return s
        }
        for i in p.exits.indices {
            p.exits[i].name = String(p.exits[i].name.prefix(80))
            // Every string that reaches the engine config is checked again here: root never trusts the app.
            do { try p.exits[i].link?.validate(); try p.exits[i].server?.validate() }
            catch { throw SanitizeError.badExit(p.exits[i].name) }
            if let g = p.exits[i].group { p.exits[i].group = Array(g.prefix(RoutingPlan.maxExits)) }
            if var px = p.exits[i].proxy {
                px.host = String(px.host.prefix(253))
                px.username = px.username.map { String($0.prefix(256)) }
                px.password = px.password.map { String($0.prefix(256)) }
                if px.kind != .http { px.tlsServerName = nil }
                if px.tlsServerName == nil { px.tlsPin = nil }
                if let n = px.tlsServerName, !ProxyServer.validServerName(n) { throw SanitizeError.badExit(p.exits[i].name) }
                if let pin = px.tlsPin, !ProxyServer.validPin(pin) { throw SanitizeError.badExit(p.exits[i].name) }
                p.exits[i].proxy = px
            }
        }
        return p
    }
}

enum KillSwitchRules {
    /// pf rules for the anchor, allow-list style. Only root (sing-box itself) reaches the internet directly;
    /// everyone else gets the tunnel, loopback and the LAN (except DNS, which must go through the tunnel).
    /// Loopback, tunnel and LAN pass with `no state`: a plain pass keeps state from the first SYN only, so the
    /// engine's replies to the app on lo0 (and the answers to connections that came in) hit `block all`.
    /// UPnP/SSDP and NAT-PMP/PCP to the router are blocked for apps: the router would tell them the home IP.
    static func text(tun: String = HelperPaths.tunName) -> String {
        let lan = SingBoxConfig.lanRanges.joined(separator: ", ")
        return """
        table <lanes_lan> const { \(lan) }
        pass out quick on lo0 all no state
        pass out quick on \(tun) all no state
        block drop out quick proto { tcp udp } from any to any port { 53 853 } user != 0
        block drop out quick proto udp from any to any port { 1900 5350 5351 } user != 0
        pass out quick from any to <lanes_lan> no state
        pass out quick proto { tcp udp } from any to any user 0
        block drop out quick all

        """
    }
}
