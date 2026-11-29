import AppKit
import ApplicationServices

private func attribute<T>(_ attribute: String, of element: AXUIElement) -> T? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
    return result as? T
}

private struct SwitchableWindow {
    let app: NSRunningApplication
    let element: AXUIElement
    let title: String
}

final class WindowSwitcher {
    private var recentApps: [pid_t] = []
    private var activationObserver: NSObjectProtocol?
    private var windows: [SwitchableWindow] = []
    private var selected = 0
    private var panel: NSPanel?

    init() {
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            recentApps = [pid]
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            self?.recentApps.removeAll { $0 == app.processIdentifier }
            self?.recentApps.insert(app.processIdentifier, at: 0)
        }
    }

    deinit {
        if let activationObserver = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    func handle(_ action: KeyboardMonitor.Action) {
        switch action {
        case let .cycle(backward):
            cycle(backward: backward)
        case .commit:
            let target = windows.indices.contains(selected) ? windows[selected] : nil
            dismiss()
            if let target = target { activate(target) }
        case .cancel:
            dismiss()
        }
    }

    private func snapshot() -> (windows: [SwitchableWindow], current: Int?) {
        let workspace = NSWorkspace.shared
        let frontmost = workspace.frontmostApplication?.processIdentifier
        let apps = workspace.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated &&
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
        let byPID = Dictionary(uniqueKeysWithValues: apps.map { ($0.processIdentifier, $0) })
        recentApps.removeAll { byPID[$0] == nil }
        var orderedPIDs = recentApps
        if let frontmost = frontmost {
            orderedPIDs.removeAll { $0 == frontmost }
            orderedPIDs.insert(frontmost, at: 0)
        }
        let orderedSet = Set(orderedPIDs)
        let orderedApps = orderedPIDs.compactMap { byPID[$0] } + apps.filter {
            !orderedSet.contains($0.processIdentifier)
        }

        var result: [SwitchableWindow] = []
        var current: Int?
        for app in orderedApps {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.1)
            var elements: [AXUIElement] = attribute(kAXWindowsAttribute, of: axApp) ?? []
            let focused: AXUIElement? = attribute(kAXFocusedWindowAttribute, of: axApp)
            if let focused = focused, let index = elements.firstIndex(where: { CFEqual($0, focused) }) {
                elements.insert(elements.remove(at: index), at: 0)
            }

            for element in elements {
                let role: String? = attribute(kAXRoleAttribute, of: element)
                let subrole: String? = attribute(kAXSubroleAttribute, of: element)
                guard role == kAXWindowRole, subrole != kAXFloatingWindowSubrole,
                      subrole != kAXSystemDialogSubrole else { continue }
                let title: String? = attribute(kAXTitleAttribute, of: element)
                if app.processIdentifier == frontmost, let focused = focused, CFEqual(element, focused) {
                    current = result.count
                }
                result.append(SwitchableWindow(
                    app: app, element: element,
                    title: title.flatMap { $0.isEmpty ? nil : $0 } ?? app.localizedName ?? "Untitled Window"
                ))
            }
        }
        return (result, current)
    }

    private func cycle(backward: Bool) {
        let step = backward ? -1 : 1
        if windows.isEmpty {
            let snapshot = snapshot()
            windows = snapshot.windows
            guard !windows.isEmpty else { return }
            selected = snapshot.current.map { ($0 + step + windows.count) % windows.count }
                ?? (backward ? windows.count - 1 : 0)
        } else {
            selected = (selected + step + windows.count) % windows.count
        }
        render()
    }

    private func dismiss() {
        panel?.orderOut(nil)
        panel = nil
        windows.removeAll()
    }

    private func activate(_ target: SwitchableWindow) {
        guard !target.app.isTerminated else { return }
        let minimized: Bool? = attribute(kAXMinimizedAttribute, of: target.element)
        if minimized == true {
            AXUIElementSetAttributeValue(target.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if target.app.isHidden { target.app.unhide() }
        target.app.activate(options: [.activateIgnoringOtherApps])
        AXUIElementSetAttributeValue(target.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(target.element, kAXRaiseAction as CFString)
    }

    private func render() {
        let maxRows = 7
        let start = max(0, min(selected - maxRows / 2, windows.count - maxRows))
        let end = min(start + maxRows, windows.count)
        let width: CGFloat = 480
        let height = CGFloat(end - start) * 52 + 52

        let overlay: NSPanel
        if let panel = panel {
            overlay = panel
        } else {
            overlay = NSPanel(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false
            )
            overlay.level = .floating
            overlay.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            overlay.hidesOnDeactivate = false
            overlay.ignoresMouseEvents = true
            overlay.isOpaque = false
            overlay.backgroundColor = .clear
            overlay.hasShadow = true
            overlay.appearance = NSAppearance(named: .darkAqua)
            panel = overlay
        }

        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true

        for index in start..<end {
            let window = windows[index]
            let y = height - 16 - CGFloat(index - start + 1) * 52
            let row = NSView(frame: NSRect(x: 14, y: y, width: width - 28, height: 48))
            if index == selected {
                row.wantsLayer = true
                row.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.72).cgColor
                row.layer?.cornerRadius = 8
            }
            let icon = NSImageView(frame: NSRect(x: 10, y: 8, width: 32, height: 32))
            icon.image = window.app.icon
            row.addSubview(icon)

            let title = NSTextField(labelWithString: window.title)
            title.font = .systemFont(ofSize: 14, weight: .semibold)
            title.lineBreakMode = .byTruncatingTail
            title.frame = NSRect(x: 52, y: 24, width: row.frame.width - 64, height: 18)
            row.addSubview(title)

            let appName = NSTextField(labelWithString: window.app.localizedName ?? "")
            appName.font = .systemFont(ofSize: 11)
            appName.lineBreakMode = .byTruncatingTail
            appName.frame = NSRect(x: 52, y: 8, width: title.frame.width, height: 14)
            row.addSubview(appName)
            background.addSubview(row)
        }

        let footer = NSTextField(labelWithString: "\(selected + 1) of \(windows.count)   ·   Esc to cancel")
        footer.alignment = .center
        footer.font = .systemFont(ofSize: 11)
        footer.frame = NSRect(x: 0, y: 13, width: width, height: 16)
        background.addSubview(footer)

        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? .zero
        overlay.setFrame(NSRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                                width: width, height: height), display: false)
        overlay.contentView = background
        overlay.orderFrontRegardless()
    }
}
