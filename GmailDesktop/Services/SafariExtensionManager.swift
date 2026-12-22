import AppKit
import CryptoKit
import Observation
import WebKit

/// Installs the unmodified browser package from its official Mozilla listing.
/// Safari's .appex, cookies, permissions and extension storage are never used.
@MainActor @Observable
final class SafariExtensionManager {
    nonisolated static let extensionID = "{d634138d-c276-4fc8-924b-40a0ea21d284}"
    static let listingURL = URL(string: "https://addons.mozilla.org/firefox/addon/1password-x-password-manager/")!
    private static let metadataURL = URL(string: "https://addons.mozilla.org/api/v5/addons/addon/1password-x-password-manager/")!
    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "onePasswordExtensionEnabled")
            didChange?()
        }
    }
    private(set) var installedURL: URL?
    private(set) var version: String?
    private(set) var webExtension: WKWebExtension?
    private(set) var isChecking = false
    private(set) var errorMessage: String?
    @ObservationIgnored var didChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var installedHash: String?

    init(defaults: UserDefaults, directory: URL? = nil) {
        self.defaults = defaults
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "com.twodayslate.GmailDesktop/Extensions/1Password", directoryHint: .isDirectory)
        isEnabled = defaults.bool(forKey: "onePasswordExtensionEnabled")
    }

    func refresh() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do { try await loadInstalled() }
        catch { clearLoaded(); errorMessage = error.localizedDescription; didChange?() }
    }

    /// Published metadata and its hash are checked before WebKit parses code.
    /// Updates preserve profile storage and leave a running old version on failure.
    func downloadLatest() async {
        guard !isChecking else { return }
        isChecking = true
        errorMessage = nil
        defer { isChecking = false }
        do {
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            let (metadata, response) = try await session.data(from: Self.metadataURL)
            try Self.validateHTTP(response)
            guard metadata.count < 1_048_576 else { throw ExtensionSupportError.message("The extension listing is too large.") }
            let listing = try JSONDecoder().decode(ExtensionListing.self, from: metadata)
            let receipt = try listing.receipt()
            let destination = directory.appendingPathComponent(receipt.archiveName)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let validExistingArchive = (try? await Task.detached { try receipt.validateArchive(at: destination) }.value) != nil
            if !validExistingArchive {
                let (temporary, downloadResponse) = try await session.download(from: receipt.url)
                defer { try? FileManager.default.removeItem(at: temporary) }
                try Self.validateHTTP(downloadResponse)
                try await Task.detached { try receipt.validateArchive(at: temporary) }.value
                // Only the suffix changes: XPI is a ZIP; no vendor file is patched.
                try Data(contentsOf: temporary, options: .mappedIfSafe).write(to: destination, options: .atomic)
            }
            try await Task.detached { try receipt.validateArchive(at: destination) }.value
            let parsed = try await Self.parse(destination, receipt: receipt)
            try JSONEncoder().encode(receipt).write(to: directory.appendingPathComponent("receipt.json"), options: .atomic)
            installedURL = destination; version = parsed.displayVersion
            webExtension = parsed; installedHash = receipt.hash; errorMessage = nil
            didChange?()
        } catch { errorMessage = error.localizedDescription }
    }

    private func loadInstalled() async throws {
        let url = directory.appendingPathComponent("receipt.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            clearLoaded(); errorMessage = nil; didChange?(); return
        }
        let receipt = try JSONDecoder().decode(ExtensionArchiveReceipt.self, from: Data(contentsOf: url))
        try receipt.validateMetadata()
        let archive = directory.appendingPathComponent(receipt.archiveName)
        try await Task.detached { try receipt.validateArchive(at: archive) }.value
        if installedHash == receipt.hash, webExtension != nil { errorMessage = nil; return }
        let parsed = try await Self.parse(archive, receipt: receipt)
        installedURL = archive; version = parsed.displayVersion
        webExtension = parsed; installedHash = receipt.hash; errorMessage = nil
        didChange?()
    }

    private static func parse(_ url: URL, receipt: ExtensionArchiveReceipt) async throws -> WKWebExtension {
        let parsed = try await WKWebExtension(resourceBaseURL: url)
        guard parsed.errors.isEmpty else { throw parsed.errors[0] }
        let applications = parsed.manifest["browser_specific_settings"] as? [String: Any] ?? parsed.manifest["applications"] as? [String: Any]
        let gecko = applications?["gecko"] as? [String: Any]
        guard gecko?["id"] as? String == extensionID, parsed.version == receipt.version else {
            throw ExtensionSupportError.message("The downloaded package is not the expected 1Password browser extension.")
        }
        return parsed
    }

    private func clearLoaded() { installedURL = nil; version = nil; webExtension = nil; installedHash = nil }
    private static func validateHTTP(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse, response.statusCode == 200, response.url?.scheme == "https" else {
            throw ExtensionSupportError.message("The official extension download failed. Try again later.")
        }
    }
}

nonisolated struct ExtensionListing: Decodable {
    let guid: String
    let current_version: Version
    struct Version: Decodable { let version: String; let file: File }
    struct File: Decodable { let url: URL; let hash: String; let size: Int; let status: String }
    func receipt() throws -> ExtensionArchiveReceipt {
        guard guid == SafariExtensionManager.extensionID, current_version.file.status == "public" else {
            throw ExtensionSupportError.message("The official listing did not return a public 1Password release.")
        }
        let file = current_version.file
        let receipt = ExtensionArchiveReceipt(version: current_version.version, url: file.url, hash: file.hash, size: file.size)
        try receipt.validateMetadata()
        return receipt
    }
}

nonisolated struct ExtensionArchiveReceipt: Codable, Sendable {
    let version: String
    let url: URL
    let hash: String
    let size: Int
    var archiveName: String { String(hash.dropFirst(7)) + ".zip" }
    func validateMetadata() throws {
        let digest = hash.dropFirst(7)
        guard url.scheme == "https", url.host == "addons.mozilla.org", url.user == nil, url.password == nil,
              url.path.hasPrefix("/firefox/downloads/"), hash.hasPrefix("sha256:"), digest.count == 64,
              digest.allSatisfy({ "0123456789abcdef".contains($0) }), (1...67_108_864).contains(size) else {
            throw ExtensionSupportError.message("The extension download metadata is invalid.")
        }
    }
    func validateArchive(at url: URL) throws {
        try validateMetadata()
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard (attributes[.size] as? NSNumber)?.intValue == size else {
            throw ExtensionSupportError.message("The downloaded extension size does not match its official listing.")
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let actual = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == hash else { throw ExtensionSupportError.message("The extension checksum did not match. Download it again.") }
    }
}

nonisolated enum ExtensionSupportError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(message) = self { message } else { nil } }
}
