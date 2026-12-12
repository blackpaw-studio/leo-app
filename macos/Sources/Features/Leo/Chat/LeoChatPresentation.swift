import Foundation
import LeoKit
import UniformTypeIdentifiers

/// Pure display rules for the chat pane.
enum LeoChatPresentation {
    /// The name used when neither a name nor its fallback leaves anything.
    static let lastResortFilename = "file"

    /// A file name that stays inside the folder it is written to: the last
    /// path component, trimmed, without leading dots. When nothing is left,
    /// `fallback` sanitized the same way, then `lastResortFilename`.
    static func safeFilename(_ name: String, fallback: String) -> String {
        sanitizedComponent(name) ?? sanitizedComponent(fallback) ?? lastResortFilename
    }

    private static func sanitizedComponent(_ name: String) -> String? {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\\" || $0 == ":" }).last.map(String.init) ?? ""
        let undotted = String(last.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "." })
        let trimmed = undotted.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// `url` when its standardized path lies strictly inside `folder`.
    static func contained(_ url: URL, in folder: URL) -> URL? {
        let root = folder.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/") ? url.standardizedFileURL : nil
    }

    static func mime(forFilename name: String) -> String {
        UTType(filenameExtension: (name as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    static func byteCount(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// Only the start of a long message is read for a one-line preview.
    private static let previewScanLimit = 2_000

    /// The one line the composer's reply banner quotes, Markdown stripped.
    static func firstLine(_ text: String) -> String {
        LeoMarkdownPlainText.plain(String(text.prefix(previewScanLimit)))
            .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? ""
    }
}
