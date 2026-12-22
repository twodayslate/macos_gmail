import SwiftUI

struct MailCommands: Commands {
    let model: AppModel
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Message") { model.compose() }.keyboardShortcut("n")
            Button("Add Account…") { model.showMainWindow(); model.showingAddAccount = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Search Mail") { model.showMainWindow(); model.activeSession?.focusSearch() }.keyboardShortcut("f")
            Button("Find on Page…") { model.showingFind = true }.keyboardShortcut("f", modifiers: [.command, .option])
        }
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Back") { model.activeSession?.webView.goBack() }.keyboardShortcut("[")
                .disabled(model.activeSession?.canGoBack != true)
            Button("Forward") { model.activeSession?.webView.goForward() }.keyboardShortcut("]")
                .disabled(model.activeSession?.canGoForward != true)
            Button("Reload Page") { model.activeSession?.reload() }.keyboardShortcut("r")
            Divider()
            Button("Zoom In") { model.zoom(by: 0.1) }.keyboardShortcut("+")
            Button("Zoom Out") { model.zoom(by: -0.1) }.keyboardShortcut("-")
            Button("Actual Size") { model.settings.zoom = 1 }.keyboardShortcut("0")
            Divider()
            Button("Toggle Adaptive Dark Mode") { model.toggleAdaptiveDarkMode() }.keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Downloads…") { model.showingDownloads = true }.keyboardShortcut("j", modifiers: [.command, .shift])
        }
        CommandMenu("Mailbox") {
            MailboxCommand(mailbox: .inbox, key: "1", model: model)
            MailboxCommand(mailbox: .starred, key: "2", model: model)
            MailboxCommand(mailbox: .important, key: "3", model: model)
            MailboxCommand(mailbox: .sent, key: "4", model: model)
            MailboxCommand(mailbox: .drafts, key: "5", model: model)
            MailboxCommand(mailbox: .all, key: "6", model: model)
            MailboxCommand(mailbox: .spam, key: "7", model: model)
            MailboxCommand(mailbox: .trash, key: "8", model: model)
            Button("Snoozed") { model.activeSession?.go(to: .snoozed) }
            Divider()
            Menu("Categories") {
                MailboxCommand(mailbox: .social, key: "1", modifiers: [.command, .option], model: model)
                MailboxCommand(mailbox: .promotions, key: "2", modifiers: [.command, .option], model: model)
                MailboxCommand(mailbox: .updates, key: "3", modifiers: [.command, .option], model: model)
                MailboxCommand(mailbox: .forums, key: "4", modifiers: [.command, .option], model: model)
            }
        }
        CommandMenu("Account") {
            ForEach(Array(model.accounts.prefix(9).enumerated()), id: \.element.id) { index, account in
                Button(account.name) { model.selectAccount(account.id) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .control])
            }
            Divider()
            Button("Add Account…") { model.showingAddAccount = true }
            Button("Gmail Settings…") { model.activeSession?.load(URL(string: "https://mail.google.com/mail/u/0/#settings/general")!) }
            Divider()
            Button("1Password Login…") { model.showPasswordHelp() }
        }
        CommandGroup(replacing: .printItem) {
            Button("Print…") { model.activeSession?.printPage() }.keyboardShortcut("p")
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts…") { model.showMainWindow(); model.showingShortcuts = true }
                .keyboardShortcut("/", modifiers: [.command, .shift])
            Link("Gmail Help", destination: URL(string: "https://support.google.com/mail/")!)
            Button("Sign in with 1Password…") { model.showPasswordHelp() }
        }
    }
}

private struct MailboxCommand: View {
    let mailbox: Mailbox
    let key: KeyEquivalent
    var modifiers: EventModifiers = [.command]
    let model: AppModel
    var body: some View {
        Button { model.activeSession?.go(to: mailbox) } label: { Text(mailbox.title) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}

struct MenuBarContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Open Gmail Desktop") { openWindow(id: "mail"); model.showMainWindow() }
        Button("New Message") { openWindow(id: "mail"); model.compose() }
        Divider()
        ForEach(model.accounts) { account in
            Button {
                openWindow(id: "mail"); model.selectAccount(account.id); model.showMainWindow()
            } label: {
                Text("\(account.name) · \(model.sessions[account.id]?.unreadCount ?? 0) unread")
            }
        }
        Divider()
        SettingsLink { Text("Settings…") }
        Button("Quit Gmail Desktop") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
