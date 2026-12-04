<p align="center">
  <img src="docs/images/hero-ru.png" alt="Lanes Zero Leak — VPN-маршрутизатор для macOS" width="100%">
</p>

<p align="center">
  <b>Русский</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak/releases/latest"><img src="https://img.shields.io/github/v/release/vaindeg/lanes-zero-leak?style=flat-square&color=2EE6B6&label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F" alt="Последняя версия"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-111?style=flat-square" alt="Apple Silicon и Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2EE6B6?style=flat-square" alt="MIT"></a>
  <a href="https://github.com/vaindeg/lanes-zero-leak/actions/workflows/tests.yml"><img src="https://img.shields.io/github/actions/workflow/status/vaindeg/lanes-zero-leak/tests.yml?branch=main&style=flat-square&label=tests" alt="Тесты"></a>
</p>

<h3 align="center">Каждому приложению — свой IP. Каждому сайту — свой сервер.<br>И ни одного пакета мимо туннеля.</h3>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak/releases/latest"><b>Скачать для macOS</b></a>
  &nbsp;·&nbsp;
  <a href="#установка">Установка за 2 минуты</a>
  &nbsp;·&nbsp;
  <a href="docs/how-it-works.md">Как это устроено</a>
</p>

<br>

<p align="center">
  <img src="docs/images/dashboard.png" alt="Обзор Lanes: статус, маршрут по умолчанию, приложения, серверы и трафик" width="100%">
</p>

## Что умеет Lanes

|  |  |
|---|---|
| 🧭 **Маршрут для каждого приложения** | Telegram через Германию, Почта через Нидерланды, банк напрямую. Каждое приложение видит в интернете тот IP, который вы ему выбрали. |
| 🌐 **Маршрут для каждого сайта** | YouTube через один сервер, ChatGPT и Claude через США. Российские сайты идут напрямую по готовому белому списку из 400+ доменов. |
| 🛡 **Kill switch на уровне системы** | Правила файрвола macOS (pf) закрывают всё, что пытается выйти мимо туннеля, даже в момент перезапуска или падения VPN. |
| 🔒 **Без утечек DNS** | Запросы к сайтам идут через ваш сервер. Встроенный «безопасный DNS» браузеров не может обойти правила. |
| ⚡ **Любые серверы** | VLESS (Reality, TLS), Hysteria2, Trojan, Shadowsocks, VMess, TUIC, AnyTLS, WireGuard, подписки из ботов и кабинетов, SOCKS5/HTTP-прокси. |
| 🔁 **Авто-группы** | Несколько серверов в одной группе: если текущий отказал, Lanes сам переходит на самый быстрый из рабочих. |
| 🎚 **Два режима** | «Обычный» — одна кнопка и белый список. «Продвинутый» — полный контроль над каждым приложением и сайтом. |
| 🧾 **Открытый код** | Без телеметрии и аналитики. Обновления подписаны: приложение ставит только сборки разработчика. |

## Как выглядит

<table>
  <tr>
    <td width="50%"><img src="docs/images/apps.png" alt="Приложения"><br><sub><b>Приложения.</b> Сервер для каждой программы и живой трафик.</sub></td>
    <td width="50%"><img src="docs/images/sites.png" alt="Сайты"><br><sub><b>Сайты.</b> Группы сайтов с готовыми наборами доменов.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/servers.png" alt="Серверы"><br><sub><b>Серверы.</b> Подписка с остатком трафика, задержка и внешний IP каждого сервера.</sub></td>
    <td width="50%"><img src="docs/images/simple.png" alt="Обычный режим"><br><sub><b>Обычный режим.</b> Одна кнопка, авто-группа и белый список.</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td width="30%" valign="top"><img src="docs/images/menubar.png" alt="Меню в строке меню"><br><sub><b>Строка меню.</b> Статус, трафик и серверы в один клик.</sub></td>
    <td width="70%" valign="top"><img src="docs/images/chooser.png" alt="Выбор режима"><br><sub><b>Первый запуск.</b> Lanes предлагает выбрать режим и проводит короткий тур по экранам.</sub></td>
  </tr>
</table>

> Интерфейс на русском, английском и китайском. На скриншотах английский; адреса серверов вымышленные.

## Установка

