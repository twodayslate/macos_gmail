import AppKit
import Observation
import WebKit

@MainActor @Observable
final class MailSession: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let accountID: UUID
    let webView: WKWebView
    let extensionHost: SafariExtensionHost
    var title = "Gmail"
    var isLoading = false
    var progress = 0.0
    var canGoBack = false
    var canGoForward = false
    var errorMessage: String?
    var unreadCount = 0
    var currentURL: URL?
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var popupWindows: [NSWindow] = []
    @ObservationIgnored private let isDemo: Bool

    init(account: MailAccount, model: AppModel, demo: Bool) {
        accountID = account.id
        self.model = model
        isDemo = demo
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = demo ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: account.id)
        extensionHost = SafariExtensionHost(profileID: account.id, websiteDataStore: configuration.websiteDataStore, persistent: !demo)
        configuration.webExtensionController = extensionHost.controller
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.applicationNameForUserAgent = "GmailDesktop/1.0"
        GDAdaptiveAppearance.apply(to: configuration.preferences, enabled: model.settings.appearance == .adaptive)
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        extensionHost.activateAccount = { [weak model] in model?.selectAccount(account.id) }
        extensionHost.extensionNotifications.deliveryEnabled = { [weak model] in model?.settings.notificationsEnabled == true && model?.isDemo == false }
        extensionHost.register(webView, main: true)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.pageZoom = model.settings.zoom
        webView.setAccessibilityIdentifier("gmailWebView")

        let relay = InboxRelay(session: self)
        configuration.userContentController.add(relay, contentWorld: .defaultClient, name: "inboxObserver")
        if let script = Self.script(named: "InboxObserver") {
            configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                                            forMainFrameOnly: true, in: .defaultClient))
        }
        let notificationRelay = NotificationRelay(session: self)
        configuration.userContentController.addScriptMessageHandler(notificationRelay, contentWorld: .page, name: "desktopNotification")
        if let script = Self.script(named: "Notifications") {
            let permission = model.notifications.permission
            configuration.userContentController.addUserScript(WKUserScript(source: script.replacingOccurrences(of: "__NOTIFICATION_PERMISSION__", with: permission),
                                                                            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.currentURL = self?.webView.url }
            },
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.title = self?.webView.title ?? "Gmail" }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.isLoading = self?.webView.isLoading ?? false }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.progress = self?.webView.estimatedProgress ?? 0 }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.canGoBack = self?.webView.canGoBack ?? false }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.canGoForward = self?.webView.canGoForward ?? false }
            }
        ]
        if demo, let url = Bundle.main.url(forResource: "Demo", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: Mailbox.inbox.url))
        }
    }

    func applyAppearance() {
        guard let settings = model?.settings else { return }
        GDAdaptiveAppearance.apply(to: webView.configuration.preferences, enabled: settings.appearance == .adaptive)
        webView.pageZoom = settings.zoom
        for window in popupWindows {
            for case let popup as WKWebView in window.contentView?.subviews ?? [] {
                GDAdaptiveAppearance.apply(to: popup.configuration.preferences, enabled: settings.appearance == .adaptive)
                popup.pageZoom = settings.zoom
            }
        }
    }

    var isShowingGoogleSignIn: Bool { LoginSupport.isGoogleSignIn(currentURL) }

    var signInWebView: WKWebView? {
        if let window = popupWindows.first(where: \.isKeyWindow),
           let popup = window.contentView?.subviews.compactMap({ $0 as? WKWebView }).first,
           LoginSupport.isGoogleSignIn(popup.url) { return popup }
        return LoginSupport.isGoogleSignIn(webView.url) ? webView : nil
    }

    func go(to mailbox: Mailbox) {
        if isDemo {
            webView.evaluateJavaScript("location.hash = '\(mailbox.fragment)'")
        } else { load(mailbox.url) }
    }
    func load(_ url: URL) { errorMessage = nil; webView.load(URLRequest(url: url)) }
    func reload() { errorMessage = nil; webView.reload() }
    func compose(_ address: MailAddress = MailAddress()) {
        if isDemo { runDOMCommand("document.querySelector('[data-compose]')?.click();") }
        else { load(address.composeURL) }
    }
    func focusSearch() {
        runDOMCommand("const field = document.querySelector('input[name=q], input[aria-label=\"Search mail\"]'); field?.focus(); field?.select();")
    }
    func printPage() { webView.printOperation(with: NSPrintInfo.shared).run() }
    func find(_ query: String, backwards: Bool = false) {
        guard !query.isEmpty else { return }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.caseSensitive = false
        configuration.wraps = true
        webView.find(query, configuration: configuration) { _ in }
    }
    private func runDOMCommand(_ script: String) {
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient, completionHandler: { _ in })
    }
    private static func script(named name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.shouldPerformDownload { decisionHandler(.download); return }
        if url.scheme?.lowercased() == "mailto" {
            if let address = MailAddress(url: url) { model?.compose(address, accountID: accountID) }
            decisionHandler(.cancel); return
        }
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        if isDemo && url.isFileURL { decisionHandler(.allow); return }
        if !mainFrame { decisionHandler(.allow); return }
        if NavigationPolicy.isGoogleWorkspace(url) { decisionHandler(.allow); return }
        // Let authenticated Gmail attachment redirects stay in WebKit until the response
        // becomes a download, even when Google's download host changes.
        let host = url.host?.lowercased() ?? ""
        if url.scheme == "https" && (host == "googleusercontent.com" || host.hasSuffix(".googleusercontent.com")) {
            decisionHandler(.allow); return
        }
        if NavigationPolicy.canOpenExternally(url) {
            if model?.settings.openLinksInBrowser == false && action.navigationType == .linkActivated {
                decisionHandler(.allow)
            } else {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            }
        } else if url.absoluteString == "about:blank" || url.scheme == "blob" {
            decisionHandler(.allow)
        } else { decisionHandler(.cancel) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        decisionHandler(!response.canShowMIMEType || disposition.lowercased().hasPrefix("attachment") ? .download : .allow)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        model?.downloads.attach(download)
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        model?.downloads.attach(download)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { errorMessage = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showNavigationError(error, in: webView)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showNavigationError(error, in: webView)
    }
    private func showNavigationError(_ error: Error, in view: WKWebView) {
        let error = error as NSError
        guard view === webView, error.code != NSURLErrorCancelled, error.code != 102 else { return }
        errorMessage = error.localizedDescription
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === self.webView { errorMessage = String(localized: "Gmail stopped responding. Reload to reconnect.") }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, !NavigationPolicy.isGoogleWorkspace(url), NavigationPolicy.canOpenExternally(url) {
            NSWorkspace.shared.open(url)
            return nil
        }
        GDAdaptiveAppearance.apply(to: configuration.preferences, enabled: model?.settings.appearance == .adaptive)
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.navigationDelegate = self
        popup.uiDelegate = self
        popup.pageZoom = model?.settings.zoom ?? 1
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = String(localized: "Gmail")
        window.isReleasedWhenClosed = false
        window.delegate = self
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 720))
        popup.frame = container.bounds
        popup.autoresizingMask = [.width, .height]
        container.addSubview(popup)
        window.contentView = container
        window.center()
        window.makeKeyAndOrderFront(nil)
        popupWindows.append(window)
        extensionHost.register(popup, opener: action.sourceFrame.isMainFrame ? webView : nil, initialURL: action.request.url)
        return popup
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let view = window.contentView?.subviews.compactMap({ $0 as? WKWebView }).first { extensionHost.unregister(view) }
        popupWindows.removeAll { $0 === window }
    }
    func webViewDidClose(_ webView: WKWebView) {
        popupWindows.first(where: { $0.contentView?.subviews.contains(webView) == true })?.close()
        popupWindows.removeAll { !$0.isVisible }
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
        let alert = NSAlert(); alert.messageText = String(localized: "Gmail"); alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK")); alert.runModal(); completionHandler()
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = String(localized: "Gmail"); alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK")); alert.addButton(withTitle: String(localized: "Cancel"))
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
        let alert = NSAlert(); alert.messageText = prompt
        let field = NSTextField(string: defaultText ?? ""); field.frame.size = NSSize(width: 320, height: 24)
        alert.accessoryView = field; alert.addButton(withTitle: String(localized: "OK")); alert.addButton(withTitle: String(localized: "Cancel"))
        completionHandler(alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil)
    }
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void) {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories; panel.canChooseFiles = true
        panel.begin { response in completionHandler(response == .OK ? panel.urls : nil) }
    }
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        let allowed = origin.protocol == "https" && ["mail.google.com", "meet.google.com", "chat.google.com"].contains(origin.host)
        decisionHandler(allowed ? .prompt : .deny)
    }

    func updateNotificationPermission(_ permission: String) {
        guard ["default", "denied", "granted"].contains(permission), webView.url.map(NavigationPolicy.isMail) == true else { return }
        webView.evaluateJavaScript("window.dispatchEvent(new CustomEvent('gmailDesktopNotificationPermission', {detail: '\(permission)'}));")
    }

    func stop() {
        extensionHost.stop()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        let windows = popupWindows
        for window in windows { window.close() }
        popupWindows.removeAll()
        observations.removeAll()
    }

    func acceptsBridge(_ message: WKScriptMessage) -> Bool {
        message.frameInfo.isMainFrame && ((message.frameInfo.request.url.map(NavigationPolicy.isMail) ?? false) ||
                                         (isDemo && message.frameInfo.request.url?.isFileURL == true))
    }
    func updateUnread(_ count: Int) {
        guard (0...999_999_999).contains(count) else { return }
        let previous = unreadCount
        unreadCount = count
        model?.unreadChanged(accountID: accountID, previous: previous, count: count)
    }
}

