import AppKit
import ApplicationServices

func attribute<T>(_ attribute: String, of element: AXUIElement) -> T? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
    return result as? T
}

private struct SwitchableWindow {
    let app: NSRunningApplication
    let element: AXUIElement
    let title: String
    let previewTarget: PreviewTarget?

    init(app: NSRunningApplication, element: AXUIElement, title: String?, includePreview: Bool) {
        self.app = app
        self.element = element
        self.title = title ?? app.localizedName ?? "Untitled Window"

        var origin = CGPoint.zero
        var size = CGSize.zero
        if includePreview, !app.isHidden,
           attribute(kAXMinimizedAttribute, of: element) != true,
           let position: AXValue = attribute(kAXPositionAttribute, of: element),
           let dimensions: AXValue = attribute(kAXSizeAttribute, of: element),
           AXValueGetValue(position, .cgPoint, &origin),
           AXValueGetValue(dimensions, .cgSize, &size),
           size.width > 0, size.height > 0 {
            previewTarget = PreviewTarget(pid: app.processIdentifier, title: title,
                                          frame: CGRect(origin: origin, size: size))
        } else {
            previewTarget = nil
        }
    }
}

private struct SwitcherItem {
    let window: SwitchableWindow
    let tab: BrowserTab?
    let previewIndex: Int?

    var title: String { tab?.title ?? window.title }
    var chromeTabKey: ChromeTabKey? {
        guard let tab = tab, window.app.bundleIdentifier == BrowserTabMode.chromeBundleIdentifier else { return nil }
        return ChromeTabKey(window: ChromeWindowKey(window), tab: tab.element, title: tab.title)
    }
}

private struct ChromeWindowKey: Hashable {
    let element: AXUIElement
    let launchDate: Date?

    init(_ window: SwitchableWindow) {
        element = window.element
        launchDate = window.app.launchDate
    }
}

private struct ChromeTabKey: Hashable {
    let window: ChromeWindowKey
    let tab: AXUIElement
    let title: String
}

private struct TemporaryTabSelection {
    let id = UUID()
    let window: SwitchableWindow
    let original: BrowserTab
    let target: BrowserTab
    let frontApp: NSRunningApplication?
    let focusedWindow: AXUIElement?
}

