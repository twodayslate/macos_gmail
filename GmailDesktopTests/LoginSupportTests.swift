import WebKit
import XCTest
@testable import GmailDesktop

@MainActor final class LoginSupportTests: XCTestCase {
    func testOnlyGoogleSignInOriginGetsFocusAssistance() {
        XCTAssertTrue(LoginSupport.isGoogleSignIn(URL(string: "https://accounts.google.com/v3/signin/identifier")))
        XCTAssertTrue(LoginSupport.isGoogleSignIn(URL(string: "https://accounts.google.com:443/signin")))
        for value in ["https://accounts.google.com.evil.example/signin", "https://mail.google.com/",
                      "http://accounts.google.com/", "https://accounts.google.com:8443/", "file:///login.html",
                      "https://someone@accounts.google.com/"] {
            XCTAssertFalse(LoginSupport.isGoogleSignIn(URL(string: value)))
        }
        XCTAssertFalse(LoginSupport.isGoogleSignIn(nil))
    }

    func testFocusesVisibleCurrentPasswordWithoutSubmitting() async throws {
        let view = try await fixture("""
        <form onsubmit="window.didSubmit=true;return false">
        <input id="hidden" type="password" style="display:none">
        <input id="disabled" type="password" disabled>
        <input id="readonly" type="password" readonly>
        <input id="new" type="password" autocomplete="new-password">
        <input id="email" type="email" autocomplete="username">
        <input id="current" type="password" autocomplete="current-password">
        <button>Sign in</button></form><script>window.didSubmit=false</script>
        """)
        let focused = await LoginSupport.focusSignInField(in: view)
        XCTAssertTrue(focused)
        let identifier = try await view.evaluateJavaScript("document.activeElement.id") as? String
        let submitted = try await view.evaluateJavaScript("window.didSubmit") as? Bool
        XCTAssertEqual(identifier, "current")
        XCTAssertEqual(submitted, false)
    }

    func testPreservesFocusedVerificationField() async throws {
        let view = try await fixture("""
        <input id="email" type="email" autocomplete="username">
        <input id="password" type="password" autocomplete="current-password">
        <input id="otp" autocomplete="one-time-code">
        """)
        _ = try await view.evaluateJavaScript("document.querySelector('#otp').focus()")
        let focused = await LoginSupport.focusSignInField(in: view)
        XCTAssertTrue(focused)
        let identifier = try await view.evaluateJavaScript("document.activeElement.id") as? String
        XCTAssertEqual(identifier, "otp")
    }

    func testDoesNotMoveFocusOnUnrelatedWebsite() async throws {
        let view = try await fixture("<input id='email' type='email'>", baseURL: URL(string: "https://example.invalid/")!)
        let focused = await LoginSupport.focusSignInField(in: view)
        XCTAssertFalse(focused)
        let identifier = try await view.evaluateJavaScript("document.activeElement.id") as? String
        XCTAssertEqual(identifier, "")
    }

    private func fixture(_ html: String, baseURL: URL = URL(string: "https://accounts.google.com/signin")!) async throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 500, height: 400), configuration: config)
        view.loadHTMLString("<!doctype html><html><body>\(html)</body></html>", baseURL: baseURL)
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if view.url == baseURL && !view.isLoading { return view }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out loading the local sign-in fixture")
        throw CocoaError(.executableRuntimeMismatch)
    }
}
