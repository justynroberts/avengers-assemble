// MIT License - Copyright (c) fintonlabs.com
import AppKit
import AssembleCore
import ServiceManagement

/// Menu bar item. Left-click assembles; right-click (or ⌃/⌥-click) opens the menu.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let defaults = UserDefaults.standard

    private let targetKey = "targetDisplayUUID"
    private let targetNameKey = "targetDisplayName"
    private let gapKey = "gap"
    private let appKey = "targetAppBundleID"
    private let appNameKey = "targetAppName"
    private let frontmost = "frontmost"
    private let defaultApp = (id: "com.googlecode.iterm2", name: "iTerm2")
    private let autoUpdateKey = "checkForUpdatesAutomatically"
    private let promptedKey = "lastPromptedUpdateVersion"

    private var availableUpdate: Release?
    private var updateTimer: Timer?
    private var installing = false

    private var autoUpdate: Bool {
        get { defaults.object(forKey: autoUpdateKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: autoUpdateKey) }
    }

    private var gap: Double {
        get { defaults.object(forKey: gapKey) as? Double ?? 8 }
        set { defaults.set(newValue, forKey: gapKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Icon.assemble()
            button.toolTip = "Assemble windows (right-click for options)"
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        menu.delegate = self

        // First check shortly after launch, then daily.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.backgroundCheck() }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            self?.backgroundCheck()
        }
    }

    // MARK: Updates

    private func backgroundCheck() {
        guard autoUpdate, !installing else { return }
        Task { @MainActor in
            guard let release = try? await Updater.latest(),
                  Updater.isNewer(release.version, than: Updater.currentVersion) else { return }
            availableUpdate = release
            // Ask once per version; afterwards it waits in the menu.
            if defaults.string(forKey: promptedKey) != release.version {
                defaults.set(release.version, forKey: promptedKey)
                offer(release)
            }
        }
    }

    @objc private func checkForUpdates() {
        Task { @MainActor in
            do {
                let release = try await Updater.latest()
                if Updater.isNewer(release.version, than: Updater.currentVersion) {
                    availableUpdate = release
                    offer(release)
                } else {
                    alert("Assemble is up to date.", info: "You have version \(Updater.currentVersion), the latest release.")
                }
            } catch {
                alert("Couldn't check for updates.", info: error.localizedDescription)
            }
        }
    }

    @objc private func installAvailableUpdate() {
        if let availableUpdate { install(availableUpdate) }
    }

    private func offer(_ release: Release) {
        let a = NSAlert()
        a.messageText = "Assemble \(release.version) is available."
        a.informativeText = "You have \(Updater.currentVersion). Assemble will install the update and restart."
        a.addButton(withTitle: "Install and Restart")
        a.addButton(withTitle: "Later")
        a.addButton(withTitle: "Release Notes")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: install(release)
        case .alertThirdButtonReturn: NSWorkspace.shared.open(release.pageURL)
        default: break
        }
    }

    private func install(_ release: Release) {
        guard !installing else { return }
        installing = true
        statusItem.button?.image = symbol("arrow.down.circle")
        statusItem.button?.toolTip = "Installing Assemble \(release.version)…"
        Task { @MainActor in
            do {
                let app = try await Updater.install(release)
                Updater.relaunch(app)
            } catch {
                installing = false
                statusItem.button?.image = Icon.assemble()
                statusItem.button?.toolTip = "Assemble windows (right-click for options)"
                alert("The update wasn't installed.", info: error.localizedDescription)
            }
        }
    }

    // MARK: Click handling

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
        if wantsMenu {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil   // so the next left-click assembles again
        } else {
            assemble()
        }
    }

    // MARK: Assemble

    @objc private func assemble() {
        guard Windows.isTrusted else {
            askForAccessibility()
            return
        }
        guard let app = targetApp() else {
            flash("xmark")   // the chosen app isn't running
            return
        }
        guard let display = targetDisplay() else {
            let name = defaults.string(forKey: targetNameKey) ?? "The chosen monitor"
            alert("\(name) isn't connected.",
                  info: "Connect it, or right-click the Assemble icon and pick another monitor.")
            return
        }
        let windows = Windows.tileable(of: app)
        guard !windows.isEmpty else { flash("xmark"); return }

        // Bring minimised windows back first. They animate out of the Dock and
        // ignore moves until that finishes, so tile after a short wait.
        let minimised = windows.filter(Windows.isMinimised)
        minimised.forEach(Windows.restore)
        app.activate(options: [.activateAllWindows])

        let frames = Layout.frames(count: windows.count, in: display.usableRectTopLeft, gap: gap)
        let tile = {
            Windows.withEnhancedUIOff(app) {
                for (window, frame) in zip(windows, frames) { Windows.place(window, in: frame) }
            }
            windows.reversed().forEach(Windows.raise)   // keep the original stacking order
            self.flash("checkmark")
        }
        if minimised.isEmpty {
            tile()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: tile)
        }
    }

    /// The system prompt appears only the first time. If an older build with a
    /// different signature was granted, Settings shows Assemble switched on but
    /// the grant doesn't match this copy; resetting clears that stale entry.
    private func askForAccessibility() {
        let a = NSAlert()
        a.messageText = "Assemble needs Accessibility permission to move windows."
        a.informativeText = """
        Turn on Assemble in System Settings > Privacy & Security > Accessibility.

        If it's already on and you still see this, the entry belongs to an older copy of Assemble. \
        Choose Reset Permission, then turn Assemble on again when asked.
        """
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Reset Permission")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn:
            Windows.requestTrust()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        case .alertSecondButtonReturn:
            Windows.resetTrust()
            Windows.requestTrust()
        default:
            break
        }
    }

    /// The app whose windows get assembled: the saved one if it's running, or
    /// whichever app is frontmost when "Frontmost App" is chosen.
    private func targetApp() -> NSRunningApplication? {
        let id = defaults.string(forKey: appKey) ?? defaultApp.id
        if id == frontmost {
            let front = NSWorkspace.shared.frontmostApplication
            return front?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : front
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first
    }

    private var targetAppTitle: String {
        let id = defaults.string(forKey: appKey) ?? defaultApp.id
        if id == frontmost { return "Frontmost App" }
        return defaults.string(forKey: appNameKey) ?? defaultApp.name
    }

    /// The chosen monitor, or the main display if none has been chosen yet.
    /// Returns nil only when a monitor was chosen and is not connected.
    private func targetDisplay() -> Display? {
        guard let uuid = defaults.string(forKey: targetKey) else {
            return Display.all().first { $0.screen == NSScreen.main } ?? Display.all().first
        }
        return Display.find(uuid: uuid)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let runTitle = targetAppTitle == "Frontmost App" ? "Assemble Frontmost App's Windows" : "Assemble \(targetAppTitle) Windows"
        if let update = availableUpdate, Updater.isNewer(update.version, than: Updater.currentVersion) {
            let item = NSMenuItem(title: "Install Update \(update.version)…", action: #selector(installAvailableUpdate), keyEquivalent: "")
            item.target = self
            item.isEnabled = !installing
            menu.addItem(item)
            menu.addItem(.separator())
        }

        let run = NSMenuItem(title: runTitle, action: #selector(assemble), keyEquivalent: "")
        run.target = self
        menu.addItem(run)
        menu.addItem(.separator())

        let appItem = NSMenuItem(title: "App: \(targetAppTitle)", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu()
        menu.addItem(appItem)
        menu.addItem(.separator())

        menu.addItem(sectionHeader("Move windows to"))
        let saved = defaults.string(forKey: targetKey)
        let displays = Display.all()
        for d in displays {
            let item = NSMenuItem(title: "\(d.name)  \(d.sizeLabel)", action: #selector(pickDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = d.uuid
            item.state = (saved == d.uuid || (saved == nil && d.screen == NSScreen.main)) ? .on : .off
            item.indentationLevel = 1
            menu.addItem(item)
        }
        if let saved, !displays.contains(where: { $0.uuid == saved }) {
            let name = defaults.string(forKey: targetNameKey) ?? "Saved monitor"
            let item = NSMenuItem(title: "\(name)  (not connected)", action: nil, keyEquivalent: "")
            item.state = .on
            item.isEnabled = false
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let gapItem = NSMenuItem(title: "Gap Between Windows", action: nil, keyEquivalent: "")
        let gapMenu = NSMenu()
        for (label, value) in [("None", 0.0), ("Small", 8.0), ("Large", 16.0)] {
            let item = NSMenuItem(title: label, action: #selector(pickGap(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = gap == value ? .on : .off
            gapMenu.addItem(item)
        }
        gapItem.submenu = gapMenu
        menu.addItem(gapItem)

        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())

        let check = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        menu.addItem(check)
        let auto = NSMenuItem(title: "Check Automatically", action: #selector(toggleAutoUpdate), keyEquivalent: "")
        auto.target = self
        auto.state = autoUpdate ? .on : .off
        menu.addItem(auto)
        menu.addItem(.separator())

        let about = NSMenuItem(title: "About Assemble: Made by FintonLabs", action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(title: "Quit Assemble", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    /// "Frontmost App", then every running app with a Dock icon. A saved app
    /// that isn't running stays listed so the choice is visible.
    private func appMenu() -> NSMenu {
        let sub = NSMenu()
        let saved = defaults.string(forKey: appKey) ?? defaultApp.id

        let front = NSMenuItem(title: "Frontmost App", action: #selector(pickApp(_:)), keyEquivalent: "")
        front.target = self
        front.representedObject = frontmost
        front.state = saved == frontmost ? .on : .off
        sub.addItem(front)
        sub.addItem(.separator())

        var seen = Set<String>()
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil
                && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .filter { seen.insert($0.bundleIdentifier!).inserted }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
        for app in apps {
            let item = NSMenuItem(title: app.localizedName ?? app.bundleIdentifier!, action: #selector(pickApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app.bundleIdentifier
            item.state = saved == app.bundleIdentifier ? .on : .off
            if let icon = app.icon?.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            sub.addItem(item)
        }
        if saved != frontmost, !apps.contains(where: { $0.bundleIdentifier == saved }) {
            let item = NSMenuItem(title: "\(targetAppTitle)  (not running)", action: nil, keyEquivalent: "")
            item.state = .on
            item.isEnabled = false
            sub.addItem(item)
        }
        return sub
    }

    @objc private func pickApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        defaults.set(id, forKey: appKey)
        defaults.set(id == frontmost ? nil : sender.title, forKey: appNameKey)
    }

    @objc private func pickDisplay(_ sender: NSMenuItem) {
        guard let uuid = sender.representedObject as? String,
              let display = Display.find(uuid: uuid) else { return }
        defaults.set(uuid, forKey: targetKey)
        defaults.set(display.name, forKey: targetNameKey)
    }

    @objc private func toggleAutoUpdate() { autoUpdate.toggle() }

    @objc private func pickGap(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double { gap = value }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            alert("Couldn't change Open at Login.", info: error.localizedDescription)
        }
    }

    @objc private func openAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let a = NSAlert()
        a.messageText = "Assemble \(version)"
        a.informativeText = "Click the menu bar icon to tile every window of your chosen app on your chosen monitor.\n\nMade by FintonLabs"
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Visit fintonlabs.com")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertSecondButtonReturn, let url = URL(string: "https://fintonlabs.com") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Helpers

    private func sectionHeader(_ title: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return NSMenuItem.sectionHeader(title: title) }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Assemble")
        image?.isTemplate = true
        return image
    }

    /// Brief icon change as feedback; no animation, so reduced motion is unaffected.
    private func flash(_ name: String) {
        statusItem.button?.image = symbol(name)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            self.statusItem.button?.image = Icon.assemble()
        }
    }

    private func alert(_ message: String, info: String, settingsURL: String? = nil) {
        let a = NSAlert()
        a.messageText = message
        a.informativeText = info
        a.addButton(withTitle: "OK")
        if settingsURL != nil { a.addButton(withTitle: "Open System Settings") }
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertSecondButtonReturn, let s = settingsURL, let url = URL(string: s) {
            NSWorkspace.shared.open(url)
        }
    }
}
