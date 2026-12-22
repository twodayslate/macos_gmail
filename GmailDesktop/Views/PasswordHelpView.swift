import SwiftUI

struct PasswordHelpView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("1Password", systemImage: "key").font(.title2.bold())
            ExtensionSetup(model: model)
            Divider()
            Text("You can also use 1Password for Mac’s Universal Autofill shortcut while a Google sign-in field is selected.")
                .font(.callout).foregroundStyle(.secondary)
            Text(verbatim: String(localized: "Press ⌘\\, or your custom shortcut. 1Password handles unlocking and choosing your login."))
                .font(.callout)
            Link("Set Up Universal Autofill", destination: LoginSupport.setupGuide)
            HStack {
                Spacer()
                Button("Back to Gmail") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 490)
        .task { if !model.isDemo { await model.safariExtension.refresh() } }
        .accessibilityIdentifier("passwordHelpView")
    }
}

struct ExtensionSettings: View {
    let model: AppModel
    var body: some View {
        Form {
            Section("1Password Browser Extension") { ExtensionSetup(model: model) }
        }
        .formStyle(.grouped)
        .task { if !model.isDemo { await model.safariExtension.refresh() } }
    }
}

private struct ExtensionSetup: View {
    let model: AppModel
    var body: some View {
        @Bindable var manager = model.safariExtension
        VStack(alignment: .leading, spacing: 12) {
            if let version = manager.version {
                Label("Installed · Version \(version)", systemImage: "checkmark.circle")
                Toggle("Enable 1Password in Gmail Desktop", isOn: $manager.isEnabled)
                    .disabled(model.isDemo)
                    .accessibilityIdentifier("enableOnePasswordExtension")
                Text("Allow 1Password to read and change websites opened here and connect to 1Password for Mac. Extension settings are separate from Safari.")
                    .font(.caption).foregroundStyle(.secondary)
                if model.activeSession?.extensionHost.isLoaded == true {
                    Label("Extension loaded", systemImage: "puzzlepiece.extension.fill").foregroundStyle(.secondary)
                    Text("Use the key button in the toolbar to open 1Password.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Text("Download the official 1Password browser extension for filling suggestions inside Gmail Desktop.")
                Button("Download 1Password Extension") { Task { await manager.downloadLatest() } }.disabled(manager.isChecking || model.isDemo)
                Text("Downloads the original package from Mozilla Add-ons into this app. Requires 1Password for Mac for desktop integration.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("To connect your accounts, install the signed Gmail Desktop app in Applications. In 1Password for Mac, open Settings → Browser → Add Browser and select Gmail Desktop. Then reopen the extension. Only authorize the app if you trust it with your vault data.")
                .font(.callout).foregroundStyle(.secondary)
            Link("Connect an Additional Browser", destination: URL(string: "https://support.1password.com/additional-browsers/")!)
            if let error = manager.errorMessage ?? model.activeSession?.extensionHost.nativeMessagingError ?? model.activeSession?.extensionHost.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
            }
            HStack {
                Button("Check Again") { Task { await manager.refresh() } }.disabled(manager.isChecking || model.isDemo)
                if manager.version != nil {
                    Button("Update Extension") { Task { await manager.downloadLatest() } }.disabled(manager.isChecking || model.isDemo)
                }
                if manager.isChecking { ProgressView().controlSize(.small) }
            }
        }
    }
}
