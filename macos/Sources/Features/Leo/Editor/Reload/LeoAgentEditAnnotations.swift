import AppKit
import Combine
import LeoKit

/// The lines of one document an agent changed (engine spec: agent-change
/// annotation), kept in step with every later edit of its buffer: a range
/// moves with the lines above it and goes once an edit touches it. One per
/// document, shared by its views; each clean reload adds the lines it changed.
@MainActor
final class LeoAgentEditAnnotations {
    private(set) var annotations = LeoLineAnnotations()
    /// Sent after `annotations` changed.
    let changes = PassthroughSubject<Void, Never>()
    /// Who a new range is marked as and when: set by the views showing the
    /// document (they belong to one row, so they agree).
    var stamp: @MainActor () -> (writer: String, date: Date) = { ("", Date()) }

    private weak var buffer: LeoEditorBuffer?
    /// The buffer's line index as of the last edit seen: the edit's "before".
    private var lines: LeoLineIndex
    private var subscriptions: Set<AnyCancellable> = []

    init(buffer: LeoEditorBuffer, reloads: AnyPublisher<LeoReloadReport, Never>) {
        self.buffer = buffer
        lines = buffer.lineIndex
        buffer.textEdits.sink { [weak self] edit in self?.textDidEdit(edit) }.store(in: &subscriptions)
        reloads.sink { [weak self] report in self?.record(report) }.store(in: &subscriptions)
    }

    /// The newest range covering `line`, if any.
    func annotation(onLine line: Int) -> LeoLineAnnotations.Range? {
        annotations.ranges.filter { $0.lines.contains(line) }.max { $0.timestamp < $1.timestamp }
    }

    /// The reload's changed lines become the agent's. A huge file or a diff
    /// past the cap marks nothing.
    private func record(_ report: LeoReloadReport) {
        guard !report.isHuge, let diff = report.reloadDiff, !diff.isTooLarge else { return }
        let (writer, date) = stamp()
        let added = diff.changedNewLines.filter { !$0.isEmpty }.map { LeoLineAnnotations.Range(lines: $0, agent: writer, timestamp: date) }
        guard !added.isEmpty else { return }
        annotations = LeoLineAnnotations(ranges: annotations.ranges + added)
        changes.send()
    }

    private func textDidEdit(_ edit: LeoTextEditObserver.Edit) {
        guard let buffer else { return }
        let before = lines
        lines = buffer.lineIndex
        guard !annotations.ranges.isEmpty else { return }
        let next = Self.lineEdit(edit, before: before, text: buffer.textStorage.mutableString)
            .map { annotations.applying($0, in: before) } ?? LeoLineAnnotations()
        guard next != annotations else { return }
        annotations = next
        changes.send()
    }

    /// `edit` (its range in the text after it) as a replacement in the text
    /// before it; nil when it doesn't fit that text (everything then goes).
    private static func lineEdit(_ edit: LeoTextEditObserver.Edit, before: LeoLineIndex, text: NSString) -> LeoLineEdit? {
        let replaced = edit.range.length - edit.delta
        guard replaced >= 0, edit.range.location + replaced <= before.length, NSMaxRange(edit.range) <= text.length else { return nil }
        return LeoLineEdit(range: edit.range.location..<(edit.range.location + replaced), replacement: text.substring(with: edit.range))
    }
}
