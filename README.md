<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Иконка Lanes: три соединённых узла на тёмной плитке">
</p>

<h1 align="center">Lanes Zero Leak Router</h1>

<p align="center">
  <b>VPN-маршрутизатор для macOS: своя дорога каждому приложению и сайту, без единой утечки настоящего IP.</b><br>
  Kill switch на уровне системы, защита от утечек DNS, VPN-подписки, личные серверы и прокси.<br>
  Бесплатно и с открытым исходным кодом.
</p>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/releases/latest"><img src="https://img.shields.io/github/v/release/vaindeg/lanes-zero-leak-router?style=flat-square&color=2EE6B6&label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F" alt="Последняя версия"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-111?style=flat-square" alt="Apple Silicon + Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2EE6B6?style=flat-square" alt="MIT"></a>
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/actions/workflows/tests.yml"><img src="https://img.shields.io/github/actions/workflow/status/vaindeg/lanes-zero-leak-router/tests.yml?branch=main&style=flat-square&label=tests" alt="Тесты"></a>
  <img src="https://img.shields.io/badge/open%20source-100%25-2EE6B6?style=flat-square" alt="Open source">
</p>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/releases/latest/download/Lanes.dmg"><img src="https://img.shields.io/badge/%D0%A1%D0%BA%D0%B0%D1%87%D0%B0%D1%82%D1%8C%20%D0%B4%D0%BB%D1%8F%20macOS-2EE6B6?style=for-the-badge&logo=apple&logoColor=black" height="40" alt="Скачать для macOS"></a>
  &nbsp;
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/archive/refs/heads/main.zip"><img src="https://img.shields.io/badge/%D0%98%D1%81%D1%85%D0%BE%D0%B4%D0%BD%D1%8B%D0%B9%20%D0%BA%D0%BE%D0%B4-1B2A2D?style=for-the-badge&logo=github&logoColor=white" height="40" alt="Исходный код"></a>
</p>

<p align="center">
  <b>Русский</b> · <a href="README.en.md">English</a>
</p>

<br>

<p align="center">
  <img src="docs/images/dashboard.png" alt="Обзор Lanes: статус, маршрут по умолчанию, приложения, серверы и трафик" width="100%">
  <br>
  <sub>Главный экран: статус защиты, маршрут по умолчанию, приложения, серверы и живой трафик.</sub>
</p>

<p align="center">
  <a href="#что-умеет-lanes">Возможности</a> ·
  <a href="#как-выглядит">Скриншоты</a> ·
  <a href="#установка">Установка</a> ·
  <a href="#как-это-работает">Как это работает</a> ·
  <a href="#безопасность">Безопасность</a> ·
  <a href="#сборка-из-исходников">Сборка</a>
</p>

## Что умеет Lanes

<table>
  <tr>
    <td width="50%">
      <br>
      <b>🧭 Маршрут для каждого приложения</b>
      <br><br>
      Telegram через Германию, Почта через Нидерланды, банк напрямую. Каждое приложение видит в интернете тот IP, который вы ему выбрали.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🌐 Маршрут для каждого сайта</b>
      <br><br>
      YouTube через один сервер, ChatGPT и Claude через США. Российские сайты идут напрямую по готовому белому списку из 400+ доменов.
      <br>&nbsp;
    </td>
  </tr>
  <tr>
    <td width="50%">
      <br>
      <b>🛡 Kill switch на уровне системы</b>
      <br><br>
      Файрвол macOS закрывает всё, что пытается выйти мимо туннеля, даже в момент перезапуска или падения VPN.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🔒 Без утечек DNS</b>
      <br><br>
      Запросы к сайтам идут через ваш сервер. Встроенный «безопасный DNS» браузеров не может обойти правила.
      <br>&nbsp;
    </td>
  </tr>
  <tr>
    <td width="50%">
      <br>
      <b>⚡ VPN-подписки, личные серверы и прокси</b>
      <br><br>
      Вставьте подписку из бота или кабинета, ссылку на свой сервер или прокси: Lanes понимает все популярные протоколы.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🔁 Авто-группы</b>
      <br><br>
      Несколько серверов в одной группе: если текущий отказал, Lanes сам переходит на самый быстрый из рабочих.
      <br>&nbsp;
    </td>
  </tr>
  <tr>
    <td width="50%">
      <br>
      <b>🎚 Два режима</b>
      <br><br>
      «Обычный» — одна кнопка и белый список. «Продвинутый» — полный контроль над каждым приложением и сайтом.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🧾 Открытый исходный код</b>
      <br><br>
      Весь код на виду, без телеметрии и аналитики. Обновления подписаны: приложение ставит только сборки разработчика.
      <br>&nbsp;
    </td>
  </tr>
</table>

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
    <td width="70%" valign="top"><img src="docs/images/chooser.png" alt="Выбор режима"><br><sub><b>Первый запуск.</b> Выбор языка (русский, английский, китайский) и режима, затем короткий тур по экранам.</sub></td>
  </tr>
</table>

> Интерфейс на русском, английском и китайском. На скриншотах английский; адреса серверов вымышленные.

## Установка

**1. Скачайте [Lanes.dmg](https://github.com/vaindeg/lanes-zero-leak-router/releases/latest/download/Lanes.dmg)** (это кнопка «Скачать для macOS» выше), откройте его и перетащите **Lanes** в папку «Программы».

<details>
<summary>Проверить, что файл не подменён</summary>

GitHub показывает SHA-256 каждого файла на странице релиза. Сравните его с хэшем скачанного архива:

```bash
shasum -a 256 ~/Downloads/Lanes.dmg
```

Встроенное обновление качает `Lanes-<версия>.zip` и ставит его, только если сходится подпись Ed25519 (`.sig`). Все файлы — на странице [последнего релиза](https://github.com/vaindeg/lanes-zero-leak-router/releases/latest).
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

<p align="center">
  <img src="docs/images/how-it-works-en.png" alt="Схема: приложения и сайты идут через туннель Lanes каждое к своему серверу, а kill switch отбрасывает всё, что пытается выйти мимо туннеля" width="100%">
</p>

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
git clone https://github.com/vaindeg/lanes-zero-leak-router.git && cd lanes-zero-leak-router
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

Баги и идеи — в [Issues](https://github.com/vaindeg/lanes-zero-leak-router/issues). Как прислать исправление — в [CONTRIBUTING.md](CONTRIBUTING.md). История версий — в [CHANGELOG.md](CHANGELOG.md).

## Лицензия

Lanes распространяется по лицензии [MIT](LICENSE). Движок sing-box — GPL-3.0-or-later: его лицензия и патч лежат в [`Licenses/`](Licenses) и внутри приложения, полный исходник прикреплён к каждому релизу. Шрифты Montserrat и Oswald — SIL Open Font License 1.1.
