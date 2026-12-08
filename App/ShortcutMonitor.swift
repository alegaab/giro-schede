import AppKit
import CoreGraphics

enum ShortcutAction {
    case step(Int)
    case release
    case cancel
    case confirm
}

@MainActor
final class ShortcutMonitor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var handledKeys: Set<Int64> = []
    private var cycling = false
    var canStart: () -> Bool = { false }
    var onAction: (ShortcutAction) -> Void = { _ in }

    var installed: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func install() {
        guard !installed else { return }
        if tap != nil { stop() }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<ShortcutMonitor>.fromOpaque(context).takeUnretainedValue()
                let handled = MainActor.assumeIsolated { monitor.handle(type, event: event) }
                return handled ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        cycling = false
        handledKeys.removeAll()
    }

    func resetGesture() { cycling = false }

    private func handle(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cycling = false
            handledKeys.removeAll()
            onAction(.cancel)
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }

        let flags = event.flags
        if type == .flagsChanged {
            if cycling && !flags.contains(.maskControl) {
                cycling = false
                onAction(.release)
            }
            return false
        }

        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return handledKeys.remove(key) != nil }
        let exclusiveModifiers: CGEventFlags = [.maskCommand, .maskAlternate]
        let isShortcut = key == 48 && flags.contains(.maskControl) &&
            flags.intersection(exclusiveModifiers).isEmpty
        guard cycling || isShortcut else { return false }
        guard type == .keyDown, canStart() else {
            if cycling { cycling = false; onAction(.cancel) }
            return false
        }

        if isShortcut {
            cycling = true
            handledKeys.insert(key)
            onAction(.step(flags.contains(.maskShift) ? -1 : 1))
            return true
        }

        guard cycling, flags.intersection(exclusiveModifiers).isEmpty else { return false }
        let action: ShortcutAction
        switch key {
        case 53: action = .cancel
        case 36, 76: action = .confirm
        case 123: action = .step(-1)
        case 124: action = .step(1)
        default:
            cycling = false
            onAction(.cancel)
            return false
        }
        if key == 53 || key == 36 || key == 76 { cycling = false }
        handledKeys.insert(key)
        onAction(action)
        return true
    }
}
