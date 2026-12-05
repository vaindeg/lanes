# Changelog · История версий

Lanes updates itself; this is what changed in each version. Files are on the [Releases](https://github.com/vaindeg/lanes-zero-leak-router/releases) page.
Lanes обновляется сам; здесь — что менялось в каждой версии. Файлы — на странице [Releases](https://github.com/vaindeg/lanes-zero-leak-router/releases).

## [0.8.3] — 2026-12-06

- Route any program, not only apps in /Applications: «Add program» takes any app, program file or folder, and programs that go online (command-line tools, scripts, apps elsewhere) show up in Apps on their own, with their path and traffic.
- The Android emulator is listed in Apps, so it can get its own route.
- Traffic shows for every app, not only apps with a rule.

## [0.8.2] — 2026-12-06

- Stripe in quick add: one click adds the dashboard, checkout and payment pages, card fields and Link as one site group, with its own icon. It opens with your first auto group picked.
- The route picker for apps and sites shows auto groups first, under their own heading; before, they sat at the end of the server list, out of sight.

## [0.8.1] — 2026-12-05

- A new version shows sooner: besides launch and every six hours, Lanes checks when you open the menu or the window and when the Mac wakes, if the last check is over half an hour old.

## [0.8] — 2026-12-05

- Lanes lives in the menu bar: close the window and it leaves the Dock, while the VPN, kill switch, subscription refresh and server checks keep working. The window opens from the menu bar or by launching Lanes again.
- Open at login: Lanes starts quietly in the menu bar, with no window. On by default, switched off in Settings → Startup.
- The menu bar announces a new version next to the status, with its own Update button and an arrow by the icon. Critical updates (a «[critical]» line in the notes) show in orange and «Later» does not hide them.
- After any update Lanes shows what changed: the release notes now travel inside the app.
- First launch: pick the interface language (Russian, English, Chinese) on the same screen as the mode.
- Menu bar: the simple mode's auto group shows the group mark instead of a flag.
- Every release also carries Lanes.dmg: the README download button gets it in one click.
- Updates come from the renamed repository, vaindeg/lanes-zero-leak-router; the old addresses redirect.
- Design: update buttons, notices and tags share one small, neatly rounded button style.

## [0.7] — 2026-12-04

- More reliable: Lanes no longer crashes on malformed links, and links the VPN couldn't start are fixed or refused when added.
- Simple mode works with any number of servers; with no working server Lanes can still load your subscription.
- With the kill switch off, a VPN that fails to start no longer cuts you off: Lanes goes direct and tells you why.
- Fewer leaks: DNS for sites that go through a server now goes through it too; browsers' built-in secure DNS no longer bypasses your rules; site icons load through their server.
- The kill switch lets only the VPN itself out, not every system process. Tailscale keeps working.
- Captive portals in hotels and cafés open again.
- Subscriptions: a server whose address changed is updated in place, servers you deleted stay deleted, and the provider's refresh interval is honoured.
- Server checks use less data and pause on Personal Hotspot.
- Interface: the tour starts with installing the service and adding a server, errors are shown in full, simple mode can manage servers and subscriptions, and insecure servers are flagged.

## [0.6] — 2026-12-04

- Updates from GitHub: Lanes checks for new versions, shows what changed and installs signed builds in one click.
- A fuller Russian whitelist.
- Translated tab bar.
- Direct lookups ask for IPv4 only.

## [0.5] — 2026-12-04

- Two modes: Simple (one button and a whitelist) and Advanced (a route for every app and site).
- First-launch onboarding and a guided tour.
- More protocols: TUIC, AnyTLS, Hysteria v1, WireGuard, Shadowsocks plugins (obfs-local, v2ray-plugin).
- Import of settings from earlier versions.
- Interface in Russian, English and Chinese.

## [0.4] — 2026-12-03

- First public version: per-app and per-site routing for macOS through sing-box, with a pf kill switch.

[0.8.3]: https://github.com/vaindeg/lanes-zero-leak-router/releases/tag/v0.8.3
[0.8.2]: https://github.com/vaindeg/lanes-zero-leak-router/releases/tag/v0.8.2
[0.8.1]: https://github.com/vaindeg/lanes-zero-leak-router/releases/tag/v0.8.1
[0.8]: https://github.com/vaindeg/lanes-zero-leak-router/releases/tag/v0.8
[0.7]: https://github.com/vaindeg/lanes-zero-leak-router/releases/tag/v0.7
[0.6]: https://github.com/vaindeg/lanes-zero-leak-router/compare/v0.4...v0.6
[0.5]: https://github.com/vaindeg/lanes-zero-leak-router/commit/d7ee871
[0.4]: https://github.com/vaindeg/lanes-zero-leak-router/tree/v0.4