@MainActor private final class InboxRelay: NSObject, WKScriptMessageHandler {
    weak var session: MailSession?
    init(session: MailSession) { self.session = session }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let session, session.acceptsBridge(message), let data = message.body as? [String: Any],
              let count = data["count"] as? Int else { return }
        session.updateUnread(count)
    }
}

@MainActor private final class NotificationRelay: NSObject, WKScriptMessageHandlerWithReply {
    weak var session: MailSession?
    init(session: MailSession) { self.session = session }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let session, session.acceptsBridge(message), let data = message.body as? [String: Any],
              let kind = data["kind"] as? String, let model = session.model else { replyHandler(nil, "Unsupported origin"); return }
        switch kind {
        case "status":
            Task { await model.notifications.refreshPermission(); replyHandler(model.notifications.permission, nil) }
        case "permission":
            Task { let result = await model.notifications.requestPermission(); replyHandler(result, nil) }
        case "show":
            model.notifications.show(accountID: session.accountID, title: String((data["title"] as? String ?? "Gmail").prefix(250)),
                                     body: String((data["body"] as? String ?? "").prefix(1000)), tag: String((data["tag"] as? String ?? UUID().uuidString).prefix(128)))
            replyHandler(true, nil)
        case "close":
            model.notifications.close(accountID: session.accountID, tag: String((data["tag"] as? String ?? "").prefix(128)))
            replyHandler(true, nil)
        default: replyHandler(nil, "Unsupported message")
        }
    }
}
