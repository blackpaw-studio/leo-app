import Foundation
import LeoKit

extension LeoMultiSelection {
    /// The carets once `edit` (in the text before it) has landed: offsets
    /// before it stay, offsets at or after its end move by its length change
    /// (an insertion at a caret pushes the caret past it), and offsets inside
    /// the replaced text stay inside the replacement. Carets that meet merge.
    func shifted(by edit: LeoLineEdit) -> LeoMultiSelection {
        let lower = edit.range.lowerBound, upper = edit.range.upperBound
        let inserted = edit.replacement.utf16.count
        let delta = inserted - (upper - lower)
        let map = { (offset: Int) -> Int in
            if offset < lower { return offset }
            if offset >= upper { return offset + delta }
            return min(offset, lower + inserted)
        }
        let moved = carets.map { LeoCaret(anchor: map($0.anchor), head: map($0.head), goalX: $0.goalX) }
        return LeoMultiSelection(moved, primary: moved[primaryIndex])
    }
}
