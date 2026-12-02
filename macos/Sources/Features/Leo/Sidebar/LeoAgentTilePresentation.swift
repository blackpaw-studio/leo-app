import Foundation
import LeoKit

/// What a tile in a tiles section shows. Pure, from the same row state the
/// two-line row reads, so a tile never disagrees with it.
struct LeoAgentTilePresentation: Equatable {
    enum Glyph: Equatable {
        case emoji(String)
        case initials(String)
    }

    enum Dot: Equatable { case running, working, stopped }

    enum Badge: Equatable { case needsInput, error, finished }

    let glyph: Glyph
    let dot: Dot
    let badge: Badge?
    /// A stopped agent is dimmed.
    let isDimmed: Bool
    let accent: LeoAppearanceColor?
    /// The hover: the name, then the detail line.
    let help: String
    let accessibilityLabel: String

    init(row: LeoAgentRow, error: String?) {
        let presentation = LeoAgentRowPresentation(row: row, error: error)
        let state = presentation.state.state
        if let emoji = presentation.leadingEmoji, !emoji.isEmpty {
            glyph = .emoji(emoji)
        } else {
            glyph = .initials(Self.initials(of: row.displayName))
        }
        switch state {
        case .working, .compacting: dot = .working
        case .stopped, .unknown, .moved: dot = .stopped
        default: dot = .running
        }
        switch state {
        case .needsYou: badge = .needsInput
        case .error: badge = .error
        case .done: badge = .finished
        default: badge = nil
        }
        isDimmed = presentation.isNameDimmed
        accent = presentation.barColor
        help = [row.displayName, presentation.detail.text].filter { !$0.isEmpty }.joined(separator: "\n")
        accessibilityLabel = presentation.accessibilityLabel(name: row.displayName)
    }

    /// Up to two letters: the first of each of the first two words.
    static func initials(of name: String) -> String {
        let words = name.split { !$0.isLetter && !$0.isNumber }
        let letters = String(words.prefix(2).compactMap(\.first))
        return (letters.isEmpty ? String(name.prefix(1)) : letters).uppercased()
    }
}
