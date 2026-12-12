import LeoKit
import Testing
import UIKit

@testable import Leo

@MainActor
struct ChatMessageBodyViewTests {
    /// A bubble's content column: the widest a message body may be.
    private static let maxWidth: CGFloat = 290

    private func host(_ body: ChatMessageBodyView) -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 2_000))
        body.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(body)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: container.topAnchor),
            body.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            body.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maxWidth),
        ])
        container.layoutIfNeeded()
        return container
    }

    private func descendants<T: UIView>(of view: UIView, as type: T.Type = T.self) -> [T] {
        view.subviews.flatMap { sub -> [T] in
            let nested = descendants(of: sub, as: type)
            return (sub as? T).map { [$0] + nested } ?? nested
        }
    }

    private func shown(_ text: String, isMine: Bool = false) -> (ChatMessageBodyView, UIView) {
        let body = ChatMessageBodyView()
        body.show(text, isMine: isMine, isSystem: false)
        let container = host(body)
        container.layoutIfNeeded()
        return (body, container)
    }

    @Test func plainTextIsOneBodyTextViewWithTodaysText() throws {
        let (body, _) = shown("just **words**")
        let view = try #require(body.plainTextView)
        #expect(view.text == "just words")
        #expect(body.blockStack == nil)
    }

    @Test func theFixtureBuildsBlocksWhoseScrollersFitTheBubble() throws {
        let (body, container) = shown(LeoChatMarkdownFixture.allBlocks)
        #expect(body.plainTextView == nil)
        let scrollers = descendants(of: container, as: UIScrollView.self).filter { $0.accessibilityIdentifier?.hasPrefix("markdown.") == true }
        #expect(scrollers.count >= 2, "a code block and a table")
        for scroll in scrollers {
            #expect(scroll.bounds.width <= Self.maxWidth, "\(scroll.accessibilityIdentifier ?? "?") is \(scroll.bounds.width) wide")
        }
        let code = try #require(scrollers.first { $0.accessibilityIdentifier == "markdown.code" })
        #expect(code.contentSize.width > code.bounds.width, "a long line scrolls rather than wraps")
    }

    @Test func showingTheSameKeyAgainKeepsTheBuiltViews() throws {
        let (body, _) = shown(LeoChatMarkdownFixture.allBlocks)
        let first = try #require(body.blockStack)
        let firstText = descendants(of: first, as: UITextView.self).first
        body.show(LeoChatMarkdownFixture.allBlocks, isMine: false, isSystem: false)
        #expect(body.blockStack === first)
        #expect(descendants(of: first, as: UITextView.self).first === firstText)
    }

    @Test func aChangedBubbleSideOrTextRebuilds() throws {
        let (body, _) = shown(LeoChatMarkdownFixture.allBlocks)
        let first = try #require(body.blockStack)
        body.show(LeoChatMarkdownFixture.allBlocks, isMine: true, isSystem: false)
        #expect(body.blockStack !== first)
        body.show("plain again", isMine: true, isSystem: false)
        #expect(body.blockStack == nil)
        #expect(body.plainTextView?.text == "plain again")
    }

    @Test func overBudgetTextStaysASinglePlainTextView() {
        let source = Array(repeating: "---", count: LeoMarkdownDocument.budget.maxBlocks + 1).joined(separator: "\n\n")
        let (body, _) = shown(source)
        #expect(body.blockStack == nil)
        #expect(body.plainTextView != nil)
    }

    @Test func aSystemNoteIsNeverBlocks() {
        let body = ChatMessageBodyView()
        body.show("# not a heading\n\n- or a list", isMine: false, isSystem: true)
        #expect(body.blockStack == nil)
        #expect(body.plainTextView?.textAlignment == .center)
    }

    @Test func copyCodePutsTheExactCodeOnTheInjectedPasteboard() throws {
        let body = ChatMessageBodyView()
        var copied: [String] = []
        body.copyCode = { copied.append($0) }
        body.show("```\n  let a = 1\n\tlet b = 2  \n```", isMine: false, isSystem: false)
        let container = host(body)
        let scroll = try #require(descendants(of: container, as: ChatCodeScrollView.self).first)
        #expect(scroll.interactions.contains { $0 is UIContextMenuInteraction }, "long press offers the menu")
        let menu = scroll.copyMenu()
        let action = try #require(menu.children.first as? UIAction)
        action.performWithSender(nil, target: nil)
        #expect(copied == ["  let a = 1\n\tlet b = 2  "])
    }
}
