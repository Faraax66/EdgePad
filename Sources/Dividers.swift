import AppKit
import ApplicationServices

/// Drag the border between two touching windows to resize both.
final class Dividers {
    private let windows = WindowGestures()
    private var pair: (a: AXUIElement, b: AXUIElement, fa: CGRect, fb: CGRect, vertical: Bool)?
    private var lastMove = 0.0

    private var hover: DispatchWorkItem?
    private var shownAt: (point: CGPoint, vertical: Bool)?

    private lazy var bar: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(white: 0.75, alpha: 0.95).cgColor
        view.layer?.cornerRadius = 3
        p.contentView = view
        return p
    }()

    /// True means "don't pass this mouse event on".
    func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let point = event.location
        let enabled = UserDefaults.standard.object(forKey: "dragDividers") as? Bool ?? true
        switch type {
        case .mouseMoved:
            hovered(at: point, enabled: enabled)
            return false
        case .leftMouseDown:
            hover?.cancel()
            pair = nil
            let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
            if enabled && event.flags.intersection(modifiers).isEmpty { find(at: point) }
            if pair == nil { hideBar() }
            return pair != nil
        case .leftMouseDragged:
            guard pair != nil else { return false }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastMove > 0.03 {
                move(to: point)
                lastMove = now
                followDrag(point)
            }
            return true
        case .leftMouseUp:
            guard pair != nil else { return false }
            move(to: point)
            followDrag(point)
            pair = nil
            return true
        default:
            return false
        }
    }

    func cancel() {
        hover?.cancel()
        pair = nil
        hideBar()
    }

    private func hovered(at p: CGPoint, enabled: Bool) {
        hover?.cancel()
        if let shown = shownAt {
            let across = shown.vertical ? p.x - shown.point.x : p.y - shown.point.y
            let along = shown.vertical ? p.y - shown.point.y : p.x - shown.point.x
            if abs(across) <= 10 && abs(along) <= 60 { return }   // still on the crease
            hideBar()
        }
        guard enabled else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.find(at: p)
            if let found = self.pair {
                // Draw on the middle of the crease, wherever the pointer is.
                let point = found.vertical
                    ? CGPoint(x: (found.fa.maxX + found.fb.minX) / 2, y: p.y)
                    : CGPoint(x: p.x, y: (found.fa.maxY + found.fb.minY) / 2)
                self.showBar(at: point, vertical: found.vertical)
            }
            self.pair = nil
        }
        hover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func followDrag(_ p: CGPoint) {
        guard let pair, let frame = windows.frame(of: pair.a) else { return }
        let point = pair.vertical ? CGPoint(x: frame.maxX, y: p.y) : CGPoint(x: p.x, y: frame.maxY)
        showBar(at: point, vertical: pair.vertical)
    }

    private func showBar(at p: CGPoint, vertical: Bool) {
        guard let primary = NSScreen.screens.first else { return }
        let cocoa = NSPoint(x: p.x, y: primary.frame.height - p.y)
        let screen = NSScreen.screens.first { $0.frame.contains(cocoa) } ?? primary
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let millimetres = CGDisplayScreenSize(id ?? CGMainDisplayID()).width
        let length = millimetres > 0 ? screen.frame.width / millimetres * 15 : 100   // 2 cm
        let size = vertical ? NSSize(width: 6, height: length) : NSSize(width: length, height: 6)
        bar.setFrame(NSRect(x: cocoa.x - size.width / 2, y: cocoa.y - size.height / 2,
                            width: size.width, height: size.height), display: true)
        bar.orderFrontRegardless()
        shownAt = (p, vertical)
    }

    private func hideBar() {
        bar.orderOut(nil)
        shownAt = nil
    }

    private var showingResizeArrows: Bool {
        guard let cursor = NSCursor.currentSystem else { return false }
        let size = cursor.image.size, spot = cursor.hotSpot
        let centred = abs(spot.x - size.width / 2) < 3 && abs(spot.y - size.height / 2) < 3
        // The text cursor is centred too, so rule it out.
        return centred && cursor.image.tiffRepresentation != NSCursor.iBeam.image.tiffRepresentation
    }

    private func find(at p: CGPoint) {
        guard showingResizeArrows else { return }
        for vertical in [true, false] {
            let dx: CGFloat = vertical ? 12 : 0, dy: CGFloat = vertical ? 0 : 12
            guard let a = windows.windowUnder(CGPoint(x: p.x - dx, y: p.y - dy)),
                  let b = windows.windowUnder(CGPoint(x: p.x + dx, y: p.y + dy)),
                  !CFEqual(a, b),
                  let fa = windows.frame(of: a), let fb = windows.frame(of: b) else { continue }
            let edgeA = vertical ? fa.maxX : fa.maxY
            let edgeB = vertical ? fb.minX : fb.minY
            let here = vertical ? p.x : p.y
            if abs(edgeA - edgeB) <= 4 && abs(here - (edgeA + edgeB) / 2) <= 10 {
                pair = (a, b, fa, fb, vertical)
                return
            }
        }
    }

    private func move(to p: CGPoint) {
        guard let (a, b, fa, fb, vertical) = pair else { return }
        var ra = fa, rb = fb
        if vertical {
            let x = min(max(p.x, fa.minX + 200), fb.maxX - 200)
            ra.size.width = x - fa.minX
            windows.set(a, ra)
            let edge = windows.frame(of: a)?.maxX ?? x   // the app may have a minimum size
            rb.origin.x = edge
            rb.size.width = fb.maxX - edge
        } else {
            let y = min(max(p.y, fa.minY + 150), fb.maxY - 150)
            ra.size.height = y - fa.minY
            windows.set(a, ra)
            let edge = windows.frame(of: a)?.maxY ?? y
            rb.origin.y = edge
            rb.size.height = fb.maxY - edge
        }
        windows.set(b, rb)
    }
}