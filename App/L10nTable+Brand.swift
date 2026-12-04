// Russian → English for the splash screen and onboarding. Same format as L10nTable.pairs.
extension L10nTable {
    static let brandPairs: [(String, String)] = [
        ("Lanes загружается", "Lanes is loading"),

        // Tour: frame
        ("Знакомство с Lanes", "Lanes tour"),
        ("Пропустить", "Skip"),
        ("Закрыть знакомство (Esc)", "Close the tour (Esc)"),
        ("Назад", "Back"),
        ("Далее", "Next"),
        ("Готово", "Done"),
        ("Шаг %@ из %@", "Step %@ of %@"),
        ("Экран %@ из %@", "Screen %@ of %@"),
        ("Тур по этому экрану", "Tour of this screen"),

        // Tour: welcome
        ("Добро пожаловать в Lanes", "Welcome to Lanes"),
        ("Lanes разводит трафик: каждое приложение и сайт идёт своим путём — через VPN, напрямую или блокируется.", "Lanes splits your traffic: every app and website takes its own path — through a VPN, direct, or blocked."),
        ("Пройдём по всем пяти экранам и покажем, что где. ← и → листают шаги, Esc закрывает тур.", "Let’s walk through all five screens and see what is where. ← and → move between steps, Esc closes the tour."),

        // Tour: Dashboard
        ("Включение и kill switch", "Power and kill switch"),
        ("Большая кнопка включает VPN — с ней начинают действовать все правила Lanes.", "The big button turns the VPN on — that is when all Lanes rules start to work."),
        ("Kill switch закрывает интернет, пока VPN выключен, чтобы ничего не ушло мимо него.", "The kill switch closes the internet while the VPN is off, so nothing slips past it."),
        ("Сюда идут приложения без своего правила.", "Apps without a rule of their own go here."),
        ("Справа выберите сервер VPN, «Напрямую» или «Блокировать». Ниже — состояние компонентов и сколько правил задано.", "On the right, pick a VPN server, “Direct” or “Block”. Below: the state of the components and how many rules you have."),
        ("Приложения с правилом", "Apps with a rule"),
        ("Все приложения, которым вы выбрали сервер, и их скорость прямо сейчас.", "Every app you picked a server for, with its speed right now."),
        ("Фильтр оставляет нужный статус, «Трафик» меняет порядок: сначала быстрые или сначала тихие.", "The filter keeps one status; “Traffic” flips the order: busiest first or quietest first."),
        ("Ваши серверы VPN: IP, статус и задержка.", "Your VPN servers: IP, status and latency."),
        ("«Обновить» проверяет их все заново.", "“Refresh” checks them all again."),
        ("Сколько идёт через серверы сейчас, загрузка и отдача, кто качает больше всего.", "How much goes through the servers right now, download and upload, and who uses the most."),
        ("График разбит по серверам; 5М, 15М и 1Ч меняют период.", "The chart is split by server; 5M, 15M and 1H change the period."),

        // Tour: Apps
        ("Поиск и «Показать»", "Search and “Show”"),
        ("Найдите программу по названию или bundle id.", "Find an app by its name or bundle id."),
        ("«Все» — все программы из /Applications, «С правилом» — только те, которым вы выбрали сервер.", "“All” lists every app in /Applications, “With a rule” only the ones you picked a server for."),
        ("Статус — куда идёт приложение", "Status: where an app goes"),
        ("Нажмите на статус в строке и выберите: сервер VPN, «Напрямую» или «Блокировать».", "Click the status in a row and pick a VPN server, “Direct” or “Block”."),
        ("«По умолчанию» значит, что своего правила нет. Фильтр у заголовка покажет только нужный статус.", "“Default” means the app has no rule of its own. The filter by the header shows one status only."),
        ("Сюда идут все программы без своего правила.", "Every app without a rule of its own goes here."),
        ("Это тот же маршрут по умолчанию, что и на главном экране: поменяете здесь — поменяется и там.", "It is the same default route as on the Dashboard: change it here and it changes there too."),
        ("Только что установили программу? Нажмите — и она появится в списке.", "Just installed an app? Click this and it shows up in the list."),

        // Tour: Web
        ("Добавить сайт", "Add a website"),
        ("Вставьте домен или любую ссылку с сайта — Lanes оставит только адрес.", "Paste a domain or any link from the site — Lanes keeps just the address."),
        ("В «Куда» выберите группу, в которую его добавить, или маршрут — тогда сайт станет новой группой.", "In “Route to”, pick a group to add it to, or a route to make the site a new group."),
        ("Одна карточка — одно правило для всех её доменов.", "One card is one rule for all of its domains."),
        ("Маршрут после стрелки → можно сменить прямо здесь: нажмите на него.", "The route after the → arrow can be changed right here: click it."),
        ("Правило сайта важнее правила приложения.", "A website rule beats an app rule."),
        ("«Изменить»", "“Edit”"),
        ("Список доменов, маршрут и программы, в которых правило действует. Там же группу можно удалить.", "The domain list, the route and the apps the rule works in. You can delete the group there too."),
        ("Создайте свою группу: название, домены и маршрут.", "Make your own group: a name, domains and a route."),
        ("Готовые наборы", "Ready-made sets"),
        ("YouTube, Госуслуги, банки и другие популярные сайты уже собраны. Нажмите набор, проверьте маршрут и сохраните.", "YouTube, Gosuslugi, banks and other popular sites are already collected. Click a set, check its route and save."),
        ("Добавленный набор пропадает из этого списка.", "A set you have added leaves this list."),

        // Tour: VPN
        ("Добавьте сервер, через который пойдёт трафик.", "Add a server for your traffic to go through."),
        ("Подписка: ссылка https://… от вашего VPN-сервиса, серверы из неё появятся сами.", "Subscription: an https://… link from your VPN service; its servers appear by themselves."),
        ("Сервер: одна ссылка vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess:// или wireguard://.", "Server: a single vless://, hysteria2://, tuic://, anytls://, trojan://, ss://, vmess:// or wireguard:// link."),
        ("Прокси: «IP:порт:логин:пароль».", "Proxy: “IP:port:login:password”."),
        ("Сводка и «Проверить все»", "Summary and “Refresh all”"),
        ("Сколько серверов в работе из общего числа.", "How many servers are working out of the total."),
        ("«Проверить все» заново меряет задержку и IP у каждого сервера. Когда VPN выключен, Lanes меряет пинг до сервера.", "“Refresh all” measures every server’s latency and IP again. While the VPN is off, Lanes measures the ping to the server."),
        ("Полоска показывает остаток трафика, сколько использовано и до какого числа действует подписка.", "The strip shows the traffic left, how much is used and until when the subscription is valid."),
        ("«Обновить» заново загружает список серверов.", "“Refresh” downloads the server list again."),
        ("«Нет в подписке» — сервер, который подписка больше не выдаёт. Он остался, потому что его используют; его можно удалить.", "“Not in subscription” marks a server the subscription no longer lists. It stayed because something uses it; you can delete it."),
        ("Разделы", "Sections"),
        ("Нажмите на заголовок, чтобы свернуть или развернуть раздел.", "Click a header to collapse or expand its section."),
        ("Перетащите заголовок, чтобы поменять разделы местами, а карточку — чтобы поменять порядок внутри раздела. «…» переименует раздел.", "Drag a header to reorder the sections, or a card to reorder it within its section. “…” renames the section."),
        ("Карточка сервера", "Server card"),
        ("Задержка, внешний IP и протокол; «Используют» — кто идёт через этот сервер.", "Latency, external IP and protocol; “Used by” shows who goes through this server."),
        ("Внизу: ↻ проверить связь (или пинг, когда VPN выключен) и ✎ изменить. Булавка закрепит сервер первым в списке.", "At the bottom: ↻ checks the connection (or the ping while the VPN is off), ✎ edits. The pin keeps the server first in the list."),
        ("Авто-группа объединяет несколько серверов: Lanes держит рабочий и сам переключается, если он перестал отвечать.", "An auto group joins several servers: Lanes keeps a working one and switches by itself when it stops answering."),
        ("Создаётся через «Добавить сервер» → «Авто-группа». Выбирайте её как обычный сервер.", "Make one with “Add server” → “Auto group”, then pick it like any other server."),

        // Tour: Settings
        ("Язык", "Language"),
        ("Русский, английский или китайский — интерфейс переключается сразу.", "Russian, English or Chinese — the interface switches at once."),
        ("VPN и служба", "VPN and service"),
        ("Здесь видно, установлена ли служба Lanes и работает ли VPN.", "Shows whether the Lanes service is installed and the VPN is running."),
        ("«Перезапустить VPN» заново отправит настройки, если что-то пошло не так. Интернет пропадёт на 2–4 секунды.", "“Restart VPN” sends the settings again if something went wrong. The internet drops for 2–4 seconds."),
        ("Если после сбоя интернет не возвращается, скопируйте эту команду и выполните её в Терминале — она снимет блокировку kill switch.", "If the internet does not come back after a failure, copy this command and run it in Terminal — it lifts the kill switch block."),
        ("Состояние службы, DNS для «напрямую» и журнал. Пригодится, если что-то не работает и нужно разобраться.", "Service state, DNS for direct traffic and the log. Useful when something does not work and you need to find out why."),
        ("Тур по одному экрану", "Tour of one screen"),
        ("Кнопка «?» вверху каждого экрана покажет тур только по нему.", "The “?” button at the top of each screen shows a tour of that screen only."),
        ("Весь тур целиком запускается здесь, в «Знакомстве».", "The whole tour starts here, under “Tour”."),

        // Settings card
        ("Знакомство", "Tour"),
        ("Короткий тур по экранам: где что находится и зачем.", "A short tour of the screens: what is where and what it does."),
        ("Показать знакомство с Lanes", "Show the Lanes tour"),

        // «Белые списки»: the simple mode's toggle card, and the Web screen's preset (RussianWhitelist.groupName)
        ("Белые списки", "Whitelist"),
        ("Белые списки (Россия)", "Whitelist (Russia)"),
    ]
}
