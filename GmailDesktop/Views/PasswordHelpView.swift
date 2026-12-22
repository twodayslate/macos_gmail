import SwiftUI

struct PasswordHelpView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label("Sign in with 1Password", systemImage: "key")
                .font(.title2.bold())
            Text("Use 1Password for Mac to fill your Google login with Universal Autofill.")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                Text("1. Return to Google’s sign-in page and select the email or password field.")
                Text(verbatim: String(localized: "2. Press ⌘\\, or your custom 1Password Autofill shortcut."))
                Text("3. Unlock 1Password and choose your Google login. Repeat on the next step if needed.")
            }
            Text("Quick Access (⇧⌘Space) can also find and fill your login. 1Password handles unlocking, login selection, and any permission prompts.")
                .font(.callout).foregroundStyle(.secondary)
            Link("Set Up 1Password Universal Autofill", destination: LoginSupport.setupGuide)
            Divider()
            Text("Use the 1Password Mac app for this workflow. Its Safari extension does not run inside Gmail Desktop.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Back to Sign-In") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 460)
        .accessibilityIdentifier("passwordHelpView")
    }
}
