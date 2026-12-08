import Foundation
import LeoKit
import LeoSyntax

extension LeoSymbolSession {
    /// Parses that an edit overtakes are asked for again this many times, then the file lists none.
    static let outlineAttempts = 3

    /// The session for the tab `tabs` has selected; nil with no file open (or a preview such as an
    /// image, which has no text). The three actions all go to that tab, whatever is selected later.
    @MainActor static func make(tabs: LeoEditorTabs) async -> LeoSymbolSession? {
        guard let model = tabs.selected, let document = model.document, !document.isPreview else { return nil }
        var outline: LeoTreeSitterDocument.Outline?
        for _ in 0..<outlineAttempts where outline == nil {
            outline = await document.buffer.highlighting.outline()
            if Task.isCancelled { return nil }
        }
        guard model.document === document else { return nil }
        let fileID = document.fileID
        let entries = (outline ?? .empty).symbols.map {
            LeoJumpBar.OutlineEntry(
                name: $0.name, kind: $0.kind, line: $0.line, container: $0.container, containerKind: $0.containerKind,
                signature: $0.signature, nameInSignature: $0.nameInSignature)
        }
        return LeoSymbolSession(
            fileName: (fileID.path as NSString).lastPathComponent, language: document.language.displayName,
            isTooLarge: document.buffer.highlighting.isTooLargeForSymbols, entries: entries,
            preview: { model.preview(line: $0) },
            endPreview: { model.endPreview(restoringScroll: $0) },
            jump: { line in
                // Depends on `LeoEditorPaneViewController` taking `model.previewRequests` through
                // `.receive(on: DispatchQueue.main)`: every preview (and the end the navigator just
                // sent) is delivered by a block already queued on the main queue, and the main queue
                // is first-in-first-out. One turn of it here lets all of them land before the reveal,
                // so none can scroll over it or leave a band behind. Deliver them synchronously and
                // this hop is a harmless no-op; deliver them any later and it is not enough.
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
                try await tabs.open(fileID, line: line)
            })
    }
}
