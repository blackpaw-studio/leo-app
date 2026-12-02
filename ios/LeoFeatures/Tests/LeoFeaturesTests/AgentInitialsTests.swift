import Testing

@testable import LeoFeatures

/// The letters a tile shows for an agent with no emoji.
struct AgentInitialsTests {
    private func initials(_ name: String, displayName: String? = nil) -> String {
        Agent(name: name, displayName: displayName).initials
    }

    @Test func aSingleWordGivesItsFirstLetter() { #expect(initials("trader") == "T") }
    @Test func twoWordsGiveBothFirstLetters() { #expect(initials("leo-app") == "LA") }
    @Test func moreWordsStopAtTwo() { #expect(initials("a-b-c") == "AB") }
    @Test func theDisplayNameWinsOverTheIdentifier() { #expect(initials("x1", displayName: "Home Hub") == "HH") }
    @Test func aNameWithNoLettersFallsBackToAGlyph() { #expect(initials("--") == "?") }
}
