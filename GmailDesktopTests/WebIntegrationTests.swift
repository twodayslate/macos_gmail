import AppKit
import WebKit
import XCTest
@testable import GmailDesktop

@MainActor final class WebIntegrationTests: XCTestCase {
    func testDemoInboxBridgeNavigationAndCompose() async throws {
        let model = AppModel()
        XCTAssertTrue(model.isDemo, "Tests must never open a real mailbox")
        let account = MailAccount(name: "Integration Test")
        let session = MailSession(account: account, model: model, demo: true)
        defer { session.stop() }
        try await waitUntil { session.unreadCount == 3 }
        session.go(to: .sent)
        try await waitUntil {
            (try? await session.webView.evaluateJavaScript("location.hash")) as? String == "#sent"
        }
        session.compose()
        try await waitUntil {
            (try? await session.webView.evaluateJavaScript("document.querySelector('.draft').classList.contains('visible')")) as? Bool == true
        }
        session.focusSearch()
        try await waitUntil {
            (try? await session.webView.evaluateJavaScript("document.activeElement.name")) as? String == "q"
        }
    }

    func testIncomingMailtoUsesPreferredAccount() throws {
        let model = AppModel()
        XCTAssertTrue(model.isDemo)
        let previousDefault = model.settings.defaultAccountID
        defer {
            model.settings.defaultAccountID = previousDefault
            for session in model.sessions.values { session.stop() }
        }
        model.start()
        let first = model.selectedAccountID
        model.addAccount(name: "Second test account")
        let second = model.selectedAccountID
        XCTAssertNotEqual(first, second)
        model.settings.defaultAccountID = first.uuidString
        model.open([try XCTUnwrap(URL(string: "mailto:sample@example.invalid?subject=Routing%20test"))])
        XCTAssertEqual(model.selectedAccountID, first)
        model.settings.defaultAccountID = ""
        model.selectAccount(second)
        model.open([try XCTUnwrap(URL(string: "mailto:sample@example.invalid"))])
        XCTAssertEqual(model.selectedAccountID, second)
    }

    func testWebKitDownloadCompletesWithExpectedBytes() async throws {
        let manager = DownloadManager()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("attachment.txt")
        manager.destinationChooser = { _ in destination }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        let download = await view.startDownload(using: URLRequest(url: URL(string: "data:text/plain;charset=utf-8,Gmail%20Desktop%20download%20test")!))
        manager.attach(download)
        try await waitUntil { manager.items.first?.isFinished == true }
        XCTAssertEqual(manager.items.first?.fraction, 1)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "Gmail Desktop download test")
    }

    func testAdaptiveDarkActuallyChangesLightPageRendering() async throws {
        #if ADAPTIVE_MODE_1
        let previous = NSApp.appearance
        NSApp.appearance = NSAppearance(named: .darkAqua)
        defer { NSApp.appearance = previous }
        let plain = try await renderedBrightness(adaptive: false)
        let adaptive = try await renderedBrightness(adaptive: true)
        XCTAssertGreaterThan(plain, 0.9, "The fixture must be a light-only page")
        XCTAssertLessThan(adaptive, 0.4, "The private WebKit setting must visibly darken the page")
        #endif
    }

    private func renderedBrightness(adaptive: Bool) async throws -> CGFloat {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        XCTAssertTrue(GDAdaptiveAppearance.apply(to: config.preferences, enabled: adaptive))
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 120), configuration: config)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        defer { view.stopLoading(); window.close() }
        view.loadHTMLString("<html><body style='margin:0;background:white;color:black'>Adaptive rendering test</body></html>", baseURL: nil)
        try await waitUntil { !view.isLoading && view.url != nil }
        // Wait for a rendered frame after the load event, not just DOM availability.
        try await Task.sleep(for: .milliseconds(300))
        let snapshot = WKSnapshotConfiguration()
        snapshot.rect = NSRect(x: 100, y: 60, width: 20, height: 20)
        let image = try await view.takeSnapshot(configuration: snapshot)
        let data = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: data))
        let color = try XCTUnwrap(bitmap.colorAt(x: 10, y: 10)?.usingColorSpace(.deviceRGB))
        return (color.redComponent + color.greenComponent + color.blueComponent) / 3
    }

    private func waitUntil(_ condition: @MainActor () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out waiting for WebKit")
        throw CocoaError(.executableRuntimeMismatch)
    }
}
