import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// A row's height is one line or two by state and otherwise constant: it
/// must not depend on which detail it shows, a pending action, selection, or
/// what the name line carries, so a tool starting must not move the rows
/// below it.
@MainActor
struct LeoAgentRowHeightTests {
    private static let width: CGFloat = 200
    private static let tolerance: CGFloat = 0.5
    private let turn = LeoTurnPreview(text: "Fixed the bug", outcome: .completed)
    private let reason = LeoAttentionReason(kind: .permission, tool: "Bash", detail: "rm -rf build")
    private let usage = LeoAgentUsage(session: LeoUsageTotals(tokens: 12_345, costUSD: 0.42))

    private func variants() -> [(String, LeoAgentRow, String?)] {
        func busy(task: String? = nil, tool: String? = nil, working: Bool = false) -> LeoAgentMetadata {
            LeoAgentMetadata(lastActiveAt: Date(), isWorking: working, task: task, usage: usage, tool: tool)
        }
        func row(
            _ status: LeoAgentStatus = .running, activity: LeoAgentRow.Activity = .idle, attention: LeoAttentionBadge? = nil,
            reason: LeoAttentionReason? = nil, metadata: LeoAgentMetadata? = nil, lastTurn: LeoTurnPreview? = nil,
            compaction: LeoRowCompaction? = nil, template: String? = "claude", brief: LeoAgentBrief? = nil
        ) -> LeoAgentRow {
            LeoAgentRow(
                host: .local, name: "alpha", template: template, status: status, activity: activity, actionDetail: nil,
                attention: attention, attentionReason: reason, metadata: metadata, lastTurn: lastTurn, compaction: compaction, brief: brief
            )
        }
        return [
            // Every state.
            ("needsYou+reason", row(attention: .needsInput, reason: reason), nil),
            ("needsYou", row(attention: .needsInput), nil),
            ("error attention", row(attention: .errored), nil),
            ("error text", row(), "Start failed: no template"),
            ("done", row(attention: .finished), nil),
            ("starting", row(.starting), nil),
            ("stopped", row(.stopped), nil),
            ("unknown", row(.unknown("weird")), nil),
            ("compacting", row(compaction: LeoRowCompaction(trigger: .auto)), nil),
            ("working", row(activity: .working, metadata: busy(working: true)), nil),
            ("idle", row(), nil),
            ("idle with brief", row(brief: LeoAgentBrief(status: "Waiting on review")), nil),
            // Every detail variant.
            ("task", row(metadata: busy(task: "Reading files")), nil),
            ("tool", row(metadata: busy(tool: "Bash")), nil),
            ("preview", row(lastTurn: turn), nil),
            ("fallback bare", row(template: nil), nil),
            ("long task", row(metadata: busy(task: String(repeating: "Reading a very long file name ", count: 6))), nil)
        ]
    }

    @Test func everyRowIsOneLineOrTwoByStateAndConstantWithinThat() {
        let oneLine = 2 * LeoAgentRowMetrics.verticalPadding + LeoAgentRowMetrics.nameLineHeight
        let twoLines = oneLine + LeoAgentRowMetrics.lineSpacing + LeoAgentRowMetrics.detailLineHeight
        for (name, row, error) in variants() {
            let hasSecondLine = LeoAgentRowPresentation(row: row, error: error).hasSecondLine
            let expected = hasSecondLine ? twoLines : oneLine
            let actual = height(row: row, error: error)
            #expect(abs(actual - expected) <= Self.tolerance, "\(name) is \(actual)pt, expected \(expected)pt")
        }
    }

    /// B-351: a refused move's reason reads in full without hovering, wrapping
    /// to two lines at most; a longer one truncates (the tooltip has it all).
    @Test func aLongErrorWrapsToTwoDetailLinesAtMost() {
        let (_, row, _) = variants().first { $0.0 == "idle" }!
        let oneDetail = 2 * LeoAgentRowMetrics.verticalPadding + LeoAgentRowMetrics.nameLineHeight
            + LeoAgentRowMetrics.lineSpacing + LeoAgentRowMetrics.detailLineHeight
        let twoDetail = oneDetail + LeoAgentRowMetrics.detailLineHeight
        let wraps = "Move refused: the destination machine already has an agent named alpha"
        let tooLong = String(repeating: "Move refused: the destination has no room. ", count: 8)
        let wrapped = height(row: row, error: wraps)
        let capped = height(row: row, error: tooLong)
        #expect(abs(wrapped - twoDetail) <= 1, "wrapped error is \(wrapped)pt, expected \(twoDetail)pt")
        #expect(abs(capped - twoDetail) <= 1, "capped error is \(capped)pt, expected \(twoDetail)pt")
    }

    @Test func theWorkingSectionRendersWorkingRowsAsOneLine() {
        let (_, row, _) = variants().first { $0.0 == "working" }!
        let oneLine = 2 * LeoAgentRowMetrics.verticalPadding + LeoAgentRowMetrics.nameLineHeight
        let actual = height(row: row, error: nil, inWorkingSection: true)
        #expect(abs(actual - oneLine) <= Self.tolerance, "working section row is \(actual)pt, expected \(oneLine)pt")
    }

    @Test func selectionAndPendingActionsDoNotChangeTheHeight() {
        let (_, row, _) = variants()[0]
        let baseline = height(row: row, error: nil)
        let selected = height(row: row, error: nil, isSelected: true)
        let pending = height(row: row, error: nil, isPending: true)
        #expect(abs(selected - baseline) <= Self.tolerance, "selected is \(selected)pt, baseline is \(baseline)pt")
        #expect(abs(pending - baseline) <= Self.tolerance, "pending is \(pending)pt, baseline is \(baseline)pt")
    }

    /// Compact (spec 2026-12-02-section-styles): the detail line moves to the
    /// tooltip, so every state is one line. The invariant is "shorter than a
    /// two-line row, and at least the name line", not a pixel value.
    @Test func aCompactRowIsOneLineInEveryState() {
        let nameLine = LeoAgentRowMetrics.nameLineHeight
        for (name, row, error) in variants() {
            let regular = height(row: row, error: error)
            let compact = height(row: row, error: error, isCompact: true)
            #expect(compact <= regular + Self.tolerance, "\(name): compact \(compact)pt, regular \(regular)pt")
            #expect(compact >= nameLine, "\(name): compact \(compact)pt is below the name line \(nameLine)pt")
            #expect(abs(compact - (2 * LeoAgentRowMetrics.verticalPadding + nameLine)) <= Self.tolerance, "\(name): compact is \(compact)pt")
        }
        let (_, busy, _) = variants().first { $0.0 == "needsYou+reason" }!
        #expect(height(row: busy, error: nil, isCompact: true) < height(row: busy, error: nil))
    }

    private func height(
        row: LeoAgentRow, error: String?, isSelected: Bool = false, isPending: Bool = false,
        inWorkingSection: Bool = false, isCompact: Bool = false
    ) -> CGFloat {
        let content = LeoAgentRowContent(
            row: row, error: error, isSelected: isSelected, isPending: isPending, nameHighlights: [],
            inWorkingSection: inWorkingSection, isCompact: isCompact
        )
        return NSHostingView(rootView: content.frame(width: Self.width)).fittingSize.height
    }
}
