<p align="center">
  <img src="docs/images/hero-en.png" alt="Lanes Zero Leak — VPN router for macOS" width="100%">
</p>

<p align="center">
  <a href="README.md">Русский</a> · <b>English</b>
</p>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak/releases/latest"><img src="https://img.shields.io/github/v/release/vaindeg/lanes-zero-leak?style=flat-square&color=2EE6B6&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-111?style=flat-square" alt="Apple Silicon and Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2EE6B6?style=flat-square" alt="MIT"></a>
  <a href="https://github.com/vaindeg/lanes-zero-leak/actions/workflows/tests.yml"><img src="https://img.shields.io/github/actions/workflow/status/vaindeg/lanes-zero-leak/tests.yml?branch=main&style=flat-square&label=tests" alt="Tests"></a>
</p>

<h3 align="center">Every app gets its own IP. Every site gets its own server.<br>Not a single packet slips past the tunnel.</h3>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak/releases/latest"><b>Download for macOS</b></a>
  &nbsp;·&nbsp;
  <a href="#install">Install in 2 minutes</a>
  &nbsp;·&nbsp;
  <a href="docs/how-it-works.md">How it works (RU)</a>
</p>

<br>

<p align="center">
  <img src="docs/images/dashboard.png" alt="Lanes dashboard: status, default route, apps, servers and live traffic" width="100%">
</p>

## What Lanes does

|  |  |
|---|---|
| 🧭 **A route for every app** | Telegram through Germany, Mail through the Netherlands, your bank direct. Each app shows the internet exactly the IP you picked for it. |
| 🌐 **A route for every site** | YouTube through one server, ChatGPT and Claude through the US. Russian sites go direct via a built-in whitelist of 400+ domains. |
| 🛡 **System-level kill switch** | macOS firewall (pf) rules drop anything that tries to leave outside the tunnel, even while the VPN restarts or crashes. |
| 🔒 **No DNS leaks** | Lookups for routed sites go through your server. Browsers' built-in "secure DNS" can't bypass your rules. |
| ⚡ **Any server** | VLESS (Reality, TLS), Hysteria2, Trojan, Shadowsocks, VMess, TUIC, AnyTLS, WireGuard, subscriptions from bots and dashboards, SOCKS5/HTTP proxies. |
| 🔁 **Auto groups** | Put several servers in one group: if the current one fails, Lanes switches to the fastest working one. |
| 🎚 **Two modes** | Simple: one button and a whitelist. Advanced: full control over every app and site. |
| 🧾 **Open source** | No telemetry, no analytics. Updates are signed: the app installs only the developer's builds. |

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/images/apps.png" alt="Apps"><br><sub><b>Apps.</b> A server for each program, with live traffic.</sub></td>
    <td width="50%"><img src="docs/images/sites.png" alt="Sites"><br><sub><b>Sites.</b> Site groups with ready-made domain sets.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/servers.png" alt="Servers"><br><sub><b>Servers.</b> Subscription data left, latency and external IP of every server.</sub></td>
    <td width="50%"><img src="docs/images/simple.png" alt="Simple mode"><br><sub><b>Simple mode.</b> One button, an auto group and a whitelist.</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td width="30%" valign="top"><img src="docs/images/menubar.png" alt="Menu bar"><br><sub><b>Menu bar.</b> Status, traffic and servers in one click.</sub></td>
    <td width="70%" valign="top"><img src="docs/images/chooser.png" alt="Mode chooser"><br><sub><b>First launch.</b> Lanes asks you to pick a mode, then gives a short tour of the screens.</sub></td>
  </tr>
</table>

> The interface speaks Russian, English and Chinese. Server addresses in the screenshots are made up.

## Install

