import AppKit
import Observation
import UserNotifications

@MainActor @Observable
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    var permission = "default"
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private var fallbackTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var observedAccounts: Set<UUID> = []

    func start() {
        UNUserNotificationCenter.current().delegate = self
        Task { await refreshPermission() }
    }
    func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: permission = "granted"
        case .denied: permission = "denied"
        default: permission = "default"
        }
        if let model {
            for session in model.sessions.values { session.updateNotificationPermission(permission) }
        }
    }
    func requestPermission() async -> String {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            model?.settings.notificationsEnabled = allowed
            await refreshPermission()
        } catch { model?.presentError(error.localizedDescription) }
        return permission
    }
    func unreadChanged(accountID: UUID, previous: Int, count: Int) {
        // The initial count after signing in must not notify for the entire old inbox.
        guard observedAccounts.insert(accountID).inserted == false, count > previous else { return }
        fallbackTasks[accountID]?.cancel()
        fallbackTasks[accountID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.show(accountID: accountID, title: String(localized: "New mail"),
                      body: String(localized: "Your inbox has \(count) unread messages."), tag: "unread-change")
        }
    }
    func show(accountID: UUID, title: String, body: String, tag: String) {
        fallbackTasks[accountID]?.cancel()
        guard let model, model.settings.notificationsEnabled, permission == "granted", !model.isDemo else { return }
        guard !NSApp.isActive || model.settings.notifyWhileActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = model.accounts.first(where: { $0.id == accountID })?.name ?? "Gmail"
        content.body = body
        content.sound = model.settings.notificationSound ? .default : nil
        content.userInfo = ["accountID": accountID.uuidString]
        let request = UNNotificationRequest(identifier: identifier(accountID: accountID, tag: tag), content: content, trigger: nil)
        Task {
            do { try await UNUserNotificationCenter.current().add(request) }
            catch { model.presentError(error.localizedDescription) }
        }
    }
    func close(accountID: UUID, tag: String) {
        let id = identifier(accountID: accountID, tag: tag)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
    private func identifier(accountID: UUID, tag: String) -> String { accountID.uuidString + ":" + tag }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let accountID = (response.notification.request.content.userInfo["accountID"] as? String).flatMap(UUID.init(uuidString:))
        let extensionID = (response.notification.request.content.userInfo["extensionProfileID"] as? String).flatMap(UUID.init(uuidString:))
        let extensionNotificationID = response.notification.request.content.userInfo["extensionNotificationID"] as? String
        let actionIdentifier = response.actionIdentifier
        Task { @MainActor [weak self] in
            if let extensionID, let extensionNotificationID {
                self?.model?.sessions[extensionID]?.extensionHost.extensionNotifications.received(id: extensionNotificationID, action: actionIdentifier)
                return
            }
            if let accountID { self?.model?.selectAccount(accountID) }
            self?.model?.showMainWindow()
            self?.model?.activeSession?.go(to: .inbox)
        }
        completionHandler()
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor [weak self] in
            completionHandler(self?.model?.settings.notifyWhileActive == true ? [.banner, .sound] : [])
        }
    }
}
