import ServiceManagement
import SwiftUI

private enum Page: String, CaseIterable, Identifiable {
    case general = "General", numpad = "Numpad", edges = "Sliding Edges"
    case corners = "Corners", windows = "Windows", permissions = "Permissions"
    var id: Self { self }
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .numpad: "circle.grid.3x3"
        case .corners: "viewfinder"
        case .edges: "slider.vertical.3"
        case .windows: "macwindow.on.rectangle"
        case .permissions: "lock.shield"
        }
    }
}
private struct NumpadPreview: NSViewRepresentable {
    let theme: String   // a change here triggers a redraw

    func makeNSView(context: Context) -> OverlayView { OverlayView() }
    func updateNSView(_ view: OverlayView, context: Context) { view.needsDisplay = true }
}
private struct CornerPicker: View {
    let title: String
    @AppStorage private var action: CornerAction

    init(title: String, corner: String) {
        self.title = title
        _action = AppStorage(wrappedValue: CornerAction.standard(corner), "corner_" + corner)
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text(title).foregroundStyle(.secondary)
            Picker(title, selection: $action) {
                ForEach(CornerAction.allCases) { Text($0.name).tag($0) }
            }
            .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}
private struct CornerPreview: View {
    @AppStorage("corner_topLeft") private var topLeft = CornerAction.standard("topLeft")
    @AppStorage("corner_topRight") private var topRight = CornerAction.standard("topRight")
    @AppStorage("corner_bottomLeft") private var bottomLeft = CornerAction.standard("bottomLeft")
    @AppStorage("corner_bottomRight") private var bottomRight = CornerAction.standard("bottomRight")

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Color.gray.opacity(0.12))
            zone(topLeft, .topLeading)
            zone(topRight, .topTrailing)
            zone(bottomLeft, .bottomLeading)
            zone(bottomRight, .bottomTrailing)
            Text("Trackpad").foregroundStyle(.tertiary)
        }
        .frame(width: 320, height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func zone(_ action: CornerAction, _ place: Alignment) -> some View {
        let used = action != .nothing
        return ZStack(alignment: place) {
            Color.clear
            Rectangle()
                .fill(used ? Color.accentColor.opacity(0.6) : Color.gray.opacity(0.25))
                .frame(width: 320 * 0.12, height: 200 * 0.18)
            Text(action.name)
                .font(.caption)
                .foregroundStyle(used ? .primary : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 40)
        }
    }
}
struct SettingsView: View {
    @State private var page: Page = Permissions.allGranted ? .general : .permissions
    @State private var accessibility = Permissions.accessibility
    @State private var inputMonitoring = Permissions.inputMonitoring
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @AppStorage("overlayTheme") private var overlayTheme = "system"
    @AppStorage("edgeWidth") private var edgeWidth = 0.11
    @AppStorage("windowGestures") private var windowGestures = true
    @AppStorage("dragDividers") private var dragDividers = true
    @AppStorage("swapSides") private var swapSides = false
    @AppStorage("holdPointer") private var holdPointer = true
    @AppStorage("fineControl") private var fineControl = true
    @AppStorage("preciseSliding") private var preciseSliding = true
    @AppStorage("showPercentage") private var showPercentage = true
    @AppStorage("sensitivity") private var sensitivity = 0.5
    @AppStorage("haptics") private var haptics = "light"
    @AppStorage("numpadTrigger") private var numpadTrigger = Trigger.control
    @AppStorage("sliderTrigger") private var sliderTrigger = Trigger.option
    @State private var triggerWarning = ""

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            List(Page.allCases, selection: Binding(get: { page }, set: { page = $0 ?? page })) { item in
                Label(item.rawValue, systemImage: item.icon).tag(item)
            }
            .listStyle(.sidebar)
            .frame(width: 180)
            Divider()
            Form { content }
                .formStyle(.grouped)
        }
        .frame(width: 640, height: 432)
        .onReceive(timer) { _ in
            accessibility = Permissions.accessibility
            inputMonitoring = Permissions.inputMonitoring
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general:
            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin))
                Toggle("Show icon in menu bar", isOn: $showMenuBarIcon)
                if !showMenuBarIcon {
                    Text("To get back here, open EdgePad again from Spotlight or Applications.")
                        .foregroundStyle(.secondary)
                }
                if let loginError {
                    Text(loginError).foregroundStyle(.red)
                }
            }
            Section {
                Button("Quit EdgePad") { NSApp.terminate(nil) }
            }
        case .numpad:
            triggerPicker("Hold to use, double-tap to lock", $numpadTrigger, other: sliderTrigger)
            Section("Overlay") {
                Picker("Theme", selection: $overlayTheme) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
                    NumpadPreview(theme: overlayTheme)
                    .frame(width: 360, height: 257)
                    .frame(maxWidth: .infinity)
            }
        case .edges:
            triggerPicker("Hold while sliding or tapping corners", $sliderTrigger, other: numpadTrigger)
            Section("Edges") {
                Slider(value: $edgeWidth, in: 0.04...0.20) {
                    Text("Width \(Int((edgeWidth * 100).rounded()))%")
                    Text("How far in from each side a slide can start")
                }
                                HStack(spacing: 16) {
                    Image(systemName: swapSides ? "speaker.wave.2.fill" : "sun.max.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 30)
                    HStack(spacing: 0) {
                        Color.gray.opacity(0.45).frame(width: 210 * edgeWidth)
                        Color.gray.opacity(0.12)
                        Color.gray.opacity(0.45).frame(width: 210 * edgeWidth)
                    }
                    .frame(width: 210, height: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    Image(systemName: swapSides ? "sun.max.fill" : "speaker.wave.2.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 30)
                }
                .frame(maxWidth: .infinity)
                toggle("Swap sides", "Off: brightness left, volume right. On: the reverse", $swapSides)
            }
            Section("While sliding") {
                toggle("Hold the pointer", "Keeps the pointer still and hidden", $holdPointer)
                toggle("Fine control", "Also hold Shift for smaller steps", $fineControl)
                toggle("Precise sliding", "Always use the smaller steps", $preciseSliding)
                toggle("Show the level indicator", "Displays the level as you slide", $showPercentage)
                Slider(value: $sensitivity, in: 0.25...2) {
                    Text("Sensitivity \(sensitivity, specifier: "%.2f")×")
                    Text("How fast the level changes")
                }
                Picker(selection: $haptics) {
                    Text("Off").tag("off")
                    Text("Light").tag("light")
                    Text("Strong").tag("strong")
                } label: {
                    Text("Haptics")
                    Text("Trackpad feedback at each step")
                }
            }
        case .corners:
            Section {
                Text("Hold \(sliderTrigger.name) and double-tap a corner to run it")
                    .foregroundStyle(.secondary)
                HStack {
                    CornerPicker(title: "Top left", corner: "topLeft")
                    CornerPicker(title: "Top right", corner: "topRight")
                }
                HStack {
                    CornerPicker(title: "Bottom left", corner: "bottomLeft")
                    CornerPicker(title: "Bottom right", corner: "bottomRight")
                }
                    CornerPreview()
                    .frame(maxWidth: .infinity)
            }
        case .windows:
            Section("Window gestures") {
                toggle("Swipe with two fingers on the top of a window",
                       "Point at a title bar, then swipe with two fingers", $windowGestures)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                    demo("↑", "Fill", CGRect(x: 0, y: 0, width: 1, height: 1))
                    demo("←", "Left half", CGRect(x: 0, y: 0, width: 0.5, height: 1))
                    demo("→", "Right half", CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
                    demo("↖", "Top left", CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
                    demo("↗", "Top right", CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
                    demo("↓", "Restore / minimize", CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
                    demo("↙", "Bottom left", CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5))
                    demo("↘", "Bottom right", CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
                }
                Text("Slide back before lifting to cancel.").foregroundStyle(.secondary)
            }
            Section {
                toggle("Drag dividers", "Drag the line between two windows to resize both", $dragDividers)
            }
        case .permissions:
            Section("Permissions") {
                row("Accessibility", accessibility, Permissions.requestAccessibility)
                row("Input Monitoring", inputMonitoring, Permissions.requestInputMonitoring)
            }
        }
    }
    private func triggerPicker(_ detail: String, _ value: Binding<Trigger>, other: Trigger) -> some View {
        Section("Activation key") {
            Picker(selection: Binding(get: { value.wrappedValue }, set: { new in
                if new.overlaps(other) {
                    triggerWarning = "\(new.name) clashes with \(other.name), used by the other feature."
                } else {
                    value.wrappedValue = new
                    triggerWarning = ""
                }
            })) {
                ForEach(Trigger.allCases) { Text($0.name).tag($0) }
            } label: {
                Text("Key")
                Text(detail)
            }
            if !triggerWarning.isEmpty {
                Text(triggerWarning).foregroundStyle(.orange)
            }
        }
    }
    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Text(title)
            Text(detail)
        }
    }

    // A small screen showing where the window ends up.
    private func demo(_ arrow: String, _ name: String, _ r: CGRect) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Color.gray.opacity(0.15)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.accentColor.opacity(0.7))
                    .frame(width: 80 * r.width, height: 50 * r.height)
                    .offset(x: 80 * r.minX, y: 50 * r.minY)
            }
            .frame(width: 80, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text("\(arrow) \(name)").font(.caption)
        }
    }
    private func row(_ name: String, _ granted: Bool, _ request: @escaping () -> Void) -> some View {
        HStack {
            Text(name)
            Spacer()
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Grant…", action: request)
            }
        }
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}