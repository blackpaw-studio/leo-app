import AppKit
import LeoKit

/// The movement commands a multi-cursor view runs at every caret, by the
/// selector AppKit sends (plain moves, and their ⇧ forms, which extend).
enum LeoMultiCursorMoves {
    struct Move: Equatable {
        let movement: LeoCaretMovement
        let extending: Bool
    }

    static let commands: [Selector: Move] = plain.merging(extending) { first, _ in first }

    private static let plain: [Selector: Move] = [
        #selector(NSResponder.moveLeft(_:)): Move(movement: .left, extending: false),
        #selector(NSResponder.moveBackward(_:)): Move(movement: .left, extending: false),
        #selector(NSResponder.moveRight(_:)): Move(movement: .right, extending: false),
        #selector(NSResponder.moveForward(_:)): Move(movement: .right, extending: false),
        #selector(NSResponder.moveUp(_:)): Move(movement: .up, extending: false),
        #selector(NSResponder.moveDown(_:)): Move(movement: .down, extending: false),
        #selector(NSResponder.moveWordLeft(_:)): Move(movement: .wordLeft, extending: false),
        #selector(NSResponder.moveWordBackward(_:)): Move(movement: .wordLeft, extending: false),
        #selector(NSResponder.moveWordRight(_:)): Move(movement: .wordRight, extending: false),
        #selector(NSResponder.moveWordForward(_:)): Move(movement: .wordRight, extending: false),
        #selector(NSResponder.moveToBeginningOfLine(_:)): Move(movement: .lineStart, extending: false),
        #selector(NSResponder.moveToLeftEndOfLine(_:)): Move(movement: .lineStart, extending: false),
        #selector(NSResponder.moveToBeginningOfParagraph(_:)): Move(movement: .lineStart, extending: false),
        #selector(NSResponder.moveToEndOfLine(_:)): Move(movement: .lineEnd, extending: false),
        #selector(NSResponder.moveToRightEndOfLine(_:)): Move(movement: .lineEnd, extending: false),
        #selector(NSResponder.moveToEndOfParagraph(_:)): Move(movement: .lineEnd, extending: false),
        #selector(NSResponder.moveToBeginningOfDocument(_:)): Move(movement: .documentStart, extending: false),
        #selector(NSResponder.moveToEndOfDocument(_:)): Move(movement: .documentEnd, extending: false),
    ]

    private static let extending: [Selector: Move] = [
        #selector(NSResponder.moveLeftAndModifySelection(_:)): Move(movement: .left, extending: true),
        #selector(NSResponder.moveBackwardAndModifySelection(_:)): Move(movement: .left, extending: true),
        #selector(NSResponder.moveRightAndModifySelection(_:)): Move(movement: .right, extending: true),
        #selector(NSResponder.moveForwardAndModifySelection(_:)): Move(movement: .right, extending: true),
        #selector(NSResponder.moveUpAndModifySelection(_:)): Move(movement: .up, extending: true),
        #selector(NSResponder.moveDownAndModifySelection(_:)): Move(movement: .down, extending: true),
        #selector(NSResponder.moveWordLeftAndModifySelection(_:)): Move(movement: .wordLeft, extending: true),
        #selector(NSResponder.moveWordBackwardAndModifySelection(_:)): Move(movement: .wordLeft, extending: true),
        #selector(NSResponder.moveWordRightAndModifySelection(_:)): Move(movement: .wordRight, extending: true),
        #selector(NSResponder.moveWordForwardAndModifySelection(_:)): Move(movement: .wordRight, extending: true),
        #selector(NSResponder.moveToBeginningOfLineAndModifySelection(_:)): Move(movement: .lineStart, extending: true),
        #selector(NSResponder.moveToLeftEndOfLineAndModifySelection(_:)): Move(movement: .lineStart, extending: true),
        #selector(NSResponder.moveToBeginningOfParagraphAndModifySelection(_:)): Move(movement: .lineStart, extending: true),
        #selector(NSResponder.moveToEndOfLineAndModifySelection(_:)): Move(movement: .lineEnd, extending: true),
        #selector(NSResponder.moveToRightEndOfLineAndModifySelection(_:)): Move(movement: .lineEnd, extending: true),
        #selector(NSResponder.moveToEndOfParagraphAndModifySelection(_:)): Move(movement: .lineEnd, extending: true),
        #selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)): Move(movement: .documentStart, extending: true),
        #selector(NSResponder.moveToEndOfDocumentAndModifySelection(_:)): Move(movement: .documentEnd, extending: true),
    ]
}
