import Foundation

// Interface tables: every Russian key once, a Chinese text for every key, placeholders kept.
// swiftc -target "$(uname -m)-apple-macos14.0" App/L10n*.swift Tests/L10n/main.swift -o build/l10n-tests && build/l10n-tests

var failures = 0
func check(_ cond: Bool, _ name: String) { if cond { print("ok  ", name) } else { print("FAIL", name); failures += 1 } }

func duplicates(_ pairs: [(String, String)]) -> [String] {
    var seen = Set<String>(), dups: [String] = []
    for (k, _) in pairs where !seen.insert(k).inserted { dups.append(k) }
    return dups
}
/// Placeholders of a text: "%@" count, or the set of "%n$@" indexes when the text reorders them.
func slots(_ s: String) -> Int {
    let positional = (1...9).filter { s.contains("%\($0)$@") }
    return positional.isEmpty ? s.components(separatedBy: "%@").count - 1 : positional.count
}
func hasCyrillic(_ s: String) -> Bool { s.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } }

let ru = L10n.table.map(\.0)
let zh = Dictionary(L10n.zhTable, uniquingKeysWith: { a, _ in a })
let keys = Set(ru)

let dupEN = duplicates(L10n.table)
check(dupEN.isEmpty, "no duplicate keys in the English table \(dupEN)")
let dupZH = duplicates(L10n.zhTable)
check(dupZH.isEmpty, "no duplicate keys in the Chinese table \(dupZH)")

let missing = ru.filter { zh[$0] == nil }
check(missing.isEmpty, "every key has Chinese (\(keys.count - Set(missing).count) of \(keys.count))")
for k in missing { print("     missing zh:", k) }

let stale = L10n.zhTable.map(\.0).filter { !keys.contains($0) }
check(stale.isEmpty, "no Chinese key that is not in the English table")
for k in stale { print("     stale zh:", k) }

let badSlots = L10n.zhTable.filter { slots($0.0) != slots($0.1) }
check(badSlots.isEmpty, "Chinese keeps every %@ placeholder")
for (k, v) in badSlots { print("     slots:", k, "→", v) }

let enSlots = L10n.table.filter { slots($0.0) != slots($0.1) }
check(enSlots.isEmpty, "English keeps every %@ placeholder")

let cyr = L10n.zhTable.filter { hasCyrillic($0.1) }
check(cyr.isEmpty, "no Russian left in the Chinese texts")
for (k, v) in cyr { print("     cyrillic:", k, "→", v) }

// The engine, both languages.
check(L10n.english("Напрямую") == "Direct", "en exact")
check(L10n.chinese("Напрямую") == "直连", "zh exact")
check(L10n.chinese("Белые списки (Россия)") == "白名单（俄罗斯）", "zh whitelist group")
check(L10n.chinese("Сервер «Германия» удалён") == "服务器“Германия”已删除", "zh template keeps an unknown piece")
check(L10n.chinese("Сайты «Госуслуги» → Напрямую") == "网站“Gosuslugi” → 直连", "zh template translates known pieces")
check(L10n.english("Сайты «Госуслуги» → Напрямую") == "Websites “Gosuslugi” → Direct", "en template translates known pieces")
check(L10n.chinese("12 серверов") == "12 个服务器", "zh counted word")
check(L10n.english("1 сервер") == "1 server" && L10n.english("3 сервера") == "3 servers", "en counted word")
check(L10n.chinese("6 из 8 в работе") == "6/8 在线" && L10n.english("6 из 8 в работе") == "6 of 8 online", "summary template")
check(L10n.english("Сервер") == "Server" && L10n.chinese("Серверы") == "服务器", "server words")
check(L10n.chinese("Lanes") == "Lanes", "zh leaves non-Russian text alone")
check(L10n.chinese("Совсем новая строка") == "Совсем новая строка", "zh leaves an unknown string Russian")

// Lang reads the stored value; anything unknown is Russian. Set in the volatile argument domain: nothing is saved.
func setLang(_ v: String) { UserDefaults.standard.setVolatileDomain([Lang.key: v], forName: UserDefaults.argumentDomain) }
for (stored, expect) in [("zh", "zh"), ("en", "en"), ("ru", "ru"), ("de", "ru")] {
    setLang(stored)
    check(Lang.current == expect && Lang.isRU == (expect == "ru") && Lang.isEN == (expect == "en") && Lang.isZH == (expect == "zh"),
          "Lang for \"\(stored)\"")
}
setLang("zh")
check(L("Настройки") == "设置", "L() in Chinese")
setLang("en")
check(L("Настройки") == "Settings", "L() in English")
UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)

print(failures == 0 ? "all passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
