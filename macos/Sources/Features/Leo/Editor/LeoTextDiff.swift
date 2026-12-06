import Foundation

/// The smallest single edit that turns one text into another: what is left
/// once the common head and tail (in UTF-16 units) are set aside.
enum LeoTextDiff {
    struct Change: Equatable {
        /// What to replace, in the old text.
        let old: NSRange
        /// What replaces it, in the new text.
        let new: NSRange

        var isEmpty: Bool { old.length == 0 && new.length == 0 }
    }

    /// Never splits a surrogate pair: a head or tail that would end inside
    /// one gives that pair up to the change.
    static func change(from old: NSString, to new: NSString) -> Change {
        let limit = min(old.length, new.length)
        var head = old.commonPrefix(with: new as String, options: .literal).utf16.count
        if head > 0, head < limit || head < old.length || head < new.length, isHighSurrogate(old.character(at: head - 1)) { head -= 1 }
        var tail = 0
        while tail < limit - head, old.character(at: old.length - 1 - tail) == new.character(at: new.length - 1 - tail) { tail += 1 }
        if tail > 0, isLowSurrogate(old.character(at: old.length - tail)) { tail -= 1 }
        return Change(
            old: NSRange(location: head, length: old.length - head - tail),
            new: NSRange(location: head, length: new.length - head - tail)
        )
    }

    private static func isHighSurrogate(_ unit: unichar) -> Bool { (0xD800...0xDBFF).contains(unit) }
    private static func isLowSurrogate(_ unit: unichar) -> Bool { (0xDC00...0xDFFF).contains(unit) }
}
