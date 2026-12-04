// Server links and the service's size limits (Engine/ServerLink.swift, Engine/RoutingPlan.swift). See L10nTable.swift.

extension L10nTable {
    static let linksPairs: [(String, String)] = [
        // HelperLimits: the count follows a colon, so no plural forms are needed.
        ("Слишком много правил для приложений: %@, можно не больше %@", "Too many app rules: %@, the limit is %@"),
        ("Слишком много групп сайтов: %@, можно не больше %@", "Too many website groups: %@, the limit is %@"),
        ("Слишком много адресов в группе сайтов «%@»: %@, можно не больше %@", "Too many addresses in the website group “%@”: %@, the limit is %@"),
        ("Слишком много приложений выбрано в группе сайтов «%@»: %@, можно не больше %@", "Too many apps selected in the website group “%@”: %@, the limit is %@"),
        ("Настройки слишком большие для службы (%@ КБ, можно до %@ КБ). Уберите часть сайтов или приложений.",
         "The settings are too large for the service (%@ KB, the limit is %@ KB). Remove some websites or apps."),

        // Links sing-box would refuse
        ("Неверные настройки плагина Shadowsocks", "Invalid Shadowsocks plugin options"),
        ("Режим obfs «%@» не поддерживается (есть http и tls)", "obfs mode “%@” is not supported (only http and tls)"),
        ("v2ray-plugin в режиме «%@» не поддерживается (только WebSocket)", "v2ray-plugin in “%@” mode is not supported (WebSocket only)"),
        ("v2ray-plugin со своим сертификатом не поддерживается", "v2ray-plugin with its own certificate is not supported"),
        ("Shadowsocks 2022 с несколькими ключами работает только с AES", "Shadowsocks 2022 with several keys works with AES only"),
        ("Недопустимое значение: путь", "Invalid value: path"),
    ]

    static let zhLinksPairs: [(String, String)] = [
        ("Слишком много правил для приложений: %@, можно не больше %@", "应用规则过多：%@，上限为 %@"),
        ("Слишком много групп сайтов: %@, можно не больше %@", "网站分组过多：%@，上限为 %@"),
        ("Слишком много адресов в группе сайтов «%@»: %@, можно не больше %@", "网站分组“%@”中的地址过多：%@，上限为 %@"),
        ("Слишком много приложений выбрано в группе сайтов «%@»: %@, можно не больше %@", "网站分组“%@”中选择的应用过多：%@，上限为 %@"),
        ("Настройки слишком большие для службы (%@ КБ, можно до %@ КБ). Уберите часть сайтов или приложений.",
         "设置对服务来说过大（%@ KB，上限为 %@ KB）。请删除部分网站或应用。"),

        ("Неверные настройки плагина Shadowsocks", "Shadowsocks 插件设置无效"),
        ("Режим obfs «%@» не поддерживается (есть http и tls)", "不支持 obfs 模式“%@”（仅支持 http 和 tls）"),
        ("v2ray-plugin в режиме «%@» не поддерживается (только WebSocket)", "不支持“%@”模式的 v2ray-plugin（仅支持 WebSocket）"),
        ("v2ray-plugin со своим сертификатом не поддерживается", "不支持带自有证书的 v2ray-plugin"),
        ("Shadowsocks 2022 с несколькими ключами работает только с AES", "多密钥的 Shadowsocks 2022 仅支持 AES"),
        ("Недопустимое значение: путь", "无效值：路径"),
    ]
}
