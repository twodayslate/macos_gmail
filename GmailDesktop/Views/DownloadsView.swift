import SwiftUI

struct DownloadsView: View {
    let manager: DownloadManager
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Downloads").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding()
            Divider()
            if manager.items.isEmpty {
                ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle", description: Text("Downloaded attachments appear here."))
            } else {
                List(manager.items) { item in DownloadRow(item: item, cancel: { manager.cancel(item) }) }
            }
        }.frame(width: 520, height: 360)
    }
}

private struct DownloadRow: View {
    let item: DownloadItem
    let cancel: () -> Void
    var body: some View {
        HStack {
            Image(systemName: item.isFinished ? "doc" : "arrow.down.circle").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text(item.name).lineLimit(1)
                if !item.isFinished { ProgressView(value: item.fraction) }
                Text(item.status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if item.isFinished, let url = item.url, item.fraction == 1 {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "magnifyingglass") }
                    .help("Show in Finder")
            } else if !item.isFinished {
                Button(action: cancel) { Image(systemName: "xmark.circle") }.help("Cancel Download")
            }
        }.padding(.vertical, 6)
    }
}

struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Keyboard Shortcuts").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Grid(alignment: .leading, horizontalSpacing: 40, verticalSpacing: 10) {
                ShortcutRow(title: "New Message", keys: "⌘N")
                ShortcutRow(title: "Search Mail", keys: "⌘F")
                ShortcutRow(title: "Find on Page", keys: "⌥⌘F")
                ShortcutRow(title: "Reload", keys: "⌘R")
                ShortcutRow(title: "Back / Forward", keys: "⌘[ / ⌘]")
                ShortcutRow(title: "Inbox / Starred / Important", keys: "⌘1 / ⌘2 / ⌘3")
                ShortcutRow(title: "Sent / Drafts / All Mail", keys: "⌘4 / ⌘5 / ⌘6")
                ShortcutRow(title: "Spam / Trash", keys: "⌘7 / ⌘8")
                ShortcutRow(title: "Switch Account", keys: "⌃⌘1…9")
                ShortcutRow(title: "Adaptive Dark Mode", keys: "⇧⌘D")
                ShortcutRow(title: "Downloads", keys: "⇧⌘J")
                ShortcutRow(title: "Zoom In / Out / Reset", keys: "⌘+ / ⌘− / ⌘0")
                ShortcutRow(title: "1Password Universal Autofill", keys: "⌘\\")
            }
            Divider()
            Text("Gmail’s own shortcuts, including j/k navigation, e to archive, and r to reply, work when you enable Keyboard shortcuts in Gmail Settings → General.")
                .font(.caption).foregroundStyle(.secondary)
            Link("Gmail’s Keyboard Shortcut Reference", destination: URL(string: "https://support.google.com/mail/answer/6594")!)
            Text("The Autofill shortcut belongs to 1Password for Mac and can be customized in 1Password settings.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width: 540)
    }
}

private struct ShortcutRow: View {
    let title: LocalizedStringResource
    let keys: String
    var body: some View {
        GridRow {
            Text(title)
            Text(keys).monospaced().foregroundStyle(.secondary).gridColumnAlignment(.trailing)
        }
    }
}
