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
    private var seen = (x: 0.0, y: 0.0)   // where the finger was in the last frame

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
        if touches.isEmpty && phase == .pending { NSLog("edges lifted while pending") }
        let now = ProcessInfo.processInfo.systemUptime
        if touches.isEmpty {
            if phase == .pending { tapped(now) }
            cancel()
            return
        }
        let flags = Trigger.flags
        let option = Trigger.sliders.isHeld(flags) && !Trigger.sliders.hasExtras(flags, allowShift: true)
        let (id, x, y) = touches[0]
        // At the outer edge the trackpad can renumber a finger mid-slide.
        if (phase == .pending || phase == .sliding) && touches.count == 1
            && abs(x - seen.x) < 0.03 && abs(y - seen.y) < 0.05 {
            finger = id
        }
        seen = (x, y)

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
                OSD.show(brightness ? OSD.brightness : OSD.volume, level: stepped)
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
        CornerAction.saved(corner).run()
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

// The built-in macOS on-screen indicator, through Apple's private OSD framework.
private enum OSD {
    static let brightness: Int64 = 1, volume: Int64 = 3, mute: Int64 = 4

    static func show(_ image: Int64, level: Double) {
        // 16 or higher covers macOS 26+, which can report itself as 16 to apps built with older tools.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 16 {
            Indicator.show(image, level: level)
            return
        }
        typealias Show = @convention(c) (AnyObject, Selector, Int64, UInt32, UInt32, UInt32,
                                         UInt32, UInt32, Bool) -> Void
        _ = dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY)
        let shared = NSSelectorFromString("sharedManager")
        let selector = NSSelectorFromString(
            "showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
        guard let type = NSClassFromString("OSDManager") as? NSObject.Type,
              let manager = type.perform(shared)?.takeUnretainedValue() as? NSObject,
              manager.responds(to: selector) else { return }
        let send = unsafeBitCast(manager.method(for: selector), to: Show.self)
        send(manager, selector, image, CGMainDisplayID(), 0x1f4, 1000,
             UInt32((level * 64).rounded()), 64, false)
    }
}
enum CornerAction: String, CaseIterable, Identifiable {
    case nothing, muteSound, muteMic, playPause, nextTrack, missionControl
    case appWindows, showDesktop, spotlight, screenshot, copyArea, lockScreen, sleepDisplay
    var id: Self { self }

    var name: String {
        switch self {
        case .nothing: "Nothing"
        case .muteSound: "Mute sound"
        case .muteMic: "Mute microphone"
        case .playPause: "Play or pause"
        case .nextTrack: "Next track"
        case .missionControl: "Mission Control"
        case .appWindows: "App windows"
        case .showDesktop: "Show desktop"
        case .spotlight: "Spotlight"
        case .screenshot: "Screenshot"
        case .copyArea: "Copy selected area"
        case .lockScreen: "Lock screen"
        case .sleepDisplay: "Sleep display"
        }
    }

    static func standard(_ corner: String) -> CornerAction {
        ["topLeft": .screenshot, "topRight": .muteSound, "bottomLeft": .sleepDisplay][corner] ?? .nothing
    }

    static func saved(_ corner: String) -> CornerAction {
        CornerAction(rawValue: UserDefaults.standard.string(forKey: "corner_" + corner) ?? "")
            ?? standard(corner)
    }

    func run() {
        switch self {
        case .nothing: break
        case .muteSound:
            Volume.toggleMute()
            OSD.show(Volume.muted ? OSD.mute : OSD.volume, level: Volume.muted ? 0 : Double(Volume.get()))
        case .muteMic: toggleMicrophone()
        case .playPause: media(16)
        case .nextTrack: media(17)
        case .missionControl: dock("com.apple.expose.awake")
        case .appWindows: dock("com.apple.expose.front.awake")
        case .showDesktop: dock("com.apple.showdesktop.awake")
        case .spotlight: press(49, .maskCommand)
        case .screenshot: press(20, [.maskCommand, .maskShift])
        case .copyArea: press(21, [.maskControl, .maskShift, .maskCommand])
        case .lockScreen: press(12, [.maskCommand, .maskControl])
        case .sleepDisplay:
            _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["displaysleepnow"])
        }
    }

    private func press(_ code: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private func media(_ key: Int) {
        for state in [0xA, 0xB] {   // down, up
            NSEvent.otherEvent(with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | (state << 8),
                data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    private func dock(_ name: String) {
        typealias Send = @convention(c) (CFString, Int32) -> Void
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") {
            unsafeBitCast(f, to: Send.self)(name as CFString, 0)
        }
    }

    private func toggleMicrophone() {
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        address.mSelector = kAudioDevicePropertyMute
        address.mScope = kAudioDevicePropertyScopeInput
        var muted = UInt32(0), length = UInt32(4)
        AudioObjectGetPropertyData(device, &address, 0, nil, &length, &muted)
        muted = muted == 0 ? 1 : 0
        AudioObjectSetPropertyData(device, &address, 0, nil, 4, &muted)
        NSSound(named: muted == 1 ? "Bottle" : "Pop")?.play()   // there's no on-screen indicator
    }
}
private enum Indicator {
    static let icon = NSImageView(frame: NSRect(x: 18, y: 14, width: 28, height: 28))
    static let bar = NSProgressIndicator(frame: NSRect(x: 58, y: 18, width: 144, height: 20))
    static var hide: DispatchWorkItem?

    static let panel: NSPanel = {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 56),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let back = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 220, height: 56))
        back.material = .hudWindow
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 16
        bar.isIndeterminate = false
        bar.maxValue = 1
        back.addSubview(icon)
        back.addSubview(bar)
        p.contentView = back
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return p
    }()

    static func show(_ image: Int64, level: Double) {
        let window = panel
        let name = image == OSD.brightness ? "sun.max.fill"
            : image == OSD.mute ? "speaker.slash.fill" : "speaker.wave.2.fill"
        icon.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 20, weight: .medium))
        bar.doubleValue = level
        if let screen = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: screen.midX - 110, y: screen.minY + 80))
        }
        window.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { window.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}