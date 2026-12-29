// Touch reading adapted from LMGXENON/mac-numpad (MIT License, per its README).
import AppKit

private let marker: Int64 = 0x45444745   // tags the keys we type ourselves
private weak var shared: Numpad?

private struct Key {
    let label: String
    let code: CGKeyCode
    let rect: CGRect   // coordinates from your drawing, top-left origin
}

private func key(_ label: String, _ code: CGKeyCode, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Key {
    // The keys' outer box (82,76 to 916,658) is stretched over the whole trackpad.
    Key(label: label, code: code,
        rect: CGRect(x: (x - 82) / 834, y: (y - 76) / 582, width: w / 834, height: h / 582))
}

private let keys = [
    key("⌫", 51, 82, 80, 222, 184), key("C", 71, 82, 284, 222, 177), key("↩", 36, 82, 480, 222, 177),
    key("7", 89, 342, 76, 170, 127), key("8", 91, 542, 76, 170, 127), key("9", 92, 745, 76, 171, 127),
    key("4", 86, 342, 233, 170, 127), key("5", 87, 542, 233, 170, 127), key("6", 88, 745, 233, 171, 127),
    key("1", 83, 345, 382, 170, 127), key("2", 84, 545, 382, 170, 127), key("3", 85, 745, 382, 171, 127),
    key("0", 82, 345, 531, 365, 127), key(".", 65, 745, 531, 171, 127),
]

final class OverlayView: NSView {
    var pressed: String? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let theme = UserDefaults.standard.string(forKey: "overlayTheme") ?? "system"
        let dark = theme == "dark" || (theme == "system" &&
            NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)

        NSColor(white: dark ? 0.10 : 0.85, alpha: 0.6).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18).fill()
        let area = bounds.insetBy(dx: 16, dy: 18)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 21),
            .foregroundColor: dark ? NSColor.white : NSColor.darkGray]
        for k in keys {
            let r = CGRect(x: area.minX + k.rect.minX * area.width, y: area.minY + k.rect.minY * area.height,
                           width: k.rect.width * area.width, height: k.rect.height * area.height)
            let isPressed = k.label == pressed
            (isPressed ? (dark ? NSColor.white : NSColor.black)
                       : NSColor(white: dark ? 0.28 : 0.97, alpha: 0.7)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10).fill()

            var textAttributes = attributes
            if isPressed { textAttributes[.foregroundColor] = dark ? NSColor.black : NSColor.white }
            let size = k.label.size(withAttributes: textAttributes)
            k.label.draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2),
                         withAttributes: textAttributes)
        }
    }
}

final class Numpad {
    private var active = false
    private let edges = Edges()
    private let windows = WindowGestures()
    private let dividers = Dividers()    
    private var locked = false
    private var controlDown = false
    private var usedAsShortcut = false
    private var pressStart = 0.0
    private var lastTap = 0.0
    private var holdTimer: DispatchWorkItem?
    private var tap: CFMachPort?
    private var fingers = Set<Int32>()
    private var anchor = CGPoint.zero
    private var panel: NSPanel!
    private let view = OverlayView(frame: NSRect(x: 0, y: 0, width: 360, height: 257))

