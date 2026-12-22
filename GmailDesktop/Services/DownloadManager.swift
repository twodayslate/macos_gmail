import AppKit
import Observation
import WebKit

@MainActor @Observable
final class DownloadItem: Identifiable {
    let id = UUID()
    var name: String
    var url: URL?
    var status: LocalizedStringResource = "Downloading…"
    var fraction = 0.0
    var isFinished = false
    @ObservationIgnored var download: WKDownload?
    @ObservationIgnored var observation: NSKeyValueObservation?
    @ObservationIgnored var scopedFolder: URL?
    init(name: String, download: WKDownload) { self.name = name; self.download = download }
}

@MainActor @Observable
final class DownloadManager: NSObject, WKDownloadDelegate {
    var items: [DownloadItem] = []
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored var destinationChooser: ((String) async -> URL?)?

    func attach(_ download: WKDownload) {
        download.delegate = self
        let item = DownloadItem(name: String(localized: "Preparing download…"), download: download)
        items.insert(item, at: 0)
        item.observation = download.progress.observe(\.fractionCompleted, options: [.new]) { [weak item] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in item?.fraction = fraction }
        }
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        guard let item = item(for: download) else { return nil }
        item.name = NavigationPolicy.safeFilename(suggestedFilename)
        if let destinationChooser {
            let destination = await destinationChooser(item.name)
            item.url = destination
            if destination == nil { item.status = "Cancelled"; item.isFinished = true; finish(item) }
            return destination
        }
        var folderError: String?
        if let settings = model?.settings, settings.saveToPreferredFolder, let bookmark = settings.folderBookmark {
            do {
                var stale = false
                let folder = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], bookmarkDataIsStale: &stale)
                guard folder.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
                item.scopedFolder = folder
                if stale { settings.folderBookmark = try folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) }
                let destination = uniqueURL(in: folder, name: item.name)
                item.url = destination; return destination
            } catch {
                item.scopedFolder?.stopAccessingSecurityScopedResource(); item.scopedFolder = nil
                settings.saveToPreferredFolder = false
                folderError = String(localized: "Choose your download folder again: \(error.localizedDescription)")
            }
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = item.name
        panel.canCreateDirectories = true
        if let folderError { panel.message = folderError }
        while true {
            let response = await panel.begin()
            guard response == .OK, let url = panel.url else {
                item.status = "Cancelled"; item.isFinished = true; finish(item)
                return nil
            }
            if FileManager.default.fileExists(atPath: url.path) {
                // The next panel grants access to the exact new filename. A sibling of
                // a powerbox-selected file isn't necessarily writable in the sandbox.
                panel.directoryURL = url.deletingLastPathComponent()
                panel.nameFieldStringValue = uniqueURL(in: url.deletingLastPathComponent(), name: url.lastPathComponent).lastPathComponent
                panel.message = String(localized: "Choose a new filename to keep both files.")
                continue
            }
            item.url = url
            return url
        }
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let item = item(for: download) else { return }
        item.status = "Finished"; item.fraction = 1; item.isFinished = true
        if model?.settings.revealDownloads == true, let url = item.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        finish(item)
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let item = item(for: download) else { return }
        item.status = "Download failed"; item.isFinished = true
        model?.presentError(error.localizedDescription)
        finish(item)
    }
    func cancel(_ item: DownloadItem) {
        item.download?.cancel { _ in }
        item.status = "Cancelled"; item.isFinished = true
        finish(item)
    }
    func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.allowsMultipleSelection = false; panel.prompt = String(localized: "Choose Folder")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                self.model?.settings.folderBookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
                self.model?.settings.saveToPreferredFolder = true
            } catch { self.model?.presentError(error.localizedDescription) }
        }
    }
    var folderName: String? {
        guard let bookmark = model?.settings.folderBookmark else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withSecurityScope], bookmarkDataIsStale: &stale).lastPathComponent
    }
    private func item(for download: WKDownload) -> DownloadItem? { items.first { $0.download === download } }
    private func finish(_ item: DownloadItem) {
        item.scopedFolder?.stopAccessingSecurityScopedResource(); item.scopedFolder = nil
        item.observation = nil; item.download = nil
    }
    private func uniqueURL(in folder: URL, name: String) -> URL {
        let original = folder.appendingPathComponent(name)
        var candidate = original
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let stem = original.deletingPathExtension().lastPathComponent
            let ext = original.pathExtension
            candidate = folder.appendingPathComponent("\(stem) (\(index))" + (ext.isEmpty ? "" : ".\(ext)"))
            index += 1
        }
        return candidate
    }
}

