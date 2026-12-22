import AppKit
import Observation
import ServiceManagement
import WebKit

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()
    let settings: AppSettings
    let safariExtension: SafariExtensionManager
    let downloads = DownloadManager()
    let notifications = NotificationService()
    let isDemo: Bool
    var accounts: [MailAccount]
    var selectedAccountID: UUID
    var sessions: [UUID: MailSession] = [:]
    var errorMessage: String?
    var showingAddAccount = false
    var showingDownloads = false
    var showingFind = false
    var showingShortcuts = false
    var showingPasswordHelp = false
    var loginItemEnabled = false
    var isDefaultMailClient = false
    @ObservationIgnored weak var mainWindow: NSWindow?
    @ObservationIgnored var openMailWindow: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var started = false
    @ObservationIgnored private weak var passwordHelpTarget: WKWebView?

    init() {
        isDemo = ProcessInfo.processInfo.arguments.contains("--demo") ||
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            NSClassFromString("XCTestCase") != nil
        let defaults = isDemo ? UserDefaults(suiteName: "com.twodayslate.GmailDesktop.demo")! : .standard
        self.defaults = defaults
        settings = AppSettings(defaults: defaults)
        safariExtension = SafariExtensionManager(defaults: defaults)
        let stored = defaults.data(forKey: "accounts").flatMap { try? JSONDecoder().decode([MailAccount].self, from: $0) } ?? []
        let initialAccounts = isDemo ? [MailAccount(name: "Demo Account")] : (stored.isEmpty ? [MailAccount(name: "Personal")] : stored)
        accounts = initialAccounts
        selectedAccountID = initialAccounts.first(where: { $0.id.uuidString == defaults.string(forKey: "selectedAccountID") })?.id ?? initialAccounts[0].id
        downloads.model = self
        notifications.model = self
        settings.didChange = { [weak self] in self?.applySettings() }
        safariExtension.didChange = { [weak self] in self?.applyExtensions() }
        if !isDemo { persistAccounts() }
    }

    var activeSession: MailSession? { sessions[selectedAccountID] }
    var selectedAccount: MailAccount? { accounts.first { $0.id == selectedAccountID } }
    var totalUnread: Int { sessions.values.reduce(0) { $0 + $1.unreadCount } }
    var activeDownloads: Int { downloads.items.filter { !$0.isFinished }.count }

    func start() {
        guard !started else { return }
        started = true
        notifications.start()
        for account in accounts { sessions[account.id] = MailSession(account: account, model: self, demo: isDemo) }
        activeSession?.extensionHost.setActive(true)
        applySettings()
        refreshSystemStatus()
    }
    func selectAccount(_ id: UUID) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        if id != selectedAccountID { activeSession?.extensionHost.setActive(false) }
        selectedAccountID = id
        activeSession?.extensionHost.setActive(true)
        if !isDemo { defaults.set(id.uuidString, forKey: "selectedAccountID") }
    }
    func addAccount(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = MailAccount(name: trimmed.isEmpty ? String(localized: "Account \(accounts.count + 1)") : String(trimmed.prefix(80)))
        accounts.append(account)
        sessions[account.id] = MailSession(account: account, model: self, demo: isDemo)
        applyExtensions()
        selectAccount(account.id)
        persistAccounts()
    }
    func renameAccount(_ id: UUID, name: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        accounts[index].name = String(name.prefix(80)); persistAccounts()
    }
    func removeAccount(_ id: UUID) async {
        guard accounts.count > 1, let session = sessions[id] else { return }
        // Called only after the account settings confirmation. Erase cookies and
        // web storage through the supported WebKit API, then discard the profile.
        await session.extensionHost.removeStoredData()
        await session.webView.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        session.stop()
        sessions.removeValue(forKey: id)
        accounts.removeAll { $0.id == id }
        if selectedAccountID == id { selectAccount(accounts[0].id) }
        if settings.defaultAccountID == id.uuidString { settings.defaultAccountID = "" }
        persistAccounts(); updateBadge()
    }
    func compose(_ address: MailAddress = MailAddress(), accountID: UUID? = nil) {
        start()
        if let accountID { selectAccount(accountID) }
        showMainWindow()
        activeSession?.compose(address)
    }
    func open(_ urls: [URL]) {
        for url in urls {
            if let address = MailAddress(url: url) { compose(address, accountID: UUID(uuidString: settings.defaultAccountID)) }
        }
    }
    func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let mainWindow { mainWindow.makeKeyAndOrderFront(nil) }
        else { openMailWindow?() }
    }
    func showPasswordHelp() {
        if let host = activeSession?.extensionHost, host.isLoaded {
            showMainWindow()
            host.performAction()
            return
        }
        let targets = sessions.values.compactMap(\.signInWebView)
        passwordHelpTarget = targets.first(where: { $0.window?.isKeyWindow == true }) ?? activeSession?.signInWebView
        showMainWindow()
        showingPasswordHelp = true
    }
    func applyExtensions() {
        let extensionToLoad = safariExtension.isEnabled && !isDemo ? safariExtension.webExtension : nil
        for session in sessions.values {
            do { try session.extensionHost.load(extensionToLoad) }
            catch { presentError(error.localizedDescription) }
        }
    }
    func restoreSignInFocus() {
        guard let target = passwordHelpTarget else { return }
        passwordHelpTarget = nil
        target.window?.makeKeyAndOrderFront(nil)
        target.window?.makeFirstResponder(target)
        Task { await LoginSupport.focusSignInField(in: target) }
    }
    func unreadChanged(accountID: UUID, previous: Int, count: Int) {
        updateBadge()
        notifications.unreadChanged(accountID: accountID, previous: previous, count: count)
    }
    private func updateBadge() {
        NSApp.dockTile.badgeLabel = settings.badgeDock && totalUnread > 0 ? totalUnread.formatted() : nil
    }
    func applySettings() {
        switch settings.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark, .adaptive: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        if !isDemo { NSApp.setActivationPolicy(settings.showDock ? .regular : .accessory) }
        for session in sessions.values { session.applyAppearance() }
        updateBadge()
    }
    func toggleAdaptiveDarkMode() {
        settings.appearance = settings.appearance == .adaptive ? .system : .adaptive
    }
    func zoom(by amount: Double) { settings.zoom = min(2, max(0.5, settings.zoom + amount)) }
    func refreshSystemStatus() {
        loginItemEnabled = SMAppService.mainApp.status == .enabled
        if let url = URL(string: "mailto:test@example.com"), let current = NSWorkspace.shared.urlForApplication(toOpen: url) {
            isDefaultMailClient = current.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
        } else { isDefaultMailClient = false }
        Task { await notifications.refreshPermission() }
        if !isDemo { Task { await safariExtension.refresh() } }
    }
    func makeDefaultMailClient() {
        Task {
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "mailto")
                refreshSystemStatus()
            } catch { presentError(error.localizedDescription) }
        }
    }
    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { presentError(error.localizedDescription) }
        refreshSystemStatus()
    }
    func clearCache() async {
        guard let session = activeSession else { return }
        await session.webView.configuration.websiteDataStore.removeData(ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache], modifiedSince: .distantPast)
        session.reload()
    }
    func presentError(_ message: String) { errorMessage = message }
    private func persistAccounts() {
        guard !isDemo else { return }
        defaults.set(try? JSONEncoder().encode(accounts), forKey: "accounts")
    }
}
