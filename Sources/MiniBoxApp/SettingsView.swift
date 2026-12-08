import MiniBoxCore
import ServiceManagement
import SwiftUI

enum AppPreferences {
    static let showInDockKey = "minibox.showInDock"
    static let openHubOnLaunchKey = "minibox.openHubOnLaunch"
    static let showMenuBarTitleKey = "minibox.showMenuBarTitle"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            showInDockKey: false,
            openHubOnLaunchKey: true,
            showMenuBarTitleKey: true
        ])
    }
}

struct SettingsView: View {
    let registry: MiniAppRegistry
    let onDockPolicyChanged: (Bool) -> Void
    let onMenuBarStyleChanged: () -> Void

    @AppStorage(AppPreferences.showInDockKey) private var showInDock = false
    @AppStorage(AppPreferences.openHubOnLaunchKey) private var openHubOnLaunch = true
    @AppStorage(AppPreferences.showMenuBarTitleKey) private var showMenuBarTitle = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginItemError: String?

    var body: some View {
        TabView {
            miniAppsTab
                .tabItem {
                    Label("Shortcuts & Mini-Apps", systemImage: "command.square")
                }

            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            ForEach(registry.apps, id: \.id) { app in
                if let settingsView = app.makeSettingsView() {
                    settingsView
                        .tabItem {
                            Label(app.name, systemImage: app.symbolName)
                        }
                }
            }
        }
        .frame(width: 600, height: 500)
    }

    private var generalTab: some View {
        Form {
            Section("Top Menu Bar & Dock") {
                Toggle("Show \"MiniBox\" label next to top menu bar icon", isOn: $showMenuBarTitle)
                    .onChange(of: showMenuBarTitle) { _, _ in
                        onMenuBarStyleChanged()
                    }

                Toggle("Show MiniBox icon in Dock", isOn: $showInDock)
                    .onChange(of: showInDock) { _, newValue in
                        onDockPolicyChanged(newValue)
                    }

                Toggle("Open MiniBox Hub window on launch", isOn: $openHubOnLaunch)

                Toggle("Launch MiniBox at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        updateLaunchAtLogin(enabled: newValue)
                    }
                ))
                if let loginItemError {
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Automation & Deep Links") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Trigger any mini-app from Terminal, Raycast, or Shortcuts:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("open minibox://run/snapshot\nopen minibox://run/snapshot.paste-last\nopen minibox://run/snapshot.gallery")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.12)))
                }
            }
        }
        .formStyle(.grouped)
    }

    private var miniAppsTab: some View {
        Form {
            Section("Global Shortcuts & Installed Mini-Apps") {
                ForEach(registry.apps, id: \.id) { app in
                    let hotkey = registry.hotkey(for: app)
                    let isRegistered = registry.isHotkeyRegistered(for: app.id)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Image(systemName: app.symbolName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(app.accentColor)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(app.category.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            ShortcutRecorderView(
                                hotkey: hotkey,
                                defaultHotkey: app.defaultHotkey,
                                onChange: { newHotkey in
                                    registry.setHotkey(newHotkey, for: app.id)
                                },
                                onReset: {
                                    registry.resetHotkey(for: app.id)
                                }
                            )

                            Toggle("", isOn: Binding(
                                get: { registry.isEnabled(app.id) },
                                set: { registry.setEnabled($0, for: app.id) }
                            ))
                            .labelsHidden()
                        }

                        if hotkey != nil && registry.isEnabled(app.id) {
                            shortcutStatusRow(isRegistered: isRegistered)
                        }

                        if !app.additionalShortcuts.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(app.additionalShortcuts) { action in
                                    let actionHotkey = registry.hotkey(for: action)
                                    let actionActive = registry.isHotkeyRegistered(for: action.id)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 10) {
                                            Image(systemName: action.symbolName)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 18)

                                            Text(action.title)
                                                .font(.system(size: 12, weight: .medium))

                                            Spacer()

                                            ShortcutRecorderView(
                                                hotkey: actionHotkey,
                                                defaultHotkey: action.defaultHotkey,
                                                onChange: { newHotkey in
                                                    registry.setHotkey(newHotkey, for: action.id)
                                                },
                                                onReset: {
                                                    registry.resetHotkey(for: action.id)
                                                }
                                            )
                                        }
                                        if actionHotkey != nil && registry.isEnabled(app.id) {
                                            shortcutStatusRow(isRegistered: actionActive)
                                        }
                                    }
                                }
                            }
                            .padding(.leading, 30)
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutStatusRow(isRegistered: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: isRegistered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isRegistered ? .green : .orange)
            Text(isRegistered
                ? "Global shortcut active system-wide"
                : "Shortcut may be reserved by macOS or another app — click above to pick another combo")
                .foregroundStyle(isRegistered ? Color.secondary : Color.orange)
        }
        .font(.caption2)
        .padding(.leading, 28)
    }

    private func updateLaunchAtLogin(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginItemError = nil
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginItemError = "Could not update Login Item (requires MiniBox.app in /Applications): \(error.localizedDescription)"
        }
    }
}
