import AppKit
import Security
import WebKit

nonisolated struct NativeHostDescriptor: Sendable {
    let executable: URL
    let arguments: [String]
}

/// Resolves only 1Password's registered Firefox host. No shell, arbitrary native
/// application, Safari identity, or app-extension handler is involved.
enum OnePasswordNativeHost {
    nonisolated static let applicationID = "com.1password.1password"
    static func resolve() throws -> NativeHostDescriptor {
        #if !DIRECT_DISTRIBUTION
        throw ExtensionSupportError.message("Desktop integration requires the GmailDesktopDirect build.")
        #else
        let home = FileManager.default.homeDirectoryForCurrentUser
        let manifests = [home.appending(path: "Library/Application Support/Mozilla/NativeMessagingHosts/com.1password.1password.json"),
                         URL(fileURLWithPath: "/Library/Application Support/Mozilla/NativeMessagingHosts/com.1password.1password.json")]
        guard let manifest = manifests.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw ExtensionSupportError.message("Install and open 1Password for Mac to register its browser helper.")
        }
        let data = try Data(contentsOf: manifest)
        guard data.count <= 65_536,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["name"] as? String == applicationID, json["type"] as? String == "stdio",
              let allowed = json["allowed_extensions"] as? [String], allowed.contains(SafariExtensionManager.extensionID),
              let path = json["path"] as? String, path.hasPrefix("/") else {
            throw ExtensionSupportError.message("1Password’s native messaging registration is invalid or does not allow this extension.")
        }
        let executable = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        try validateExecutable(executable)
        // These are the documented Firefox native-messaging arguments, using the
        // actual installed package's ID. Our app's own signed identity is retained.
        return NativeHostDescriptor(executable: executable, arguments: [manifest.path, SafariExtensionManager.extensionID])
        #endif
    }

    nonisolated static func validateExecutable(_ url: URL) throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let rule = "anchor apple generic and identifier \"com.1password.browser-support\" and certificate leaf[subject.OU] = \"2BUA8C4S2C\""
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let code, let requirement,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), requirement) == errSecSuccess else {
            throw ExtensionSupportError.message("The 1Password browser helper’s signature could not be verified. Reinstall 1Password for Mac.")
        }
    }
}

/// Standard native-messaging framing: UTF-8 JSON, native-endian UInt32 length.
/// Limit inbound messages to 1 MiB and outbound messages to 4 MiB.
nonisolated struct NativeMessageFramer {
    static let maximumIncomingSize = 1_048_576
    static let maximumOutgoingSize = 4_194_304
    private var buffered = Data()
    var hasPartialMessage: Bool { !buffered.isEmpty }

    mutating func receive(_ bytes: Data) throws -> [Data] {
        buffered.append(bytes)
        var messages: [Data] = []
        var consumed = 0
        while buffered.count - consumed >= 4 {
            let length = Int(buffered.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: consumed, as: UInt32.self) })
            guard (1...Self.maximumIncomingSize).contains(length) else {
                throw ExtensionSupportError.message("The native helper sent an invalid message length.")
            }
            guard buffered.count - consumed - 4 >= length else { break }
            let start = buffered.startIndex + consumed + 4
            messages.append(Data(buffered[start..<(start + length)]))
            consumed += 4 + length
        }
        if consumed > 0 { buffered.removeFirst(consumed) }
        return messages
    }

    static func encode(_ payload: Data) throws -> Data {
        guard (1...maximumOutgoingSize).contains(payload.count) else {
            throw ExtensionSupportError.message("The native message exceeds the supported size.")
        }
        var size = UInt32(payload.count)
        var result = withUnsafeBytes(of: &size) { Data($0) }
        result.append(payload)
        return result
    }
}

/// All mutable I/O state is confined to queue. Only opaque bytes cross back to
/// the main actor; message bodies and helper stderr are never logged.
nonisolated final class NativeMessagingConnection: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.twodayslate.GmailDesktop.native-messaging")
    private let writer = DispatchQueue(label: "com.twodayslate.GmailDesktop.native-messaging-writer")
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var framer = NativeMessageFramer()
    private var closed = false
    private let onMessage: @Sendable (Data) -> Void
    private let onClose: @Sendable (String) -> Void

    init(descriptor: NativeHostDescriptor, onMessage: @escaping @Sendable (Data) -> Void,
         onClose: @escaping @Sendable (String) -> Void) throws {
        self.onMessage = onMessage; self.onClose = onClose
        process.executableURL = descriptor.executable
        process.arguments = descriptor.arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // No inherited DYLD or browser-identification environment overrides.
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": FileManager.default.homeDirectoryForCurrentUser.path]
        // A helper can close stdin while a write is in flight. Return EPIPE
        // instead of terminating the host app with SIGPIPE.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            self?.receive(data)
        }
    }

    private func receive(_ data: Data) {
        queue.async { [self] in
            guard !closed else { return }
            if data.isEmpty {
                finish(framer.hasPartialMessage ? "The native helper closed during a message." :
                    "The 1Password helper closed the connection. Authorize Gmail Desktop in 1Password’s Browser settings, then retry.")
                return
            }
            do { for payload in try framer.receive(data) { onMessage(payload) } }
            catch { finish(error.localizedDescription) }
        }
    }

    func send(_ payload: Data) {
        queue.async { [self] in
            guard !closed else { return }
            do {
                let frame = try NativeMessageFramer.encode(payload)
                // A helper that stops reading must not block the queue used to
                // disconnect or terminate it.
                writer.async { [self] in
                    do { try input.fileHandleForWriting.write(contentsOf: frame) }
                    catch { queue.async { self.finish("The native message could not be delivered to 1Password.") } }
                }
            } catch { finish(error.localizedDescription) }
        }
    }

    func close() { queue.async { [self] in finish("Native messaging stopped.") } }

    private func finish(_ reason: String) {
        guard !closed else { return }
        closed = true
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        // Retain the Process until exit; the check avoids signalling a reused PID.
        let child = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        onClose(reason)
    }
}