final class WindowSwitcher {
    private var recentApps: [pid_t] = []
    private var activationObserver: NSObjectProtocol?
    private var items: [SwitcherItem] = []
    private var selected = 0
    private var panel: NSPanel?
    private var displayBounds: NSRect = .zero
    private var thumbnails: [Int: NSImage] = [:]
    private var previewViews: [Int: [NSImageView]] = [:]
    private var previewPage: Range<Int>?
    private var previewTask: Task<Void, Never>?
    private var previewSession = UUID()
    private var tabTask: Task<Void, Never>?
    private var chromePreviews: [ChromeTabKey: NSImage] = [:]
    private var chromePreviewViews: [ChromeTabKey: NSImageView] = [:]
    private var temporarySelection: TemporaryTabSelection?
    private var activeChromeTab: (key: ChromeTabKey, tab: BrowserTab)?
    private var activeChromeTask: Task<Void, Never>?
    private var chromeRefreshTimer: Timer?
    private var chromeTabPendingRestoration: BrowserTab?
    private var showsPreviews = false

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
            self?.activeChromeTab = nil
            self?.activeChromeTask?.cancel()
        }
        chromeRefreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshActiveChromeTab()
        }
    }

    deinit {
        chromeRefreshTimer?.invalidate()
        if let activationObserver = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    func handle(_ action: KeyboardMonitor.Action) {
        switch action {
        case let .cycle(backward):
            cycle(backward: backward)
        case .commit:
            let target = items.indices.contains(selected) ? items[selected] : nil
            dismiss()
            if let target = target {
                activate(target.window)
                target.tab?.select()
            }
        case .cancel:
            dismiss()
        }
    }

    private func snapshot() -> (windows: [SwitchableWindow], current: Int?) {
        let workspace = NSWorkspace.shared
        showsPreviews = CGPreflightScreenCaptureAccess()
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
                    title: title.flatMap { $0.isEmpty ? nil : $0 }, includePreview: showsPreviews
                ))
            }
        }
        return (result, current)
    }

    private func cycle(backward: Bool) {
        let step = backward ? -1 : 1
        if items.isEmpty {
            activeChromeTask?.cancel()
            let snapshot = snapshot()
            let chromeWindows = Set(snapshot.windows.filter {
                $0.app.bundleIdentifier == BrowserTabMode.chromeBundleIdentifier
            }.map(ChromeWindowKey.init))
            chromePreviews = chromePreviews.filter { chromeWindows.contains($0.key.window) }
            items = snapshot.windows.enumerated().map { index, window in
                SwitcherItem(window: window, tab: nil, previewIndex: window.previewTarget == nil ? nil : index)
            }
            guard !items.isEmpty else { return }
            selected = snapshot.current.map { ($0 + step + items.count) % items.count }
                ?? (backward ? items.count - 1 : 0)
            let pointer = NSEvent.mouseLocation
            displayBounds = (NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main)?
                .visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
            loadTabs(for: snapshot.windows)
        } else {
            selected = (selected + step + items.count) % items.count
        }
        render()
    }

    private func dismiss() {
        previewTask?.cancel()
        restoreTemporarySelection()
        chromeTabPendingRestoration = nil
        panel?.orderOut(nil)
        panel = nil
        items.removeAll()
        tabTask?.cancel()
        tabTask = nil
        previewTask = nil
        previewPage = nil
        previewSession = UUID()
        thumbnails.removeAll()
        previewViews.removeAll()
        chromePreviewViews.removeAll()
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

    private func focusedWindow(of app: NSRunningApplication) -> AXUIElement? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        return attribute(kAXFocusedWindowAttribute, of: element)
    }

    private func pruneChromeTabs(in window: SwitchableWindow, keeping tabs: [BrowserTab]) {
        let windowKey = ChromeWindowKey(window)
        let liveKeys = Set(tabs.map { ChromeTabKey(window: windowKey, tab: $0.element, title: $0.title) })
        chromePreviews = chromePreviews.filter { $0.key.window != windowKey || liveKeys.contains($0.key) }
    }

    @MainActor private func captureChromePreview(
        for item: SwitcherItem, isCurrent: () -> Bool = { true }
    ) async -> Bool {
        guard let tab = item.tab, let key = item.chromeTabKey,
              tab.isSelected, tab.matchesCurrentTitle else { return false }
        // The window title can change when Chrome selects a different tab.
        let title: String? = attribute(kAXTitleAttribute, of: item.window.element)
        let window = SwitchableWindow(app: item.window.app, element: item.window.element,
                                      title: title, includePreview: true)
        guard let target = window.previewTarget else { return false }
        var captured = false
        await WindowPreviews.load(targets: [0: target], indices: [0]) { _, image in
            guard !Task.isCancelled, !window.app.isTerminated, isCurrent(),
                  tab.isSelected, tab.matchesCurrentTitle else { return }
            let thumbnail = NSImage(cgImage: image, size: .zero)
            self.chromePreviews[key] = thumbnail
            self.chromePreviewViews[key]?.image = thumbnail
            captured = true
        }
        return captured
    }

    @MainActor private func populateChromePreview(for item: SwitcherItem) async {
        if let original = chromeTabPendingRestoration {
            // A following capture must not mistake the temporary tab for the user's selection.
            guard original.isSelected else { return }
            chromeTabPendingRestoration = nil
        }
        guard let tab = item.tab, let key = item.chromeTabKey, chromePreviews[key] == nil,
              tab.matchesCurrentTitle, !item.window.app.isTerminated else { return }
        if tab.isSelected {
            _ = await captureChromePreview(for: item)
            return
        }

        let selectedTabs = items.compactMap { candidate -> BrowserTab? in
            guard candidate.window.element == item.window.element, let tab = candidate.tab,
                  tab.isSelected else { return nil }
            return tab
        }
        guard selectedTabs.count == 1, let original = selectedTabs.first else { return }
        let frontApp = NSWorkspace.shared.frontmostApplication
        let selection = TemporaryTabSelection(window: item.window, original: original, target: tab,
                                              frontApp: frontApp, focusedWindow: frontApp.flatMap(focusedWindow))
        temporarySelection = selection
        defer {
            if temporarySelection?.id == selection.id { restoreTemporarySelection() }
        }
        tab.select()
        // Accessibility selection can change before Chrome has painted the page.
        do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return }
        guard !Task.isCancelled else { return }
        _ = await captureChromePreview(for: item)
    }

    private func restoreTemporarySelection() {
        guard let selection = temporarySelection else { return }
        temporarySelection = nil
        guard !selection.window.app.isTerminated else { return }
        let restoreTab = selection.target.isSelected || selection.original.isSelected || !items.contains {
            $0.window.element == selection.window.element && $0.tab?.isSelected == true
        }
        if restoreTab {
            selection.original.select(force: true)
            if !selection.original.isSelected { chromeTabPendingRestoration = selection.original }
        }
        guard let frontApp = selection.frontApp, !frontApp.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == selection.window.app.processIdentifier,
              focusedWindow(of: selection.window.app) == selection.window.element
        else { return }
        let sameApp = frontApp.processIdentifier == selection.window.app.processIdentifier
        if sameApp {
            guard let focused = selection.focusedWindow, focused != selection.window.element else { return }
        }
        if let focused = selection.focusedWindow {
            activate(SwitchableWindow(app: frontApp, element: focused, title: nil, includePreview: false))
        } else {
            frontApp.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private func refreshActiveChromeTab() {
        guard items.isEmpty, activeChromeTask == nil else { return }
        guard BrowserTabMode.current != .windowsOnly, CGPreflightScreenCaptureAccess(), AXIsProcessTrusted() else {
            activeChromeTab = nil
            chromePreviews.removeAll()
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == BrowserTabMode.chromeBundleIdentifier,
              let focused = focusedWindow(of: app) else {
            activeChromeTab = nil
            return
        }
        let window = SwitchableWindow(app: app, element: focused, title: nil, includePreview: false)
        let windowKey = ChromeWindowKey(window)
        if let active = activeChromeTab, active.key.window == windowKey,
           active.tab.isSelected, active.tab.matchesCurrentTitle { return }
        activeChromeTab = nil
        activeChromeTask = Task { @MainActor [weak self] in
            defer { self?.activeChromeTask = nil }
            let scan = Task.detached { BrowserTab.inWindow(focused, isCancelled: { Task.isCancelled }) }
            #if compiler(>=5.7)
            let tabs = await withTaskCancellationHandler(operation: { await scan.value }, onCancel: { scan.cancel() })
            #else
            let tabs = await withTaskCancellationHandler(handler: { scan.cancel() }, operation: { await scan.value })
            #endif
            guard !Task.isCancelled, let self = self, self.items.isEmpty,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  self.focusedWindow(of: app) == focused else { return }
            self.pruneChromeTabs(in: window, keeping: tabs)
            let selected = tabs.filter { $0.isSelected }
            guard selected.count == 1, let tab = selected.first else { return }
            let item = SwitcherItem(window: window, tab: tab, previewIndex: nil)
            let captured = await self.captureChromePreview(for: item) {
                NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier &&
                    self.focusedWindow(of: app) == focused
            }
            if captured, let key = item.chromeTabKey {
                self.activeChromeTab = (key, tab)
            }
        }
    }

    private func loadTabs(for windows: [SwitchableWindow]) {
        let mode = BrowserTabMode.current
        let browserWindows = windows.enumerated().filter { _, window in
            mode.includes(bundleIdentifier: window.app.bundleIdentifier)
        }
        guard !browserWindows.isEmpty else { return }
        let session = previewSession
        tabTask = Task.detached(priority: .userInitiated) { [weak self] in
            for (index, window) in browserWindows {
                guard !Task.isCancelled else { return }
                let tabs = BrowserTab.inWindow(window.element, isCancelled: { Task.isCancelled })
                let selectedTabs = window.previewTarget == nil ? [] : tabs.indices.filter { tabs[$0].isSelected }
                let activeTab = selectedTabs.count == 1 ? selectedTabs.first : nil
                await self?.appendTabs(tabs, in: index, activeTab: activeTab, session: session)
            }
        }
    }

    @MainActor private func appendTabs(_ tabs: [BrowserTab], in windowIndex: Int, activeTab: Int?, session: UUID) {
        guard !Task.isCancelled, previewSession == session else { return }
        let window = items[windowIndex].window
        let isChrome = window.app.bundleIdentifier == BrowserTabMode.chromeBundleIdentifier
        let tabItems = tabs.enumerated().map { index, tab in
            SwitcherItem(window: window, tab: tab, previewIndex: !isChrome && index == activeTab ? windowIndex : nil)
        }
        if isChrome { pruneChromeTabs(in: window, keeping: tabs) }
        items.append(contentsOf: tabItems)
        if !tabItems.isEmpty { render() }
    }

    private func loadPreviews(for page: Range<Int>) {
        guard previewPage != page else { return }
        previewPage = page
        previewTask?.cancel()
        restoreTemporarySelection()
        var pending = Set<Int>()
        let indices = ([selected] + page.filter { $0 != selected }).compactMap { index -> Int? in
            guard let source = items[index].previewIndex, thumbnails[source] == nil,
                  pending.insert(source).inserted else { return nil }
            return source
        }
        let chromeItems = ([selected] + page.filter { $0 != selected }).map { items[$0] }.filter {
            guard let key = $0.chromeTabKey else { return false }
            return $0.window.previewTarget != nil && chromePreviews[key] == nil
        }
        guard !indices.isEmpty || !chromeItems.isEmpty else { return }
        let targets = Dictionary(uniqueKeysWithValues: items.enumerated().compactMap { index, item -> (Int, PreviewTarget)? in
            guard item.tab == nil, let target = item.window.previewTarget else { return nil }
            return (index, target)
        })
        let session = previewSession
        previewTask = Task { @MainActor [weak self] in
            if !indices.isEmpty {
                await WindowPreviews.load(targets: targets, indices: indices) { index, image in
                    guard !Task.isCancelled, let self = self, self.previewSession == session,
                          self.previewPage == page else { return }
                    let thumbnail = NSImage(cgImage: image, size: .zero)
                    self.thumbnails[index] = thumbnail
                    self.previewViews[index]?.forEach { $0.image = thumbnail }
                }
            }
            for item in chromeItems {
                guard !Task.isCancelled, let self = self, self.previewSession == session else { return }
                await self.populateChromePreview(for: item)
            }
        }
    }

    private func render() {
        let inset: CGFloat = 14
        let gap: CGFloat = 10
        let footerHeight: CGFloat = 32
        let availableWidth = max(1, displayBounds.width - 4 * inset)
        let availableHeight = max(1, displayBounds.height - 4 * inset - footerHeight)
        let cardWidth = min(224, availableWidth)
        let cardHeight = min(160, availableHeight)
        let columns = min(items.count, 4, Int((availableWidth + gap) / (cardWidth + gap)))
        let rows = min(3, Int((availableHeight + gap) / (cardHeight + gap)))
        let pageSize = columns * rows
        let start = selected / pageSize * pageSize
        let end = min(start + pageSize, items.count)
        let visibleRows = (end - start + columns - 1) / columns
        let width = 2 * inset + CGFloat(columns) * (cardWidth + gap) - gap
        let height = 2 * inset + CGFloat(visibleRows) * (cardHeight + gap) - gap + footerHeight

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

        previewViews.removeAll()
        chromePreviewViews.removeAll()
        for index in start..<end {
            let item = items[index]
            let app = item.window.app
            let x = inset + CGFloat((index - start) % columns) * (cardWidth + gap)
            let y = height - inset - cardHeight - CGFloat((index - start) / columns) * (cardHeight + gap)
            let card = NSView(frame: NSRect(x: x, y: y, width: cardWidth, height: cardHeight))
            let isSelected = index == selected
            card.wantsLayer = true
            card.layer?.cornerRadius = 8
            card.layer?.backgroundColor = NSColor.white.withAlphaComponent(isSelected ? 0.23 : 0.07).cgColor
            card.layer?.borderColor = NSColor.white.withAlphaComponent(isSelected ? 0.95 : 0.14).cgColor
            card.layer?.borderWidth = isSelected ? 2 : 1

            let icon = NSImageView(frame: NSRect(x: 9, y: cardHeight - 29, width: 20, height: 20))
            icon.image = app.icon
            card.addSubview(icon)

            let title = NSTextField(labelWithString: item.title)
            title.font = .systemFont(ofSize: 13, weight: .semibold)
            title.lineBreakMode = .byTruncatingTail
            title.toolTip = item.title
            title.frame = NSRect(x: 35, y: cardHeight - 27, width: max(0, cardWidth - 44), height: 17)
            card.addSubview(title)

            if item.tab != nil {
                let browser = NSTextField(labelWithString: "\(app.localizedName ?? "Browser") · Tab")
                browser.textColor = .secondaryLabelColor
                browser.font = .systemFont(ofSize: 11)
                browser.lineBreakMode = .byTruncatingTail
                browser.frame = NSRect(x: 35, y: cardHeight - 45, width: max(0, cardWidth - 44), height: 15)
                card.addSubview(browser)
            }
            let previewInset: CGFloat = item.tab == nil ? 44 : 62
            let preview = NSImageView(frame: NSRect(x: 8, y: 8, width: max(0, cardWidth - 16),
                                                   height: max(0, cardHeight - previewInset)))
            preview.imageScaling = .scaleProportionallyDown
            let key = item.chromeTabKey
            let cached = showsPreviews ? key.flatMap { chromePreviews[$0] } : nil
            preview.image = cached ?? item.previewIndex.flatMap { thumbnails[$0] } ?? app.icon
            if let key = key, showsPreviews {
                chromePreviewViews[key] = preview
            }
            if let source = item.previewIndex {
                previewViews[source, default: []].append(preview)
            }
            card.addSubview(preview)
            background.addSubview(card)
        }

        let footer = NSTextField(labelWithString: "\(selected + 1) of \(items.count)   ·   Esc to cancel")
        footer.alignment = .center
        footer.font = .systemFont(ofSize: 11)
        footer.frame = NSRect(x: 0, y: 13, width: width, height: 16)
        background.addSubview(footer)

        overlay.setFrame(NSRect(x: displayBounds.midX - width / 2, y: displayBounds.midY - height / 2,
                                width: width, height: height), display: false)
        overlay.contentView = background
        overlay.orderFrontRegardless()
        loadPreviews(for: start..<end)
    }
}