**1. Скачайте** `Lanes-<версия>.zip` со страницы [последнего релиза](https://github.com/vaindeg/lanes-zero-leak/releases/latest), распакуйте и перетащите **Lanes** в «Программы».

<details>
<summary>Проверить, что файл не подменён</summary>

GitHub показывает SHA-256 каждого файла на странице релиза. Сравните его с хэшем скачанного архива:

```bash
shasum -a 256 ~/Downloads/Lanes-*.zip
```

Кроме того, каждый релиз подписан ключом Ed25519 (`Lanes-<версия>.zip.sig`), и встроенное обновление ставит архив, только если подпись сходится.
</details>

**2. Первый запуск.** Lanes — бесплатный open-source проект без платной подписи Apple, поэтому macOS спросит разрешение один раз: «Системные настройки → Конфиденциальность и безопасность → **Всё равно открыть**». Если кнопки нет, выполните в Терминале:

```bash
xattr -dr com.apple.quarantine /Applications/Lanes.app
```

**3. Установите службу.** Тур первого запуска сам подведёт к кнопке **«Установить службу»**. macOS спросит пароль от Mac, Lanes его не видит. То же самое одной командой:

```bash
sudo /Applications/Lanes.app/Contents/Resources/Daemon/install.sh
```

<p align="center"><img src="docs/images/install.png" alt="Установка службы в Настройках" width="80%"></p>

**4. Добавьте VPN** — ссылку на подписку, ссылку на сервер или прокси — и нажмите большую кнопку. Готово.

> [!TIP]
> Перед включением выключите TUN/VPN-режим в других VPN-клиентах (Happ и т. п.): два системных туннеля мешают друг другу. Tailscale выключать не нужно.

Дальше Lanes обновляется сам: когда выходит новая версия, в углу окна появляется кнопка **«Обновить»**.

## Как это работает

```mermaid
flowchart LR
    A["Приложения<br/>и браузеры"] --> T["Туннель Lanes<br/>(sing-box, utun199)"]
    T -- "YouTube" --> NL["Сервер NL"]
    T -- "Telegram" --> DE["Сервер DE"]
    T -- "ChatGPT, Claude" --> US["Сервер US"]
    T -- "белый список" --> D["Напрямую"]
    K{{"Kill switch (pf)"}} -. "всё мимо туннеля<br/>отбрасывается" .-> X(("Интернет"))
```

| Часть | Что делает |
|---|---|
| **Lanes.app** | Интерфейс и значок в строке меню. Хранит серверы и правила, показывает трафик. В систему сам не лезет. |
| **lanes-helper** | Служба с правами root. Проверяет план от приложения, собирает конфиг, держит kill switch и DNS, раз в 30 секунд перепроверяет всё. |
| **sing-box** | Движок: системный туннель и все протоколы. Если он упадёт, launchd поднимет его за секунды, а kill switch всё это время держит сеть закрытой. |

Подробно — DNS, правила pf, где лежат данные и известные ограничения — в документе [**Как устроен Lanes**](docs/how-it-works.md).

## Безопасность

- **Открытый код.** Всё, что делает приложение и служба, лежит в этом репозитории. Собрать можно самому одной командой.
- **Подписанные обновления.** Каждый релиз подписан Ed25519. Подменённый архив или взломанный аккаунт GitHub не смогут разослать чужую сборку.
- **Без телеметрии.** Lanes ходит в сеть только к вашим серверам, к вашей подписке и к GitHub за обновлениями.
- **Секреты не утекают в журналы.** Ключи, пароли и адрес подписки не пишутся ни в журнал приложения, ни в журнал движка.

Нашли уязвимость? Напишите приватно, как описано в [SECURITY.md](SECURITY.md).

## Если что-то пошло не так

Аварийное выключение снимает блокировку kill switch и возвращает обычный DNS. Работает даже без приложения:

```bash
sudo "/Library/Application Support/Lanes/bin/emergency-off.sh"
```

Полное удаление службы:

```bash
sudo "/Library/Application Support/Lanes/bin/uninstall.sh"
```

Обе команды есть в Lanes на вкладке «Настройки» с кнопкой «Копировать».

## Сборка из исходников

Нужны только Xcode Command Line Tools:

```bash
xcode-select --install
```

```bash
git clone https://github.com/vaindeg/lanes-zero-leak.git && cd lanes-zero-leak
```

Бинарник движка слишком большой для git: возьмите `Lanes.app/Contents/Resources/bin/sing-box` из релиза и положите в `Vendor/`, либо соберите его по [инструкции](Vendor/README-sing-box.md). Затем:

```bash
./build.sh
```

Тесты движка (300+ проверок) и таблиц перевода:

```bash
swiftc -target "$(uname -m)-apple-macos14.0" Engine/*.swift Tests/Engine/main.swift -o build/engine-tests && build/engine-tests
```

```bash
swiftc -target "$(uname -m)-apple-macos14.0" App/L10n*.swift Tests/L10n/main.swift -o build/l10n-tests && build/l10n-tests
```

<details>
<summary>Что где лежит</summary>

```
App/        интерфейс: SwiftUI, строка меню, переводы
Engine/     ссылки и подписки, план маршрутов, конфиг sing-box, правила pf
Helper/     служба root: проверка плана, kill switch, DNS
Daemon/     установка, удаление, аварийное выключение, plist служб
Vendor/     патч sing-box и инструкция по сборке
Tests/      тесты движка и переводов
Tools/      выпуск релиза, ключ подписи, иконка
docs/       документация и картинки
```
</details>

## Участие

Баги и идеи — в [Issues](https://github.com/vaindeg/lanes-zero-leak/issues). Как прислать исправление — в [CONTRIBUTING.md](CONTRIBUTING.md). История версий — в [CHANGELOG.md](CHANGELOG.md).

## Лицензия

Lanes распространяется по лицензии [MIT](LICENSE). Движок sing-box — GPL-3.0-or-later: его лицензия и патч лежат в [`Licenses/`](Licenses) и внутри приложения, полный исходник прикреплён к каждому релизу. Шрифты Montserrat и Oswald — SIL Open Font License 1.1.
