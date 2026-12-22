import SwiftUI
import WebKit

struct MailWindow: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        MailContent(session: model.activeSession)
            .frame(minWidth: 720, minHeight: 480)
            .background(WindowReader { window in
                window.identifier = NSUserInterfaceItemIdentifier("mail-main")
                model.mainWindow = window
                window.setFrameAutosaveName("GmailDesktopMainWindow")
            })
            .navigationTitle(model.selectedAccount?.name ?? "Gmail Desktop")
            .navigationSubtitle(model.isDemo ? String(localized: "Demo · No account connected") : (model.activeSession?.title ?? "Gmail"))
            .toolbar { MailToolbar(model: model) }
            .sheet(isPresented: $model.showingAddAccount) { AddAccountView(model: model) }
            .sheet(isPresented: $model.showingDownloads) { DownloadsView(manager: model.downloads) }
            .sheet(isPresented: $model.showingShortcuts) { ShortcutsView() }
            .sheet(isPresented: $model.showingPasswordHelp, onDismiss: model.restoreSignInFocus) { PasswordHelpView(model: model) }
            .popover(isPresented: $model.showingFind) { FindView(session: model.activeSession) }
            .alert("Gmail Desktop", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: { Text(model.errorMessage ?? "") }
            .task {
                model.openMailWindow = { openWindow(id: "mail") }
                model.start()
            }
    }
}

private struct MailContent: View {
    let session: MailSession?
    var body: some View {
        ZStack(alignment: .top) {
            if let session {
                WebViewContainer(webView: session.webView)
                    .id(session.accountID)
                if session.isLoading {
                    ProgressView(value: session.progress)
                        .progressViewStyle(.linear)
                        .accessibilityLabel("Loading Gmail")
                }
                if let error = session.errorMessage {
                    ConnectionErrorView(message: error, retry: session.reload)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                }
            } else { ProgressView("Opening Gmail…").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
}

private struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

private struct ConnectionErrorView: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("Couldn’t connect to Gmail", systemImage: "wifi.exclamationmark")
        } description: { Text(message) } actions: {
            Button("Reload", action: retry).buttonStyle(.borderedProminent)
        }
    }
}

struct MailToolbar: ToolbarContent {
    @Bindable var model: AppModel
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.activeSession?.webView.goBack() } label: { Label("Back", systemImage: "chevron.left") }
                .disabled(model.activeSession?.canGoBack != true).help("Back (⌘[)")
            Button { model.activeSession?.webView.goForward() } label: { Label("Forward", systemImage: "chevron.right") }
                .disabled(model.activeSession?.canGoForward != true).help("Forward (⌘])")
            Button { model.activeSession?.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                .help("Reload (⌘R)")
        }
        ToolbarItem(placement: .principal) {
            AccountMenu(model: model)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { model.showPasswordHelp() } label: { Label("1Password", systemImage: "key") }
                .help("1Password").accessibilityIdentifier("passwordHelpButton")
                .background(ExtensionAnchor(host: model.activeSession?.extensionHost))
            Button { model.compose() } label: { Label("New Message", systemImage: "square.and.pencil") }
                .help("New Message (⌘N)").accessibilityIdentifier("composeButton")
            Button { model.toggleAdaptiveDarkMode() } label: {
                Label("Adaptive Dark Mode", systemImage: model.settings.appearance == .adaptive ? "moon.fill" : "moon")
            }
            .help("Toggle Adaptive Dark Mode (⌘⇧D)").accessibilityIdentifier("adaptiveDarkModeButton")
            Button { model.showingDownloads = true } label: {
                Label("Downloads", systemImage: model.activeDownloads > 0 ? "arrow.down.circle.fill" : "arrow.down.circle")
            }.help("Downloads (⌘⇧J)")
        }
    }
}

private struct ExtensionAnchor: NSViewRepresentable {
    let host: SafariExtensionHost?
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        host?.popupAnchor = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { host?.popupAnchor = view }
}

private struct AccountMenu: View {
    @Bindable var model: AppModel
    var body: some View {
        Menu {
            ForEach(model.accounts) { account in
                Button { model.selectAccount(account.id) } label: {
                    Label(account.name, systemImage: model.selectedAccountID == account.id ? "checkmark.circle.fill" : "person.crop.circle")
                }
            }
            Divider()
            Button("Add Account…", systemImage: "person.badge.plus") { model.showingAddAccount = true }
        } label: {
            Label(model.selectedAccount?.name ?? "Gmail", systemImage: "person.crop.circle")
        }
        .accessibilityLabel("Switch Account")
    }
}

struct AddAccountView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label("Add a Gmail Account", systemImage: "person.crop.circle.badge.plus").font(.title2.bold())
            Text("Give this account a name, then sign in with Google. Each account keeps its own sign-in session.")
                .foregroundStyle(.secondary)
            TextField("Account name", text: $name, prompt: Text("Work, Personal…"))
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Continue") { model.addAccount(name: name); dismiss() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.padding(28).frame(width: 420)
    }
}

struct FindView: View {
    let session: MailSession?
    @State private var query = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack {
            TextField("Find on Page", text: $query)
                .focused($focused).onSubmit { session?.find(query) }
            Button { session?.find(query, backwards: true) } label: { Image(systemName: "chevron.up") }
                .help("Previous Match").disabled(query.isEmpty)
            Button { session?.find(query) } label: { Image(systemName: "chevron.down") }
                .help("Next Match").disabled(query.isEmpty)
        }.padding().frame(width: 360).onAppear { focused = true }
    }
}
