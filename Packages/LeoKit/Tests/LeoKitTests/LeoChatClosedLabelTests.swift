import Foundation
import Testing

@testable import LeoKit

struct LeoChatClosedLabelTests {
    static let allowed = #"{"values":["allow"]}"#

    struct Case: Sendable, CustomTestStringConvertible {
        let state: String
        let closedReason: String?
        let answer: String?
        let expected: String?
        var testDescription: String { "\(state)/\(closedReason ?? "-")/\(answer ?? "-") → \(expected ?? "nil")" }
    }

    static let cases: [Case] = [
        Case(state: "open", closedReason: nil, answer: nil, expected: nil),
        Case(state: "answered", closedReason: nil, answer: #"{"values":["terminal"]}"#, expected: "Answered in terminal"),
        Case(state: "answered", closedReason: nil, answer: allowed, expected: "Answered: Approve"),
        Case(state: "answered", closedReason: "used", answer: allowed, expected: "Allowed: ran once"),
        Case(state: "answered", closedReason: "revoked", answer: allowed, expected: "Revoked"),
        Case(state: "answered", closedReason: "expired", answer: allowed, expected: "Expired"),
        Case(state: "expired", closedReason: nil, answer: nil, expected: "Expired"),
        Case(state: "expired", closedReason: "timeout", answer: nil, expected: "Expired"),
    ]

    @Test(arguments: cases) func labelsEveryStateAndReason(_ item: Case) throws {
        let message = try LeoDeniedActionCardTests.card(state: item.state, closedReason: item.closedReason, answer: item.answer)
        #expect(LeoChatClosedLabel.text(for: message) == item.expected)
    }
}
