import AppKit
import ApplicationServices

enum BrowserTabMode: Int, CaseIterable {
    case windowsOnly, chrome, all

    static let chromeBundleIdentifier = "com.google.Chrome"
    static let preferenceKey = "browserTabMode"
    static var current: Self {
        Self(rawValue: UserDefaults.standard.integer(forKey: preferenceKey)) ?? .windowsOnly
    }

    var title: String {
        switch self {
        case .windowsOnly: return "Windows only"
        case .chrome: return "Windows plus tabs from Google Chrome"
        case .all: return "Windows plus tabs from all supported browsers"
        }
    }

    func includes(bundleIdentifier: String?) -> Bool {
        guard let id = bundleIdentifier, self != .windowsOnly else { return false }
        if id == Self.chromeBundleIdentifier { return true }
        return self == .all && [
            "com.apple.Safari", "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox"
        ].contains(id)
    }
}

struct BrowserTab {
    let element: AXUIElement
    let title: String
    var isSelected: Bool { attribute(kAXSelectedAttribute, of: element) == true }
    private let canPress: Bool
    private let selectionAttribute: String?

    private init?(element: AXUIElement) {
        var actions: CFArray?
        AXUIElementCopyActionNames(element, &actions)
        let canPress = (actions as? [String])?.contains(kAXPressAction) == true
        let writableSelection = [kAXSelectedAttribute, kAXValueAttribute].first { name in
            var settable = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success
                && settable.boolValue
        }
        guard canPress || writableSelection != nil else { return nil }
        self.element = element
        self.canPress = canPress
        self.selectionAttribute = writableSelection
        self.title = Self.title(of: element)
    }

    private static func title(of element: AXUIElement) -> String {
        if let title: String = attribute(kAXTitleAttribute, of: element), !title.isEmpty { return title }
        if let description: String = attribute(kAXDescriptionAttribute, of: element), !description.isEmpty {
            return description
        }
        return "Untitled Tab"
    }

    var matchesCurrentTitle: Bool { title == Self.title(of: element) }

    func select(force: Bool = false) {
        if !force, isSelected { return }
        if canPress, AXUIElementPerformAction(element, kAXPressAction as CFString) == .success { return }
        if let name = selectionAttribute {
            AXUIElementSetAttributeValue(element, name as CFString, kCFBooleanTrue)
        }
    }

    static func inWindow(_ window: AXUIElement, isCancelled: () -> Bool) -> [Self] {
        var pending: [AXUIElement] = attribute(kAXChildrenAttribute, of: window) ?? []
        var visited = Set<AXUIElement>()
        var index = 0
        while index < pending.count, !isCancelled() {
            let node = pending[index]
            index += 1
            guard visited.insert(node).inserted,
                  let role: String = attribute(kAXRoleAttribute, of: node),
                  role != "AXWebArea", role != kAXWindowRole else { continue }
            let children: [AXUIElement] = attribute(kAXChildrenAttribute, of: node) ?? []
            if role == kAXTabGroupRole {
                let items = tabs(in: node, children: children, isCancelled: isCancelled)
                if !items.isEmpty { return items }
            }
            pending.append(contentsOf: children)
        }
        return []
    }

    private static func tabs(
        in group: AXUIElement, children: [AXUIElement], isCancelled: () -> Bool
    ) -> [Self] {
        let exposedTabs: [AXUIElement] = attribute(kAXTabsAttribute, of: group) ?? []
        var pending = Array((children + exposedTabs).reversed())
        var visited = Set<AXUIElement>()
        var items: [Self] = []
        while !isCancelled(), let node = pending.popLast() {
            guard visited.insert(node).inserted,
                  let role: String = attribute(kAXRoleAttribute, of: node) else { continue }
            if role == kAXRadioButtonRole {
                if let tab = Self(element: node) { items.append(tab) }
            } else if [kAXTabGroupRole, kAXGroupRole, kAXScrollAreaRole].contains(role) {
                let nested: [AXUIElement] = attribute(kAXChildrenAttribute, of: node) ?? []
                pending.append(contentsOf: nested.reversed())
            }
        }
        return items
    }
}
