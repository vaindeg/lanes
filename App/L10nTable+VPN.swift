// Russian → English for the VPN (exits) screen redesign. Same format as L10nTable.pairs.
extension L10nTable {
    static let vpnPairs: [(String, String)] = [
        // Counted words (see `Plural.count`): one Russian form per key, English plural after 1.
        ("%@ сервер", "%@ server"),
        ("%@ сервера", "%@ servers"),
        ("%@ серверов", "%@ servers"),
        ("%@ приложение", "%@ app"),
        ("%@ приложения", "%@ apps"),
        ("%@ приложений", "%@ apps"),
        ("%@ сайт", "%@ site"),
        ("%@ сайта", "%@ sites"),
        ("%@ сайтов", "%@ sites"),

        // Summary row and section headers
        ("%@ из %@ в работе", "%@ of %@ online"),
        ("ещё не проверены", "not checked yet"),
        ("средняя задержка %@", "avg latency %@"),
        ("средний пинг %@", "avg ping %@"),
        ("Название раздела", "Section name"),
        ("перетащите, чтобы изменить порядок", "drag to reorder"),
        ("не обновилась", "update failed"),

        // Cards
        ("авто", "auto"),
        ("нет в подписке", "not in subscription"),
        ("Подписка больше не выдаёт этот сервер. Он остался, потому что его используют. Можно удалить.",
         "The subscription no longer lists this server. It was kept because something uses it. You can delete it."),

        // Subscription refresh: servers it no longer lists
        ("удалено (нет в подписке): %@", "removed (no longer in the subscription): %@"),
        ("нет в подписке, но используются: %@", "not in the subscription but in use: %@"),
        ("Подписка «%@»: удалён сервер «%@»: его больше нет в подписке", "Subscription “%@”: server “%@” removed: it is no longer in the subscription"),
    ]
}
