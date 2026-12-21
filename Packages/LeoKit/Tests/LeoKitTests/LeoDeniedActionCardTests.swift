import Foundation
import Testing

@testable import LeoKit

struct LeoDeniedActionCardTests {
    static func card(
        state: String = "open", closedReason: String? = nil, answer: String? = nil, denied: Bool = true,
        summary: String = "rm -rf build", reason: String? = "Destructive command"
    ) throws -> LeoChatMessage {
        let encoded = try #require(String(bytes: JSONEncoder().encode(summary), encoding: .utf8))
        let permission = #"{"tool":"Bash","summary":\#(encoded),"denied":\#(denied)\#(reason.map { #","reason":"\#($0)""# } ?? "")}"#
        let fields = [
            #""id":"01JA","agent":"zeus","direction":"out","kind":"permission","text":"Bash: x","state":"\#(state)","ts":0"#,
            #""input":{"type":"buttons","options":[{"value":"allow","label":"Approve"},{"value":"deny","label":"Deny"}]}"#,
            #""permission":\#(permission)"#,
            closedReason.map { #""closed_reason":"\#($0)""# }, answer.map { #""answer":\#($0)"# },
        ].compactMap { $0 }
        return try JSONDecoder().decode(LeoChatMessage.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    @Test func decodesTheDeniedCardFromLeo380() throws {
        let message = try Self.card()
        #expect(message.permission == LeoChatPermission(tool: "Bash", summary: "rm -rf build", denied: true, reason: "Destructive command"))
        #expect(message.isDeniedAction)
        #expect(message.isOpen)
        #expect(message.answerInput?.options.map(\.value) == ["allow", "deny"])
    }

    @Test func aCardWithoutPermissionStillDecodesAndIsNotDenied() throws {
        let json = #"{"id":"01JA","agent":"zeus","direction":"out","kind":"permission","text":"Bash: ls","state":"open","ts":0}"#
        let message = try JSONDecoder().decode(LeoChatMessage.self, from: Data(json.utf8))
        #expect(message.permission == nil)
        #expect(!message.isDeniedAction)
    }

    @Test func aPermissionWithoutTheDeniedFlagIsNotDenied() throws {
        let json = #"{"id":"01JA","agent":"zeus","direction":"out","kind":"permission","text":"x","state":"open","ts":0,"permission":{"tool":"Bash","summary":"ls"}}"#
        let message = try JSONDecoder().decode(LeoChatMessage.self, from: Data(json.utf8))
        #expect(message.permission?.denied == false)
        #expect(!message.isDeniedAction)
    }

    @Test func theCardKeepsAHugeInputByteIdentical() throws {
        let input = String(repeating: "line é \"quoted\" \t tab\n", count: 3_000)
        #expect(input.utf8.count > 64 * 1024)
        let card = try #require(LeoDeniedActionCard(message: try Self.card(summary: input)))
        #expect(card.input == input)
        #expect(card.reason == "Destructive command")
    }

    @Test func aNonDeniedPermissionGivesNoCard() throws {
        #expect(LeoDeniedActionCard(message: try Self.card(denied: false)) == nil)
    }

    @Test func answeredAndRoundTripsKeepThePermission() throws {
        let message = try Self.card()
        #expect(message.answered(LeoChatAnswer(values: ["allow"])).permission == message.permission)
        let again = try JSONDecoder().decode(LeoChatMessage.self, from: JSONEncoder().encode(message))
        #expect(again.permission == message.permission)
    }
}
