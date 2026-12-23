import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoDispatchPopoverKeysTests {
    typealias Keys = LeoDispatchPopoverKeys

    private static let agent = LeoAgentRow.ID(host: .local, name: "a")

    private static func ref(_ id: String) -> LeoDispatchRef { LeoDispatchRef(host: .local, id: id) }

    private static let rows = ["1", "2", "3"].map(ref)

    private func press(
        _ key: Keys.Key, openable: LeoAgentRow.ID? = agent, keyboard: Bool = true,
        highlight: String? = "2", rows: [LeoDispatchRef] = rows
    ) -> Keys.Outcome {
        Keys.outcome(
            for: key, openable: openable, isKeyboardOpen: keyboard, highlight: highlight.map(Self.ref), rows: rows)
    }

    @Test func rightOpensTheSelectedAgentsDispatches() {
        #expect(press(.right, keyboard: false) == .open(Self.agent))
        #expect(press(.right, openable: nil, keyboard: false) == .passThrough)
    }

    @Test(arguments: [Keys.Key.up, .down, .left, .returnKey])
    func otherKeysKeepTheSidebarsMeaningUnlessTheKeyboardOpenedIt(key: Keys.Key) {
        #expect(press(key, keyboard: false) == .passThrough)
    }

    @Test func upAndDownMoveTheHighlightAndStopAtTheEnds() {
        #expect(press(.up) == .highlight(Self.ref("1")))
        #expect(press(.down) == .highlight(Self.ref("3")))
        #expect(press(.up, highlight: "1") == .highlight(Self.ref("1")))
        #expect(press(.down, highlight: "3") == .highlight(Self.ref("3")))
    }

    @Test func returnOpensAndLeftCloses() {
        #expect(press(.returnKey) == .activate(Self.ref("2")))
        #expect(press(.left) == .close)
        #expect(press(.right) == .stay)
    }

    @Test(arguments: [Keys.Key.up, .down, .returnKey])
    func withNothingToOpenTheKeysDoNothing(key: Keys.Key) {
        #expect(press(key, highlight: nil, rows: []) == .stay)
    }

    @Test func anEndedHighlightGoesToTheNextRowElseTheLast() {
        let (one, two, three) = (Self.ref("1"), Self.ref("2"), Self.ref("3"))
        #expect(Keys.highlight(two, from: Self.rows, to: [one, two, three]) == two)
        #expect(Keys.highlight(two, from: Self.rows, to: [one, three]) == three)
        #expect(Keys.highlight(three, from: Self.rows, to: [one, two]) == two)
        #expect(Keys.highlight(two, from: Self.rows, to: []) == nil)
        #expect(Keys.highlight(nil, from: Self.rows, to: [one]) == nil)
    }
}
