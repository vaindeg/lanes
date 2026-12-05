# Lanes for Android and Windows: the plan

Status: planned, not started. The macOS app stays the reference for behaviour and design.

## Goal

- One repository, three apps: `App/` (macOS, as now), `android/`, `windows/`.
- Every release carries `Lanes.dmg`, `Lanes.apk` and `Lanes-Setup.exe` under one version number, plus the engine source.
  The README gets three buttons: «Скачать для macOS / Windows / Android», each pointing at
  `releases/latest/download/<file>`. One shared version keeps every button and the macOS updater working.
- «Install from a link»: a person gives the repository link to their coding assistant and says «install it». The README
  keeps a short, exact install section per system so an assistant can follow it. Nothing more is planned for that.

## What is shared

- The engine: sing-box `1.14.7-lanes` (GPL-3.0), same patch, built per platform.
- The logic now in `Engine/*.swift` (~3,100 lines): links and subscriptions, the routing plan, the sing-box config,
  the Russian whitelist. Port it once to Go as `core/` (sing-box is Go), with the Swift tests ported as Go tests, and use
  it from Android (gomobile, next to libbox) and Windows (inside the service). macOS keeps its Swift engine for now.

## Android (first)

- Kotlin + Jetpack Compose, minSdk 26, target the current SDK.
- Tunnel: `VpnService` + sing-box `libbox` (gomobile .aar) in the app process. Per-app routing comes from the system
  (`addAllowedApplication` / `addDisallowedApplication`); per-site routing from the sing-box rules.
- Kill switch: the system's «Always-on VPN» + «Block connections without VPN». Lanes opens that settings screen and
  shows whether it is on. Works from boot, unlike macOS before the FileVault unlock.
- Updates: the same GitHub feed and Ed25519 check as macOS, then the system installer
  (`REQUEST_INSTALL_PACKAGES`). The APK signing key is made once and kept like the macOS release key; losing it means
  users can never update.
- Licence: libbox is linked into the app, so the Android app is GPL-3.0-or-later (macOS and Windows stay MIT, the engine
  runs there as a separate process).
- Design, redone for Android rather than copied:
  - window size classes: compact (phones, bottom navigation), medium (foldables, small tablets: navigation rail),
    expanded (tablets, two panes);
  - one-hand reach: the power button and the main actions in the lower half;
  - Material 3 structure with the Lanes look (dark theme, mint accent, Oswald/Montserrat), edge-to-edge,
    predictive back, system font scaling up to 200 %, TalkBack labels;
  - a quick-settings tile and a persistent notification for the tunnel state (the Android counterpart of the menu bar);
  - screenshots for review at 360×800, 412×915, a foldable and a tablet, in ru/en/zh.
- Distribution: the APK on GitHub Releases. Google Play is optional and later.

## Windows (second)

- .NET 8 + WinUI 3 for the interface; a Windows service (LocalSystem) runs sing-box, the counterpart of the macOS helper.
- Tunnel: sing-box TUN with wintun; per-app rules by process path, per-site rules as on macOS.
- Kill switch: Windows Firewall rules (block outbound by default, allow the engine and the LAN), which persist across
  reboots and apply before sign-in.
- Built on GitHub Actions (windows runner), so no Windows machine is needed to build; one is needed to test.
- Unsigned at first: SmartScreen shows «Windows protected your PC» → «More info» → «Run anyway». A code-signing
  certificate is optional.

## Needed from the owner

- Disk space: the Mac has about 9 GB free; the Android toolchain needs about 15 GB (JDK, Go, Android SDK and NDK, an
  emulator image, Gradle caches). Free up space or connect the T7 drive for the SDK.
- A yes to download: JDK 21, Go, Android command-line tools, SDK, NDK, an emulator image.
- An Android phone with USB debugging for the final checks (the emulator covers the rest).
- A Windows PC, or a Windows 11 virtual machine on the Mac (UTM is free), for testing.
- Decisions: GPL-3.0 for the Android app; no paid signing or store accounts for now.

## Order of work

1. `core/` in Go with the ported tests.
2. libbox + core as an .aar; a bare VPN that connects with one server.
3. The Android interface, screen by screen, with screenshots for review.
4. Updates, the APK release in `Tools/release.sh`, the README buttons.
5. Windows: service, firewall kill switch, interface, CI build, installer.
