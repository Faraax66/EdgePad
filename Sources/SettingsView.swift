import ServiceManagement
import SwiftUI

private enum Page: String, CaseIterable, Identifiable {
    case general = "General", numpad = "Numpad", edges = "Sliding Edges"
    case windows = "Windows", permissions = "Permissions"
    var id: Self { self }
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .numpad: "circle.grid.3x3"
        case .edges: "slider.vertical.3"
        case .windows: "macwindow.on.rectangle"
        case .permissions: "lock.shield"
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
            Section("Overlay") {
                Picker("Theme", selection: $overlayTheme) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            }
        case .edges:
            Section("Edges") {
                Slider(value: $edgeWidth, in: 0.04...0.20) {
                    Text("Width \(Int((edgeWidth * 100).rounded()))%")
                }
                HStack(spacing: 0) {
                    Color.gray.opacity(0.45).frame(width: 210 * edgeWidth)
                    Color.gray.opacity(0.12)
                    Color.gray.opacity(0.45).frame(width: 210 * edgeWidth)
                }
                .frame(width: 210, height: 130)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: .infinity)
                Toggle("Swap sides", isOn: $swapSides)
            }
            Section("While sliding") {
                Toggle("Hold the pointer", isOn: $holdPointer)
                Toggle("Fine control (Shift + Option)", isOn: $fineControl)
                Toggle("Precise sliding", isOn: $preciseSliding)
                Toggle("Show the percentage", isOn: $showPercentage)
                Slider(value: $sensitivity, in: 0.25...2) {
                    Text("Sensitivity \(sensitivity, specifier: "%.2f")×")
                }
                Picker("Haptics", selection: $haptics) {
                    Text("Off").tag("off")
                    Text("Light").tag("light")
                    Text("Strong").tag("strong")
                }
            }
        case .windows:
            Section("Window gestures") {
                Toggle("Swipe on the top of a window", isOn: $windowGestures)
                Toggle("Drag dividers", isOn: $dragDividers)
            }
        case .permissions:
            Section("Permissions") {
                row("Accessibility", accessibility, Permissions.requestAccessibility)
                row("Input Monitoring", inputMonitoring, Permissions.requestInputMonitoring)
            }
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