@MainActor final class NativeMessagingBridge {
    typealias Resolver = @MainActor () throws -> NativeHostDescriptor
    var didFail: ((String) -> Void)?
    private(set) var connections: [UUID: NativeMessagingConnection] = [:]
    private var ports: [UUID: WKWebExtension.MessagePort] = [:]
    private var replies: [UUID: (Any?, Error?) -> Void] = [:]
    private var timeouts: [UUID: Task<Void, Never>] = [:]
    private let resolver: Resolver

    init(resolver: @escaping Resolver = OnePasswordNativeHost.resolve) { self.resolver = resolver }

    func send(_ message: Any, applicationID: String?, reply: @escaping (Any?, Error?) -> Void) {
        do {
            try validateApplication(applicationID)
            let data = try JSONSerialization.data(withJSONObject: message, options: [.fragmentsAllowed])
            _ = try NativeMessageFramer.encode(data)
            let id = UUID()
            let connection = try makeConnection(id)
            connections[id] = connection; replies[id] = reply
            timeouts[id] = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                self?.finish(id, error: ExtensionSupportError.message("1Password did not reply to the native message."))
            }
            connection.send(data)
        } catch { didFail?(error.localizedDescription); reply(nil, error) }
    }

    func connect(_ port: WKWebExtension.MessagePort) throws {
        try validateApplication(port.applicationIdentifier)
        let id = UUID()
        let connection = try makeConnection(id)
        ports[id] = port; connections[id] = connection
        port.messageHandler = { [weak self] message, error in
            guard let self else { return }
            do {
                if let error { throw error }
                let payload = try JSONSerialization.data(withJSONObject: message ?? NSNull(), options: [.fragmentsAllowed])
                _ = try NativeMessageFramer.encode(payload)
                self.connections[id]?.send(payload)
            } catch { self.finish(id, error: error) }
        }
        port.disconnectHandler = { [weak self] _ in self?.finish(id) }
    }

    func stop() {
        for id in Array(connections.keys) { finish(id) }
    }

    private func validateApplication(_ id: String?) throws {
        guard id == OnePasswordNativeHost.applicationID else {
            throw ExtensionSupportError.message("This extension may only connect to the registered 1Password helper.")
        }
        guard connections.count < 8 else { throw ExtensionSupportError.message("Too many native messaging connections.") }
    }

    private func makeConnection(_ id: UUID) throws -> NativeMessagingConnection {
        try NativeMessagingConnection(descriptor: resolver(), onMessage: { [weak self] data in
            DispatchQueue.main.async { self?.received(data, id: id) }
        }, onClose: { [weak self] reason in
            DispatchQueue.main.async { self?.finish(id, error: ExtensionSupportError.message(reason)) }
        })
    }

    private func received(_ data: Data, id: UUID) {
        guard connections[id] != nil else { return }
        do {
            let value = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            if let reply = replies.removeValue(forKey: id) {
                finish(id); reply(value, nil)
            } else if let port = ports[id] {
                port.sendMessage(value) { [weak self] error in
                    if let error { self?.finish(id, error: error) }
                }
            }
        } catch { finish(id, error: ExtensionSupportError.message("The native helper sent invalid JSON.")) }
    }

    private func finish(_ id: UUID, error: Error? = nil) {
        guard let connection = connections.removeValue(forKey: id) else { return }
        timeouts.removeValue(forKey: id)?.cancel()
        let reply = replies.removeValue(forKey: id)
        let port = ports.removeValue(forKey: id)
        port?.messageHandler = nil; port?.disconnectHandler = nil
        port?.disconnect(throwing: error)
        connection.close()
        if let error { didFail?(error.localizedDescription) }
        reply?(nil, error ?? ExtensionSupportError.message("Native messaging stopped."))
    }
}
