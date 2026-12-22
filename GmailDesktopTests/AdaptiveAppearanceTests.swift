import AppKit
import WebKit
import XCTest
@testable import GmailDesktop

@MainActor final class AdaptiveAppearanceTests: XCTestCase {
    func testPrivateSwitchIsAvailableOnTargetOS() throws {
        #if ADAPTIVE_MODE_1
        XCTAssertTrue(GDAdaptiveAppearance.isAvailable())
        let preferences = WKPreferences()
        XCTAssertTrue(GDAdaptiveAppearance.apply(to: preferences, enabled: true))
        XCTAssertTrue(GDAdaptiveAppearance.apply(to: preferences, enabled: false))
        #else
        XCTAssertFalse(GDAdaptiveAppearance.isAvailable())
        #endif
    }
}

