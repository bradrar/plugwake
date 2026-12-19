// Plugwake: a menu bar app that keeps the Mac awake with the lid
// closed only while the charger is connected.
//
// Charger in   -> pmset disablesleep 1 (closing the lid does not sleep)
// Charger out  -> pmset disablesleep 0, and if the lid is already closed,
//                 put the Mac to sleep right away
// Lid closed while on the charger -> the built-in screen goes black
//                 (see BuiltInScreen.swift) and comes back when it opens
// Switched off or quit -> disablesleep 0 (normal sleep)
//
// pmset disablesleep needs root, so the app runs it through `sudo -n`,
// relying on a sudoers rule that allows only `pmset disablesleep 0/1`.
// "Set Up Permission..." in the menu creates that rule (asks for your
// password once). Going to sleep (`pmset sleepnow`) needs no permission.

import AppKit
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement

let sudoersPath = "/etc/sudoers.d/plugwake"
let enabledKey = "enabled"
let launchedBeforeKey = "launchedBefore"

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let detailLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let enabledItem = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "e")
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let setupItem = NSMenuItem(title: "Set Up Permission…", action: #selector(setUpPermission), keyEquivalent: "")
    private var timer: Timer?
    private var lastOnAC: Bool?
    private let screen = BuiltInScreen()
    private var shuttingDown = false  // quitting or uninstalling: change nothing more
    private var lidPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0
    private var permissionProblem = false
    private var permissionOK = true  // checked at launch and after setup
    private var signalSources: [DispatchSourceSignal] = []
    // While on the charger, hold the same "keep awake" assertions a
    // keep-awake app would, so remote apps (Parsec) treat the Mac as in use.
    private var systemAssertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0
    private var userActivityAssertion: IOPMAssertionID = 0

    private var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Only one copy may run. If another is already running, quit quietly.
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != me }
        if !others.isEmpty {
            exit(0)  // exit, not terminate: must not switch the other copy's setting off
        }

        // Opened straight from the downloaded disk image: ask to install first.
        if Bundle.main.bundlePath.hasPrefix("/Volumes/") {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = "Move Plugwake to Applications first"
            a.informativeText = "Drag Plugwake onto the Applications folder in the installer window, then open it from Applications."
            a.addButton(withTitle: "Quit")
            a.runModal()
            exit(0)
        }

        // If the app is stopped with a signal (for example a logout or a
        // force quit from Terminal), still switch closed-lid sleep back off.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        let menu = NSMenu()
        statusLine.isEnabled = false
        detailLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(detailLine)
        menu.addItem(.separator())
        enabledItem.target = self
        loginItem.target = self
        setupItem.target = self
        menu.addItem(enabledItem)
        menu.addItem(loginItem)
        menu.addItem(setupItem)
        menu.addItem(.separator())
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let about = NSMenuItem(title: "Plugwake \(version) on GitHub", action: #selector(openGitHub), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let uninstallItem = NSMenuItem(title: "Uninstall Plugwake…", action: #selector(uninstall), keyEquivalent: "")
        uninstallItem.target = self
        menu.addItem(uninstallItem)
        let quit = NSMenuItem(title: "Quit Plugwake", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu

        // First launch from Applications: start at login by default (can be
        // turned off in the menu). Never register a copy outside Applications.
        let inApplications = Bundle.main.bundlePath.hasPrefix("/Applications/")
        if inApplications, !UserDefaults.standard.bool(forKey: launchedBeforeKey) {
            UserDefaults.standard.set(true, forKey: launchedBeforeKey)
            try? SMAppService.mainApp.register()
        } else if inApplications, SMAppService.mainApp.status == .enabled {
            // Re-point "Open at Login" at this copy, in case it was
            // registered from another location.
            try? SMAppService.mainApp.unregister()
            try? SMAppService.mainApp.register()
        }

        // React immediately when the power source changes.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<AppDelegate>.fromOpaque(ctx).takeUnretainedValue().reconcile()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        // Safety net: re-check every 5 seconds in case another app changed it.
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.reconcile() }

        watchLid()

        // After any wake, re-check (plugging in while asleep wakes the Mac).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.lastOnAC = nil
            self?.reconcile()
        }

        permissionOK = hasPermission()
        reconcile()

        // First run on a new Mac: the permission rule isn't there yet.
        if !permissionOK {
            DispatchQueue.main.async { [weak self] in self?.offerPermissionSetup() }
        }
    }

    /// Calls updateScreen() as soon as the lid opens or closes.
    private func watchLid() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        lidPort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { ctx, _, _, _ in
            guard let ctx else { return }
            Unmanaged<AppDelegate>.fromOpaque(ctx).takeUnretainedValue().updateScreen()
        }, Unmanaged.passUnretained(self).toOpaque(), &lidNotification)
    }

    /// Black while the lid is closed on the charger, normal otherwise.
    private func updateScreen() {
        if shuttingDown { return }
        screen.setBlack(enabled && isOnACPower() && isLidClosed())
    }

    private func hasPermission() -> Bool {
        run("/usr/bin/sudo", ["-n", "-l", "/usr/bin/pmset", "disablesleep", "1"]).status == 0
    }

    private func offerPermissionSetup() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "One-time setup"
        a.informativeText = """
            To keep your Mac awake with the lid closed, Plugwake needs permission \
            to switch macOS's closed-lid sleep on and off.

            It adds a single rule that allows only "pmset disablesleep 0" and \
            "pmset disablesleep 1". You'll be asked for your password once.
            """
        a.addButton(withTitle: "Set Up Permission")
        a.addButton(withTitle: "Later")
        if a.runModal() == .alertFirstButtonReturn {
            setUpPermission()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        shuttingDown = true
        screen.setBlack(false)
        holdAwakeAssertions(false)
        setDisableSleep(false)
    }

    // MARK: - Removal

    private func appWasRemoved() -> Bool {
        // bundlePath keeps the path the app was launched from; after a move
        // to the Trash nothing exists there any more.
        !FileManager.default.fileExists(atPath: Bundle.main.bundlePath)
    }

    /// Everything Plugwake changed, undone (except the permission rule,
    /// which needs your password: see uninstall()).
    private func restoreNormalSleep() {
        shuttingDown = true
        screen.setBlack(false)
        holdAwakeAssertions(false)
        setDisableSleep(false)
        try? SMAppService.mainApp.unregister()
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
            UserDefaults.standard.synchronize()
        }
    }

    /// macOS only decides on closed-lid sleep when the lid closes. If
    /// closed-lid mode is switched off while the lid is already shut, the
    /// Mac would stay awake until the lid is opened, so sleep it now.
    private func sleepIfLidClosed() {
        if isLidClosed() {
            run("/usr/bin/pmset", ["sleepnow"])
        }
    }

    private func cleanUpAfterRemoval() {
        timer?.invalidate()
        restoreNormalSleep()
        sleepIfLidClosed()
        exit(0)  // already cleaned up; skip applicationWillTerminate
    }

    @objc private func uninstall() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Uninstall Plugwake?"
        a.informativeText = """
            Your Mac goes back to normal sleep. Plugwake removes its login item, \
            its settings and its permission rule (you'll be asked for your password), \
            then moves itself to the Trash.
            """
        a.addButton(withTitle: "Uninstall")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }

        timer?.invalidate()
        restoreNormalSleep()  // needs the rule, so it runs first

        let script = "do shell script \"/bin/rm -f /etc/sudoers.d/plugwake /etc/sudoers.d/lid-on-charger\" " +
                     "with administrator privileges with prompt \"Plugwake is removing its permission rule.\""
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        let ruleRemoved = err == nil

        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, _ in
            self.sleepIfLidClosed()
            if !ruleRemoved {
                self.alert("Plugwake is uninstalled",
                           "Your Mac is back to normal sleep. The permission rule wasn't removed. " +
                           "To remove it, run this in Terminal:\n\nsudo rm -f /etc/sudoers.d/plugwake")
            }
            exit(0)
        }
    }

    // MARK: - Core logic

    func reconcile() {
        if shuttingDown { return }
        // The app was deleted or moved to the Trash while running: put the
        // Mac back to normal sleep, remove what the app added, and quit.
        if appWasRemoved() {
            cleanUpAfterRemoval()
            return
        }
        updateScreen()
        let onAC = isOnACPower()
        let want = enabled && onAC
        let wasOn = currentDisableSleep()
        if wasOn != want {
            permissionProblem = !setDisableSleep(want)
        } else {
            permissionProblem = false
        }
        // Closed-lid mode just went off (unplugged, or Enabled switched off)
        // while the lid is shut: sleep now, as a normal Mac would.
        if wasOn, !want, !permissionProblem {
            sleepIfLidClosed()
        }
        // Just plugged in (or just woke up on the charger): tell macOS a user
        // is active so it comes fully awake, with network and remote apps
        // running, even with the lid closed. Repeat shortly after, while the
        // wake finishes.
        if want, lastOnAC != true {
            declareUserActive()
            for delay in [2.0, 6.0, 15.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.enabled, self.isOnACPower() else { return }
                    self.declareUserActive()
                }
            }
        }
        holdAwakeAssertions(want)
        lastOnAC = onAC
        refreshUI()
    }

    private func declareUserActive() {
        IOPMAssertionDeclareUserActivity("Plugwake: charger connected" as CFString,
                                         kIOPMUserActiveLocal, &userActivityAssertion)
    }

    private func holdAwakeAssertions(_ on: Bool) {
        if on {
            if systemAssertion == 0 {
                IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "Plugwake: keep the Mac awake" as CFString, &systemAssertion)
            }
            if displayAssertion == 0 {
                IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "Plugwake: keep the display on" as CFString, &displayAssertion)
            }
        } else {
            if systemAssertion != 0 { IOPMAssertionRelease(systemAssertion); systemAssertion = 0 }
            if displayAssertion != 0 { IOPMAssertionRelease(displayAssertion); displayAssertion = 0 }
        }
    }

    private func isOnACPower() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        else { return false }
        return type == kIOPMACPowerKey
    }

    private func isLidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? Bool) ?? false
    }

    private func currentDisableSleep() -> Bool {
        let out = run("/usr/bin/pmset", ["-g"]).output
        for line in out.split(separator: "\n") where line.contains("SleepDisabled") {
            return line.split(whereSeparator: { $0 == " " || $0 == "\t" }).last == "1"
        }
        return false
    }

    @discardableResult
    private func setDisableSleep(_ on: Bool) -> Bool {
        run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "disablesleep", on ? "1" : "0"]).status == 0
    }

    @discardableResult
    private func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    // MARK: - UI

    private func refreshUI() {
        let active = currentDisableSleep()
        let symbol: String
        if permissionProblem {
            symbol = "exclamationmark.triangle"
            statusLine.title = "Needs permission"
            detailLine.title = "Choose Set Up Permission… below"
        } else if !enabled {
            symbol = "laptopcomputer.slash"
            statusLine.title = "Off"
            detailLine.title = "Lid closed = normal sleep"
        } else if active {
            symbol = "powerplug.fill"
            statusLine.title = "On: charger connected"
            detailLine.title = "Lid closed = stays awake, screen black"
        } else {
            symbol = "powerplug"
            statusLine.title = "Waiting: on battery"
            detailLine.title = "Lid closed = sleeps"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: statusLine.title)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "Plugwake: \(statusLine.title)"

        enabledItem.state = enabled ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        setupItem.isHidden = !permissionProblem && permissionOK
    }

    // MARK: - Actions

    @objc private func toggleEnabled() {
        enabled.toggle()
        reconcile()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            alert("Couldn't change Open at Login", error.localizedDescription +
                  "\n\nYou can add it yourself in System Settings > General > Login Items.")
        }
        reconcile()
    }

    @objc private func setUpPermission() {
        let user = NSUserName()
        let rule = "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset disablesleep 1, /usr/bin/pmset disablesleep 0"
        // Write to a private temp file, validate with visudo, then install.
        // (No double quotes: this text goes inside an AppleScript string.
        // mktemp paths never contain spaces.)
        let shell = "t=$(/usr/bin/mktemp) && printf '%s\\n' '\(rule)' > $t && " +
                    "/usr/sbin/visudo -cf $t && " +
                    "/usr/bin/install -o root -g wheel -m 0440 $t \(sudoersPath); rm -f $t"
        let script = "do shell script \"\(shell)\" with administrator privileges " +
                     "with prompt \"Plugwake needs permission to switch closed-lid sleep on and off.\""
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        if let err, (err[NSAppleScript.errorNumber] as? Int) != -128 {
            alert("Setup failed", "\(err[NSAppleScript.errorMessage] ?? "Unknown error")")
        }
        permissionOK = hasPermission()
        reconcile()
    }

    @objc private func openGitHub() {
        NSWorkspace.shared.open(URL(string: "https://github.com/bradrar/plugwake")!)
    }

    @objc private func quit() {
        timer?.invalidate()
        shuttingDown = true
        screen.setBlack(false)
        holdAwakeAssertions(false)
        if currentDisableSleep(), setDisableSleep(false) {
            sleepIfLidClosed()
        }
        NSApp.terminate(nil)
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
