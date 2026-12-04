import Foundation

/// English and Chinese for messages of the model and the power button: pings that cannot run, switching on with
/// no servers, the component strip, the first-version import, subscriptions without Happ.
extension L10nTable {
    static let appPairs: [(String, String)] = [
        // Exit cards: «Пинг» that cannot measure
        ("TCP-пинг недоступен", "TCP ping unavailable"),
        ("TCP-пинг недоступен: серверы группы работают по UDP. Задержку покажет проверка при включённом движке.",
         "TCP ping unavailable: the group’s servers use UDP. The check with the engine on will show the latency."),
        ("TCP-пинг недоступен: прокси за другим сервером, а тот работает по UDP. Задержку покажет проверка при включённом движке.",
         "TCP ping unavailable: the proxy sits behind another server, and that one uses UDP. The check with the engine on will show the latency."),
        ("TCP-пинг недоступен: сервер работает по UDP. Задержку покажет проверка при включённом движке.",
         "TCP ping unavailable: the server uses UDP. The check with the engine on will show the latency."),
        ("Пинг «%@»: %@", "Ping “%@”: %@"),

        // Power button and component strip
        ("Нет ни одного сервера: включать нечего. Добавьте подписку или сервер на экране VPN, потом включите защиту.",
         "There are no servers, so there is nothing to switch on. Add a subscription or a server on the VPN screen, then turn protection on."),
        ("KILL SWITCH", "KILL SWITCH"),
        ("выключено или ещё не проверено", "off or not checked yet"),

        // Service
        ("Путь к приложению обновлён для службы", "App location updated for the service"),

        // Subscriptions
        ("Подписка «%@»: Happ не найден на этом Mac, Lanes представился своим идентификатором устройства",
         "Subscription “%@”: Happ was not found on this Mac, Lanes used its own device ID"),

        // First-version import
        ("Правила приложений не перенесены (их серверы не перенесены): %@", "App rules not moved over (their servers were not moved): %@"),
        ("Не прочитаны (повреждены в старом файле), серверов: %@", "Unreadable (damaged in the old file), servers: %@"),
    ]

    /// Simplified Chinese, parallel to `appPairs`.
    static let zhAppPairs: [(String, String)] = [
        ("TCP-пинг недоступен", "TCP Ping 不可用"),
        ("TCP-пинг недоступен: серверы группы работают по UDP. Задержку покажет проверка при включённом движке.",
         "TCP Ping 不可用：该组的服务器使用 UDP。开启引擎后的检测会显示延迟。"),
        ("TCP-пинг недоступен: прокси за другим сервером, а тот работает по UDP. Задержку покажет проверка при включённом движке.",
         "TCP Ping 不可用：该代理位于另一台服务器之后，而那台服务器使用 UDP。开启引擎后的检测会显示延迟。"),
        ("TCP-пинг недоступен: сервер работает по UDP. Задержку покажет проверка при включённом движке.",
         "TCP Ping 不可用：该服务器使用 UDP。开启引擎后的检测会显示延迟。"),
        ("Пинг «%@»: %@", "Ping“%@”：%@"),

        ("Нет ни одного сервера: включать нечего. Добавьте подписку или сервер на экране VPN, потом включите защиту.",
         "没有任何服务器，无法开启。请先在 VPN 页面添加订阅或服务器，再开启保护。"),
        ("KILL SWITCH", "断网保护"),
        ("выключено или ещё не проверено", "已关闭或尚未检测"),

        ("Путь к приложению обновлён для службы", "已为服务更新应用位置"),

        ("Подписка «%@»: Happ не найден на этом Mac, Lanes представился своим идентификатором устройства",
         "订阅“%@”：此 Mac 上未找到 Happ，Lanes 使用了自己的设备标识"),

        ("Правила приложений не перенесены (их серверы не перенесены): %@", "未迁移的应用规则（其服务器未迁移）：%@"),
        ("Не прочитаны (повреждены в старом файле), серверов: %@", "无法读取（旧文件中已损坏）的服务器：%@"),
    ]
}
