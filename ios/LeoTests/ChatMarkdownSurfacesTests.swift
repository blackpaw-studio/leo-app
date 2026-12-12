import LeoKit
import Testing
import UIKit

@testable import Leo

@MainActor
struct ChatMarkdownSurfacesTests {
    @Test func theChatListPreviewStripsMarkdown() {
        let message = LeoChatMessage(
            id: "1", agent: "a", direction: .outbound, kind: .text, text: "## Done\n\n- built **app**\n- ran `tests`",
            ts: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(ChatPresentation.preview(message) == "Done • built app • ran tests")
    }

    @Test func aPreviewKeepsItsKindPrefixAndDropsCodeFences() {
        let ask = LeoChatMessage(
            id: "2", agent: "a", direction: .outbound, kind: .ask, text: "Ship **now**?\n\n```\nrm -rf\n```",
            ts: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(ChatPresentation.preview(ask) == "❓ Ship now?")
    }

    @Test func aQuestionPromptRendersInlineMarkdown() throws {
        let font = UIFont.preferredFont(forTextStyle: .body)
        let prompt = ChatQuestionsCard.promptText("Ship **v2** to `prod`?", font: font)
        #expect(prompt.string == "Ship v2 to prod?")
        let bold = try #require(prompt.attribute(.font, at: 5, effectiveRange: nil) as? UIFont)
        #expect(bold.fontDescriptor.symbolicTraits.contains(.traitBold))
        let plain = try #require(prompt.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        #expect(!plain.fontDescriptor.symbolicTraits.contains(.traitBold))
    }
}
