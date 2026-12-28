import ComposableArchitecture
import Foundation
import LeoKit

/// Reads and exports the images the annotation editor works on.
@DependencyClient
public struct ImageAnnotationClient: Sendable {
    /// The upright size of the image at `url`; nil when it can't be annotated
    /// (animated, SVG, too large, unreadable). Reads the header only.
    public var annotatablePixelSize: @Sendable (_ url: URL) -> CGSize? = { _ in nil }
    /// Draws the marks into a new file, in a folder of its own named by `id`.
    public var export: @Sendable (_ attachment: ImageAnnotationAttachment, _ id: UUID) async throws -> ImageAnnotationExport
    /// Deletes the folder of an export nothing uses any more.
    public var discard: @Sendable (_ exportedFile: URL) async -> Void
}

extension ImageAnnotationClient: DependencyKey {
    public static let testValue = ImageAnnotationClient()

    private static let folderPrefix = "annotated-"

    public static let liveValue = ImageAnnotationClient(
        annotatablePixelSize: { url in
            ImageAnnotationSource.isAnnotatable(url) ? ImageAnnotationSource.pixelSize(url) : nil
        },
        export: { attachment, id in
            let folder = URL.temporaryDirectory.appending(path: folderPrefix + id.uuidString, directoryHint: .isDirectory)
            do {
                return try await ImageAnnotationExporter.export(attachment, into: folder)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        },
        discard: { file in
            let folder = file.deletingLastPathComponent().standardizedFileURL
            let name = folder.lastPathComponent
            // Only ever a folder `export` made.
            guard name.hasPrefix(folderPrefix), UUID(uuidString: String(name.dropFirst(folderPrefix.count))) != nil,
                  folder.deletingLastPathComponent().path == URL.temporaryDirectory.standardizedFileURL.path else { return }
            try? FileManager.default.removeItem(at: folder)
        }
    )
}

extension DependencyValues {
    public var imageAnnotation: ImageAnnotationClient {
        get { self[ImageAnnotationClient.self] }
        set { self[ImageAnnotationClient.self] = newValue }
    }
}
