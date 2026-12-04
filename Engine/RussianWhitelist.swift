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
/// - December 2026 check: about 400 more Russian services opened from a US VPS exit. The ones that answered
///   403/451, a "VPN" page or nothing at all (regional governments, *.gov.ru, utilities, clinics, shops) were added,
///   with the services the official mobile-shutdown whitelist names.
/// Only the services' own domains and their own CDNs: no shared foreign CDNs (Cloudflare, CDN77, Akamai) and no
/// news media, which open fine from abroad.
enum RussianWhitelist {
    /// Name of the site group (the preset and the simple mode's hidden group).
    static let groupName = "Белые списки (Россия)"

    /// Domains by category, for the preset's description and for review.
    static let categories: [(name: String, domains: [String])] = [
        ("Госуслуги и госсервисы", [
            "gosuslugi.ru", "госуслуги.рф", "gu-st.ru", "goskey.ru",
            "nalog.ru",
            "mos.ru", "mosreg.ru", "emias.info", "gu.spb.ru", "gorzdrav.spb.ru",
            "sudrf.ru", "mos-gorsud.ru", "arbitr.ru",
            "gibdd.ru", "мвд.рф", "rosreestr.ru", "cbr.ru",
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
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "cloudpayments.ru", "genbank.ru", "homecredit.ru", "kubankredit.ru", "lifepay.ru", "modulbank.ru",
            "moneta.ru", "novikom.ru", "ofd.ru", "platron.ru", "prodamus.ru", "pskb.com", "rncb.ru", "robokassa.ru",
            "skbbank.ru", "sravni.ru", "taxcom.ru", "tkbbank.ru", "uniteller.ru", "vbrr.ru", "vtb24.ru",
            "wb-bank.ru",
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
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "5post.ru", "av.ru", "chizhik.club", "detmir.ru", "dixy.ru", "globus.ru", "goldapple.ru", "hoff.ru",
            "kari.com", "korablik.ru", "lmru.tech", "maxidom.ru", "metro-cc.ru", "monetka.ru", "okeydostavka.ru",
            "okmarket.ru", "petrovich.ru", "podrygka.ru", "r-ulybka.ru", "rivegauche.ru", "sima-land.ru",
            "sportmaster.ru", "technopark.ru", "utkonos.ru", "winelab.ru",
        ]),
        ("Яндекс, доставка и такси", [
            "yandex.ru", "ya.ru", "yandex.net", "yastatic.net",
            "go.yandex", "taxi.yandex", "eda.yandex", "lavka.yandex", "yadi.sk",
            "samokat.ru", "kuper.ru", "sbermarket.ru", "cdek.ru",
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "belkacar.ru", "burgerkingrus.ru", "citydrive.ru", "delimobil.ru", "dodopizza.ru", "dostavista.ru",
            "karavaevi.ru", "rostics.ru", "taximaxim.ru", "turbopages.org", "vkusnoitochka.ru", "yandex.cloud",
            "yandex.com", "yandex.st", "yandexcloud.net",
        ]),
        ("Соцсети и почта", [
            "vk.com", "vk.ru", "vk.me", "vkontakte.ru", "vkvideo.ru", "userapi.com", "vkuser.net", "vk-cdn.net",
            "vkuseraudio.net", "vkuservideo.net", "vk-portal.net", "mvk.com",
            "ok.ru", "odnoklassniki.ru", "mycdn.me",
            "mail.ru", "imgsmail.ru",
            "max.ru", "oneme.ru",
            "dzen.ru",
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "cdn-vk.ru", "dzeninfra.ru", "mradx.net", "okcdn.ru", "rambler.ru", "vk.cc",
        ]),
        ("Видео и кино", [
            "rutube.ru", "rtbcdn.ru",
            "kinopoisk.ru", "okko.tv", "ivi.ru", "ivi.tv", "wink.ru", "premier.one", "start.ru", "kion.ru", "more.tv",
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "1tv.ru", "khl.ru", "litres.ru", "matchtv.ru", "ntv.ru", "ren.tv", "rustore.ru", "rutubelist.ru",
            "smotrim.ru", "vitrina.tv", "vkplay.ru",
        ]),
        ("Операторы связи", [
            "mts.ru", "beeline.ru", "megafon.ru", "tele2.ru", "t2.ru", "yota.ru",
            "rt.ru", "rostelecom.ru", "domru.ru", "ttk.ru", "sbermobile.ru", "motivtelecom.ru",
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "dom.ru", "ertelecom.ru", "letai.ru", "megafon.tv", "mgts.ru", "ufanet.ru", "vtbmobile.ru",
        ]),
        ("Транспорт и почта", [
            "rzd.ru", "rzd-bonus.ru", "onelya.ru",
            "aeroflot.ru", "pobeda.aero", "tutu.ru",
            "pochta.ru", "russianpost.ru", "dellin.ru",
            "2gis.ru", "2gis.com",
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "aviasales.ru", "avs.io", "busfor.ru", "central-ppk.ru", "dpd.ru", "fpc.ru", "gismeteo.ru",
            "gpnbonus.ru", "grandtrain.ru", "mosmetro.ru", "nordwindairlines.ru", "pecom.ru", "platon.ru", "s7.ru",
            "sberlogistics.ru", "sletat.ru", "sutochno.ru", "svo.aero", "travelata.ru", "ufs-online.ru", "utair.ru",
            "velobike.ru", "whoosh-bike.ru",
        ]),
        ("Работа и справочники", [
            "hh.ru", "hhcdn.ru", "consultant.ru",
            // Added December 2026: refused or timed out from a foreign IP, or on the official whitelist.
            "1c.ru", "bitrix.info", "bkvet.ru", "dzvr.ru", "evotor.ru", "hrlink.ru", "kontur.ru", "rabota.ru",
            "refocus.ru", "rosagroleasing.ru", "rosatom.ru", "rosneft.ru", "rostec.ru", "ruwiki.ru", "saby.ru",
            "sbis.ru", "tensor.ru", "trueconf.ru", "yadro.ru", "zarplata.ru",
        ]),
        ("Регионы и ведомства", [
            "49gov.ru", "admhmao.ru", "admin-smolensk.ru", "admlr.lipetsk.ru", "admtyumen.ru", "ako.ru",
            "altairegion22.ru", "astrobl.ru", "auth-nsdi.ru", "bashkortostan.ru", "belregion.ru", "bryanskobl.ru",
            "cap.ru", "chestnyznak.ru", "cikrf.ru", "crpt.ru", "donland.ru", "dvinaland.ru", "e-mordovia.ru",
            "egov66.ru", "fedresurs.ru", "fss.ru", "gov-murman.ru", "gov.ru", "gov.spb.ru", "gov39.ru",
            "government-nnov.ru", "government.ru", "govvrn.ru", "irkobl.ru", "ivanovoobl.ru", "izbirkom.ru",
            "kamgov.ru", "khabkrai.ru", "kirovreg.ru", "krasnodar.ru", "kremlin.ru", "krskstate.ru", "kurganobl.ru",
            "lenobl.ru", "midural.ru", "novreg.ru", "nso.ru", "omskportal.ru", "onf.ru", "orel-region.ru",
            "orenburg-gov.ru", "permkrai.ru", "petersburgedu.ru", "pnzreg.ru", "pravmin74.ru", "primorsky.ru",
            "pskov.ru", "r-19.ru", "reestr-zalogov.ru", "res-nsdi.ru", "rkomi.ru", "samregion.ru", "stavregion.ru",
            "tatar.ru", "tatarstan.ru", "trudvsem.ru", "tularegion.ru", "tverreg.ru", "udmurt.ru", "ulgov.ru",
            "volgograd.ru", "vologda-oblast.ru", "vsrf.ru", "yanao.ru", "yarregion.ru", "объясняем.рф",
            "честныйзнак.рф",
        ]),
        ("Образование", [
            "bolshayaperemena.online", "dobro.ru", "edu.ru", "eljur.ru", "foxford.ru", "geekbrains.ru",
            "infourok.ru", "lizaalert.org", "myrosmol.ru", "rsv.ru", "sberclass.ru", "sferum.ru", "sirius.online",
            "skillbox.ru", "skyeng.ru", "skysmart.ru", "sochisirius.ru", "tvoyhod.online", "znanierussia.ru",
            "будьвдвижении.рф",
        ]),
        ("Медицина и аптеки", [
            "asna.ru", "citilab.ru", "eapteka.ru", "farmlend.ru", "fdoctor.ru", "kdl.ru", "mamadeti.ru", "medsi.ru",
            "planetazdorovo.ru", "smclinic.ru", "stolichki.ru", "zdorov.ru", "zdravcity.ru",
        ]),
        ("ЖКХ", [
            "esplus.ru", "kvartplata.info", "mosgaz.ru", "mosoblgaz.ru", "mosvodokanal.ru", "pes.spb.ru",
            "rosseti.ru", "tns-e.ru",
        ]),
        ("Страхование", [
            "alfastrah.ru", "makc.ru", "reso.ru", "sogaz.ru", "soglasie.ru", "vsk.ru",
        ]),
        ("Объявления и недвижимость", [
            "auto.ru", "cdn-cian.ru", "cian.ru", "pik.ru", "profi.ru", "samolet.ru", "youla.ru",
        ]),
    ]

    /// All domains, de-duplicated, in category order.
    static var domains: [String] {
        var seen = Set<String>()
        return categories.flatMap(\.domains).filter { seen.insert($0).inserted }
    }
}
