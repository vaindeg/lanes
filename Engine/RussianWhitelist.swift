import Foundation

/// «Белые списки»: Russian sites that refuse or break for visitors from abroad (banks, state services,
/// marketplaces, VK...). Sent straight from the home IP: in the simple mode by its «Белые списки» toggle, in the
/// advanced mode as a ready-made site group preset on the Web screen.
///
/// Every entry is a domain suffix (covers its subdomains). Keep the list within `HelperLimits.domainsPerSite`.
///
/// Why these (checked December 2026):
/// - Since 15 April 2026 Минцифры's guideline asks banks, marketplaces and big IT services to turn away visitors
///   whose IP is foreign or looks like a VPN (hosting ranges, geo mismatch); press reports name Сбер, Т-Банк, ВТБ,
///   Альфа, Ozon, Wildberries, Мегамаркет, Магнит, VK, Яндекс (Go, Еда, Музыка), Кинопоиск, Okko, Иви, РЖД,
///   Пятёрочка, Перекрёсток, Лемана Про, ВкусВилл, Туту. A VPN exit, even a Russian one, gets refused there.
/// - Blocked for any foreign IP before that: РЖД (since 2022), Госуслуги and ФНС at times, mos.ru, mosreg.ru,
///   ФССП, Росреестр, Почта России, Мосэнергосбыт, ПЭСК, Автодор, ЕИРЦ МО, Горздрав СПб (the community
///   "Russia outside" list, early 2026).
/// - Bank antifraud flags foreign and datacenter IPs: logins abroad get extra checks or a residency question.
/// - The rest are what the Минцифры mobile-shutdown whitelist (2025–2026) treats as everyday services: operators'
///   accounts, delivery, streaming, hh.ru, 2ГИС. Russian users need them from the home IP anyway.
/// Only the services' own domains and their own CDNs: no shared foreign CDNs (Cloudflare, CDN77, Akamai) and no
/// news media, which open fine from abroad.
enum RussianWhitelist {
    /// Name of the site group (the preset and the simple mode's hidden group).
    static let groupName = "Белые списки (Россия)"

    /// Domains by category, for the preset's description and for review.
    static let categories: [(name: String, domains: [String])] = [
        ("Госуслуги и госсервисы", [
            "gosuslugi.ru", "госуслуги.рф", "gu-st.ru", "goskey.ru",
            "nalog.gov.ru", "nalog.ru",
            "mos.ru", "mosreg.ru", "emias.info", "gu.spb.ru", "gorzdrav.spb.ru",
            "fssp.gov.ru", "sfr.gov.ru", "pfr.gov.ru", "sudrf.ru", "mos-gorsud.ru", "arbitr.ru",
            "gibdd.ru", "мвд.рф", "rosreestr.gov.ru", "rosreestr.ru", "cbr.ru",
            "mosenergosbyt.ru", "pesc.ru", "мособлеирц.рф", "avtodor-tr.ru",
        ]),
        ("Банки и платежи", [
            "sberbank.ru", "sber.ru", "sberbank.com", "domclick.ru",
            "tbank.ru", "tinkoff.ru", "cdn-tinkoff.ru", "tcsbank.ru",
            "vtb.ru", "open.ru",
            "alfabank.ru", "alfabank.servicecdn.ru",
            "gazprombank.ru", "raiffeisen.ru", "rshb.ru", "psbank.ru",
            "sovcombank.ru", "halvacard.ru", "mkb.ru", "pochtabank.ru", "mtsbank.ru",
            "rosbank.ru", "uralsib.ru", "akbars.ru", "bspb.ru",
            "yoomoney.ru", "yookassa.ru", "nspk.ru", "mironline.ru", "moex.com",
        ]),
        ("Маркетплейсы и магазины", [
            "ozon.ru", "ozone.ru", "ozonusercontent.com",
            "wildberries.ru", "wb.ru", "wbbasket.ru", "wbstatic.net",
            "avito.ru", "avito.st",
            "megamarket.ru", "sbermegamarket.ru",
            "lamoda.ru", "lmcdn.ru",
            "dns-shop.ru", "mvideo.ru", "eldorado.ru", "citilink.ru",
            "magnit.ru", "mm.ru", "5ka.ru", "perekrestok.ru", "x5.ru", "lenta.com", "vkusvill.ru", "auchan.ru",
            "lemanapro.ru", "leroymerlin.ru", "vseinstrumenti.ru", "emex.ru",
        ]),
        ("Яндекс, доставка и такси", [
            "yandex.ru", "ya.ru", "yandex.net", "yastatic.net",
            "go.yandex", "taxi.yandex", "eda.yandex", "lavka.yandex", "yadi.sk", "disk.yandex.com",
            "samokat.ru", "kuper.ru", "sbermarket.ru", "cdek.ru",
        ]),
        ("Соцсети и почта", [
            "vk.com", "vk.ru", "vk.me", "vkontakte.ru", "vkvideo.ru", "userapi.com", "vkuser.net", "vk-cdn.net",
            "vkuseraudio.net", "vkuservideo.net", "vk-portal.net", "mvk.com",
            "ok.ru", "odnoklassniki.ru", "mycdn.me",
            "mail.ru", "imgsmail.ru",
            "max.ru", "oneme.ru",
            "dzen.ru",
        ]),
        ("Видео и кино", [
            "rutube.ru", "rtbcdn.ru",
            "kinopoisk.ru", "okko.tv", "ivi.ru", "ivi.tv", "wink.ru", "premier.one", "start.ru", "kion.ru", "more.tv",
        ]),
        ("Операторы связи", [
            "mts.ru", "beeline.ru", "megafon.ru", "tele2.ru", "t2.ru", "yota.ru",
            "rt.ru", "rostelecom.ru", "domru.ru", "ttk.ru", "sbermobile.ru", "motivtelecom.ru",
        ]),
        ("Транспорт и почта", [
            "rzd.ru", "rzd-bonus.ru", "onelya.ru",
            "aeroflot.ru", "pobeda.aero", "tutu.ru",
            "pochta.ru", "russianpost.ru", "dellin.ru",
            "2gis.ru", "2gis.com",
        ]),
        ("Работа и справочники", [
            "hh.ru", "hhcdn.ru", "consultant.ru",
        ]),
    ]

    /// All domains, de-duplicated, in category order.
    static var domains: [String] {
        var seen = Set<String>()
        return categories.flatMap(\.domains).filter { seen.insert($0).inserted }
    }
}
