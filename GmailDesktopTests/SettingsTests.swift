import XCTest
@testable import GmailDesktop

@MainActor final class SettingsTests: XCTestCase {
    func testSettingsPersistWithoutAccountCredentials() throws {
        let suite = "GmailDesktopTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.appearance, .adaptive)
        settings.appearance = .dark
        settings.zoom = 1.3
        settings.notificationSound = false
        let restored = AppSettings(defaults: defaults)
        XCTAssertEqual(restored.appearance, .dark)
        XCTAssertEqual(restored.zoom, 1.3)
        XCTAssertFalse(restored.notificationSound)
    }
    func testCannotHideBothDockAndMenuBar() throws {
        let suite = "GmailDesktopTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.showDock = false
        XCTAssertTrue(settings.showMenuBar)
        settings.showMenuBar = false
        XCTAssertTrue(settings.showDock)
    }
    func testAccountsRoundTripWithStableProfileIdentifiers() throws {
        let account = MailAccount(name: "Work")
        let restored = try JSONDecoder().decode(MailAccount.self, from: JSONEncoder().encode(account))
        XCTAssertEqual(restored, account)
    }
}

