import AppKit
import WebKit
import XCTest
@testable import GmailDesktop

@MainActor final class SafariExtensionTests: XCTestCase {
    func testRejectsUnrelatedNativeExecutable() {
        XCTAssertThrowsError(try OnePasswordNativeHost.validateExecutable(URL(fileURLWithPath: "/usr/bin/true")))
    }

    func testPublicNativeMessagingDelegatesWithFictionalHelper() async throws {
        let fixture = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (host, view) = makeHost(nativeHostResolver: {
            NativeHostDescriptor(executable: URL(fileURLWithPath: "/bin/cat"), arguments: [])
        })
        defer { host.stop(); withExtendedLifetime(view) {} }
        try host.load(fixture.extension)
        let popup = try XCTUnwrap(host.context?.action(for: nil)?.popupWebView)
        try await waitUntil { (try? await popup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String == "1" }
        let response = try await popup.callAsyncJavaScript("return await browser.runtime.sendNativeMessage('com.1password.1password', {fictional:'hello'});", in: nil, contentWorld: .page) as? [String: String]
        XCTAssertEqual(response, ["fictional": "hello"])
        let values = try await popup.callAsyncJavaScript("""
            return await new Promise((resolve, reject) => {
                window.testPort = browser.runtime.connectNative('com.1password.1password');
                const values = [];
                testPort.onMessage.addListener(value => {
                    values.push(value);
                    if (values.length === 2) resolve(values);
                });
                testPort.onDisconnect.addListener(() => reject(new Error('unexpected disconnect')));
                testPort.postMessage({sequence:1});
                testPort.postMessage({sequence:2});
            });
            """, in: nil, contentWorld: .page) as? [[String: Int]]
        XCTAssertEqual(values, [["sequence": 1], ["sequence": 2]])
        let denied = try await popup.callAsyncJavaScript("""
            try { await browser.runtime.sendNativeMessage('unrelated.host', {}); return false; }
            catch { return true; }
            """, in: nil, contentWorld: .page) as? Bool
        XCTAssertEqual(denied, true)
        host.unload()
        XCTAssertFalse(host.isLoaded)
    }

    func testNotificationAdapterExistsOnlyOnExtensionPagesAndDoesNotRequestPermission() async throws {
        let fixture = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (host, view) = makeHost()
        defer { host.stop(); view.stopLoading() }
        try host.load(fixture.extension)
        let popup = try XCTUnwrap(host.context?.action(for: nil)?.popupWebView)
        try await waitUntil { (try? await popup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String == "1" }
        let state = try await popup.callAsyncJavaScript("""
            const listener = () => {};
            chrome.notifications.onClicked.addListener(listener);
            const added = chrome.notifications.onClicked.hasListener(listener);
            chrome.notifications.onClicked.removeListener(listener);
            const removed = !chrome.notifications.onClicked.hasListener(listener);
            const permission = await browser.notifications.getPermissionLevel();
            let denied = false;
            try { await browser.notifications.create('fictional', {type:'basic',title:'Test',message:'Never delivered'}); }
            catch { denied = true; }
            return {added, removed, denied, permission};
            """, in: nil, contentWorld: .page) as? [String: Any]
        XCTAssertEqual(state?["added"] as? Bool, true)
        XCTAssertEqual(state?["removed"] as? Bool, true)
        XCTAssertEqual(state?["denied"] as? Bool, true)
        XCTAssertEqual(state?["permission"] as? String, "denied")
        view.loadHTMLString("<html><body>Fictional website</body></html>", baseURL: URL(string: "https://extension-test.example/inbox")!)
        try await waitUntil { !view.isLoading && view.url != nil }
        let exposed = try await view.evaluateJavaScript("!!globalThis.chrome?.notifications || !!globalThis.webkit?.messageHandlers?.extensionNotifications") as? Bool
        XCTAssertEqual(exposed, false)
    }

    func testNavigationTargetUsesActualTabAndOpenerIdentifiers() async throws {
        let fixture = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (host, view) = makeHost()
        defer { host.stop(); withExtendedLifetime(view) {} }
        try host.load(fixture.extension)
        let popup = try XCTUnwrap(host.context?.action(for: nil)?.popupWebView)
        try await waitUntil { (try? await popup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String == "1" }
        _ = try await popup.evaluateJavaScript("window.targets = []; chrome.webNavigation.onCreatedNavigationTarget.addListener(details => targets.push(details)); true")
        let config = WKWebViewConfiguration()
        config.webExtensionController = host.controller
        let child = WKWebView(frame: .zero, configuration: config)
        let target = URL(string: "https://extension-test.example/new-target")!
        host.register(child, opener: view, initialURL: target)
        defer { host.unregister(child) }
        try await waitUntil { (try? await popup.evaluateJavaScript("targets.length")) as? Int == 1 }
        let values = try await popup.callAsyncJavaScript("return {target:targets[0], tabs:await browser.tabs.query({})};", in: nil, contentWorld: .page) as? [String: Any]
        let event = try XCTUnwrap(values?["target"] as? [String: Any])
        let tabs = try XCTUnwrap(values?["tabs"] as? [[String: Any]])
        let actual = try XCTUnwrap(tabs.first { $0["url"] as? String == target.absoluteString })
        XCTAssertEqual(try XCTUnwrap(event["tabId"] as? Int), try XCTUnwrap(actual["id"] as? Int))
        XCTAssertEqual(try XCTUnwrap(event["sourceTabId"] as? Int), try XCTUnwrap(actual["openerTabId"] as? Int))
        XCTAssertEqual(event["url"] as? String, target.absoluteString)
        XCTAssertEqual(event["sourceFrameId"] as? Int, 0)
    }

    func testContentInjectionBackgroundMessagingPopupAndUnload() async throws {
        let fixture = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (host, view) = makeHost()
        defer { view.stopLoading(); host.stop() }
        try host.load(fixture.extension)
        let context = try XCTUnwrap(host.context)
        XCTAssertTrue(context.isLoaded)
        XCTAssertFalse(context.hasPermission(.init(rawValue: "clipboardWrite")), "Optional permissions must not be silently granted")
        XCTAssertTrue(context.hasAccess(to: URL(string: "https://extension-test.example/")!))
        XCTAssertFalse(context.hasAccess(to: URL(string: "https://unrelated.example/")!))
        view.loadHTMLString("<html><body>Fictional extension fixture</body></html>", baseURL: URL(string: "https://extension-test.example/inbox")!)
        try await waitUntil {
            (try? await view.evaluateJavaScript("document.documentElement.dataset.extensionReply")) as? String == "1"
        }
        let popup = try XCTUnwrap(context.action(for: nil)?.popupWebView)
        try await waitUntil {
            (try? await popup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String == "1"
        }
        host.unload()
        XCTAssertFalse(context.isLoaded)
        XCTAssertTrue(host.controller.extensionContexts.isEmpty)
        // A subsequent document must no longer get the extension content script.
        view.loadHTMLString("<html><body>After disabling</body></html>", baseURL: URL(string: "https://extension-test.example/disabled")!)
        try await waitUntil { !view.isLoading && view.url?.path == "/disabled" }
        let injected = try await view.evaluateJavaScript("document.documentElement.dataset.extensionReply ?? null")
        XCTAssertTrue(injected is NSNull)
    }

    func testProfilesHaveSeparateTabsAndExtensionStorage() async throws {
        let fixture = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (first, firstView) = makeHost()
        let (second, secondView) = makeHost()
        defer { first.stop(); second.stop() }
        try first.load(fixture.extension)
        try second.load(fixture.extension)
        XCTAssertFalse(first.controller === second.controller)
        XCTAssertEqual(first.context?.openTabs.count, 1)
        XCTAssertEqual(second.context?.openTabs.count, 1)
        let firstPopup = try XCTUnwrap(first.context?.action(for: nil)?.popupWebView)
        let secondPopup = try XCTUnwrap(second.context?.action(for: nil)?.popupWebView)
        try await waitUntil {
            let firstResult = (try? await firstPopup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String
            let secondResult = (try? await secondPopup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String
            return firstResult == "1" && secondResult == "1"
        }
        _ = try await firstPopup.evaluateJavaScript("browser.storage.local.set({profileMarker:'first'}); true")
        try await waitUntil {
            (try? await firstPopup.callAsyncJavaScript("return (await browser.storage.local.get('profileMarker')).profileMarker;", in: nil, contentWorld: .page)) as? String == "first"
        }
        let secondMarker = try await secondPopup.callAsyncJavaScript("return (await browser.storage.local.get('profileMarker')).profileMarker ?? null;", in: nil, contentWorld: .page)
        XCTAssertTrue(secondMarker is NSNull)
        first.unregister(firstView)
        XCTAssertEqual(first.context?.openTabs.count, 0)
        XCTAssertEqual(second.context?.openTabs.count, 1)
        withExtendedLifetime(secondView) {}
    }

    func testExtensionOriginAndStorageSurviveContextReload() async throws {
        let fixture = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (host, view) = makeHost(persistent: true)
        defer { host.stop(); withExtendedLifetime(view) {} }
        try host.load(fixture.extension)
        let baseURL = try XCTUnwrap(host.context?.baseURL)
        let popup = try XCTUnwrap(host.context?.action(for: nil)?.popupWebView)
        try await waitUntil { (try? await popup.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String == "1" }
        _ = try await popup.callAsyncJavaScript("await browser.storage.local.set({marker:'kept'}); localStorage.setItem('marker','kept'); return true;", in: nil, contentWorld: .page)
        host.unload()
        try host.load(fixture.extension)
        XCTAssertEqual(host.context?.baseURL, baseURL)
        let reopened = try XCTUnwrap(host.context?.action(for: nil)?.popupWebView)
        try await waitUntil { (try? await reopened.evaluateJavaScript("document.querySelector('#result')?.textContent")) as? String == "1" }
        let stored = try await reopened.callAsyncJavaScript("return (await browser.storage.local.get('marker')).marker + ':' + localStorage.getItem('marker');", in: nil, contentWorld: .page) as? String
        XCTAssertEqual(stored, "kept:kept")
        await host.removeStoredData()
        XCTAssertFalse(host.isLoaded)
        await view.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    private func makeHost(persistent: Bool = false,
                          nativeHostResolver: @escaping NativeMessagingBridge.Resolver = OnePasswordNativeHost.resolve) -> (SafariExtensionHost, WKWebView) {
        let profileID = UUID()
        let store = persistent ? WKWebsiteDataStore(forIdentifier: profileID) : WKWebsiteDataStore.nonPersistent()
        let host = SafariExtensionHost(profileID: profileID, websiteDataStore: store, persistent: persistent, nativeHostResolver: nativeHostResolver)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.webExtensionController = host.controller
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: config)
        host.register(view, main: true)
        host.setActive(true)
        return (host, view)
    }

    private func makeExtension() async throws -> (directory: URL, extension: WKWebExtension) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 2, "name": "Fictional host test", "version": "1.0",
            "permissions": ["tabs", "storage", "nativeMessaging", "notifications", "webNavigation", "https://extension-test.example/*"],
            "optional_permissions": ["clipboardWrite"],
            "background": ["scripts": ["background.js"]],
            "browser_action": ["default_popup": "popup.html"],
            "content_scripts": [["matches": ["https://extension-test.example/*"], "js": ["content.js"], "run_at": "document_idle"]]
        ]
        let files = [
            "background.js": "browser.runtime.onMessage.addListener(async () => ({count: (await browser.tabs.query({})).length}));",
            "content.js": "browser.runtime.sendMessage({probe:true}).then(reply => document.documentElement.dataset.extensionReply = String(reply.count));",
            "popup.html": "<html><body><p id='result'>Loading</p><script src='popup.js'></script></body></html>",
            "popup.js": "browser.runtime.sendMessage({probe:true}).then(reply => document.querySelector('#result').textContent = String(reply.count));"
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: directory.appendingPathComponent("manifest.json"))
        for (name, value) in files { try value.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        return (directory, try await WKWebExtension(resourceBaseURL: directory))
    }

    private func waitUntil(_ condition: @MainActor () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while ContinuousClock.now < deadline {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out waiting for the fictional web extension")
        throw CocoaError(.executableRuntimeMismatch)
    }
}
