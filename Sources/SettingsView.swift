import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @State private var accessibility = Permissions.accessibility
    @State private var inputMonitoring = Permissions.inputMonitoring
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage("overlayTheme") private var overlayTheme = "system"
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
        .frame(width: 420, height: 480)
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
