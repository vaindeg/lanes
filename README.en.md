<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Lanes icon: three connected nodes on a dark tile">
</p>

<h1 align="center">Lanes Zero Leak Router</h1>

<p align="center">
  <b>A VPN router for macOS: its own route for every app and site, and your real IP never leaks.</b><br>
  System-level kill switch, DNS leak protection, VPN subscriptions, personal servers and proxies.<br>
  Free and open source.
</p>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/releases/latest"><img src="https://img.shields.io/github/v/release/vaindeg/lanes-zero-leak-router?style=flat-square&color=2EE6B6&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-111?style=flat-square" alt="Apple Silicon + Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2EE6B6?style=flat-square" alt="MIT"></a>
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/actions/workflows/tests.yml"><img src="https://img.shields.io/github/actions/workflow/status/vaindeg/lanes-zero-leak-router/tests.yml?branch=main&style=flat-square&label=tests" alt="Tests"></a>
  <img src="https://img.shields.io/badge/open%20source-100%25-2EE6B6?style=flat-square" alt="Open source">
</p>

<p align="center">
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/releases/latest/download/Lanes.dmg"><img src="https://img.shields.io/badge/Download%20for%20macOS-2EE6B6?style=for-the-badge&logo=apple&logoColor=black" height="40" alt="Download for macOS"></a>
  &nbsp;
  <a href="https://github.com/vaindeg/lanes-zero-leak-router/archive/refs/heads/main.zip"><img src="https://img.shields.io/badge/Source%20code-1B2A2D?style=for-the-badge&logo=github&logoColor=white" height="40" alt="Source code"></a>
</p>

<p align="center">
  <a href="README.md">Русский</a> · <b>English</b>
</p>

<br>

<p align="center">
  <img src="docs/images/dashboard.png" alt="Lanes dashboard: status, default route, apps, servers and live traffic" width="100%">
  <br>
  <sub>The dashboard: protection status, default route, apps, servers and live traffic.</sub>
</p>

<p align="center">
  <a href="#what-lanes-does">Features</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#install">Install</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#security">Security</a> ·
  <a href="#build-from-source">Build</a>
</p>

## What Lanes does

<table>
  <tr>
    <td width="50%">
      <br>
      <b>🧭 A route for every app</b>
      <br><br>
      Telegram through Germany, Mail through the Netherlands, your bank direct. Each app shows the internet exactly the IP you picked for it.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🌐 A route for every site</b>
      <br><br>
      YouTube through one server, ChatGPT and Claude through the US. Russian sites go direct via a built-in whitelist of 400+ domains.
      <br>&nbsp;
    </td>
  </tr>
  <tr>
    <td width="50%">
      <br>
      <b>🛡 System-level kill switch</b>
      <br><br>
      The macOS firewall drops anything that tries to leave outside the tunnel, even while the VPN restarts or crashes.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🔒 No DNS leaks</b>
      <br><br>
      Lookups for routed sites go through your server. Browsers' built-in "secure DNS" can't bypass your rules.
      <br>&nbsp;
    </td>
  </tr>
  <tr>
    <td width="50%">
      <br>
      <b>⚡ VPN subscriptions, personal servers and proxies</b>
      <br><br>
      Paste a subscription from a bot or dashboard, a link to your own server or a proxy: Lanes speaks all the popular protocols.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🔁 Auto groups</b>
      <br><br>
      Put several servers in one group: if the current one fails, Lanes switches to the fastest working one.
      <br>&nbsp;
    </td>
  </tr>
  <tr>
    <td width="50%">
      <br>
      <b>🎚 Two modes</b>
      <br><br>
      Simple: one button and a whitelist. Advanced: full control over every app and site.
      <br>&nbsp;
    </td>
    <td width="50%">
      <br>
      <b>🧾 Fully open source</b>
      <br><br>
      All the code is out in the open, with no telemetry or analytics. Updates are signed: the app installs only the developer's builds.
      <br>&nbsp;
    </td>
  </tr>
</table>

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
    <td width="70%" valign="top"><img src="docs/images/chooser.png" alt="Mode chooser"><br><sub><b>First launch.</b> Pick a language (English, Russian or Chinese) and a mode, then take a short tour of the screens.</sub></td>
  </tr>
</table>

> The interface speaks Russian, English and Chinese. Server addresses in the screenshots are made up.

## Install

**1. Download [Lanes.dmg](https://github.com/vaindeg/lanes-zero-leak-router/releases/latest/download/Lanes.dmg)** (the "Download for macOS" button above), open it and drag **Lanes** into Applications.

<details>
<summary>Check that the file wasn't tampered with</summary>

GitHub shows the SHA-256 of every file on the release page. Compare it with the hash of your download:

```bash
shasum -a 256 ~/Downloads/Lanes.dmg
```

The built-in updater downloads `Lanes-<version>.zip` and installs it only if its Ed25519 signature (`.sig`) matches. All files are on the [latest release](https://github.com/vaindeg/lanes-zero-leak-router/releases/latest) page.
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

<p align="center">
  <img src="docs/images/how-it-works-en.png" alt="Diagram: apps and sites go through the Lanes tunnel, each to its own server, while the kill switch drops anything that tries to leave outside the tunnel" width="100%">
</p>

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
git clone https://github.com/vaindeg/lanes-zero-leak-router.git && cd lanes-zero-leak-router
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

Bugs and ideas go to [Issues](https://github.com/vaindeg/lanes-zero-leak-router/issues). How to send a fix: [CONTRIBUTING.md](CONTRIBUTING.md). Version history: [CHANGELOG.md](CHANGELOG.md).

## License

Lanes is released under the [MIT License](LICENSE). The sing-box engine is GPL-3.0-or-later: its license and patch are in [`Licenses/`](Licenses) and inside the app, and the full source is attached to every release. The Montserrat and Oswald fonts are under the SIL Open Font License 1.1.
