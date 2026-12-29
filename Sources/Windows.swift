import AppKit
import ApplicationServices

/// Two-finger swipe with the pointer on a window's top strip.
final class WindowGestures {
    private enum Action { case fill, left, right, topLeft, topRight, bottomLeft, bottomRight, down }
    private var window: AXUIElement?
    private var total = CGPoint.zero          // x: right, y: up (finger movement)
    private var consumed = false              // also swallow the momentum that follows
    private var saved: [(window: AXUIElement, frame: CGRect)] = []

    private lazy var preview: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = NSColor.systemGray.withAlphaComponent(0.35)
        p.level = .statusBar
        p.ignoresMouseEvents = true
        return p
    }()

    /// True means "don't pass this scroll on".
    func swallows(_ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 { return consumed }
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)

        if phase == 1 {                        // fingers started moving
            cancel()
            consumed = false
            guard UserDefaults.standard.object(forKey: "windowGestures") as? Bool ?? true,
                  let found = windowUnder(event.location), let f = frame(of: found),
                  event.location.y - f.minY < 36 else { return false }
            window = found
            total = .zero
            consumed = true
        }
        guard let window else { return false }

        let natural = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? true
        let sign: CGFloat = natural ? 1 : -1
        total.x += sign * CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
        total.y -= sign * CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))

        if phase == 4 {                        // lifted: place it
            if let action = action() { apply(action, to: window) }
            cancel()
        } else if phase == 8 {
            cancel()
        } else {
            showPreview(window)
        }
        return true
    }

    func cancel() {
        window = nil
        preview.orderOut(nil)
    }

    private func action() -> Action? {
        let (x, y) = (total.x, total.y)
        guard max(abs(x), abs(y)) > 50 else { return nil }   // slid back: cancel
        if min(abs(x), abs(y)) > 0.5 * max(abs(x), abs(y)) {
            if y > 0 { return x < 0 ? .topLeft : .topRight }
            return x < 0 ? .bottomLeft : .bottomRight
        }
        if abs(x) > abs(y) { return x < 0 ? .left : .right }
        return y > 0 ? .fill : .down
    }

    /// All rectangles use the Accessibility system: origin at the top left.
    private func target(_ action: Action, _ window: AXUIElement) -> CGRect? {
        guard let current = frame(of: window), let primary = NSScreen.screens.first else { return nil }
        let areas = NSScreen.screens.map { s -> CGRect in
            let v = s.visibleFrame
            return CGRect(x: v.minX, y: primary.frame.height - v.maxY, width: v.width, height: v.height)
        }
        let center = CGPoint(x: current.midX, y: current.midY)
        guard let a = areas.first(where: { $0.contains(center) }) ?? areas.first else { return nil }
        let w = a.width / 2, h = a.height / 2
        switch action {
        case .fill: return a
        case .left: return CGRect(x: a.minX, y: a.minY, width: w, height: a.height)
        case .right: return CGRect(x: a.midX, y: a.minY, width: w, height: a.height)
        case .topLeft: return CGRect(x: a.minX, y: a.minY, width: w, height: h)
        case .topRight: return CGRect(x: a.midX, y: a.minY, width: w, height: h)
        case .bottomLeft: return CGRect(x: a.minX, y: a.midY, width: w, height: h)
        case .bottomRight: return CGRect(x: a.midX, y: a.midY, width: w, height: h)
        case .down: return saved.first { CFEqual($0.window, window) }?.frame
        }
    }

    private func showPreview(_ window: AXUIElement) {
        guard let action = action(), let r = target(action, window),
              let primary = NSScreen.screens.first else { preview.orderOut(nil); return }
        preview.setFrame(NSRect(x: r.minX, y: primary.frame.height - r.maxY,
                                width: r.width, height: r.height), display: true)
        preview.orderFrontRegardless()
    }

    private func apply(_ action: Action, to window: AXUIElement) {
        let index = saved.firstIndex { CFEqual($0.window, window) }
        if action == .down {
            if let index {
                set(window, saved[index].frame)
                saved.remove(at: index)
            } else {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
            return
        }
        guard let r = target(action, window) else { return }
        if index == nil, let current = frame(of: window) { saved.append((window, current)) }
        if saved.count > 30 { saved.removeFirst() }
        set(window, r)
    }

    private func windowUnder(_ point: CGPoint) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element else { return nil }
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &value) == .success, let value {
            return (value as! AXUIElement)
        }
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        return value as? String == kAXWindowRole ? element : nil
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &s) == .success
        else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &origin)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    private func set(_ window: AXUIElement, _ r: CGRect) {
        var origin = r.origin, size = r.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
    }
}