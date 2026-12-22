import CryptoKit
import XCTest
@testable import GmailDesktop

@MainActor final class NativeMessagingTests: XCTestCase {
    func testFramingPartialHeadersUnicodeAndMultipleMessages() throws {
        let first = Data("{\"fictional\":\"📧\"}".utf8)
        let second = Data("null".utf8)
        let frames = try NativeMessageFramer.encode(first) + NativeMessageFramer.encode(second)
        var framer = NativeMessageFramer()
        XCTAssertEqual(try framer.receive(frames.prefix(2)), [])
        XCTAssertTrue(framer.hasPartialMessage)
        XCTAssertEqual(try framer.receive(frames.dropFirst(2).prefix(5)), [])
        XCTAssertEqual(try framer.receive(frames.dropFirst(7)), [first, second])
        XCTAssertFalse(framer.hasPartialMessage)
    }

    func testRejectsOversizedAndEmptyFrames() {
        for length in [UInt32(0), UInt32(NativeMessageFramer.maximumIncomingSize + 1), UInt32.max] {
            var length = length
            let bytes = withUnsafeBytes(of: &length) { Data($0) }
            var framer = NativeMessageFramer()
            XCTAssertThrowsError(try framer.receive(bytes))
        }
        XCTAssertThrowsError(try NativeMessageFramer.encode(Data()))
        XCTAssertThrowsError(try NativeMessageFramer.encode(Data(count: NativeMessageFramer.maximumOutgoingSize + 1)))
    }

    func testOneShotFailureAndStopCompleteRepliesAndReleaseConnections() async throws {
        let bridge = NativeMessagingBridge(resolver: { NativeHostDescriptor(executable: URL(fileURLWithPath: "/usr/bin/true"), arguments: []) })
        let ended = expectation(description: "EOF completes reply")
        bridge.send(["fictional": "request"], applicationID: OnePasswordNativeHost.applicationID) { value, error in
            XCTAssertNil(value); XCTAssertNotNil(error); ended.fulfill()
        }
        await fulfillment(of: [ended], timeout: 5)
        XCTAssertTrue(bridge.connections.isEmpty)

        let stopped = expectation(description: "stop completes pending reply")
        let waiting = NativeMessagingBridge(resolver: { NativeHostDescriptor(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"]) })
        waiting.send(["fictional": "pending"], applicationID: OnePasswordNativeHost.applicationID) { _, error in
            XCTAssertNotNil(error); stopped.fulfill()
        }
        waiting.stop()
        await fulfillment(of: [stopped], timeout: 5)
        XCTAssertTrue(waiting.connections.isEmpty)
    }

    func testUnapprovedApplicationCannotLaunchHelper() {
        var resolved = false
        let bridge = NativeMessagingBridge(resolver: { resolved = true; throw CocoaError(.fileNoSuchFile) })
        var rejected = false
        bridge.send([:], applicationID: "arbitrary.host") { _, error in rejected = error != nil }
        XCTAssertTrue(rejected)
        XCTAssertFalse(resolved)
    }

    func testDisconnectWithFullPipeDoesNotWaitForUnresponsiveHelper() async throws {
        let stopped = expectation(description: "disconnect unblocks a full stdin pipe")
        let connection = try NativeMessagingConnection(
            descriptor: NativeHostDescriptor(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"]),
            onMessage: { _ in XCTFail("sleep must not reply") }, onClose: { _ in stopped.fulfill() })
        connection.send(Data(repeating: 32, count: NativeMessageFramer.maximumOutgoingSize))
        // Let the worker enter its blocking write before closing the connection.
        try await Task.sleep(for: .milliseconds(100))
        connection.close()
        await fulfillment(of: [stopped], timeout: 4)
    }

    func testArchiveHashAndMetadataValidation() throws {
        let bytes = Data("fictional archive".utf8)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try bytes.write(to: file)
        let hash = "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let official = URL(string: "https://addons.mozilla.org/firefox/downloads/file/1/fictional.xpi")!
        let receipt = ExtensionArchiveReceipt(version: "1", url: official, hash: hash, size: bytes.count)
        XCTAssertNoThrow(try receipt.validateArchive(at: file))
        try Data("changed archive!".utf8).write(to: file)
        XCTAssertThrowsError(try receipt.validateArchive(at: file))
        XCTAssertThrowsError(try ExtensionArchiveReceipt(version: "1", url: URL(string: "https://unrelated.example/archive.zip")!, hash: hash, size: bytes.count).validateMetadata())
        XCTAssertThrowsError(try ExtensionArchiveReceipt(version: "1", url: official, hash: "sha256:../../unsafe", size: bytes.count).validateMetadata())
    }
}
