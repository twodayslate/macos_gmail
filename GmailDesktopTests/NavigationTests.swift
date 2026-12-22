import XCTest
@testable import GmailDesktop

final class NavigationTests: XCTestCase {
    func testGoogleOriginAllowlistDoesNotAcceptLookalikes() {
        XCTAssertTrue(NavigationPolicy.isGoogleWorkspace(URL(string: "https://accounts.google.com/signin")!))
        XCTAssertTrue(NavigationPolicy.isMail(URL(string: "https://mail.google.com/mail/u/0/")!))
        for input in ["https://mail.google.com.evil.example/", "https://evilgoogle.com/", "http://mail.google.com/", "file:///mail.google.com/"] {
            XCTAssertFalse(NavigationPolicy.isGoogleWorkspace(URL(string: input)!))
            XCTAssertFalse(NavigationPolicy.isMail(URL(string: input)!))
        }
    }
    func testExternalNavigationDoesNotLaunchExecutableSchemes() {
        for input in ["javascript:alert(1)", "file:///tmp/a", "data:text/html,hello", "custom-launcher:run"] {
            XCTAssertFalse(NavigationPolicy.canOpenExternally(URL(string: input)!))
        }
        XCTAssertTrue(NavigationPolicy.canOpenExternally(URL(string: "https://example.com/")!))
    }
    func testMailboxRoutes() {
        XCTAssertEqual(Mailbox.all.url.fragment, "all")
        XCTAssertEqual(Mailbox.important.url.fragment, "imp")
        XCTAssertEqual(Mailbox.promotions.url.fragment, "category/promotions")
        XCTAssertTrue(Mailbox.allCases.allSatisfy { NavigationPolicy.isMail($0.url) })
    }
    func testFilenameCannotTraverseDirectories() {
        XCTAssertEqual(NavigationPolicy.safeFilename("../../sensitive.txt"), "sensitive.txt")
        XCTAssertEqual(NavigationPolicy.safeFilename(".."), "Download")
        XCTAssertEqual(NavigationPolicy.safeFilename(""), "Download")
        XCTAssertEqual(NavigationPolicy.safeFilename("Quarterly Report.pdf"), "Quarterly Report.pdf")
    }
}

