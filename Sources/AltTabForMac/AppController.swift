import AppKit
import ApplicationServices
import ServiceManagement

final class AppController: NSObject, NSApplicationDelegate {
    private let monitor = KeyboardMonitor()
    private let switcher = WindowSwitcher()
    private let defaults = UserDefaults.standard
    private let loginHelperID = "com.hakimsjo.AltTabForMac.LoginHelper"
    private var statusItem: NSStatusItem?
    private var permissionItem: NSMenuItem?
    private var screenRecordingItem: NSMenuItem?
    private var permissionTimer: Timer?
    private var preferences: NSWindow?
    private let modifierPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let keyPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let browserTabsPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let loginCheckbox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        monitor.onAction = { [weak self] action in self?.switcher.handle(action) }
        refreshPermission()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshPermission()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        switcher.dismiss()
        monitor.stop()
    }

    private func installMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "Alt Tab for Mac")
        if item.button?.image == nil { item.button?.title = "⇥" }
        item.button?.toolTip = "Alt Tab for Mac"

        let menu = NSMenu()
        func add(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.target = self
            menu.addItem(entry)
            return entry
        }
        _ = add("Preferences…", action: #selector(showPreferences), key: ",")
        permissionItem = add("Allow Accessibility Access…", action: #selector(openAccessibilitySettings))
        screenRecordingItem = add("Enable Window Previews…", action: #selector(openScreenRecordingSettings))
        menu.addItem(.separator())
        _ = add("Quit Alt Tab for Mac", action: #selector(quit), key: "q")
        item.menu = menu
        statusItem = item
    }

    private func refreshPermission() {
        let trusted = AXIsProcessTrusted()
        if trusted, monitor.tap == nil {
            monitor.start()
        } else if !trusted, monitor.tap != nil {
            switcher.dismiss()
            monitor.stop()
        }
        permissionItem?.isHidden = trusted && monitor.tap != nil
        permissionItem?.title = trusted ? "Keyboard Access Help…" : "Allow Accessibility Access…"
        screenRecordingItem?.isHidden = CGPreflightScreenCaptureAccess()
    }

    @objc private func openScreenRecordingSettings() {
        guard !CGPreflightScreenCaptureAccess(), !CGRequestScreenCaptureAccess() else {
            refreshPermission()
            return
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openAccessibilitySettings() {
        if !AXIsProcessTrusted() {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        } else {
            showAlert("The keyboard shortcut is unavailable",
                      details: "Check Input Monitoring in Privacy settings if your Mac prompts for it, then quit and reopen Alt Tab for Mac.")
        }
    }

    @objc private func showPreferences() {
        if preferences == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 490, height: 200),
                styleMask: [.titled, .closable], backing: .buffered, defer: false
            )
            window.title = "Alt Tab for Mac Preferences"
            window.isReleasedWhenClosed = false

            let label = NSTextField(labelWithString: "Activation shortcut")
            modifierPopup.addItems(withTitles: Shortcut.modifiers.map { $0.0 })
            keyPopup.addItems(withTitles: Shortcut.keys.map { $0.0 })
            for popup in [modifierPopup, keyPopup] {
                popup.target = self
                popup.action = #selector(changeShortcut)
            }
            let row = NSStackView(views: [label, modifierPopup, keyPopup])
            row.alignment = .centerY
            row.spacing = 10

            let tip = NSTextField(wrappingLabelWithString:
                "Hold the modifier and press the key to cycle. Add Shift to go backward, or press Esc to cancel.")
            tip.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            tip.textColor = .secondaryLabelColor
            loginCheckbox.target = self
            loginCheckbox.action = #selector(changeLaunchAtLogin)

            browserTabsPopup.addItems(withTitles: BrowserTabMode.allCases.map { $0.title })
            browserTabsPopup.target = self
            browserTabsPopup.action = #selector(changeBrowserTabMode)
            let tabOptions = NSStackView(views: [NSTextField(labelWithString: "Switcher items"), browserTabsPopup])
            tabOptions.alignment = .centerY
            tabOptions.spacing = 10

            let layout = NSStackView(views: [row, tip, tabOptions, loginCheckbox])
            layout.orientation = .vertical
            layout.alignment = .leading
            layout.spacing = 14
            layout.translatesAutoresizingMaskIntoConstraints = false
            if let content = window.contentView {
                content.addSubview(layout)
                NSLayoutConstraint.activate([
                    layout.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
                    layout.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
                    layout.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
                    tip.widthAnchor.constraint(equalTo: layout.widthAnchor)
                ])
            }
            window.center()
            preferences = window
        }

        let shortcut = Shortcut()
        modifierPopup.selectItem(at: shortcut.modifierIndex)
        keyPopup.selectItem(at: shortcut.keyIndex)
        browserTabsPopup.selectItem(at: BrowserTabMode.current.rawValue)
        refreshLoginCheckbox()
        NSApp.activate(ignoringOtherApps: true)
        preferences?.makeKeyAndOrderFront(nil)
    }

    @objc private func changeShortcut() {
        defaults.set(modifierPopup.indexOfSelectedItem, forKey: "shortcutModifier")
        defaults.set(keyPopup.indexOfSelectedItem, forKey: "shortcutKey")
        monitor.shortcut = Shortcut()
    }

    @objc private func changeBrowserTabMode() {
        defaults.set(browserTabsPopup.indexOfSelectedItem, forKey: BrowserTabMode.preferenceKey)
    }

    private func refreshLoginCheckbox() {
        if #available(macOS 13.0, *) {
            let status = SMAppService.loginItem(identifier: loginHelperID).status
            loginCheckbox.state = (status == .enabled || status == .requiresApproval) ? .on : .off
            loginCheckbox.toolTip = status == .requiresApproval ? "Approve the login item in System Settings." : nil
        } else {
            loginCheckbox.state = defaults.bool(forKey: "launchAtLogin") ? .on : .off
        }
    }

    @objc private func changeLaunchAtLogin() {
        let enable = loginCheckbox.state == .on
        if #available(macOS 13.0, *) {
            let service = SMAppService.loginItem(identifier: loginHelperID)
            do {
                if enable {
                    try service.register()
                } else {
                    try service.unregister()
                }
                if enable && service.status == .requiresApproval {
                    showAlert("Approve the login item in System Settings",
                              details: "Open Login Items and allow Alt Tab for Mac.")
                }
            } catch {
                showAlert("Could not change Launch at Login", details: error.localizedDescription)
            }
        } else if SMLoginItemSetEnabled(loginHelperID as CFString, enable) {
            defaults.set(enable, forKey: "launchAtLogin")
        } else {
            showAlert("Could not change Launch at Login",
                      details: "Move Alt Tab for Mac to Applications, reopen it, and try again.")
        }
        refreshLoginCheckbox()
    }

    private func showAlert(_ title: String, details: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
