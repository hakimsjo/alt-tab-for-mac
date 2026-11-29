import AppKit
import CoreGraphics

struct Shortcut {
    static let modifiers: [(String, CGEventFlags)] = [
        ("Option", .maskAlternate),
        ("Control", .maskControl),
        ("Command", .maskCommand),
        ("Control + Option", [.maskControl, .maskAlternate]),
        ("Control + Command", [.maskControl, .maskCommand]),
        ("Option + Command", [.maskAlternate, .maskCommand])
    ]
    static let keys: [(String, Int64)] = [
        ("Tab", 48), ("Backtick", 50), ("Space", 49), ("F6", 97), ("F8", 100), ("F9", 101)
    ]
    static let modifierMask: CGEventFlags = [.maskAlternate, .maskControl, .maskCommand]

    let modifierIndex: Int
    let keyIndex: Int

    init(defaults: UserDefaults = .standard) {
        let modifier = defaults.integer(forKey: "shortcutModifier")
        let key = defaults.integer(forKey: "shortcutKey")
        modifierIndex = Self.modifiers.indices.contains(modifier) ? modifier : 0
        keyIndex = Self.keys.indices.contains(key) ? key : 0
    }

    var flags: CGEventFlags { Self.modifiers[modifierIndex].1 }
    var keyCode: Int64 { Self.keys[keyIndex].1 }
}

final class KeyboardMonitor {
    enum Action {
        case cycle(backward: Bool)
        case commit
        case cancel
    }

    var shortcut = Shortcut() {
        didSet { cancel() }
    }
    var onAction: ((Action) -> Void)?
    private(set) var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var engaged = false
    private var swallowedKeys = Set<Int64>()

    func start() {
        guard tap == nil else { return }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let newTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context = context else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
                return monitor.consume(type, event: event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let newSource = CFMachPortCreateRunLoopSource(nil, newTap, 0) else { return }

        tap = newTap
        source = newSource
        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, kCFRunLoopCommonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
    }

    func stop() {
        cancel()
        swallowedKeys.removeAll()
        if let source = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes) }
        if let tap = tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    private func send(_ action: Action) {
        DispatchQueue.main.async { [weak self] in self?.onAction?(action) }
    }

    private func cancel() {
        guard engaged else { return }
        engaged = false
        send(.cancel)
    }

    private func consume(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancel()
            swallowedKeys.removeAll()
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }

        let flags = event.flags.intersection(Shortcut.modifierMask)
        if engaged && !flags.isSuperset(of: shortcut.flags) {
            engaged = false
            send(.commit)
        }

        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return swallowedKeys.remove(key) != nil }
        guard type == .keyDown else { return false }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if engaged && key == 53 {
            cancel()
            swallowedKeys.insert(key)
            return true
        }

        if key == shortcut.keyCode && flags == shortcut.flags && !isRepeat {
            engaged = true
            swallowedKeys.insert(key)
            send(.cycle(backward: event.flags.contains(.maskShift)))
            return true
        }

        return isRepeat && swallowedKeys.contains(key)
    }
}
