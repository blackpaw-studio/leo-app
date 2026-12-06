import Foundation

/// The outcome of a search over a snapshot of the text.
enum LeoEditorFindResult: Equatable, Sendable {
    /// No query.
    case empty
    /// `ranges` in document order; `isCapped` when there were more than
    /// `LeoFindMatcher.cap` (the count shows "10,000+").
    case matches(ranges: [NSRange], isCapped: Bool)
    /// The pattern didn't compile.
    case invalid(String)

    var ranges: [NSRange] {
        if case .matches(let ranges, _) = self { return ranges }
        return []
    }

    /// "2 of 3", "No results", "10,000+", or the error.
    func summary(current: Int?) -> String {
        switch self {
        case .empty: return ""
        case .invalid: return "Invalid pattern"
        case .matches(let ranges, let isCapped):
            if ranges.isEmpty { return "No results" }
            let total = isCapped ? "\(LeoFindMatcher.cap.formatted())+" : ranges.count.formatted()
            guard let current else { return total }
            return "\(current + 1) of \(total)"
        }
    }
}

enum LeoFindMatcher {
    static let cap = 10_000

    /// Every non-empty match of `query` in `text`, stopping at the cap or on
    /// task cancellation (a cancelled search returns what it had; its caller
    /// has moved on).
    static func search(_ query: LeoFindQuery, in text: String, limit: Int = cap) -> LeoEditorFindResult {
        let regex: NSRegularExpression?
        do {
            regex = try query.regularExpression()
        } catch {
            return .invalid(error.localizedDescription)
        }
        guard let regex else { return .empty }
        let nsText = text as NSString
        var ranges: [NSRange] = []
        var isCapped = false
        regex.enumerateMatches(in: text, range: NSRange(location: 0, length: nsText.length)) { match, _, stop in
            guard let range = match?.range, range.length > 0 else { return }
            if Task.isCancelled || ranges.count == limit {
                isCapped = ranges.count == limit
                stop.pointee = true
                return
            }
            ranges.append(range)
        }
        return .matches(ranges: ranges, isCapped: isCapped)
    }

    /// `search` off the main actor, cancelled with the calling task.
    static func searchOffMain(_ query: LeoFindQuery, in text: String) async -> LeoEditorFindResult {
        let task = Task.detached(priority: .userInitiated) { search(query, in: text) }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// The replacement for `range` of `text` under `query`, expanding `$n`
    /// from the match. nil when the range no longer matches.
    static func replacement(for range: NSRange, of text: String, query: LeoFindQuery, with replacement: String) -> String? {
        guard let regex = try? query.regularExpression(),
              let match = regex.firstMatch(in: text, options: [.anchored, .withTransparentBounds, .withoutAnchoringBounds], range: range), match.range == range else { return nil }
        return regex.replacementString(for: match, in: text, offset: 0, template: query.template(for: replacement))
    }

    /// Every match with its replacement (`$n` expanded), in one pass and
    /// without the count's cap. Empty for no query or a broken pattern.
    static func replacements(for query: LeoFindQuery, in text: String, with replacement: String) -> [(range: NSRange, replacement: String)] {
        guard let regex = try? query.regularExpression() else { return [] }
        let template = query.template(for: replacement)
        var pairs: [(NSRange, String)] = []
        regex.enumerateMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) { match, _, _ in
            guard let match, match.range.length > 0 else { return }
            pairs.append((match.range, regex.replacementString(for: match, in: text, offset: 0, template: template)))
        }
        return pairs
    }
}
