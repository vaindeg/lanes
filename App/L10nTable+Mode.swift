import Foundation

/// English for the two modes: the mode chooser, «Главная» of the simple mode, its tour, the mode switch in Settings.
/// «Белые списки» itself is in brandPairs.
extension L10nTable {
    static let modePairs: [(String, String)] = [
        // Mode chooser
        ("Выберите режим", "Choose a mode"),
        ("Обычный", "Simple"),
        ("Продвинутый", "Advanced"),
        ("Обычный VPN с бесплатными белыми списками и без утечек реального IP.",
         "A regular VPN with free whitelists and no leaks of your real IP."),
        ("Полный контроль: какой IP видит каждый сайт и приложение, весь трафик под контролем. Для опытных пользователей и строгой анонимности.",
         "Full control: which IP every site and app sees, all traffic under control. For experienced users and strict anonymity."),
        ("Режим можно сменить в любой момент в настройках", "You can change the mode in Settings at any time"),

        // Settings: mode switch
        ("Режим", "Mode"),
        ("Включить обычный режим?", "Switch to Simple mode?"),
        ("Включить продвинутый режим?", "Switch to Advanced mode?"),
        ("Включить", "Switch"),
        ("Ваши серверы, приложения и сайты сохранятся. В обычном режиме весь трафик идёт через выбранный VPN, правила для приложений и сайтов не действуют, но не удаляются.", "Your servers, apps and sites are kept. In Simple mode all traffic goes through the chosen VPN; app and site rules do not apply, but they are not deleted."),
        ("В продвинутом режиме белые списки настраиваются на экране Web: можно взять готовый пресет «Белые списки».",
         "In Advanced mode whitelists are set up on the Web screen: you can take the ready-made “Whitelist” preset."),

        // «Главная»: switches and the VPN list
        ("Российские сайты, которые не открываются из-за рубежа (Госуслуги, банки, Ozon, ВК…), идут напрямую с вашего домашнего IP, остальное через VPN",
         "Russian sites that don’t open from abroad (Gosuslugi, banks, Ozon, VK…) go direct from your home IP, everything else through the VPN"),
        ("Российские сайты, которые не открываются из-за рубежа (Госуслуги, банки, Ozon, ВК…), идут напрямую с вашего домашнего IP, остальное через VPN.",
         "Russian sites that don’t open from abroad (Gosuslugi, banks, Ozon, VK…) go direct from your home IP, everything else through the VPN."),
        ("включены", "on"),
        ("выключены", "off"),
        ("Добавьте VPN: ссылку на подписку, ссылку на сервер или прокси.", "Add a VPN: a subscription link, a server link or a proxy."),
        ("Группа", "Group"),
        ("В группе нет серверов", "The group has no servers"),
        ("Сейчас: «%@»", "Now: “%@”"),
        ("Лучший рабочий сервер из группы", "The best working server of the group"),
        ("Какие серверы входят в группу", "Servers in the group"),
        ("Удалить сервер?", "Delete the server?"),
        ("Правила продвинутого режима, которые шли через этот сервер, будут заблокированы.",
         "Advanced-mode rules that went through this server will be blocked."),

        // Group members sheet
        ("Группа сама выбирает самый быстрый рабочий сервер из отмеченных и переключается, если он перестал отвечать.",
         "The group picks the fastest working server among the checked ones and switches if it stops answering."),
        ("Серверы из белых списков работают только в мобильных сетях России. Отметьте их, если пользуетесь таким интернетом.",
         "Whitelist servers work only on Russian mobile networks. Check them if that is the internet you use."),

        // Simple tour
        ("Кнопка включения", "Power button"),
        ("Включает VPN: весь трафик пойдёт через выбранный сервер, сайты увидят его IP, а не ваш.",
         "Turns the VPN on: all traffic goes through the chosen server, and sites see its IP, not yours."),
        ("Закрывает интернет, пока VPN выключен, чтобы ваш настоящий IP никуда не ушёл.",
         "Closes the internet while the VPN is off, so your real IP never gets out."),
        ("«Добавить»: ссылка на подписку, ссылка на сервер или прокси.", "“Add”: a subscription link, a server link or a proxy."),
        ("Нажмите на сервер, и весь трафик пойдёт через него.", "Click a server and all traffic goes through it."),
        ("«Группа» сама выбирает лучший рабочий сервер. Значок справа в её строке открывает список серверов группы.",
         "“Group” picks the best working server by itself. The icon at the right of its row opens the group’s server list."),
        ("Нужно больше контроля над приложениями и сайтами — включите продвинутый режим в настройках.",
         "Need more control over apps and sites? Turn on Advanced mode in Settings."),
        ("Язык и режим", "Language and mode"),
        ("Продвинутый режим даёт правила для каждого приложения и сайта. Серверы, приложения и сайты сохраняются при любом переключении.", "Advanced mode adds rules for every app and site. Servers, apps and sites are kept whenever you switch."),

        // Journal
        ("Включён обычный режим", "Simple mode on"),
        ("Включён продвинутый режим", "Advanced mode on"),
        ("Весь трафик → %@", "All traffic → %@"),
        ("Белые списки включены", "Whitelist on"),
        ("Белые списки выключены", "Whitelist off"),
        ("Группа обычного режима: %@", "Simple mode group: %@"),
        ("Обычный режим: состав группы обновлён", "Simple mode: group members updated"),
    ]
}
