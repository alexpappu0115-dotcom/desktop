import SwiftUI
import DesktopKit

struct SettingsView: View {
    let config: ServerConfig
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                LabeledContent("ID server", value: config.idServerAddress)
                LabeledContent("Relay server", value: config.relayAddress)
                LabeledContent("Console", value: config.consoleAPIBaseURL.absoluteString)
            } header: {
                Text("Server")
            }

            Section {
                Text(config.serverPublicKey)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                if !config.isValid {
                    ForEach(config.validationErrors, id: \.self) { error in
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    }
                }
            } header: {
                Text("Server key")
            } footer: {
                Text("Used to verify the server. This key is public.")
            }

            Section {
                Text("Console sign-in isn't available in this version. Connect by ID from the machine list.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Console account")
            }

            Section {
                LabeledContent("Version", value: Self.versionString)
            } header: {
                Text("About")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
