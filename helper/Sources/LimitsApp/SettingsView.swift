import LimitsCore
import SwiftUI

/// Settings: which providers are shown and in what order, the opt-ins (off
/// by default) and the login item.
struct SettingsView: View {
    let model: AppModel
    let delegate: AppDelegate
    /// Set while the Keychain consent question is showing.
    @State private var askingOAuthConsent = false

    /// The cadences offered, plus the stored one if it is not among them.
    private var probeChoices: [TimeInterval] {
        let current = model.settings.optIns.claudeProbeInterval
        return ClaudeProbeSchedule.choices.contains(current)
            ? ClaudeProbeSchedule.choices
            : (ClaudeProbeSchedule.choices + [current]).sorted()
    }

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
                Picker(
                    "Probe every",
                    selection: Binding(
                        get: { model.settings.optIns.claudeProbeInterval },
                        set: { model.setClaudeProbeInterval($0) }
                    )
                ) {
                    ForEach(probeChoices, id: \.self) { interval in
                        Text("\(Int(interval / 60)) minutes").tag(interval)
                    }
                }
                .disabled(!model.settings.optIns.claudeProbe)
                Text(ClaudeProbeSchedule.costDescription(interval: model.settings.optIns.claudeProbeInterval))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("It runs claude in \(ClaudeProbeProvider.folderHint) and needs the Claude status line. "
                    + "It never signs in or trusts the folder for you: if Claude Code asks, the probe stops and says so here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let status = model.probeStatus {
                    Text(model.isProbing ? "Probing…" : status)
                        .font(.caption)
                } else if model.isProbing {
                    Text("Probing…").font(.caption)
                }
                Toggle(
                    "Claude usage endpoint",
                    isOn: Binding(
                        get: { model.settings.optIns.claudeOAuth },
                        set: { on in
                            // Turning it on asks first: nothing touches the
                            // Keychain until the user agrees.
                            if on { askingOAuthConsent = true } else { model.setClaudeOAuth(false) }
                        }
                    )
                )
                Text("Reads Claude Code's sign-in token from the Keychain when it collects. The endpoint is undocumented and may change.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Both are off by default.")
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
        .alert(ClaudeOAuthUsageProvider.consentTitle, isPresented: $askingOAuthConsent) {
            Button("Allow Keychain Access") { model.setClaudeOAuth(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(ClaudeOAuthUsageProvider.consentText)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.refreshLoginItem() }
    }
}
