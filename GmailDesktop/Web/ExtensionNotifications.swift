import UserNotifications
import WebKit

/// Basic notification APIs omitted by WebKit, backed by the app's existing
/// notification permission. Never requests OS permission automatically.
@MainActor final class ExtensionNotifications: NSObject, WKScriptMessageHandlerWithReply {
    var allowedOrigin: URL?
    var hasManifestPermission = false
    var deliveryEnabled: () -> Bool = { false }
    private let profileID: UUID
    private var views: [WeakView] = []
    private var options: [String: [String: Any]] = [:]
    private var generation = 0
    private let center = UNUserNotificationCenter.current()

    init(profileID: UUID) { self.profileID = profileID }

    func configure(_ configuration: WKWebViewConfiguration) {
        guard let url = Bundle.main.url(forResource: "ExtensionNotifications", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return }
        configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "extensionNotifications")
        configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
                                                                       forMainFrameOnly: false, in: .page))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard hasManifestPermission, let origin = allowedOrigin, message.frameInfo.securityOrigin.protocol == origin.scheme,
              message.frameInfo.securityOrigin.host == origin.host,
              let data = message.body as? [String: Any], let operation = data["operation"] as? String else {
            replyHandler(nil, "Notification access denied for this page."); return
        }
        if let view = message.webView, !views.contains(where: { $0.value === view }) { views.append(WeakView(view)) }
        let started = generation
        Task {
            do {
                let result = try await perform(operation, data: data, generation: started)
                replyHandler(result, nil)
            } catch { replyHandler(nil, error.localizedDescription) }
        }
    }

    private func perform(_ operation: String, data: [String: Any], generation started: Int) async throws -> Any {
        guard allowedOrigin != nil, started == generation else { throw ExtensionSupportError.message("The extension is disabled.") }
        switch operation {
        case "register": return true
        case "permission":
            let settings = await center.notificationSettings()
            return deliveryEnabled() && [.authorized, .provisional].contains(settings.authorizationStatus) ? "granted" : "denied"
        case "getAll":
            let delivered = await center.deliveredNotifications()
            let pending = await center.pendingNotificationRequests()
            var result: [String: Bool] = [:]
            for id in delivered.map({ $0.request.identifier }) + pending.map(\.identifier) where id.hasPrefix(prefix) {
                result[String(id.dropFirst(prefix.count))] = true
            }
            return result
        case "clear":
            let id = try notificationID(data)
            let existed = options.removeValue(forKey: id) != nil
            remove(id)
            if existed { emit("closed", args: [id, false]) }
            return existed
        case "create", "update":
            let id = operation == "create" && (data["id"] as? String ?? "").isEmpty ? UUID().uuidString : try notificationID(data)
            guard let supplied = data["options"] as? [String: Any] else { throw ExtensionSupportError.message("Invalid notification options.") }
            if operation == "update", options[id] == nil { return false }
            var merged = operation == "update" ? options[id] ?? [:] : [:]
            merged.merge(supplied) { _, new in new }
            guard merged["type"] as? String == "basic", let title = merged["title"] as? String,
                  let body = merged["message"] as? String else {
                throw ExtensionSupportError.message("This host supports basic extension notifications with a title and message.")
            }
            let settings = await center.notificationSettings()
            guard started == generation, allowedOrigin != nil, deliveryEnabled(),
                  [.authorized, .provisional].contains(settings.authorizationStatus) else {
                throw ExtensionSupportError.message("Enable notifications in Gmail Desktop and macOS to show extension notifications.")
            }
            let content = UNMutableNotificationContent()
            content.title = String(title.prefix(250)); content.body = String(body.prefix(1000))
            content.userInfo = ["extensionProfileID": profileID.uuidString, "extensionNotificationID": id]
            let buttons = Array(((merged["buttons"] as? [[String: Any]]) ?? []).prefix(2))
            let categoryID = prefix + id
            let actions = buttons.enumerated().map { index, button in
                UNNotificationAction(identifier: "extension-button-\(index)", title: String((button["title"] as? String ?? "").prefix(80)))
            }
            var categories = await center.notificationCategories()
            categories = Set(categories.filter { $0.identifier != categoryID })
            categories.insert(UNNotificationCategory(identifier: categoryID, actions: actions, intentIdentifiers: [], options: [.customDismissAction]))
            center.setNotificationCategories(categories)
            content.categoryIdentifier = categoryID
            guard started == generation, allowedOrigin != nil else { throw ExtensionSupportError.message("The extension is disabled.") }
            try await center.add(UNNotificationRequest(identifier: prefix + id, content: content, trigger: nil))
            guard started == generation else { remove(id); throw ExtensionSupportError.message("The extension is disabled.") }
            options[id] = merged
            return operation == "create" ? id as Any : true as Any
        default: throw ExtensionSupportError.message("Unsupported notification operation.")
        }
    }

    func received(id: String, action: String) {
        if action == UNNotificationDefaultActionIdentifier { emit("clicked", args: [id]) }
        else if action == UNNotificationDismissActionIdentifier { options[id] = nil; emit("closed", args: [id, true]) }
        else if action.hasPrefix("extension-button-"),
                let index = Int(action.dropFirst("extension-button-".count)) { emit("buttonClicked", args: [id, index]) }
    }

    func stop() {
        allowedOrigin = nil; hasManifestPermission = false; generation += 1
        for id in options.keys { remove(id) }
        options.removeAll(); views.removeAll()
    }
    private var prefix: String { "extension:" + profileID.uuidString + ":" }
    private func notificationID(_ data: [String: Any]) throws -> String {
        guard let id = data["id"] as? String, !id.isEmpty, id.utf8.count <= 256 else { throw ExtensionSupportError.message("Invalid notification identifier.") }
        return id
    }
    private func remove(_ id: String) {
        center.removeDeliveredNotifications(withIdentifiers: [prefix + id]); center.removePendingNotificationRequests(withIdentifiers: [prefix + id])
    }
    private func emit(_ name: String, args: [Any]) {
        guard allowedOrigin != nil else { return }
        views.removeAll { $0.value == nil }
        for view in views.compactMap(\.value) {
            view.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('gmailDesktopExtensionNotification', {detail:{name,args}})); return true;",
                                     arguments: ["name": name, "args": args], in: nil, in: .page, completionHandler: { _ in })
        }
    }
    private final class WeakView {
        weak var value: WKWebView?
        init(_ value: WKWebView) { self.value = value }
    }
}
