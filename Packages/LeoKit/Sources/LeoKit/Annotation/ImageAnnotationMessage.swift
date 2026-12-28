import Foundation

/// Message text for sends that carry annotated images.
public enum ImageAnnotationMessage {
    /// The text to send. A message with no text reaches the agent only as
    /// "(attachments)", so say what was marked up. `originals` has one entry
    /// per attached file: the original's name, or nil if it isn't annotated.
    public static func text(_ typed: String, originals: [String?]) -> String {
        let names = originals.compactMap { $0 }
        guard isBlank(typed), let first = names.first, names.count == originals.count else { return typed }
        return names.count == 1 ? "Marked up \(first)" : "Marked up \(names.count) images"
    }

    /// The composer's text with the editor's caption on a new line.
    public static func appending(caption: String, to text: String) -> String {
        let caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if caption.isEmpty { return text }
        if isBlank(text) { return caption }
        return text.hasSuffix("\n") ? text + caption : "\(text)\n\(caption)"
    }

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }
}
