#if DEBUG
import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit

/// `-chatImagesFixture`: agent-0's thread holds one message of four images (the
/// third one tall) and, after it, a message of a single image, for driving the
/// full-screen image viewer. Layered on `-navFixture`.
///
/// `-annotateFixture` makes the single image a phone screenshot to mark up, and
/// a send succeed; `-annotateSendFails` makes it fail and `-annotateSendHangs`
/// never answer.
enum ChatImagesFixture {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-chatImagesFixture") }

    private static var isAnnotating: Bool { ProcessInfo.processInfo.arguments.contains("-annotateFixture") }
    private static var sendFails: Bool { ProcessInfo.processInfo.arguments.contains("-annotateSendFails") }
    private static var sendHangs: Bool { ProcessInfo.processInfo.arguments.contains("-annotateSendHangs") }
    private struct Offline: LocalizedError { let errorDescription: String? = "The connection was lost." }

    static let agent = "agent-0"
    static let multiID = "img-multi"
    static let singleID = "img-single"
    /// Attachment ids of the four-image message, in order.
    static let multiImageIDs = ["pic-1", "pic-2", "pic-3", "pic-4"]
    static let singleImageID = "pic-solo"

    private struct Picture {
        let digit: String
        let color: UIColor
        let size: CGSize
    }

    private static let pictures: [String: Picture] = [
        "pic-1": Picture(digit: "1", color: .systemTeal, size: CGSize(width: 600, height: 400)),
        "pic-2": Picture(digit: "2", color: .systemOrange, size: CGSize(width: 600, height: 400)),
        "pic-3": Picture(digit: "3", color: .systemPurple, size: CGSize(width: 400, height: 1_600)),
        "pic-4": Picture(digit: "4", color: .systemGreen, size: CGSize(width: 600, height: 400)),
        "pic-solo": Picture(digit: "A", color: .systemPink, size: CGSize(width: 600, height: 400))
    ]

    private static func attachment(_ id: String) -> LeoChatAttachment {
        let isBasket = isAnnotating && id == singleImageID
        return LeoChatAttachment(id: id, filename: isBasket ? "basket.png" : "\(id).png", mime: "image/png", bytes: 1_000)
    }

    static let messages: [LeoChatMessage] = {
        let start = Date().addingTimeInterval(-600)
        return [
            LeoChatMessage(
                id: multiID, agent: agent, direction: .outbound, kind: .text, text: "Four screenshots from the run.",
                ts: start, attachments: multiImageIDs.map(attachment)
            ),
            LeoChatMessage(
                id: singleID, agent: agent, direction: .outbound, kind: .text, text: "And one more.",
                ts: start.addingTimeInterval(60), attachments: [attachment(singleImageID)]
            )
        ]
    }()

    static func prepare(_ values: inout DependencyValues) {
        values.chatClient.messages = { _, _, _ in LeoChatPage(messages: messages, hasMore: false) }
        values.chatClient.download = { _, attachment in
            try await Task.sleep(for: .milliseconds(300))
            if isAnnotating, attachment.id == singleImageID { return try await BasketPicture.write() }
            let picture = pictures[attachment.id] ?? Picture(digit: "?", color: .gray, size: CGSize(width: 600, height: 400))
            let url = URL.temporaryDirectory.appending(path: "\(attachment.id).png")
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let png = UIGraphicsImageRenderer(size: picture.size, format: format).pngData { context in
                picture.color.setFill()
                context.fill(CGRect(origin: .zero, size: picture.size))
                let side = min(picture.size.width, picture.size.height)
                let text = NSAttributedString(string: picture.digit, attributes: [
                    .font: UIFont.systemFont(ofSize: side * 0.6, weight: .heavy), .foregroundColor: UIColor.white
                ])
                let bounds = text.size()
                text.draw(at: CGPoint(x: (picture.size.width - bounds.width) / 2, y: (picture.size.height - bounds.height) / 2))
                UIColor.white.setStroke()
                context.cgContext.setLineWidth(8)
                context.cgContext.stroke(CGRect(origin: .zero, size: picture.size).insetBy(dx: 4, dy: 4))
            }
            try png.write(to: url)
            return url
        }
        guard isAnnotating else { return }
        values.chatClient.upload = { _, file in
            try await Task.sleep(for: sendHangs ? .seconds(3_600) : .milliseconds(500))
            if sendFails { throw Offline() }
            return LeoChatAttachment(id: file.id.uuidString, filename: file.filename, mime: file.mime, bytes: 1_000)
        }
        values.chatClient.send = { _, agent, draft in
            LeoChatMessage(
                id: UUID().uuidString, agent: agent, direction: .inbound, kind: .text, text: draft.text, ts: Date(),
                attachments: draft.attachmentIDs.map { LeoChatAttachment(id: $0, filename: "sent.png", mime: "image/png", bytes: 1_000) }
            )
        }
    }
}

/// A phone screenshot of a shopping basket, as in the annotation mockups.
@MainActor
private enum BasketPicture {
    private static let scale: CGFloat = 3
    private static let size = CGSize(width: 402, height: 874)
    private static let green = UIColor(red: 0.13, green: 0.49, blue: 0.34, alpha: 1)

    static func write() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "basket.png")
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        try UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            text("9:41", at: CGPoint(x: 24, y: 18), size: 15, weight: .semibold)
            text("Basket", at: CGPoint(x: 20, y: 62), size: 32, weight: .bold)
            let items = [("Oat crackers", "2 packs", "$6.40"), ("Green apples", "1 kg", "$3.90"), ("Rye bread", "1 loaf", "$41.50")]
            for (index, item) in items.enumerated() {
                let y = 128 + CGFloat(index) * 86
                fill(CGRect(x: 20, y: y, width: 66, height: 66), radius: 12, UIColor(white: 0.95, alpha: 1))
                fill(CGRect(x: 36, y: y + 16, width: 34, height: 34), radius: 17, green.withAlphaComponent(0.6))
                text(item.0, at: CGPoint(x: 102, y: y + 10), size: 17, weight: .semibold)
                text(item.1, at: CGPoint(x: 102, y: y + 34), size: 14, weight: .regular)
                text(item.2, at: CGPoint(x: 330, y: y + 20), size: 17, weight: .medium)
            }
            for (index, line) in [("Subtotal", "$51.80"), ("Delivery", "$2.00"), ("Total", "$53.80")].enumerated() {
                let y = 420 + CGFloat(index) * 38
                text(line.0, at: CGPoint(x: 20, y: y), size: 17, weight: index == 2 ? .bold : .regular)
                text(line.1, at: CGPoint(x: 330, y: y), size: 17, weight: index == 2 ? .bold : .regular)
            }
            fill(CGRect(x: 20, y: 556, width: 362, height: 56), radius: 10, UIColor(white: 0.95, alpha: 1))
            text("Leave by the side door", at: CGPoint(x: 36, y: 574), size: 16, weight: .regular)
            fill(CGRect(x: 20, y: 780, width: 362, height: 56), radius: 14, green)
            text("Place Order", at: CGPoint(x: 152, y: 797), size: 18, weight: .semibold, color: .white)
        }.write(to: url)
        return url
    }

    private static func text(_ string: String, at point: CGPoint, size: CGFloat, weight: UIFont.Weight, color: UIColor = .black) {
        (string as NSString).draw(at: point, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }

    private static func fill(_ rect: CGRect, radius: CGFloat, _ color: UIColor) {
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
    }
}
#endif
