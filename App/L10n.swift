import Foundation

// MARK: - Interface language (RU / EN / ZH)
//
// The code keeps writing Russian; `L("…")` turns it into English or Simplified Chinese when the user picked one in
// Settings. Plain strings are looked up as they are. Strings built with interpolation are matched against templates
// in which "%@" stands for any piece (`L("Выход «\(name)» удалён")` matches "Выход «%@» удалён"), and the
// pieces are translated too when they are known strings themselves ("Напрямую" → "Direct").
// Anything not in the table stays Russian. Chinese falls back to English for a key that has no Chinese yet.
// Log-file lines never go through here: only what is on screen.
// Views re-render on a switch because RootView and the menu bar view are keyed by the language.

enum Lang {
    static let key = "lang"
    /// "ru", "en" or "zh" (the values stored under `key`); anything else counts as Russian.
    static var current: String {
        switch UserDefaults.standard.string(forKey: key) {
        case "en": return "en"
        case "zh": return "zh"
        default: return "ru"
        }
    }
    static var isRU: Bool { current == "ru" }
    static var isEN: Bool { current == "en" }
    static var isZH: Bool { current == "zh" }
}

/// Russian in, the current interface language out.
func L(_ ru: String) -> String {
    switch Lang.current {
    case "en": return L10n.english(ru)
    case "zh": return L10n.chinese(ru)
    default: return ru
    }
}

enum L10n {
    static func english(_ ru: String) -> String { en.translate(ru) }
    static func chinese(_ ru: String) -> String { zh.translate(ru) }

    private static let en = Translator(table)
    private static let zh = Translator(chineseTable)

    /// One target language: exact strings, templates and a cache of the strings built from them.
    private final class Translator: @unchecked Sendable {
        private let exact: [String: String]
        /// Most specific first, so "Выход «%@» удалён" wins over "%@ удалён".
        private let templates: [Template]
        private let cache = Cache()

        init(_ pairs: [(String, String)]) {
            exact = Dictionary(pairs.filter { !$0.0.contains("%@") }, uniquingKeysWith: { a, _ in a })
            templates = pairs.compactMap { Template(ru: $0.0, out: $0.1) }.sorted { $0.weight > $1.weight }
        }

        func translate(_ ru: String, depth: Int = 0) -> String {
            if let e = exact[ru] { return e }
            // Deep enough for messages joined from many pieces, such as a subscription summary with its skipped
            // servers: each joined piece costs a level, and every level works on shorter text.
            guard depth < 16, ru.unicodeScalars.contains(where: { (0x0400...0x04FF).contains($0.value) }) else { return ru }
            if depth == 0, let hit = cache.get(ru) { return hit }
            var out = ru
            for t in templates where ru.contains(t.anchor) {
                if let parts = t.match(ru) {
                    out = t.fill(parts.map { translate($0, depth: depth + 1) })
                    break
                }
            }
            if depth == 0 { cache.set(ru, out) }
            return out
        }
    }

    private struct Template {
        let regex: NSRegularExpression
        /// The text in the target language.
        let out: String
        /// The longest fixed piece: a cheap test before the regex.
        let anchor: String
        let weight: Int

        init?(ru: String, out: String) {
            let pieces = ru.components(separatedBy: "%@")
            guard pieces.count > 1 else { return nil }
            let pattern = "^" + pieces.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "(.*?)") + "$"
            guard let r = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
            regex = r
            self.out = out
            anchor = pieces.max(by: { $0.count < $1.count }) ?? ""
            weight = pieces.reduce(0) { $0 + $1.count }
        }

        func match(_ s: String) -> [String]? {
            let ns = s as NSString
            guard let m = regex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
            return (1..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }

        /// "%@" in order, or "%1$@", "%2$@" when the target language's order differs.
        func fill(_ parts: [String]) -> String {
            if out.contains("$@") {
                var s = out
                for (i, p) in parts.enumerated() { s = s.replacingOccurrences(of: "%\(i + 1)$@", with: p) }
                return s
            }
            let pieces = out.components(separatedBy: "%@")
            var s = pieces[0]
            for i in 1..<pieces.count { s += (i - 1 < parts.count ? parts[i - 1] : "") + pieces[i] }
            return s
        }
    }

    private final class Cache: @unchecked Sendable {
        private var store: [String: String] = [:]
        private let lock = NSLock()
        func get(_ k: String) -> String? { lock.lock(); defer { lock.unlock() }; return store[k] }
        func set(_ k: String, _ v: String) {
            lock.lock(); defer { lock.unlock() }
            if store.count > 4000 { store.removeAll() }
            store[k] = v
        }
    }

    /// Russian → English. Keys with "%@" are templates.
    static let table: [(String, String)] = L10nTable.pairs + L10nTable.vpnPairs + L10nTable.brandPairs + L10nTable.menuPairs + L10nTable.modePairs + L10nTable.migratePairs + L10nTable.updatePairs + L10nTable.errorPairs + L10nTable.appPairs + L10nTable.linksPairs
        + L10nTable.uiPairs

    /// Russian → Simplified Chinese, parallel to `table` (same keys; see L10nTableZH*.swift).
    static let zhTable: [(String, String)] = L10nTable.zhPairs + L10nTable.zhVPNPairs + L10nTable.zhBrandPairs + L10nTable.zhMenuPairs + L10nTable.zhModePairs + L10nTable.zhMigratePairs + L10nTable.zhUpdatePairs + L10nTable.zhErrorPairs + L10nTable.zhAppPairs + L10nTable.zhLinksPairs
        + L10nTable.zhUiPairs

    /// What the Chinese translator works from: every key of `table`, in Chinese, or in English while a key has no
    /// Chinese yet.
    static let chineseTable: [(String, String)] = {
        let zh = Dictionary(zhTable, uniquingKeysWith: { a, _ in a })
        return table.map { ($0.0, zh[$0.0] ?? $0.1) }
    }()
}