**1. Download** `Lanes-<version>.zip` from the [latest release](https://github.com/vaindeg/lanes-zero-leak/releases/latest), unzip it and drag **Lanes** into Applications.

<details>
<summary>Check that the file wasn't tampered with</summary>

GitHub shows the SHA-256 of every file on the release page. Compare it with the hash of your download:

```bash
shasum -a 256 ~/Downloads/Lanes-*.zip
```

Every release is also signed with Ed25519 (`Lanes-<version>.zip.sig`), and the built-in updater installs an archive only if the signature matches.
</details>

**2. First launch.** Lanes is a free open-source project without a paid Apple signature, so macOS asks once: System Settings → Privacy & Security → **Open Anyway**. If there's no button, run:

```bash
xattr -dr com.apple.quarantine /Applications/Lanes.app
```

**3. Install the service.** The first-launch tour takes you to **Install Service**. macOS asks for your Mac password; Lanes never sees it. Or in one command:

```bash
sudo /Applications/Lanes.app/Contents/Resources/Daemon/install.sh
```

<p align="center"><img src="docs/images/install.png" alt="Installing the service in Settings" width="80%"></p>

**4. Add a VPN** (a subscription link, a server link or a proxy) and press the big button. Done.

> [!TIP]
> Turn off TUN/VPN mode in other VPN clients first: two system-wide tunnels get in each other's way. Tailscale can stay on.

From then on Lanes updates itself: when a new version is out, an **Update** button appears in the corner of the window.

## How it works

```mermaid
flowchart LR
    A["Apps<br/>and browsers"] --> T["Lanes tunnel<br/>(sing-box, utun199)"]
    T -- "YouTube" --> NL["Server NL"]
    T -- "Telegram" --> DE["Server DE"]
    T -- "ChatGPT, Claude" --> US["Server US"]
    T -- "whitelist" --> D["Direct"]
    K{{"Kill switch (pf)"}} -. "anything outside the tunnel<br/>is dropped" .-> X(("Internet"))
```

| Part | What it does |
|---|---|
| **Lanes.app** | The window and the menu bar icon. Keeps servers and rules, shows traffic. Never touches the system itself. |
| **lanes-helper** | A root service. Checks the plan sent by the app, builds the config, holds the kill switch and DNS, and re-checks everything every 30 seconds. |
| **sing-box** | The engine: the system tunnel and all protocols. If it crashes, launchd brings it back in seconds while the kill switch keeps the network closed. |

The full write-up (DNS, pf rules, where data lives, known limitations) is in [**How Lanes works**](docs/how-it-works.md) (Russian).

## Security

- **Open source.** Everything the app and the service do is in this repository. You can build it yourself with one command.
- **Signed updates.** Every release is signed with Ed25519. A swapped archive or a hijacked GitHub account can't push someone else's build.
- **No telemetry.** Lanes talks only to your servers, your subscription and GitHub (for updates).
- **No secrets in logs.** Keys, passwords and subscription URLs are never written to the app log or the engine log.

Found a vulnerability? Report it privately as described in [SECURITY.md](SECURITY.md).

## If something goes wrong

Emergency off lifts the kill switch block and restores normal DNS. It works even without the app:

```bash
sudo "/Library/Application Support/Lanes/bin/emergency-off.sh"
```

Remove the service completely:

```bash
sudo "/Library/Application Support/Lanes/bin/uninstall.sh"
```

Both commands are also in Lanes under Settings, with a Copy button.

## Build from source

All you need is the Xcode Command Line Tools:

```bash
xcode-select --install
```

```bash
git clone https://github.com/vaindeg/lanes-zero-leak.git && cd lanes-zero-leak
```

The engine binary is too large for git: take `Lanes.app/Contents/Resources/bin/sing-box` from a release and put it in `Vendor/`, or build it with [these steps](Vendor/README-sing-box.md). Then:

```bash
./build.sh
```

Engine tests (300+ checks) and translation table tests:

```bash
swiftc -target "$(uname -m)-apple-macos14.0" Engine/*.swift Tests/Engine/main.swift -o build/engine-tests && build/engine-tests
```

```bash
swiftc -target "$(uname -m)-apple-macos14.0" App/L10n*.swift Tests/L10n/main.swift -o build/l10n-tests && build/l10n-tests
```

<details>
<summary>What's where</summary>

```
App/        the interface: SwiftUI, menu bar, translations
Engine/     links and subscriptions, routing plan, sing-box config, pf rules
Helper/     the root service: plan checks, kill switch, DNS
Daemon/     install, uninstall, emergency off, service plists
Vendor/     the sing-box patch and build steps
Tests/      engine and translation tests
Tools/      release script, signing key, icon
docs/       documentation and images
```
</details>

## Contributing

Bugs and ideas go to [Issues](https://github.com/vaindeg/lanes-zero-leak/issues). How to send a fix: [CONTRIBUTING.md](CONTRIBUTING.md). Version history: [CHANGELOG.md](CHANGELOG.md).

## License

Lanes is released under the [MIT License](LICENSE). The sing-box engine is GPL-3.0-or-later: its license and patch are in [`Licenses/`](Licenses) and inside the app, and the full source is attached to every release. The Montserrat and Oswald fonts are under the SIL Open Font License 1.1.
