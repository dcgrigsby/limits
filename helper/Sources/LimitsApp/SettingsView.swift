import LimitsCore
import SwiftUI

/// Settings: which providers are shown and in what order, the opt-ins (off
/// by default) and the login item.
struct SettingsView: View {
    let model: AppModel
    let delegate: AppDelegate

    var body: some View {
        Form {
            Section("Providers") {
                ForEach(Array(model.providerSettings.enumerated()), id: \.element.id) { index, provider in
                    HStack {
                        Toggle(
                            UsageProviders.displayName(provider.id),
                            isOn: Binding(
                                get: { provider.enabled },
                                set: { model.setEnabled(provider.id, $0) }
                            )
                        )
                        Spacer()
                        Button {
                            model.move(provider.id, by: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .disabled(index == 0)
                        .help("Move up")
                        .accessibilityLabel("Move \(UsageProviders.displayName(provider.id)) up")
                        Button {
                            model.move(provider.id, by: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .disabled(index == model.providerSettings.count - 1)
                        .help("Move down")
                        .accessibilityLabel("Move \(UsageProviders.displayName(provider.id)) down")
                    }
                }
                Text("The display and the menu show providers in this order.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Fresher Claude data (optional)") {
                Toggle(
                    "Background Claude probe",
                    isOn: Binding(get: { model.settings.optIns.claudeProbe }, set: { model.setClaudeProbe($0) })
                )
                Text("Sends a tiny Claude request about every 10 minutes (about 144 a day), using your quota.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(
                    "Claude usage endpoint",
                    isOn: Binding(get: { model.settings.optIns.claudeOAuth }, set: { model.setClaudeOAuth($0) })
                )
                Text("Reads Claude Code's sign-in token from the Keychain when it collects. The endpoint is undocumented.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Both are off by default. This build saves the choice; the collectors arrive in a later update.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Display") {
                if let device = model.settings.pairedDevice {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(device.name)
                            if let config = device.displayConfig {
                                Text("\(config.pixelWidth)×\(config.pixelHeight), rotated \(config.rotation)°")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Forget") { model.forgetDisplay() }
                    }
                } else {
                    Text("No display paired.")
                        .foregroundStyle(.secondary)
                }
                Button(model.settings.pairedDevice == nil ? "Pair a Display…" : "Pair Another Display…") {
                    delegate.onboarding.show(at: .bluetooth)
                }
            }

            Section("General") {
                Toggle(
                    "Open at Login",
                    isOn: Binding(get: { model.loginItem.enabled }, set: { model.setLaunchAtLogin($0) })
                )
                if let note = model.loginItem.note {
                    HStack {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Login Items…") { LoginItem.openSystemSettings() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.refreshLoginItem() }
    }
}
