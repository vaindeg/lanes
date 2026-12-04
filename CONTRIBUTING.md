# Contributing · Участие

Thanks for helping Lanes. Bug reports, ideas, translations and fixes are all welcome.
Спасибо, что помогаете Lanes. Нам пригодятся отчёты об ошибках, идеи, переводы и исправления.

## Before you start · Перед началом

- **Bugs and ideas** go to [Issues](https://github.com/vaindeg/lanes-zero-leak-router/issues/new/choose). Look for an existing one first.
  **Ошибки и идеи** — в [Issues](https://github.com/vaindeg/lanes-zero-leak-router/issues/new/choose). Сначала поищите, нет ли уже такого.
- **Security problems** go privately through [SECURITY.md](SECURITY.md), never to a public issue.
  **Уязвимости** — только приватно, по [SECURITY.md](SECURITY.md).
- **Never paste real server links, keys, passwords or subscription URLs** in issues, logs or screenshots.
  **Не вставляйте настоящие ссылки на серверы, ключи, пароли и адреса подписок** в issues, журналы и скриншоты.

## Build and test · Сборка и тесты

You only need the Xcode Command Line Tools (`xcode-select --install`) and macOS 14 or newer.
Нужны только Xcode Command Line Tools и macOS 14 или новее.

```bash
ARCHS=arm64 ./build.sh
```

```bash
swiftc -target "$(uname -m)-apple-macos14.0" Engine/*.swift Tests/Engine/main.swift -o build/engine-tests && build/engine-tests
```

```bash
swiftc -target "$(uname -m)-apple-macos14.0" App/L10n*.swift Tests/L10n/main.swift -o build/l10n-tests && build/l10n-tests
```

`build.sh` installs the build into `/Applications`. The engine binary is not in git: see [Vendor/README-sing-box.md](Vendor/README-sing-box.md).
`build.sh` ставит сборку в «Программы». Бинарника движка нет в git: см. [Vendor/README-sing-box.md](Vendor/README-sing-box.md).

## Pull requests

1. Keep one change per pull request, with a short description of what and why.
   Одно изменение на pull request, с коротким описанием: что и зачем.
2. Both test suites must pass; GitHub runs them automatically.
   Оба набора тестов должны проходить; GitHub прогоняет их сам.
3. Interface text: the Russian string is the key. Add the English and Chinese text to the `L10nTable*.swift` tables.
   Тексты интерфейса: ключ — русская строка, английский и китайский текст добавьте в таблицы `L10nTable*.swift`.
4. Anything that touches the root service (`Helper/`, `Daemon/`, `Engine/HelperProtocol.swift`) or the kill switch needs a test and a clear explanation.
   Всё, что касается службы root и kill switch, — только с тестом и понятным объяснением.
5. Interface style: dividers go only between rows, never under the last one.
   Стиль интерфейса: разделители только между строками, под последней строкой их нет.

By sending a pull request you agree that your contribution is released under the [MIT License](LICENSE).
Отправляя pull request, вы соглашаетесь, что ваш вклад распространяется по [лицензии MIT](LICENSE).
