import AppKit
import SwiftUI

@main
struct GmailDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Gmail Desktop", id: "mail") {
            MailWindow(model: model)
        }
        .defaultSize(width: 1240, height: 820)
        .windowResizability(.contentMinSize)
        .commands { MailCommands(model: model) }

        Settings { SettingsView(model: model) }

        MenuBarExtra(isInserted: Binding(get: { model.settings.showMenuBar }, set: { model.settings.showMenuBar = $0 })) {
            MenuBarContent(model: model)
        } label: {
            Label {
                if model.totalUnread > 0 { Text(model.totalUnread, format: .number) }
                else { Text("Gmail Desktop") }
            } icon: { Image(systemName: model.totalUnread > 0 ? "envelope.badge" : "envelope") }
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { AppModel.shared.start() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppModel.shared.showMainWindow(); return true
    }
    func application(_ application: NSApplication, open urls: [URL]) { AppModel.shared.open(urls) }
    func applicationDidBecomeActive(_ notification: Notification) { AppModel.shared.refreshSystemStatus() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.activeDownloads > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = String(localized: "Downloads are still running")
        alert.informativeText = String(localized: "Quitting will cancel your active downloads.")
        alert.addButton(withTitle: String(localized: "Keep Downloading"))
        alert.addButton(withTitle: String(localized: "Quit"))
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void
    func makeNSView(context: Context) -> WindowProbe {
        let view = WindowProbe(); view.onWindow = onWindow; return view
    }
    func updateNSView(_ nsView: WindowProbe, context: Context) {}
    final class WindowProbe: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onWindow?(window) }
        }
    }
}

