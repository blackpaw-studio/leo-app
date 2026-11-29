import LeoFeatures
import LeoKit
import OSLog
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Turns camera shots, photo-library picks and Files picks into local
/// `ChatFile`s (copied into a private temporary folder) for the composer.
@MainActor
final class AttachmentPickerDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate,
    PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    private nonisolated static let logger = Logger(subsystem: "studio.blackpaw.leo.ios", category: "chat")
    private static let jpegQuality: CGFloat = 0.85

    private let picked: (ChatFile) -> Void
    private let rejected: (String) -> Void
    private nonisolated static let outbox = URL.temporaryDirectory.appending(path: "leo-chat-outbox", directoryHint: .isDirectory)

    init(picked: @escaping (ChatFile) -> Void, rejected: @escaping (String) -> Void = { _ in }) {
        self.picked = picked
        self.rejected = rejected
    }

    // MARK: Camera

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        guard let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: Self.jpegQuality) else { return }
        let name = "Photo \(Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))).jpg"
            .replacingOccurrences(of: ":", with: "-")
        store(data, name: name, mime: "image/jpeg", kind: .photo)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    // MARK: Photo library

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        for result in results {
            let provider = result.itemProvider
            guard let type = provider.registeredContentTypes.first(where: { $0.conforms(to: .image) }) else { continue }
            let suggested = provider.suggestedName ?? "Photo"
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { [weak self] url, _, error in
                guard let url else {
                    Self.logger.error("chat: photo pick failed \(error?.localizedDescription ?? "no file", privacy: .public)")
                    return
                }
                let ext = type.preferredFilenameExtension ?? url.pathExtension
                let mime = type.preferredMIMEType ?? "image/jpeg"
                // The temporary file goes away when this handler returns, so copy it now.
                let name = "\(suggested).\(ext)"
                let outcome = Result { try Self.copy(url, as: name) }
                Task { @MainActor [weak self] in
                    self?.finish(outcome, name: name, mime: mime, kind: .photo)
                }
            }
        }
    }

    // MARK: Paste

    /// The type to attach a pasted item as: an image, or any other type that is
    /// not text or a web link (rich text and links paste as text).
    static func attachmentType(of provider: NSItemProvider) -> UTType? {
        let types = provider.registeredContentTypes
        return types.first { $0.conforms(to: .image) }
            ?? types.first { !$0.conforms(to: .text) && !$0.conforms(to: .url) }
    }

    /// Attaches what a paste put on the pasteboard: images (named and
    /// encoded by `LeoPastedImage`) and copied files.
    func attachPasted(_ providers: [NSItemProvider]) {
        for provider in providers {
            if let type = provider.registeredContentTypes.first(where: { $0.conforms(to: .image) }) {
                _ = provider.loadDataRepresentation(for: type) { [weak self] data, error in
                    guard let data, let image = LeoPastedImage(data: data) else {
                        Self.logger.error("chat: image paste failed \(error?.localizedDescription ?? "unreadable image", privacy: .public)")
                        return
                    }
                    Task { @MainActor [weak self] in
                        self?.store(image.data, name: image.filename, mime: image.mime, kind: .photo)
                    }
                }
            } else if let type = Self.attachmentType(of: provider) {
                let suggested = provider.suggestedName
                _ = provider.loadFileRepresentation(for: type, openInPlace: false) { [weak self] url, _, error in
                    guard let url else {
                        Self.logger.error("chat: file paste failed \(error?.localizedDescription ?? "no file", privacy: .public)")
                        return
                    }
                    // The representation keeps the copied file's own name when it has one.
                    let filename = url.lastPathComponent.isEmpty
                        ? [suggested ?? "File", type.preferredFilenameExtension].compactMap { $0 }.joined(separator: ".")
                        : url.lastPathComponent
                    let mime = type.preferredMIMEType ?? "application/octet-stream"
                    let outcome = Result { try Self.copy(url, as: filename) }
                    Task { @MainActor [weak self] in
                        self?.finish(outcome, name: filename, mime: mime, kind: .file)
                    }
                }
            }
        }
    }

    // MARK: Files

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        for url in urls {
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            let outcome = Result { try Self.copy(url, as: url.lastPathComponent) }
            try? FileManager.default.removeItem(at: url)  // the picker's own temporary copy
            finish(outcome, name: url.lastPathComponent, mime: mime, kind: .file)
        }
    }

    private func store(_ data: Data, name: String, mime: String, kind: ChatFile.Kind) {
        let url = Self.uniqueFolder().appending(path: name)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
            picked(ChatFile(id: UUID(), url: url, filename: name, mime: mime, kind: kind))
        } catch {
            Self.logger.error("chat: saving a picked photo failed \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Copies a picked file into its own folder on disk (never into memory),
    /// refusing one over the upload cap before any bytes move. One folder per
    /// file keeps its real name without collisions.
    private nonisolated static func copy(_ source: URL, as name: String) throws -> URL {
        let destination = try LeoChatFileIntake.copy(source, to: uniqueFolder().appending(path: name))
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: destination.path
        )
        return destination
    }

    private func finish(_ outcome: Result<URL, any Error>, name: String, mime: String, kind: ChatFile.Kind) {
        switch outcome {
        case .success(let url):
            picked(ChatFile(id: UUID(), url: url, filename: name, mime: mime, kind: kind))
        case .failure(let error):
            Self.logger.error("chat: attaching \(name, privacy: .private) failed \(error.localizedDescription, privacy: .public)")
            rejected(Self.reason(for: error, name: name))
        }
    }

    private nonisolated static func uniqueFolder() -> URL {
        outbox.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    private nonisolated static func reason(for error: any Error, name: String) -> String {
        if case LeoChatUpload.Failure.tooLarge = error { return "\(name): \(error.localizedDescription)" }
        return String(localized: "Couldn't attach \(name).")
    }
}
