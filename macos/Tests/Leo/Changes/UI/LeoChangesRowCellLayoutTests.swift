import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The orange dot sits beside the +/− counts on every row, however long the name is and whatever
/// the cell showed before it was reused.
@MainActor
struct LeoChangesRowCellLayoutTests {
    private static let names = ["A.swift", "File007.swift", "File217.swift", "LeoChangesDiffHostViewController.swift", "x.swift", "File037.swift"]
    /// The dot hugs the counts: the row's spacing, plus the counts label's own slack.
    private static let nearEnough: CGFloat = 14

    private func row(_ name: String, dot: Bool = true, counts: Bool = true) -> LeoChangesRowModel {
        let diff = LeoFileDiff(
            path: "src/mod07/\(name)", oldPath: nil, status: .modified, similarity: nil, oldMode: "100644", newMode: "100644", isBinary: false,
            isSubmodule: false, hunks: [], isValidUTF8: true, oldBlob: nil, newBlob: nil)
        return LeoChangesRowModel(
            file: LeoChangedFile(diff: diff, state: .loaded, additions: counts ? 3 : nil, deletions: counts ? 3 : nil),
            hasUncommittedEdits: dot, commentCount: 0, isViewed: false)
    }

    private func cell(width: CGFloat) -> LeoChangesRowCell {
        let cell = LeoChangesRowCell(identifier: NSUserInterfaceItemIdentifier("row"))
        cell.frame = NSRect(x: 0, y: 0, width: width, height: LeoChangesRowCell.height)
        return cell
    }

    private func gap(_ cell: LeoChangesRowCell) -> CGFloat {
        let frames = cell.dotAndCountsFrames
        return frames.counts.minX - frames.dot.maxX
    }

    @Test(arguments: [300.0, 480.0, 700.0])
    func theDotSitsBesideTheCountsOnEveryRow(width: Double) {
        for name in Self.names {
            let fresh = cell(width: width)
            fresh.show(row(name))
            #expect(gap(fresh) <= Self.nearEnough, "\(name) at \(width)")
        }
    }

    @Test(arguments: [300.0, 480.0, 700.0])
    func aReusedCellPlacesTheDotAsAFreshOneDoes(width: Double) {
        let reused = cell(width: width)
        for name in Self.names + Self.names.reversed() {
            reused.show(row(name))
            #expect(gap(reused) <= Self.nearEnough, "\(name) at \(width)")
            // A row with neither dot nor counts in between, as a filtered list produces.
            reused.show(row(name, dot: false, counts: false))
            _ = reused.dotAndCountsFrames
        }
    }

    /// Git's status arrives after the rows: the dot appears on a cell that was laid out without it.
    @Test(arguments: [300.0, 480.0])
    func aDotThatAppearsLaterStillSitsBesideTheCounts(width: Double) {
        for name in Self.names {
            let cell = cell(width: width)
            cell.show(row(name, dot: false))
            _ = cell.dotAndCountsFrames
            cell.show(row(name))
            #expect(gap(cell) <= Self.nearEnough, "\(name) at \(width), laid out between")
            let other = self.cell(width: width)
            other.show(row(name, dot: false))
            other.show(row(name))
            #expect(gap(other) <= Self.nearEnough, "\(name) at \(width), no layout between")
        }
    }
}
