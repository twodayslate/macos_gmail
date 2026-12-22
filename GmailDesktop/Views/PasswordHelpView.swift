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
            Section("1Password for Safari") { ExtensionSetup(model: model) }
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
                Text("Allow 1Password to read and change websites opened here and connect to 1Password for Mac. Its settings and sign-in are separate from Safari.")
                    .font(.caption).foregroundStyle(.secondary)
                if model.activeSession?.extensionHost.isLoaded == true {
                    Label("Extension loaded", systemImage: "puzzlepiece.extension.fill").foregroundStyle(.secondary)
                    Text("Use the key button in the toolbar to open 1Password. Finish any sign-in or unlock steps in the extension.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Text("Install 1Password for Safari to get its popup and filling suggestions inside Gmail Desktop.")
                Button("Install 1Password for Safari…") { manager.openInstaller() }.disabled(model.isDemo)
                Text("The Mac App Store downloads the official extension. Return here after installation; Gmail Desktop will detect it automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = manager.errorMessage ?? model.activeSession?.extensionHost.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
            }
            HStack {
                Button("Check Again") { Task { await manager.refresh() } }.disabled(manager.isChecking || model.isDemo)
                Button("Choose Installed App…") { manager.chooseInstalledApplication() }.disabled(model.isDemo)
                if manager.isChecking { ProgressView().controlSize(.small) }
            }
        }
    }
}
