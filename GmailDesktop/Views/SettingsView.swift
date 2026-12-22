import SwiftUI

struct SettingsView: View {
    let model: AppModel
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings(model: model) }
            Tab("Accounts", systemImage: "person.2") { AccountSettings(model: model) }
            Tab("Appearance", systemImage: "circle.lefthalf.filled") { AppearanceSettings(settings: model.settings) }
            Tab("Notifications", systemImage: "bell") { NotificationSettings(model: model) }
            Tab("Downloads", systemImage: "arrow.down.circle") { DownloadSettings(model: model) }
            Tab("Extensions", systemImage: "puzzlepiece.extension") { ExtensionSettings(model: model) }
        }
        .frame(width: 580, height: 460)
        .onAppear { model.refreshSystemStatus() }
    }
}

private struct GeneralSettings: View {
    let model: AppModel
    @Bindable var settings: AppSettings
    init(model: AppModel) { self.model = model; settings = model.settings }
    var body: some View {
        Form {
            Section("Default Mail App") {
                LabeledContent("Email links") {
                    if model.isDefaultMailClient { Label("Gmail Desktop is the default", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button("Make Default…") { model.makeDefaultMailClient() }.disabled(model.isDemo) }
                }
                Text("Open mailto links from other apps as Gmail drafts. macOS will ask you to confirm the change.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Behavior") {
                Toggle("Show in menu bar", isOn: $settings.showMenuBar)
                Toggle("Show in Dock", isOn: $settings.showDock)
                Toggle("Open web links in the default browser", isOn: $settings.openLinksInBrowser)
                Toggle("Launch at login", isOn: Binding(get: { model.loginItemEnabled }, set: model.setLaunchAtLogin))
                    .disabled(model.isDemo)
            }
            Section {
                Button("Clear Web Cache…") {
                    Task { await model.clearCache() }
                }
                Text("Clears cached pages for the selected account and reloads Gmail. Your sign-in is preserved.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

private struct AccountSettings: View {
    @Bindable var model: AppModel
    @State private var removing: MailAccount?
    var body: some View {
        Form {
            Section("Accounts") {
                ForEach(model.accounts) { account in
                    AccountSettingsRow(account: account, model: model, onRemove: { removing = account })
                }
                Button("Add Account…", systemImage: "person.badge.plus") { model.showMainWindow(); model.showingAddAccount = true }
            }
            Section("Default Account for Email Links") {
                Picker("Compose from", selection: Binding(get: { model.settings.defaultAccountID }, set: { model.settings.defaultAccountID = $0 })) {
                    Text("Current account").tag("")
                    ForEach(model.accounts) { account in Text(account.name).tag(account.id.uuidString) }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove this account?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove and Sign Out", role: .destructive) {
                if let id = removing?.id { Task { await model.removeAccount(id) } }
                removing = nil
            }
        } message: { Text("This removes the account’s local sign-in and website data. Your Gmail messages stay on Google.") }
    }
}

private struct AccountSettingsRow: View {
    let account: MailAccount
    let model: AppModel
    let onRemove: () -> Void
    @State private var name: String
    init(account: MailAccount, model: AppModel, onRemove: @escaping () -> Void) {
        self.account = account; self.model = model; self.onRemove = onRemove
        _name = State(initialValue: account.name)
    }
    var body: some View {
        HStack {
            Image(systemName: "person.crop.circle").foregroundStyle(.secondary)
            TextField("Account name", text: $name)
                .onSubmit { model.renameAccount(account.id, name: name) }
                .onChange(of: name) { _, newValue in model.renameAccount(account.id, name: newValue) }
            Button("Open") { model.selectAccount(account.id); model.showMainWindow() }
            Button(role: .destructive, action: onRemove) { Image(systemName: "minus.circle") }
                .disabled(model.accounts.count < 2).help("Remove Account")
        }
    }
}

private struct AppearanceSettings: View {
    @Bindable var settings: AppSettings
    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                Text("Adaptive Dark uses Safari’s page darkening to make light websites easier to read. Websites that already support dark mode may keep their own design.")
                    .font(.caption).foregroundStyle(.secondary)
                if !GDAdaptiveAppearance.isAvailable() {
                    Label("Adaptive darkening is unavailable in this build. Dark appearance still works.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Page Size") {
                LabeledContent("Zoom") {
                    HStack {
                        Button { settings.zoom = max(0.5, settings.zoom - 0.1) } label: { Image(systemName: "minus") }
                        Text(settings.zoom, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(minWidth: 48)
                        Button { settings.zoom = min(2, settings.zoom + 0.1) } label: { Image(systemName: "plus") }
                        Button("Reset") { settings.zoom = 1 }
                    }
                }
            }
        }.formStyle(.grouped)
    }
}

private struct NotificationSettings: View {
    let model: AppModel
    @Bindable var settings: AppSettings
    init(model: AppModel) { self.model = model; settings = model.settings }
    var body: some View {
        Form {
            Section("New Mail") {
                Toggle("Show notifications", isOn: $settings.notificationsEnabled)
                    .onChange(of: settings.notificationsEnabled) { _, enabled in
                        if enabled { Task { _ = await model.notifications.requestPermission() } }
                    }
                Toggle("Play a sound", isOn: $settings.notificationSound)
                Toggle("Notify while the app is active", isOn: $settings.notifyWhileActive)
                Toggle("Badge Dock icon with unread count", isOn: $settings.badgeDock)
                if model.notifications.permission == "denied" {
                    Label("Notifications are disabled in System Settings.", systemImage: "bell.slash").font(.caption)
                }
                Button("Open Notification Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            }
            Section {
                Text("Notifications and unread counts update while Gmail Desktop is running, including when its window is closed. Quit the app to stop checking accounts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

private struct DownloadSettings: View {
    let model: AppModel
    @Bindable var settings: AppSettings
    init(model: AppModel) { self.model = model; settings = model.settings }
    var body: some View {
        Form {
            Section("Save Attachments") {
                Toggle("Save to a preferred folder", isOn: $settings.saveToPreferredFolder)
                    .onChange(of: settings.saveToPreferredFolder) { _, enabled in
                        if enabled && settings.folderBookmark == nil { model.downloads.chooseFolder() }
                    }
                LabeledContent("Folder") {
                    Text(model.downloads.folderName ?? String(localized: "Ask for each download"))
                        .foregroundStyle(.secondary)
                    Button("Choose…") { model.downloads.chooseFolder() }
                }
                Toggle("Reveal files in Finder after downloading", isOn: $settings.revealDownloads)
            }
            Section {
                Text("Attachments use Gmail’s signed-in connection. Files are saved only to a location you choose.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}
