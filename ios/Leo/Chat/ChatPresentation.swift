import Foundation
import LeoKit
import QuickLook
import UIKit

/// How chat messages read in lists and cells.
enum ChatPresentation {
    private static let previewScanLimit = 2_000

    /// One line for the Chats list.
    static func preview(_ message: LeoChatMessage) -> String {
        // Markdown shows as plain text in a list row; only the start of a long message is read.
        let text = LeoMarkdownPlainText.plain(String(message.text.prefix(previewScanLimit)))
        let body = switch message.kind {
        case .voice: message.transcript.map { "🎤 \($0)" } ?? String(localized: "🎤 Voice note")
        case .file: text.isEmpty ? "📎 \(message.attachments.first?.filename ?? String(localized: "Attachment"))" : "📎 \(text)"
        case .task: "\(message.task ?? String(localized: "Task")): \(text)"
        case .ask: "❓ \(text)"
        case .permission: String(localized: "Permission: \(text)")
        case .system, .text, .unknown:
            text.isEmpty && !message.attachments.isEmpty ? "📎 \(message.attachments[0].filename)" : text
        }
        let flat = body.replacingOccurrences(of: "\n", with: " ")
        return message.direction == .inbound ? String(localized: "You: \(flat)") : flat
    }

    static func time(_ date: Date, now: Date = Date()) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    static func stateLine(_ message: LeoChatMessage) -> String? {
        guard message.direction == .inbound else { return nil }
        return switch message.state {
        case "pending": String(localized: "Sending…")
        case "failed": String(localized: "Not delivered")
        case "delivered": String(localized: "Delivered")
        default: nil
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

extension ChatPresentation {
    /// The viewer for an opened attachment (images take the gallery before this).
    @MainActor static func viewer(for attachment: LeoChatAttachment, url: URL) -> UIViewController {
        guard attachment.isMarkdown, let data = try? Data(contentsOf: url) else {
            return ChatQuickLookController(url: url, title: attachment.filename)
        }
        // Non-UTF-8 bytes fall back to Latin-1, which accepts every byte, so decoding never fails.
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let viewer = ChatMarkdownViewController(text: text, fileURL: url, title: attachment.filename)
        return UINavigationController(rootViewController: viewer)
    }
}

/// QuickLook over one local file.
final class ChatQuickLookController: QLPreviewController, QLPreviewControllerDataSource {
    private let item: Item

    init(url: URL, title: String) {
        item = Item(previewItemURL: url, previewItemTitle: title)
        super.init(nibName: nil, bundle: nil)
        dataSource = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { item }

    private final class Item: NSObject, QLPreviewItem {
        let previewItemURL: URL?
        let previewItemTitle: String?

        init(previewItemURL: URL, previewItemTitle: String) {
            self.previewItemURL = previewItemURL
            self.previewItemTitle = previewItemTitle
        }
    }
}
