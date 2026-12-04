# Security policy · Политика безопасности

Lanes runs a root service and holds a kill switch, so security reports matter a lot to us.
Lanes работает со службой root и держит kill switch, поэтому сообщения об уязвимостях для нас очень важны.

## Supported versions · Поддерживаемые версии

Only the [latest release](https://github.com/vaindeg/lanes-zero-leak-router/releases/latest) gets fixes. Lanes updates itself, so please check the issue on the latest version first.

Исправления выходят только для [последнего релиза](https://github.com/vaindeg/lanes-zero-leak-router/releases/latest). Lanes обновляется сам, поэтому сначала проверьте проблему на последней версии.

## Reporting a vulnerability · Как сообщить об уязвимости

**Please don't open a public issue for security problems.**
**Не открывайте публичный issue для уязвимостей.**

Use GitHub's private report instead: [**Report a vulnerability**](https://github.com/vaindeg/lanes-zero-leak-router/security/advisories/new) (Security tab → Report a vulnerability). Only the maintainer sees it.

Используйте приватное сообщение GitHub: [**Report a vulnerability**](https://github.com/vaindeg/lanes-zero-leak-router/security/advisories/new) (вкладка Security → Report a vulnerability). Его видит только разработчик.

Please include · Пожалуйста, укажите:
- the Lanes version and macOS version · версию Lanes и macOS;
- what an attacker can do and what they need for it · что может сделать атакующий и что ему для этого нужно;
- steps to reproduce · шаги для воспроизведения.

**Never send your real server links, keys, passwords or subscription URLs.** Replace them with made-up ones.
**Никогда не присылайте настоящие ссылки на серверы, ключи, пароли и адреса подписок.** Замените их выдуманными.

We aim to reply within 7 days and to ship a fix in the next release.
Мы стараемся ответить в течение 7 дней и выпустить исправление в следующем релизе.

## What counts · Что считается уязвимостью

- traffic or DNS leaving outside the tunnel while protection is on · трафик или DNS мимо туннеля при включённой защите;
- ways to make the root service run code, read or write files it shouldn't · способы заставить службу root выполнить код, прочитать или записать чужие файлы;
- secrets (keys, passwords, subscription URLs) ending up in logs or on disk unprotected · секреты в журналах или открытых файлах;
- bypassing the update signature check · обход проверки подписи обновлений.

Known limitations are listed in [How Lanes works](docs/how-it-works.md#известные-ограничения).
Известные ограничения перечислены в документе [Как устроен Lanes](docs/how-it-works.md#известные-ограничения).
