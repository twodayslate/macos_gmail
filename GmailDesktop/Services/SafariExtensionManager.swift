import AppKit
import Observation
import Security
import UniformTypeIdentifiers
import WebKit

/// Locates the vendor-signed extension without copying or modifying its app bundle.
@MainActor @Observable
final class SafariExtensionManager {
    static let applicationID = "com.1password.safari"
    nonisolated static let extensionID = "com.1password.safari.extension"
    static let storeURL = URL(string: "macappstore://apps.apple.com/app/id1569813296")!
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
    @ObservationIgnored private var scopedURL: URL?
    @ObservationIgnored private var installedRevision: String?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: "onePasswordExtensionEnabled")
    }

    func refresh() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let candidates = candidateApplications()
            guard let url = candidates.lazy.compactMap(Self.extensionURL(in:)).first else {
                installedURL = nil; version = nil; webExtension = nil; installedRevision = nil
                errorMessage = nil
                didChange?()
                return
            }
            let bundle = try await Task.detached(priority: .userInitiated) { try Self.validatedBundle(at: url) }.value
            let revision = url.path + ":" + (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
            if installedRevision == revision, webExtension != nil { return }
            let parsed = try await WKWebExtension(appExtensionBundle: bundle)
            guard parsed.errors.isEmpty else { throw parsed.errors[0] }
            installedURL = url
            version = parsed.displayVersion
            webExtension = parsed
            installedRevision = revision
            errorMessage = nil
            didChange?()
        } catch {
            installedURL = nil; version = nil; webExtension = nil; installedRevision = nil
            errorMessage = error.localizedDescription
            didChange?()
        }
    }

    func openInstaller() { NSWorkspace.shared.open(Self.storeURL) }

    func chooseInstalledApplication() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose 1Password for Safari")
        panel.message = String(localized: "Choose the original 1Password for Safari app installed from the Mac App Store.")
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                guard Self.extensionURL(in: url) != nil else {
                    throw ExtensionSupportError.message(String(localized: "This app does not contain the 1Password Safari web extension."))
                }
                // Verification runs off the UI thread in refresh(). The picker
                // only persists access to the selected application here.
                let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
                self.defaults.set(bookmark, forKey: "onePasswordApplicationBookmark")
                Task { await self.refresh() }
            } catch { self.errorMessage = error.localizedDescription }
        }
    }

    private func candidateApplications() -> [URL] {
        var result: [URL] = []
        if let data = defaults.data(forKey: "onePasswordApplicationBookmark") {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) {
                if scopedURL != url {
                    scopedURL?.stopAccessingSecurityScopedResource()
                    scopedURL = url.startAccessingSecurityScopedResource() ? url : nil
                }
                if stale, let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    defaults.set(bookmark, forKey: "onePasswordApplicationBookmark")
                }
                result.append(url)
            }
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.applicationID) { result.append(url) }
        result.append(URL(fileURLWithPath: "/Applications/1Password for Safari.app", isDirectory: true))
        result.append(FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications/1Password for Safari.app", directoryHint: .isDirectory))
        return result
    }

    static func extensionURL(in application: URL) -> URL? {
        let plugins = application.appending(path: "Contents/PlugIns", directoryHint: .isDirectory)
        guard let urls = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) else { return nil }
        return urls.first { $0.pathExtension == "appex" && Bundle(url: $0)?.bundleIdentifier == extensionID }
    }

    nonisolated static func validatedBundle(at url: URL) throws -> Bundle {
        guard let bundle = Bundle(url: url), bundle.bundleIdentifier == extensionID,
              let metadata = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
              metadata["NSExtensionPointIdentifier"] as? String == "com.apple.Safari.web-extension" else {
            throw ExtensionSupportError.message(String(localized: "Choose the original 1Password Safari web extension."))
        }
        var code: SecStaticCode?
        var requirement: SecRequirement?
        // Mac App Store builds are re-signed by Apple. Check Apple's Store
        // certificate or the vendor's developer certificate, then verify the
        // signed TeamIdentifier for both distribution paths below.
        let rule = "anchor apple generic and identifier \"com.1password.safari.extension\" and (certificate leaf[field.1.2.840.113635.100.6.1.9] exists or certificate leaf[subject.OU] = \"2BUA8C4S2C\")"
        var signingInformation: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let code, let requirement,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), requirement) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInformation) == errSecSuccess,
              let information = signingInformation as? [String: Any],
              information[kSecCodeInfoTeamIdentifier as String] as? String == "2BUA8C4S2C" else {
            throw ExtensionSupportError.message(String(localized: "The 1Password extension’s signature could not be verified. Reinstall 1Password for Safari from the Mac App Store."))
        }
        return bundle
    }
}

enum ExtensionSupportError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(message) = self { message } else { nil } }
}
