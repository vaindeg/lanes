import Foundation

/// Some apps do their networking in programs that live outside their bundle, so a rule for the bundle
/// alone misses them: Claude runs Claude Code from ~/Library/Application Support/Claude/claude-code,
/// ChatGPT runs Codex helpers from ~/.codex. Each such folder gets the app's rule too.
enum AppCompanions {
    static func paths(for bundleID: String) -> [String] {
        let home = NSHomeDirectory()
        switch bundleID {
        case "com.anthropic.claudefordesktop":
            return [home + "/Library/Application Support/Claude/claude-code"]
        case "com.openai.codex", "com.openai.chat":
            return [home + "/.codex"]
        default:
            return []
        }
    }

    /// The plan as the helper should see it: companion folders added next to their apps.
    static func expand(_ plan: RoutingPlan) -> RoutingPlan {
        var p = plan
        var ids = Dictionary(plan.apps.map { ($0.bundlePath, $0.bundleID) }, uniquingKeysWith: { a, _ in a })
        // Apps named only in a site rule have no app rule to take the bundle id from: read it from the bundle.
        for path in Set(plan.sites.flatMap(\.onlyApps)) where ids[path] == nil {
            if let id = Bundle(path: path)?.bundleIdentifier { ids[path] = id }
        }
        for app in plan.apps {
            for path in paths(for: app.bundleID) where !p.apps.contains(where: { $0.bundlePath == path }) {
                p.apps.append(AppRoute(bundlePath: path, bundleID: app.bundleID + ".companion",
                                       displayName: app.displayName + " (фоновые программы)", target: app.target))
            }
        }
        for i in p.sites.indices where !p.sites[i].onlyApps.isEmpty {
            for app in p.sites[i].onlyApps {
                for path in paths(for: ids[app] ?? "") where !p.sites[i].onlyApps.contains(path) {
                    p.sites[i].onlyApps.append(path)
                }
            }
        }
        return p
    }
}