    func start() {
        shared = self
        panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        startTouches()
        startTap()

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.screensDidSleepNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.reset() }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reconnectTouches()
            }
        }
    }

    private func reset() {
        dividers.cancel()
        edges.cancel()
        windows.cancel()
        holdTimer?.cancel()
        locked = false
        controlDown = false
        setActive(false)
    }

    private func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        CGAssociateMouseAndMouseCursorPosition(on ? 0 : 1)
        if on {
            anchor = CGEvent(source: nil)?.location ?? .zero
            if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: screen.midX - view.frame.width / 2, y: screen.minY + 40))
            }
            view.needsDisplay = true
            panel.orderFrontRegardless()
        } else {
            view.pressed = nil
            panel.orderOut(nil)
        }
    }

    private func startTap() {
        let types: [CGEventType] = [.flagsChanged, .keyDown, .mouseMoved, .scrollWheel,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, type, event, _ in
            let keep = shared?.handle(type, event) ?? true
            return keep ? Unmanaged.passUnretained(event) : nil
        }, userInfo: nil)

        guard let tap else {   // permission not granted yet, try again shortly
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startTap() }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    /// Returns false to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return true
        }
        if event.getIntegerValueField(.eventSourceUserData) == marker { return true }

        switch type {
        case .flagsChanged:
            Trigger.flags = event.flags
            controlChanged(event.flags)
            return true
        case .keyDown:
            if locked && event.getIntegerValueField(.keyboardEventKeycode) == 53 {   // Esc
                locked = false
                setActive(false)
                return false
            }
            if controlDown { cancelForShortcut() }
            return true
        default:
            if !active && edges.swallows(type) { return false }        
            if !active && type == .scrollWheel && windows.swallows(event) { return false }
            if !active && dividers.swallows(type, event) { return false }
            if active {
                if type == .mouseMoved { CGWarpMouseCursorPosition(anchor) }
                return false
            }
            if controlDown && (type == .leftMouseDown || type == .rightMouseDown) { cancelForShortcut() }
            return true
        }
    }

    private func cancelForShortcut() {
        usedAsShortcut = true
        lastTap = 0
        holdTimer?.cancel()
        if !locked { setActive(false) }
    }

    private func controlChanged(_ flags: CGEventFlags) {
        let control = Trigger.numpad.isHeld(flags)
        let others = Trigger.numpad.hasExtras(flags)
        let now = ProcessInfo.processInfo.systemUptime

        if control && !controlDown {
            controlDown = true
            usedAsShortcut = others
            pressStart = now
            if !locked && !others {
                let work = DispatchWorkItem { [weak self] in self?.setActive(true) }
                holdTimer = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            }
        } else if control && others {
            cancelForShortcut()
        } else if !control && controlDown {
            controlDown = false
            holdTimer?.cancel()
            let quickTap = !usedAsShortcut && now - pressStart < 0.2
            if locked {
                if quickTap { locked = false; setActive(false) }
                return
            }
            setActive(false)
            if quickTap && now - lastTap < 0.4 {
                locked = true
                lastTap = 0
                setActive(true)
            } else {
                lastTap = quickTap ? now : 0
            }
        }
    }

    // MARK: Trackpad touches (Apple's private MultitouchSupport framework)

    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int, Double, Int) -> Void
    private typealias Create = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer?, Callback?) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void

        private var device: UnsafeMutableRawPointer?
    private var reconnect: DispatchWorkItem?

    private static let onTouch: Callback = { _, data, count, _, _ in
        var touches: [(Int32, Double, Double)] = []
        if let data {
            for i in 0..<max(count, 0) {
                let base = data + i * 96
                let state = base.load(fromByteOffset: 20, as: Int32.self)
                guard state == 3 || state == 4 else { continue }   // only real contact
                touches.append((base.load(fromByteOffset: 24, as: Int32.self),
                                Double(base.load(fromByteOffset: 32, as: Float.self)),
                                Double(base.load(fromByteOffset: 36, as: Float.self))))
            }
        }
        DispatchQueue.main.async { shared?.frame(touches) }
    }

    private let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)

    private func function<T>(_ name: String, _ type: T.Type) -> T? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    private func startTouches() {
        guard let create = function("MTDeviceCreateDefault", Create.self),
              let register = function("MTRegisterContactFrameCallback", Register.self),
              let start = function("MTDeviceStart", Start.self),
              let new = create() else {
            NSLog("EdgePad: trackpad not available")
            return
        }
        device = new
        register(new, Self.onTouch)
        start(new, 0)
    }

    private func stopTouches() {
        typealias Action = @convention(c) (UnsafeMutableRawPointer?) -> Void
        guard let device else { return }
        function("MTUnregisterContactFrameCallback", Register.self)?(device, Self.onTouch)
        function("MTDeviceStop", Action.self)?(device)
        function("MTDeviceRelease", Action.self)?(device)
        self.device = nil
    }

    private func reconnectTouches() {
        reconnect?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reset()
            self.fingers = []
            self.stopTouches()
            self.startTouches()
        }
        reconnect = work
        // Give the trackpad a moment to come back first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private var lastContact: [String: Double] = [:]

    private func frame(_ touches: [(Int32, Double, Double)]) {
        if active { edges.cancel() } else { edges.frame(touches) }
        let now = ProcessInfo.processInfo.systemUptime
        for (id, x, y) in touches {
            let point = CGPoint(x: x, y: 1 - y)
            guard let k = keys.first(where: { $0.rect.insetBy(dx: -0.001, dy: -0.001).contains(point) })
            else { continue }
            // New finger, fewer than three down, and the key has been free for a moment.
            if !fingers.contains(id), active, touches.count < 3,
                    now - (lastContact[k.label] ?? 0) > 0.07 {
                type(k)
            }
            lastContact[k.label] = now
        }
        fingers = Set(touches.map { $0.0 })
    }

    private func type(_ k: Key) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: k.code, keyDown: down)
            event?.flags = []   // so a held Control doesn't turn 7 into Control+7
            event?.setIntegerValueField(.eventSourceUserData, value: marker)
            event?.post(tap: .cghidEventTap)
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        view.pressed = k.label
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak view] in view?.pressed = nil }
    }
}