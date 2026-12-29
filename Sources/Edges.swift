import AppKit
import AudioToolbox

private let cornerWidth = 0.12, cornerHeight = 0.18, sensitivity = 0.5
private var edgeWidth: Double { UserDefaults.standard.object(forKey: "edgeWidth") as? Double ?? 0.11 }
private func flag(_ key: String, _ fallback: Bool) -> Bool {
    UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
}
private var holdPointer: Bool { flag("holdPointer", true) }

final class Edges {
    private enum Phase { case idle, pending, sliding, ignore }   // ignore = until all fingers lift
    private var phase = Phase.idle
    private var finger: Int32 = 0
    private var start = (x: 0.0, y: 0.0, time: 0.0)
    private var lastY = 0.0, level = 0.0, shown = -1.0
    private var lastTap = (corner: "", time: 0.0)
    private var swallowClicksUntil = 0.0
    private var anchor = CGPoint.zero
    private let hud = HUD()

    /// Called by the event tap. True means "don't pass this mouse event on".
    func swallows(_ type: CGEventType) -> Bool {
        let holding = phase == .pending || phase == .sliding
        if type == .scrollWheel { return holding }
        if type == .mouseMoved {
            let held = holding && holdPointer
            if held { CGWarpMouseCursorPosition(anchor) }
            return held
        }
        return holding || ProcessInfo.processInfo.systemUptime < swallowClicksUntil
    }

    func cancel() {
        release()
        phase = .idle
    }

    private func release() {
        CGAssociateMouseAndMouseCursorPosition(1)
        if phase == .sliding { CGDisplayShowCursor(CGMainDisplayID()) }
    }

    private func abandon() {
        release()
        phase = .ignore
    }

    func frame(_ touches: [(Int32, Double, Double)]) {
        let now = ProcessInfo.processInfo.systemUptime
        if touches.isEmpty {
            if phase == .pending { tapped(now) }
            cancel()
            return
        }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let option = flags.contains(.maskAlternate) && !flags.contains(.maskCommand) && !flags.contains(.maskControl)
        let (id, x, y) = touches[0]

        // A second finger, or letting go of Option, ends the gesture for good.
        if touches.count > 1 || (phase != .idle && (!option || id != finger)) {
            if phase != .ignore { abandon() }
            return
        }

        switch phase {
        case .idle:
            let side = min(x, 1 - x)   // distance from the nearest side edge
            let inCorner = side < cornerWidth && (y < cornerHeight || y > 1 - cornerHeight)
            guard option, side < edgeWidth || inCorner else { phase = .ignore; return }
            phase = .pending
            finger = id
            start = (x, y, now)
            anchor = CGEvent(source: nil)?.location ?? .zero
            if holdPointer { CGAssociateMouseAndMouseCursorPosition(0) }
        case .pending:
            if min(start.x, 1 - start.x) >= edgeWidth { return }   // corner: taps only
            if abs(x - start.x) > 0.08 { abandon(); return }
            guard now - start.time > 0.08, abs(y - start.y) > 0.025 else { return }
            phase = .sliding
            lastY = y
            let brightness = (start.x < 0.5) != flag("swapSides", false)
            level = Double(brightness ? Brightness.get() : Volume.get())
            shown = level
            if holdPointer { hideCursorInBackground() }
        case .sliding:
            let speed = UserDefaults.standard.object(forKey: "sensitivity") as? Double ?? sensitivity
            level = min(1, max(0, level + (y - lastY) * speed))
            lastY = y
            let fine = flag("preciseSliding", true)
                || (flag("fineControl", true) && flags.contains(.maskShift))
            let steps = fine ? 64.0 : 16.0
            let stepped = (level * steps).rounded() / steps
            guard stepped != shown else { return }
            shown = stepped
            let brightness = (start.x < 0.5) != flag("swapSides", false)
            if brightness { Brightness.set(Float(stepped)) } else { Volume.set(Float(stepped)) }
            if flag("showPercentage", true) {
                hud.show("\(brightness ? "Brightness" : "Volume") \(Int((stepped * 100).rounded()))%")
            }
            let haptic = UserDefaults.standard.string(forKey: "haptics") ?? "light"
            if haptic != "off" {
                NSHapticFeedbackManager.defaultPerformer.perform(
                    haptic == "strong" ? .levelChange : .alignment, performanceTime: .now)
            }
        case .ignore:
            break
        }
    }

    private func tapped(_ now: Double) {
        swallowClicksUntil = now + 0.3
        let top = start.y > 1 - cornerHeight, bottom = start.y < cornerHeight
        guard now - start.time < 0.25, top || bottom else { return }
        let corner = (top ? "top" : "bottom") + (start.x < 0.5 ? "Left" : "Right")
        guard lastTap.corner == corner, now - lastTap.time < 0.45 else {
            lastTap = (corner, now)
            return
        }
        lastTap = ("", 0)
        switch corner {
        case "topLeft": screenshot()
        case "topRight": Volume.toggleMute(); hud.show(Volume.muted ? "Muted" : "Sound on")
        case "bottomLeft": _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["displaysleepnow"])
        default: break
        }
    }

    private func screenshot() {   // same as pressing Command+Shift+3
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 20, keyDown: down)
            event?.flags = [.maskCommand, .maskShift]
            event?.post(tap: .cghidEventTap)
        }
    }

    private func hideCursorInBackground() {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let all = UnsafeMutableRawPointer(bitPattern: -2)
        if let c = dlsym(all, "_CGSDefaultConnection"), let s = dlsym(all, "CGSSetConnectionProperty") {
            let id = unsafeBitCast(c, to: Connection.self)()
            _ = unsafeBitCast(s, to: SetProperty.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        }
        CGDisplayHideCursor(CGMainDisplayID())
    }
}

private enum Volume {
    static var device: AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }
    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }
    static func get() -> Float {
        var v = Float32(0), size = UInt32(4)
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
        return v
    }
    static func set(_ value: Float) {
        var v = value
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
    }
    static var muted: Bool {
        var v = UInt32(0), size = UInt32(4)
        var a = address(kAudioDevicePropertyMute)
        AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
        return v != 0
    }
    static func toggleMute() {
        var v: UInt32 = muted ? 0 : 1
        var a = address(kAudioDevicePropertyMute)
        AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
    }
}

private enum Brightness {   // built-in display, through Apple's private DisplayServices
    typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias Set = @convention(c) (UInt32, Float) -> Int32
    static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    static var display: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), count: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }
    static func get() -> Float {
        var v: Float = 0.5
        if let f = dlsym(lib, "DisplayServicesGetBrightness") { _ = unsafeBitCast(f, to: Get.self)(display, &v) }
        return v
    }
    static func set(_ v: Float) {
        if let f = dlsym(lib, "DisplayServicesSetBrightness") { _ = unsafeBitCast(f, to: Set.self)(display, v) }
    }
}

private final class HUD {
    private let label = NSTextField(labelWithString: "")
    private var hide: DispatchWorkItem?
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 56),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let back = NSVisualEffectView(frame: p.contentView!.bounds)
        back.material = .hudWindow
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 16
        label.frame = NSRect(x: 0, y: 17, width: 220, height: 22)
        label.alignment = .center
        label.font = .systemFont(ofSize: 16, weight: .medium)
        back.addSubview(label)
        p.contentView = back
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return p
    }()

    func show(_ text: String) {
        let p = panel
        label.stringValue = text
        if let screen = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: screen.midX - 110, y: screen.minY + 80))
        }
        p.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { p.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}