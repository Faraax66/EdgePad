import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @State private var accessibility = Permissions.accessibility
    @State private var inputMonitoring = Permissions.inputMonitoring
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage("overlayTheme") private var overlayTheme = "system"
    @AppStorage("edgeWidth") private var edgeWidth = 0.11
    @AppStorage("windowGestures") private var windowGestures = true
    @AppStorage("dragDividers") private var dragDividers = true
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Permissions") {
                row("Accessibility", accessibility, Permissions.requestAccessibility)
                row("Input Monitoring", inputMonitoring, Permissions.requestInputMonitoring)
            }
            Section("Numpad") {
                Picker("Overlay theme", selection: $overlayTheme) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            }
            Section("Sliding edges") {
                Slider(value: $edgeWidth, in: 0.04...0.20) {
                    Text("Width \(Int((edgeWidth * 100).rounded()))%")
                }
                HStack(spacing: 0) {
                    Color.gray.opacity(0.45).frame(width: 210 * edgeWidth)
                    Color.gray.opacity(0.12)
                    Color.gray.opacity(0.45).frame(width: 210 * edgeWidth)
                }
                .frame(width: 210, height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: .infinity)
            }
            Section("Window gestures") {
                Toggle("Swipe on the top of a window", isOn: $windowGestures)
                Toggle("Drag dividers", isOn: $dragDividers)
            }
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
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 720)
        .onReceive(timer) { _ in
            accessibility = Permissions.accessibility
            inputMonitoring = Permissions.inputMonitoring
            openAtLogin = SMAppService.mainApp.status == .enabled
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
