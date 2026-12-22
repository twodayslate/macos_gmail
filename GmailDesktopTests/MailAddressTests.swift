import XCTest
@testable import GmailDesktop

final class MailAddressTests: XCTestCase {
    func testMailtoPreservesFieldsAndEncoding() throws {
        let input = try XCTUnwrap(URL(string: "mailto:alex%2Btag@example.com?cc=sam%40example.com&bcc=team%40example.com&subject=Hello%20%26%20welcome&body=Line%201%0ALine%202%20%E2%9C%93"))
        let address = try XCTUnwrap(MailAddress(url: input))
        XCTAssertEqual(address.to, "alex+tag@example.com")
        XCTAssertEqual(address.cc, "sam@example.com")
        XCTAssertEqual(address.bcc, "team@example.com")
        XCTAssertEqual(address.subject, "Hello & welcome")
        XCTAssertEqual(address.body, "Line 1\nLine 2 ✓")
        let query = try XCTUnwrap(URLComponents(url: address.composeURL, resolvingAgainstBaseURL: false)).queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "to" }?.value, "alex+tag@example.com")
        XCTAssertEqual(query.first { $0.name == "body" }?.value, address.body)
        XCTAssertEqual(address.composeURL.host, "mail.google.com")
    }
    func testMailtoMergesRecipientsAndIgnoresUnsupportedHeaders() throws {
        let address = try XCTUnwrap(MailAddress(url: URL(string: "mailto:first@example.com?TO=second@example.com&cc=a@example.com&cc=b@example.com&attach=file:///etc/passwd")!))
        XCTAssertEqual(address.to, "first@example.com,second@example.com")
        XCTAssertEqual(address.cc, "a@example.com,b@example.com")
        XCTAssertFalse(address.composeURL.absoluteString.contains("passwd"))
    }
    func testMailtoTreatsPlusAsLiteralAndDecodesOnce() throws {
        let address = try XCTUnwrap(MailAddress(url: URL(string: "mailto:a+tag@example.com?subject=A+B%2520C")!))
        XCTAssertEqual(address.to, "a+tag@example.com")
        XCTAssertEqual(address.subject, "A+B%20C")
    }
    func testMailtoRemovesHeaderNewlinesButPreservesBody() throws {
        let address = try XCTUnwrap(MailAddress(url: URL(string: "mailto:a@example.com%0D%0A?subject=Hello%0D%0ABcc:evil&body=a%0D%0Ab")!))
        XCTAssertFalse(address.to.contains("\n"))
        XCTAssertFalse(address.subject.contains("\r"))
        XCTAssertEqual(address.body, "a\r\nb")
    }
    func testRejectsOtherSchemesAndAuthority() {
        XCTAssertNil(MailAddress(url: URL(string: "https://example.com")!))
        XCTAssertNil(MailAddress(url: URL(string: "mailto://example.com/address")!))
    }
    func testEmptyMailtoCreatesBlankDraft() throws {
        let address = try XCTUnwrap(MailAddress(url: URL(string: "mailto:")!))
        XCTAssertEqual(address.to, "")
        XCTAssertTrue(address.composeURL.absoluteString.contains("view=cm"))
    }
}

