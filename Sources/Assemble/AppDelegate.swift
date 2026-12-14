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

    private var gap: Double {
        get { defaults.object(forKey: gapKey) as? Double ?? 8 }
        set { defaults.set(newValue, forKey: gapKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Icon.assemble()
            button.toolTip = "Assemble iTerm windows (right-click for options)"
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        menu.delegate = self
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
        guard ITerm.isRunning else {
            flash("xmark")
            return
        }
        guard let display = targetDisplay() else {
            let name = defaults.string(forKey: targetNameKey) ?? "The chosen monitor"
            alert("\(name) isn't connected.",
                  info: "Connect it, or right-click the Assemble icon and pick another monitor.")
            return
        }
        do {
            let ids = try ITerm.visibleWindowIDs()
            guard !ids.isEmpty else { flash("xmark"); return }
            let frames = Layout.frames(count: ids.count, in: display.usableRectTopLeft, gap: gap)
            try ITerm.place(Array(zip(ids, frames)).map { (id: $0.0, frame: $0.1) })
            flash("checkmark")
        } catch ITerm.Failure.notAuthorised {
            alert("Assemble isn't allowed to control iTerm.",
                  info: "Open System Settings > Privacy & Security > Automation, and turn on iTerm under Assemble.",
                  settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        } catch {
            alert("Couldn't move the iTerm windows.", info: "\(error)")
        }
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

        let run = NSMenuItem(title: "Assemble iTerm Windows", action: #selector(assemble), keyEquivalent: "")
        run.target = self
        menu.addItem(run)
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

        let about = NSMenuItem(title: "About Assemble: Made by FintonLabs", action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(title: "Quit Assemble", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func pickDisplay(_ sender: NSMenuItem) {
        guard let uuid = sender.representedObject as? String,
              let display = Display.find(uuid: uuid) else { return }
        defaults.set(uuid, forKey: targetKey)
        defaults.set(display.name, forKey: targetNameKey)
    }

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
        a.informativeText = "Click the menu bar icon to tile every iTerm window on your chosen monitor.\n\nMade by FintonLabs"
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
