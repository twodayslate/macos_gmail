import AppKit
import Observation
import WebKit

/// One controller and one extension context per Gmail account. Safari's website
/// data, extension storage, and permission settings are never imported.
@MainActor @Observable
final class SafariExtensionHost: NSObject, WKWebExtensionControllerDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let controller: WKWebExtensionController
    private(set) var context: WKWebExtensionContext?
    private(set) var errorMessage: String?
    private(set) var nativeMessagingError: String?
    private(set) var actionLabel = String(localized: "1Password")
    private(set) var badge = ""
    @ObservationIgnored weak var popupAnchor: NSView?
    @ObservationIgnored var activateAccount: (() -> Void)?
    @ObservationIgnored private var tabs: [ExtensionTab] = []
    @ObservationIgnored private var auxiliaryWindows: [NSWindow] = []
    @ObservationIgnored private var windowObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var errorObserver: NSObjectProtocol?
    @ObservationIgnored private var shortcutMonitor: Any?
    @ObservationIgnored private let websiteDataStore: WKWebsiteDataStore
    @ObservationIgnored private let profileID: UUID
    @ObservationIgnored private var active = false
    @ObservationIgnored private var currentAction: WKWebExtension.Action?
    @ObservationIgnored private let nativeMessaging: NativeMessagingBridge
    @ObservationIgnored let extensionNotifications: ExtensionNotifications

    init(profileID: UUID, websiteDataStore: WKWebsiteDataStore, persistent: Bool,
         nativeHostResolver: @escaping NativeMessagingBridge.Resolver = OnePasswordNativeHost.resolve) {
        self.profileID = profileID
        self.websiteDataStore = websiteDataStore
        nativeMessaging = NativeMessagingBridge(resolver: nativeHostResolver)
        extensionNotifications = ExtensionNotifications(profileID: profileID)
        let configuration: WKWebExtensionController.Configuration = persistent ? .init(identifier: profileID) : .nonPersistent()
        configuration.defaultWebsiteDataStore = websiteDataStore
        let viewConfiguration = WKWebViewConfiguration()
        viewConfiguration.websiteDataStore = websiteDataStore
        extensionNotifications.configure(viewConfiguration)
        if let url = Bundle.main.url(forResource: "ExtensionNavigation", withExtension: "js"),
           let script = try? String(contentsOf: url, encoding: .utf8) {
            viewConfiguration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
                                                                               forMainFrameOnly: false, in: .page))
        }
        configuration.webViewConfiguration = viewConfiguration
        controller = WKWebExtensionController(configuration: configuration)
        super.init()
        controller.delegate = self
        nativeMessaging.didFail = { [weak self] in self?.nativeMessagingError = $0 }
    }

    var isLoaded: Bool { context?.isLoaded == true }

    func load(_ webExtension: WKWebExtension?) throws {
        if context?.webExtension === webExtension { return }
        unload()
        guard let webExtension else { return }
        let context = WKWebExtensionContext(for: webExtension)
        // Stable within this profile; WebKit stores extension data under the
        // controller's account-specific identifier.
        context.uniqueIdentifier = SafariExtensionManager.extensionID
        context.baseURL = URL(string: "webkit-extension://onepassword-browser-\(profileID.uuidString.lowercased())/")!
        extensionNotifications.allowedOrigin = context.baseURL
        extensionNotifications.hasManifestPermission = (webExtension.manifest["permissions"] as? [String])?.contains("notifications") == true
        for permission in webExtension.requestedPermissions {
            context.setPermissionStatus(.grantedExplicitly, for: permission)
        }
        for pattern in webExtension.requestedPermissionMatchPatterns {
            context.setPermissionStatus(.grantedExplicitly, for: pattern)
        }
        // Loading is reached only after enabling the extension in its setup UI.
        // Optional permissions use the ordinary delegate prompts below.
        try controller.load(context)
        self.context = context
        errorMessage = nil
        nativeMessagingError = nil
        errorObserver = NotificationCenter.default.addObserver(forName: WKWebExtensionContext.errorsDidUpdateNotification,
                                                               object: context, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshErrors() }
        }
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self, self.active, self.tabs.contains(where: { $0.view?.window?.isKeyWindow == true }),
                      self.context?.performCommand(for: event) == true else { return false }
                return true
            }
            return handled ? nil : event
        }
        if active { focusMainTab() }
    }

    func unload() {
        nativeMessaging.stop()
        extensionNotifications.stop()
        nativeMessagingError = nil
        currentAction?.closePopup(); currentAction = nil
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor); self.shortcutMonitor = nil }
        if let errorObserver { NotificationCenter.default.removeObserver(errorObserver); self.errorObserver = nil }
        if let context, context.isLoaded {
            do { try controller.unload(context) } catch { errorMessage = error.localizedDescription }
        }
        context = nil
        badge = ""
        // Close extension-owned onboarding/options windows when disabled.
        let windows = auxiliaryWindows
        for window in windows { window.close() }
    }

    func removeStoredData() async {
        unload()
        let types = WKWebExtensionController.allExtensionDataTypes
        let records = await controller.dataRecords(ofTypes: types)
        await controller.removeData(ofTypes: types, from: records)
    }

    @discardableResult
    func register(_ view: WKWebView, main: Bool = false, extensionPage: Bool = false,
                  opener: WKWebView? = nil, initialURL: URL? = nil) -> ExtensionTab {
        if let tab = tabs.first(where: { $0.view === view }) { return tab }
        let tab = ExtensionTab(view: view, host: self, isMain: main)
        tab.isExtensionPage = extensionPage
        tab.opener = tabs.first { $0.view === opener }
        tab.initialURL = initialURL
        tabs.append(tab)
        controller.didOpenWindow(tab.extensionWindow)
        controller.didOpenTab(tab)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self, weak tab] note in
                guard let window = note.object as? NSWindow else { return }
                Task { @MainActor in
                    guard let self, tab?.view?.window === window else { return }
                    self.focusChanged()
                }
            })
        }
        return tab
    }

    func unregister(_ view: WKWebView) {
        guard let tab = tabs.first(where: { $0.view === view }) else { return }
        controller.didCloseTab(tab, windowIsClosing: true)
        controller.didCloseWindow(tab.extensionWindow)
        tab.invalidate()
        tabs.removeAll { $0 === tab }
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active { focusMainTab() }
        else { controller.didFocusWindow(nil); currentAction?.closePopup() }
    }

    private func focusMainTab() {
        guard let tab = tabs.first(where: \.isMain) else { return }
        controller.didFocusWindow(tab.extensionWindow)
        controller.didActivateTab(tab)
    }

    private func focusChanged() {
        guard active else { return }
        if let tab = tabs.first(where: { $0.view?.window?.isKeyWindow == true }) {
            controller.didFocusWindow(tab.extensionWindow)
            controller.didActivateTab(tab)
        } else { controller.didFocusWindow(nil) }
    }

    func performAction() {
        guard let context, context.isLoaded,
              let tab = tabs.first(where: { !$0.isMain && $0.view?.window?.isKeyWindow == true }) ?? tabs.first(where: \.isMain) else { return }
        activateAccount?()
        controller.didFocusWindow(tab.extensionWindow)
        controller.didActivateTab(tab)
        context.userGesturePerformed(in: tab)
        context.performAction(for: tab)
    }

    func stop() {
        unload()
        for tab in tabs { tab.invalidate() }
        tabs.removeAll()
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers.removeAll()
        controller.delegate = nil
    }

    private func refreshErrors() { errorMessage = context?.errors.first?.localizedDescription }

    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor context: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        tabs.map(\.extensionWindow)
    }
    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        guard active else { return nil }
        return tabs.first(where: { $0.view?.window?.isKeyWindow == true })?.extensionWindow
    }

    func webExtensionController(_ controller: WKWebExtensionController, didUpdate action: WKWebExtension.Action,
                                forExtensionContext context: WKWebExtensionContext) {
        actionLabel = action.label
        badge = action.badgeText
    }

    func webExtensionController(_ controller: WKWebExtensionController, presentActionPopup action: WKWebExtension.Action,
                                for context: WKWebExtensionContext) async throws {
        guard let popover = action.popupPopover,
              let anchor = popupAnchor ?? tabs.first(where: \.isMain)?.view, anchor.window != nil else {
            throw ExtensionSupportError.message(String(localized: "Open the Gmail window to use 1Password."))
        }
        currentAction?.closePopup()
        currentAction = action
        action.popupWebView?.uiDelegate = self
        action.popupWebView?.navigationDelegate = self
        popover.behavior = .transient
        let rect = popupAnchor != nil ? anchor.bounds : NSRect(x: anchor.bounds.maxX - 80, y: anchor.isFlipped ? 0 : anchor.bounds.maxY - 1, width: 1, height: 1)
        popover.show(relativeTo: rect, of: anchor, preferredEdge: .minY)
    }

    func webExtensionController(_ controller: WKWebExtensionController, sendMessage message: Any,
                                toApplicationWithIdentifier applicationIdentifier: String?,
                                for extensionContext: WKWebExtensionContext, replyHandler: @escaping (Any?, Error?) -> Void) {
        guard extensionContext === context else {
            replyHandler(nil, ExtensionSupportError.message("The extension is no longer loaded.")); return
        }
        nativeMessaging.send(message, applicationID: applicationIdentifier, reply: replyHandler)
    }

    func webExtensionController(_ controller: WKWebExtensionController, connectUsing port: WKWebExtension.MessagePort,
                                for extensionContext: WKWebExtensionContext) async throws {
        guard extensionContext === context else { throw ExtensionSupportError.message("The extension is no longer loaded.") }
        do { try nativeMessaging.connect(port) }
        catch { nativeMessagingError = error.localizedDescription; throw error }
    }

    func webExtensionController(_ controller: WKWebExtensionController, openNewTabUsing configuration: WKWebExtension.TabConfiguration,
                                for context: WKWebExtensionContext) async throws -> (any WKWebExtensionTab)? {
        try openTab(configuration.url ?? context.optionsPageURL ?? context.baseURL, active: configuration.shouldBeActive,
                    opener: (configuration.parentTab as? ExtensionTab)?.view)
    }

    func webExtensionController(_ controller: WKWebExtensionController, openOptionsPageFor context: WKWebExtensionContext) async throws {
        guard let url = context.optionsPageURL else { return }
        _ = try openTab(url, active: true)
    }

    func webExtensionController(_ controller: WKWebExtensionController, openNewWindowUsing configuration: WKWebExtension.WindowConfiguration,
                                for context: WKWebExtensionContext) async throws -> (any WKWebExtensionWindow)? {
        guard !configuration.shouldBePrivate, configuration.tabs.isEmpty, configuration.tabURLs.count <= 1 else {
            throw ExtensionSupportError.message(String(localized: "Gmail Desktop supports one page per extension window."))
        }
        let tab = try openTab(configuration.tabURLs.first ?? context.optionsPageURL ?? context.baseURL, active: configuration.shouldBeFocused)
        if !configuration.frame.isNull, !configuration.frame.isEmpty { tab.view?.window?.setFrame(configuration.frame, display: true) }
        return tab.extensionWindow
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissions permissions: Set<WKWebExtension.Permission>,
                                in tab: (any WKWebExtensionTab)?, for context: WKWebExtensionContext) async -> (Set<WKWebExtension.Permission>, Date?) {
        let allowed = await askPermission(permissions.map(\.rawValue).sorted().joined(separator: "\n"))
        return (allowed ? permissions : [], nil)
    }
    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionToAccess urls: Set<URL>,
                                in tab: (any WKWebExtensionTab)?, for context: WKWebExtensionContext) async -> (Set<URL>, Date?) {
        let allowed = await askPermission(Set(urls.map { $0.host ?? $0.scheme ?? "" }).sorted().joined(separator: "\n"))
        return (allowed ? urls : [], nil)
    }
    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionMatchPatterns patterns: Set<WKWebExtension.MatchPattern>,
                                in tab: (any WKWebExtensionTab)?, for context: WKWebExtensionContext) async -> (Set<WKWebExtension.MatchPattern>, Date?) {
        let allowed = await askPermission(patterns.map(\.string).sorted().joined(separator: "\n"))
        return (allowed ? patterns : [], nil)
    }
    private func askPermission(_ detail: String) async -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Allow additional access for 1Password?")
        alert.informativeText = detail
        alert.addButton(withTitle: String(localized: "Allow"))
        alert.addButton(withTitle: String(localized: "Don’t Allow"))
        if let window = tabs.first(where: \.isMain)?.view?.window { return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn }
        return false
    }

    private func openTab(_ url: URL, active: Bool, opener: WKWebView? = nil) throws -> ExtensionTab {
        guard canLoad(url) else { throw ExtensionSupportError.message(String(localized: "This extension URL is not supported.")) }
        let configuration = controller.extensionContext(for: url)?.webViewConfiguration ?? WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore
        configuration.webExtensionController = controller
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760), configuration: configuration)
        let tab = showAuxiliaryView(view, active: active, extensionPage: controller.extensionContext(for: url) != nil,
                                    opener: opener, initialURL: url)
        view.load(URLRequest(url: url))
        return tab
    }

    @discardableResult
    private func showAuxiliaryView(_ view: WKWebView, active: Bool, extensionPage: Bool,
                                   opener: WKWebView? = nil, initialURL: URL? = nil) -> ExtensionTab {
        view.navigationDelegate = self; view.uiDelegate = self
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = String(localized: "1Password — Gmail Desktop")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = view
        window.center()
        auxiliaryWindows.append(window)
        let tab = register(view, extensionPage: extensionPage, opener: opener, initialURL: initialURL)
        if active { window.makeKeyAndOrderFront(nil) } else { window.orderBack(nil) }
        return tab
    }

    fileprivate func navigate(_ url: URL, in tab: ExtensionTab) throws {
        guard canLoad(url), let previous = tab.view else { throw ExtensionSupportError.message(String(localized: "This extension URL is not supported.")) }
        let extensionPage = controller.extensionContext(for: url) != nil
        if tab.isMain, extensionPage {
            // Keep Gmail's native view in its SwiftUI container; show extension
            // pages in their own window rather than changing its configuration.
            _ = try openTab(url, active: true)
            return
        }
        if extensionPage != tab.isExtensionPage, let window = previous.window {
            let configuration = controller.extensionContext(for: url)?.webViewConfiguration ?? WKWebViewConfiguration()
            configuration.websiteDataStore = websiteDataStore
            configuration.webExtensionController = controller
            let replacement = WKWebView(frame: previous.frame, configuration: configuration)
            replacement.navigationDelegate = self; replacement.uiDelegate = self
            previous.stopLoading(); previous.navigationDelegate = nil; previous.uiDelegate = nil
            tab.replaceView(replacement)
            tab.isExtensionPage = extensionPage
            window.contentView = replacement
        }
        tab.view?.load(URLRequest(url: url))
    }

    private func canLoad(_ url: URL) -> Bool {
        controller.extensionContext(for: url) != nil || (url.scheme == "https" && url.user == nil && url.password == nil) || url.absoluteString == "about:blank"
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if canLoad(url) {
            let extensionPage = controller.extensionContext(for: url) != nil
            let tab = tabs.first { $0.view === webView }
            if action.targetFrame?.isMainFrame != false,
               extensionPage != (tab?.isExtensionPage ?? true) {
                decisionHandler(.cancel)
                do {
                    if let tab { try navigate(url, in: tab) }
                    else { _ = try openTab(url, active: true) }
                } catch { errorMessage = error.localizedDescription }
            } else { decisionHandler(.allow) }
        }
        else {
            if NavigationPolicy.canOpenExternally(url), action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard navigationAction.request.url.map(canLoad) ?? true else { return nil }
        if let url = navigationAction.request.url, controller.extensionContext(for: url) == nil {
            do { _ = try openTab(url, active: true, opener: navigationAction.sourceFrame.isMainFrame ? webView : nil) }
            catch { errorMessage = error.localizedDescription }
            return nil
        }
        let view = WKWebView(frame: .zero, configuration: configuration)
        showAuxiliaryView(view, active: true, extensionPage: true,
                          opener: navigationAction.sourceFrame.isMainFrame ? webView : nil,
                          initialURL: navigationAction.request.url)
        return view
    }
    func webViewDidClose(_ webView: WKWebView) { auxiliaryWindows.first { $0.contentView === webView }?.close() }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let view = window.contentView as? WKWebView { unregister(view); view.stopLoading(); view.uiDelegate = nil; view.navigationDelegate = nil }
        auxiliaryWindows.removeAll { $0 === window }
    }
}

