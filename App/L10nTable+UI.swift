import Foundation

/// English and Chinese for the pre-release UI pass: setup steps of the tours, the setup banner, the error banner,
/// the install notes, server and subscription menus of the simple mode, the WebKit and certificate warnings.
/// `zhUiPairs` is parallel (same keys).
extension L10nTable {
    static let uiPairs: [(String, String)] = [
        // MARK: Kill switch (a Latin key: the label is no longer hard-coded)
        ("Kill switch", "Kill switch"),
        ("Закрывает интернет, пока VPN выключен. Пока VPN включён, мимо него ничего не уходит и без этого переключателя.",
         "Blocks the internet while the VPN is off. While the VPN is on, nothing gets past it even without this switch."),

        // MARK: Tours: what to do first
        ("Перед началом", "Before you start"),
        ("Сначала установите службу", "Install the service first"),
        ("Без неё Lanes не может включить VPN: кнопка включения пока неактивна.",
         "Without it Lanes can't turn the VPN on: the power button stays inactive for now."),
        ("Нажмите «Установить службу» и введите пароль от Mac. Его спрашивает macOS, Lanes его не видит.",
         "Click “Install service” and enter your Mac password. macOS asks for it; Lanes never sees it."),
        ("Добавьте сервер", "Add a server"),
        ("Серверов пока нет, трафику некуда идти. Нажмите «Добавить сервер» и вставьте ссылку.",
         "No servers yet, so traffic has nowhere to go. Click “Add server” and paste a link."),
        ("Добавьте VPN", "Add a VPN"),
        ("Серверов пока нет. Нажмите «Добавить» и вставьте ссылку на подписку от VPN-сервиса, ссылку на сервер или прокси.",
         "No servers yet. Click “Add” and paste a subscription link from your VPN service, a server link or a proxy."),
        ("Пока служба не установлена, кнопка неактивна: установите её в настройках.",
         "Until the service is installed the button is inactive: install it in Settings."),

        // MARK: Tours: the screens as they are
        ("Сервер VPN, «Напрямую» или «Блокировать» выбирается справа вверху. Ниже — компоненты, справа — сколько серверов в работе и сколько правил задано.",
         "Pick a VPN server, “Direct” or “Block” at the top right. Below are the components; on the right, how many servers are online and how many rules are set."),
        ("Здесь появятся приложения, которым вы выбрали сервер, и их скорость прямо сейчас.",
         "Apps you route through a server will show up here with their current speed."),
        ("Правила задаются на вкладке «Приложения».", "Rules are set on the Apps tab."),
        ("«Статус» и «Трафик» меняют порядок, повторное нажатие разворачивает его.",
         "“Status” and “Traffic” change the order; a second click reverses it."),
        ("Здесь появятся ваши серверы VPN: IP, статус и задержка.", "Your VPN servers will show up here: IP, status and latency."),
        ("Добавьте их на вкладке VPN.", "Add them on the VPN tab."),
        ("Надёжнее всего: весь трафик через сервер, нужное — напрямую. Часть трафика программ идёт через системные процессы macOS, и правило для самой программы его не ловит.",
         "Safest setup: all traffic through a server, and only what you need direct. Some app traffic goes through macOS system processes, which a rule for the app itself doesn't catch."),
        ("Telegram Web, YouTube, ChatGPT, Claude, «Белые списки» и другие уже собраны. Нажмите набор, проверьте маршрут и сохраните.",
         "Telegram Web, YouTube, ChatGPT, Claude, “Whitelist” and more are ready. Click a set, check the route and save."),
        ("«Авто-группа» объединяет несколько серверов и сама переключается на рабочий.",
         "An “Auto group” combines several servers and switches to a working one by itself."),
        ("Нажмите на сервер, и весь трафик пойдёт через него. «…» в строке проверит, переименует или удалит его.",
         "Click a server and all traffic goes through it. The “…” in its row checks, renames or deletes it."),

        // MARK: Setup banner, error banner
        ("Без неё VPN не включится. Пароль от Mac спросит macOS.", "The VPN won't turn on without it. macOS will ask for your Mac password."),
        ("Добавьте подписку или ссылку на сервер, чтобы VPN было куда подключаться.",
         "Add a subscription or a server link so the VPN has somewhere to connect."),
        ("Скрыть", "Hide"),

        // MARK: Safer setup (apps)
        ("Правила для приложений задаются на вкладке «Приложения». Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "App rules are set on the Apps tab. Safest setup: all traffic through a server, and only what you need direct."),
        ("Куда идут программы без своего правила. Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "Where apps without their own rule go. Safest setup: all traffic through a server, and only what you need direct."),
        ("Правил пока нет. Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "No rules yet. Safest setup: all traffic through a server, and only what you need direct."),
        ("Страницы грузит macOS, часть трафика мимо правила", "macOS loads its pages: some traffic skips the rule"),
        ("Приложение показывает веб-страницы через WebKit, как Safari. Их загружает системный процесс macOS, и правило для самого приложения его не ловит: этот трафик пойдёт по маршруту «Остальные приложения». Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "This app shows web pages through WebKit, like Safari. A macOS system process loads them, and a rule for the app itself doesn't catch it: that traffic takes the “All other apps” route. Safest setup: all traffic through a server, and only what you need direct."),

        // MARK: Servers
        ("Проверка сертификата выключена: провайдер или сеть могут подменить сервер",
         "Certificate check is off: your ISP or the network can impersonate the server"),
        ("Сертификат не проверяется", "Certificate not checked"),
        ("Сертификат не проверяется: сервер могут подменить", "Certificate not checked: the server can be impersonated"),
        ("VPN выключен: «Пинг» меряет задержку до сервера (TCP), внешний IP виден при включённом VPN.",
         "VPN is off: “Ping” measures the latency to the server (TCP); the external IP shows while the VPN is on."),
        ("IP появится после проверки при включённом VPN", "The IP appears after a check while the VPN is on"),
        ("Выберите серверы. Lanes раз в минуту проверяет каждый, держится за рабочий и сам переходит на другой, если тот отвалился. Начинает с самого быстрого.",
         "Pick servers. Lanes checks each one every minute, keeps to a working one and switches by itself if it drops. It starts with the fastest."),
        // The code chip of an unnamed auto group ("au" would be Australia's flag).
        ("авт", "aut"),
        ("Переименовать", "Rename"),
        ("Переименовать сервер", "Rename server"),
        ("Действия с сервером", "Server actions"),
        ("Действия с подпиской", "Subscription actions"),
        ("Убрать подписку", "Remove subscription"),

        // MARK: Sites
        ("Групп пока нет. Например: YouTube → нужный сервер, ваш банк → напрямую с вашего IP.",
         "No groups yet. For example: YouTube → the server you need, your bank → direct from your own IP."),
        ("Удалить группу сайтов?", "Delete the site group?"),
        ("Правило и список доменов удалятся. Эти сайты пойдут по правилу своей программы.",
         "The rule and its domain list will be deleted. These sites will follow their app's rule."),

        // MARK: Settings
        ("Установится фоновая служба Lanes: она включает VPN и kill switch.",
         "This installs the Lanes background service: it turns the VPN and kill switch on."),
        ("Пароль от Mac спросит macOS; при вводе его не видно. Lanes его не получает.",
         "macOS asks for your Mac password; it stays invisible as you type. Lanes never gets it."),
        ("macOS покажет уведомление «Добавлены фоновые объекты» — это она.",
         "macOS will show a “Background Items Added” notification: that's the service."),
        ("Kill switch закрывает интернет всем приложениям, пока VPN выключен. Если приложение не открывается, эта команда в Терминале снимет блокировку:",
         "The kill switch blocks the internet for every app while the VPN is off. If Lanes won't open, this Terminal command lifts the block:"),
        ("Команда для Терминала: удаляет службу Lanes, снимает блокировку kill switch и возвращает DNS. Потом перетащите Lanes в Корзину; настройки останутся в ~/Library/Application Support/Lanes.",
         "A Terminal command: it removes the Lanes service, lifts the kill switch block and restores DNS. Then drag Lanes to the Trash; your settings stay in ~/Library/Application Support/Lanes."),

        // MARK: Menu bar
        ("Весь трафик пойдёт через этот сервер", "All traffic will go through this server"),
    ]

    static let zhUiPairs: [(String, String)] = [
        ("Kill switch", "断网保护"),
        ("Закрывает интернет, пока VPN выключен. Пока VPN включён, мимо него ничего не уходит и без этого переключателя.",
         "VPN 关闭时断开网络。VPN 开启时，即使不打开此开关，也不会有流量绕过它。"),

        ("Перед началом", "开始之前"),
        ("Сначала установите службу", "请先安装服务"),
        ("Без неё Lanes не может включить VPN: кнопка включения пока неактивна.", "没有它，Lanes 无法开启 VPN：电源按钮暂时不可用。"),
        ("Нажмите «Установить службу» и введите пароль от Mac. Его спрашивает macOS, Lanes его не видит.",
         "点击“安装服务”并输入 Mac 密码。密码由 macOS 询问，Lanes 看不到。"),
        ("Добавьте сервер", "添加服务器"),
        ("Серверов пока нет, трафику некуда идти. Нажмите «Добавить сервер» и вставьте ссылку.", "还没有服务器，流量无处可去。点击“添加服务器”并粘贴链接。"),
        ("Добавьте VPN", "添加 VPN"),
        ("Серверов пока нет. Нажмите «Добавить» и вставьте ссылку на подписку от VPN-сервиса, ссылку на сервер или прокси.",
         "还没有服务器。点击“添加”，粘贴 VPN 服务的订阅链接、服务器链接或代理。"),
        ("Пока служба не установлена, кнопка неактивна: установите её в настройках.", "服务安装之前按钮不可用：请在设置中安装。"),

        ("Сервер VPN, «Напрямую» или «Блокировать» выбирается справа вверху. Ниже — компоненты, справа — сколько серверов в работе и сколько правил задано.",
         "在右上角选择 VPN 服务器、“直连”或“拦截”。下方是组件，右侧显示在线服务器数和已设规则数。"),
        ("Здесь появятся приложения, которым вы выбрали сервер, и их скорость прямо сейчас.", "你为其选择了服务器的应用会显示在这里，并附带当前速度。"),
        ("Правила задаются на вкладке «Приложения».", "规则在“应用”标签页中设置。"),
        ("«Статус» и «Трафик» меняют порядок, повторное нажатие разворачивает его.", "“状态”和“流量”切换排序，再次点击则反转顺序。"),
        ("Здесь появятся ваши серверы VPN: IP, статус и задержка.", "你的 VPN 服务器会显示在这里：IP、状态和延迟。"),
        ("Добавьте их на вкладке VPN.", "请在 VPN 标签页中添加。"),
        ("Надёжнее всего: весь трафик через сервер, нужное — напрямую. Часть трафика программ идёт через системные процессы macOS, и правило для самой программы его не ловит.",
         "最稳妥的做法：所有流量走服务器，只把需要的设为直连。部分应用流量经由 macOS 系统进程发出，针对应用本身的规则无法捕获。"),
        ("Telegram Web, YouTube, ChatGPT, Claude, «Белые списки» и другие уже собраны. Нажмите набор, проверьте маршрут и сохраните.",
         "Telegram Web、YouTube、ChatGPT、Claude、“白名单”等已备好。点击一个预设，检查路线后保存。"),
        ("«Авто-группа» объединяет несколько серверов и сама переключается на рабочий.", "“自动组”将多台服务器合在一起，并自动切换到可用的那台。"),
        ("Нажмите на сервер, и весь трафик пойдёт через него. «…» в строке проверит, переименует или удалит его.",
         "点击服务器，所有流量都会经由它。行内的“…”可以检测、重命名或删除它。"),

        ("Без неё VPN не включится. Пароль от Mac спросит macOS.", "没有它 VPN 无法开启。macOS 会询问 Mac 密码。"),
        ("Добавьте подписку или ссылку на сервер, чтобы VPN было куда подключаться.", "添加订阅或服务器链接，VPN 才有地方可连。"),
        ("Скрыть", "隐藏"),

        ("Правила для приложений задаются на вкладке «Приложения». Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "应用规则在“应用”标签页中设置。最稳妥的做法：所有流量走服务器，只把需要的设为直连。"),
        ("Куда идут программы без своего правила. Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "没有单独规则的应用的去向。最稳妥的做法：所有流量走服务器，只把需要的设为直连。"),
        ("Правил пока нет. Надёжнее всего: весь трафик через сервер, нужное — напрямую.", "还没有规则。最稳妥的做法：所有流量走服务器，只把需要的设为直连。"),
        ("Страницы грузит macOS, часть трафика мимо правила", "网页由 macOS 加载，部分流量绕过规则"),
        ("Приложение показывает веб-страницы через WebKit, как Safari. Их загружает системный процесс macOS, и правило для самого приложения его не ловит: этот трафик пойдёт по маршруту «Остальные приложения». Надёжнее всего: весь трафик через сервер, нужное — напрямую.",
         "此应用像 Safari 一样通过 WebKit 显示网页。网页由 macOS 系统进程加载，针对应用本身的规则无法捕获：这部分流量会走“其他应用”的路线。最稳妥的做法：所有流量走服务器，只把需要的设为直连。"),

        ("Проверка сертификата выключена: провайдер или сеть могут подменить сервер", "证书验证已关闭：运营商或网络可能冒充该服务器"),
        ("Сертификат не проверяется", "未验证证书"),
        ("Сертификат не проверяется: сервер могут подменить", "未验证证书：服务器可能被冒充"),
        ("VPN выключен: «Пинг» меряет задержку до сервера (TCP), внешний IP виден при включённом VPN.",
         "VPN 已关闭：“Ping”测量到服务器的延迟（TCP），外部 IP 在 VPN 开启时可见。"),
        ("IP появится после проверки при включённом VPN", "VPN 开启并检测后将显示 IP"),
        ("Выберите серверы. Lanes раз в минуту проверяет каждый, держится за рабочий и сам переходит на другой, если тот отвалился. Начинает с самого быстрого.",
         "选择服务器。Lanes 每分钟检测一次每台服务器，保持使用可用的那台，掉线时自动切换。从最快的开始。"),
        ("авт", "自动"),
        ("Переименовать", "重命名"),
        ("Переименовать сервер", "重命名服务器"),
        ("Действия с сервером", "服务器操作"),
        ("Действия с подпиской", "订阅操作"),
        ("Убрать подписку", "移除订阅"),

        ("Групп пока нет. Например: YouTube → нужный сервер, ваш банк → напрямую с вашего IP.", "还没有分组。例如：YouTube → 指定服务器，你的银行 → 用你自己的 IP 直连。"),
        ("Удалить группу сайтов?", "删除网站组？"),
        ("Правило и список доменов удалятся. Эти сайты пойдут по правилу своей программы.", "该规则及其域名列表将被删除。这些网站将按所在应用的规则走。"),

        ("Установится фоновая служба Lanes: она включает VPN и kill switch.", "将安装 Lanes 后台服务：它负责开启 VPN 和断网保护。"),
        ("Пароль от Mac спросит macOS; при вводе его не видно. Lanes его не получает.", "Mac 密码由 macOS 询问，输入时不会显示。Lanes 不会获得它。"),
        ("macOS покажет уведомление «Добавлены фоновые объекты» — это она.", "macOS 会显示“已添加后台项目”通知，那就是它。"),
        ("Kill switch закрывает интернет всем приложениям, пока VPN выключен. Если приложение не открывается, эта команда в Терминале снимет блокировку:",
         "VPN 关闭时，断网保护会为所有应用断开网络。如果 Lanes 打不开，在终端运行此命令即可解除封锁："),
        ("Команда для Терминала: удаляет службу Lanes, снимает блокировку kill switch и возвращает DNS. Потом перетащите Lanes в Корзину; настройки останутся в ~/Library/Application Support/Lanes.",
         "终端命令：删除 Lanes 服务、解除断网保护封锁并恢复 DNS。之后将 Lanes 拖到废纸篓；设置会保留在 ~/Library/Application Support/Lanes。"),

        ("Весь трафик пойдёт через этот сервер", "所有流量将经由此服务器"),
    ]
}
