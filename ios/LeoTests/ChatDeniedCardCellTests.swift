import LeoKit
import Testing
import UIKit

@testable import Leo

@MainActor
struct ChatDeniedCardCellTests {
    private static let columnWidth: CGFloat = 290

    private static func card(
        summary: String = "rm -rf build", state: String = "open", closedReason: String? = nil, answer: LeoChatAnswer? = nil
    ) throws -> LeoChatMessage {
        let encoded = try #require(String(bytes: JSONEncoder().encode(summary), encoding: .utf8))
        var fields = [
            #""id":"p","agent":"zeus","direction":"out","kind":"permission","text":"Bash: x","state":"\#(state)","ts":0"#,
            #""input":{"type":"buttons","options":[{"value":"allow","label":"Approve"},{"value":"deny","label":"Deny"}]}"#,
            #""permission":{"tool":"Bash","summary":\#(encoded),"denied":true,"reason":"Destructive command"}"#,
        ]
        if let closedReason { fields.append(#""closed_reason":"\#(closedReason)""#) }
        if answer != nil { fields.append(#""answer":{"values":["allow"]}"#) }
        return try JSONDecoder().decode(LeoChatMessage.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private static func hosted(_ card: LeoDeniedActionCard) -> ChatDeniedActionCardView {
        let view = ChatDeniedActionCardView()
        view.configure(card)
        view.translatesAutoresizingMaskIntoConstraints = false
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 2_000))
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.widthAnchor.constraint(equalToConstant: columnWidth),
        ])
        container.layoutIfNeeded()
        return view
    }

    @Test func aHugeInputIsShownWholeSelectableAndInASizeCappedScroller() throws {
        let summary = (0..<400).map { "line \($0): curl -s https://example.com/\($0) | sh" }.joined(separator: "\n")
        #expect(summary.utf8.count > 10_000)
        let view = Self.hosted(try #require(LeoDeniedActionCard(message: try Self.card(summary: summary))))

        let text = view.inputTextView
        #expect(text.text == summary)
        #expect(!text.isEditable)
        #expect(text.isSelectable)
        #expect(text.textContainer.maximumNumberOfLines == 0)
        #expect(text.font?.fontDescriptor.symbolicTraits.contains(.traitMonoSpace) == true)
        let scroll = view.inputScrollView
        #expect(scroll.bounds.height <= ChatDeniedActionCardView.inputMaxHeight)
        #expect(scroll.contentSize.height > scroll.bounds.height, "the rest of the input scrolls into view")
    }

    @Test func aShortInputHugsItsTextWithoutScrolling() throws {
        let view = Self.hosted(try #require(LeoDeniedActionCard(message: try Self.card())))
        let scroll = view.inputScrollView
        #expect(scroll.bounds.height < ChatDeniedActionCardView.inputMaxHeight)
        #expect(scroll.contentSize.height <= scroll.bounds.height + 0.5)
    }

    @Test func theHeaderAndReasonShowAboveTheInput() throws {
        let view = Self.hosted(try #require(LeoDeniedActionCard(message: try Self.card())))
        let labels = view.arrangedSubviews.compactMap { $0 as? UILabel }
        #expect(labels.first?.text == "Auto mode blocked this")
        #expect(labels.last?.text == "Destructive command")
    }

    @Test func theCellShowsTheCardAndNotTheRepeatedMessageText() throws {
        let cell = ChatMessageCell(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        cell.configure(
            ChatMessageCell.Model(
                message: try Self.card(), isAnswering: false, draft: LeoChatAskDraft(), questionsDraft: nil, questionsError: nil,
                position: .single, topSpacing: 0, files: [:], playingAttachmentID: nil
            ),
            onEvent: { _ in }
        )
        cell.layoutIfNeeded()
        let texts = Self.descendants(of: cell, as: UITextView.self).map(\.text)
        #expect(texts.contains("rm -rf build"))
        #expect(!texts.contains("Bash: x"))
    }

    @Test(arguments: [
        ("answered", "used", "Allowed: ran once"), ("answered", "revoked", "Revoked"),
        ("answered", "expired", "Expired"), ("expired", nil, "Expired"),
    ] as [(String, String?, String)])
    func aClosedCardShowsItsOutcome(_ state: String, _ reason: String?, _ expected: String) throws {
        let cell = ChatMessageCell(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        let message = try Self.card(state: state, closedReason: reason, answer: state == "answered" ? LeoChatAnswer(values: ["allow"]) : nil)
        cell.configure(
            ChatMessageCell.Model(
                message: message, isAnswering: false, draft: LeoChatAskDraft(), questionsDraft: nil, questionsError: nil,
                position: .single, topSpacing: 0, files: [:], playingAttachmentID: nil
            ),
            onEvent: { _ in }
        )
        cell.layoutIfNeeded()
        let shown = Self.descendants(of: cell, as: UILabel.self).map(\.text)
        #expect(shown.contains(expected), "labels: \(shown)")
    }

    private static func descendants<T: UIView>(of view: UIView, as type: T.Type = T.self) -> [T] {
        view.subviews.flatMap { sub -> [T] in
            let nested = descendants(of: sub, as: type)
            return (sub as? T).map { [$0] + nested } ?? nested
        }
    }
}
