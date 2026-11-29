import AppKit
import UniformTypeIdentifiers

@MainActor
func chooseWorkbookDestination(title: String, suggestedName: String, window: NSWindow?) async -> URL? {
    let panel = NSSavePanel()
    panel.title = title
    panel.nameFieldStringValue = suggestedName
    panel.canCreateDirectories = true
    if let type = UTType(filenameExtension: "xlsx") { panel.allowedContentTypes = [type] }
    return await withCheckedContinuation { continuation in
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            continuation.resume(returning: response == .OK ? panel.url : nil)
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) }
        else { panel.begin(completionHandler: finish) }
    }
}
