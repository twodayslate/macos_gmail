import Foundation
import Observation

nonisolated enum AppearanceMode: String, CaseIterable, Identifiable, Codable {
    case system, light, dark, adaptive
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self {
        case .system: "Follow System"
        case .light: "Light"
        case .dark: "Dark"
        case .adaptive: "Adaptive Dark"
        }
    }
}

@MainActor @Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var didChange: (() -> Void)?
    var appearance: AppearanceMode { didSet { save() } }
    var showMenuBar: Bool { didSet { if !showMenuBar && !showDock { showDock = true }; save() } }
    var showDock: Bool { didSet { if !showDock && !showMenuBar { showMenuBar = true }; save() } }
    var badgeDock: Bool { didSet { save() } }
    var notificationsEnabled: Bool { didSet { save() } }
    var notificationSound: Bool { didSet { save() } }
    var notifyWhileActive: Bool { didSet { save() } }
    var zoom: Double { didSet { save() } }
    var revealDownloads: Bool { didSet { save() } }
    var saveToPreferredFolder: Bool { didSet { save() } }
    var defaultAccountID: String { didSet { save() } }
    var openLinksInBrowser: Bool { didSet { save() } }
    var folderBookmark: Data? { didSet { save() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "adaptive") ?? .adaptive
        showMenuBar = defaults.object(forKey: "showMenuBar") as? Bool ?? true
        showDock = defaults.object(forKey: "showDock") as? Bool ?? true
        badgeDock = defaults.object(forKey: "badgeDock") as? Bool ?? true
        notificationsEnabled = defaults.bool(forKey: "notificationsEnabled")
        notificationSound = defaults.object(forKey: "notificationSound") as? Bool ?? true
        notifyWhileActive = defaults.bool(forKey: "notifyWhileActive")
        zoom = min(2, max(0.5, defaults.object(forKey: "zoom") as? Double ?? 1))
        revealDownloads = defaults.bool(forKey: "revealDownloads")
        saveToPreferredFolder = defaults.bool(forKey: "saveToPreferredFolder")
        defaultAccountID = defaults.string(forKey: "defaultAccountID") ?? ""
        openLinksInBrowser = defaults.object(forKey: "openLinksInBrowser") as? Bool ?? true
        folderBookmark = defaults.data(forKey: "folderBookmark")
        if !showDock && !showMenuBar { showMenuBar = true }
    }

    private func save() {
        defaults.set(appearance.rawValue, forKey: "appearance")
        for (key, value) in ["showMenuBar": showMenuBar, "showDock": showDock, "badgeDock": badgeDock,
                             "notificationsEnabled": notificationsEnabled, "notificationSound": notificationSound,
                             "notifyWhileActive": notifyWhileActive, "revealDownloads": revealDownloads,
                             "saveToPreferredFolder": saveToPreferredFolder, "openLinksInBrowser": openLinksInBrowser] {
            defaults.set(value, forKey: key)
        }
        defaults.set(zoom, forKey: "zoom")
        defaults.set(defaultAccountID, forKey: "defaultAccountID")
        defaults.set(folderBookmark, forKey: "folderBookmark")
        didChange?()
    }
}

nonisolated struct MailAccount: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    init(id: UUID = UUID(), name: String) { self.id = id; self.name = name }
}

