import AppKit
import ServiceManagement
import Darwin

// Lanes lives in the menu bar. The Dock icon shows only while the main window is open; closing the window leaves
// Lanes running in the menu bar (subscriptions keep refreshing, the menu keeps showing status). At login Lanes starts
// quietly: menu bar only, no window. The VPN itself never depends on any of this: the root service runs it.

/// Start at login, through the system's login items.
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }
    static var enabled: Bool { status == .enabled }
    static var needsApproval: Bool { status == .requiresApproval }

    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            return false
        }
    }

    private static let offeredKey = "loginItemOffered"

    /// Lanes starts with the Mac by default, switched on once: after that the user's choice in Settings stands.
    static func enableOnce() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: offeredKey) else { return }
        d.set(true, forKey: offeredKey)
        if status == .notRegistered || status == .notFound { set(true) }
    }

    /// Whether this launch is the one macOS made at login. macOS marks the launch event for login items; as a
    /// fallback, a launch within 90 s of the Dock starting (macOS starts it at login) counts too while Lanes is a
    /// login item.
    static func launchedAtLogin() -> Bool {
        if let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEOpenApplication),
           e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            return true
        }
        guard enabled,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let started = dock.launchDate ?? processStart(dock.processIdentifier) else { return false }
        return Date().timeIntervalSince(started) < 90
    }

    private static func processStart(_ pid: pid_t) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let t = info.kp_proc.p_starttime
        guard t.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }
}

/// The main window and the Dock icon that goes with it.
@MainActor
enum MainWindow {
    /// Asks the menu bar (always alive) to open the window: only a SwiftUI view can call openWindow.
    static let openRequest = Notification.Name("app.lanes.openMainWindow")
    /// Set for a quiet launch: the window SwiftUI opens by itself at launch is closed as soon as it appears.
    static var suppressFirst = false

    static func show() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NotificationCenter.default.post(name: openRequest, object: nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The window's content appeared. False when it was the launch window of a quiet start (already closing).
    static func didAppear() -> Bool {
        if suppressFirst {
            suppressFirst = false
            DispatchQueue.main.async { windows().forEach { $0.close() } }
            return false
        }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    static func closeLaunchWindowIfShown() {
        let shown = windows().filter(\.isVisible)
        guard suppressFirst, !shown.isEmpty else { return }
        suppressFirst = false
        shown.forEach { $0.close() }
    }

    /// The window closed: Lanes stays in the menu bar, without a Dock icon.
    static func didDisappear() {
        if windows().contains(where: \.isVisible) { return }
        NSApp.setActivationPolicy(.accessory)
    }

    private static func windows() -> [NSWindow] {
        NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }
    }
}

final class LanesAppDelegate: NSObject, NSApplicationDelegate {
    @MainActor
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Decided this early so a quiet start never flashes a Dock icon. «--menubar» is the same start by hand.
        if CommandLine.arguments.contains("--menubar") || LoginItem.launchedAtLogin() { startQuietly() }
    }

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        // The launch event is readable only now: the login mark macOS puts on it is the surest sign.
        if !MainWindow.suppressFirst && NSApp.activationPolicy() == .regular && LoginItem.launchedAtLogin() {
            startQuietly()
            // The launch window may be on screen already: close it now; if not, it closes when it appears.
            DispatchQueue.main.async { MainWindow.closeLaunchWindowIfShown() }
        }
        LoginItem.enableOnce()
    }

    @MainActor
    private func startQuietly() {
        MainWindow.suppressFirst = true
        NSApp.setActivationPolicy(.accessory)
    }

    /// Lanes opened again (Finder, Launchpad, Spotlight) while it runs in the menu bar: show the window.
    @MainActor
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainWindow.show() }
        return true
    }

    /// Closing the window keeps Lanes in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

