import Testing

@testable import Ghostty
@testable import LeoKit

/// What a tile in a tiles section shows: the agent's emoji (initials without
/// one), a status dot, a dimmed look when stopped, and the name and detail as
/// its tooltip.
struct LeoAgentTilePresentationTests {
    private func row(
        _ name: String, displayName: String? = nil, status: LeoAgentStatus = .running, activity: LeoAgentRow.Activity = .idle,
        attention: LeoAttentionBadge? = nil, emoji: String? = nil
    ) -> LeoAgentRow {
        LeoAgentRow(
            host: .local, name: name, displayName: displayName, template: nil, status: status, activity: activity, actionDetail: nil,
            attention: attention, appearance: emoji.map { LeoAgentAppearance(emoji: $0, color: nil) }
        )
    }

    @Test func showsTheEmojiElseUpToTwoInitials() {
        #expect(LeoAgentTilePresentation(row: row("home", emoji: "🏠"), error: nil).glyph == .emoji("🏠"))
        #expect(LeoAgentTilePresentation(row: row("home-assistant"), error: nil).glyph == .initials("HA"))
        #expect(LeoAgentTilePresentation(row: row("trader"), error: nil).glyph == .initials("T"))
        #expect(LeoAgentTilePresentation(row: row("a", displayName: "Weather Bot Prime"), error: nil).glyph == .initials("WB"))
    }

    @Test func theStatusDotFollowsRunningWorkingAndStopped() {
        #expect(LeoAgentTilePresentation(row: row("a"), error: nil).dot == .running)
        #expect(LeoAgentTilePresentation(row: row("a", activity: .working), error: nil).dot == .working)
        #expect(LeoAgentTilePresentation(row: row("a", status: .stopped), error: nil).dot == .stopped)
    }

    @Test func aStoppedAgentIsDimmed() {
        #expect(LeoAgentTilePresentation(row: row("a", status: .stopped), error: nil).isDimmed)
        #expect(!LeoAgentTilePresentation(row: row("a"), error: nil).isDimmed)
    }

    @Test func attentionBadgesFollowTheRowsAttention() {
        #expect(LeoAgentTilePresentation(row: row("a", attention: .needsInput), error: nil).badge == .needsInput)
        #expect(LeoAgentTilePresentation(row: row("a", attention: .errored), error: nil).badge == .error)
        // A finished agent gets no badge: long-lived assistants sit in `.done`, and a dot read as "unread".
        #expect(LeoAgentTilePresentation(row: row("a", attention: .finished), error: nil).badge == nil)
        #expect(LeoAgentTilePresentation(row: row("a"), error: nil).badge == nil)
    }

    @Test func theTooltipIsTheNameThenTheDetailLine() {
        let tile = LeoAgentTilePresentation(row: row("a", displayName: "Alpha"), error: nil)
        #expect(tile.help.hasPrefix("Alpha\n"))
        #expect(tile.help.count > "Alpha\n".count)
    }
}