@MainActor final class ExtensionTab: NSObject, WKWebExtensionTab {
    weak var view: WKWebView?
    weak var host: SafariExtensionHost?
    let isMain: Bool
    var isExtensionPage = false
    weak var opener: ExtensionTab?
    var initialURL: URL?
    let extensionWindow = ExtensionWindow()
    private var observations: [NSKeyValueObservation] = []
    init(view: WKWebView, host: SafariExtensionHost, isMain: Bool) {
        self.view = view; self.host = host; self.isMain = isMain
        super.init()
        extensionWindow.tab = self
        observe(view)
    }
    func replaceView(_ view: WKWebView) {
        observations.removeAll()
        self.view = view
        observe(view)
    }
    private func observe(_ view: WKWebView) {
        let urlObservation = view.observe(\.url, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.changed(.URL) }
        }
        let titleObservation = view.observe(\.title, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.changed(.title) }
        }
        let loadingObservation = view.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.changed(.loading) }
        }
        observations = [urlObservation, titleObservation, loadingObservation]
    }
    private func changed(_ property: WKWebExtension.TabChangedProperties) { host?.controller.didChangeTabProperties(property, for: self) }
    func invalidate() { observations.removeAll() }
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { extensionWindow }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { view }
    func parentTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { opener }
    func url(for context: WKWebExtensionContext) -> URL? { view?.url ?? initialURL }
    func pendingURL(for context: WKWebExtensionContext) -> URL? { view?.url == nil ? initialURL : nil }
    func isSelected(for context: WKWebExtensionContext) -> Bool { true }
    func loadURL(_ url: URL, for context: WKWebExtensionContext) async throws { try host?.navigate(url, in: self) }
    func activate(for context: WKWebExtensionContext) async throws {
        host?.activateAccount?()
        view?.window?.makeKeyAndOrderFront(nil)
        if let view { view.window?.makeFirstResponder(view) }
        host?.controller.didActivateTab(self)
    }
    func close(for context: WKWebExtensionContext) async throws {
        // Extension-created tabs can close themselves; a Gmail account cannot
        // be deleted or signed out through the tabs API.
        if !isMain { view?.window?.close() }
    }
}

@MainActor final class ExtensionWindow: NSObject, WKWebExtensionWindow {
    weak var tab: ExtensionTab?
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { tab.map { [$0] } ?? [] }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { tab }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { tab?.isMain == true ? .normal : .popup }
    func frame(for context: WKWebExtensionContext) -> CGRect { tab?.view?.window?.frame ?? .zero }
    func screenFrame(for context: WKWebExtensionContext) -> CGRect { tab?.view?.window?.screen?.frame ?? .zero }
    func focus(for context: WKWebExtensionContext) async throws { try await tab?.activate(for: context) }
    func close(for context: WKWebExtensionContext) async throws { try await tab?.close(for: context) }
}
