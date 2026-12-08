import Testing

@testable import LeoKit

struct LeoEditorStatusTests {
    private func status(cursors: Int = 1, branch: String? = "main") -> LeoEditorStatus {
        LeoEditorStatus(
            branch: branch, machine: "This Mac", line: 12, column: 5, indentation: .spaces(4), lineEndings: .lf,
            language: "Swift", cursorCount: cursors)
    }

    @Test func machineTextNamesTheTransport() {
        #expect(LeoEditorStatus.machineText(host: .local, isOffline: false) == "This Mac")
        #expect(LeoEditorStatus.machineText(host: .remote("hera"), isOffline: false) == "hera · SFTP")
        #expect(LeoEditorStatus.machineText(host: .remote("hera"), isOffline: true) == "hera · offline")
    }

    @Test func pendingOfflineText() {
        #expect(
            LeoEditorStatus.machineText(host: .remote("hera"), isOffline: true, isPendingSave: true)
                == "hera · offline · Unsaved · saves on reconnect")
        // A save only goes pending for a remote file; This Mac never reads as pending.
        #expect(LeoEditorStatus.machineText(host: .local, isOffline: false, isPendingSave: true) == "This Mac")
        #expect(LeoEditorStatus.machineText(host: .remote("hera"), isOffline: true, isPendingSave: false) == "hera · offline")
    }

    @Test func segmentsRunBranchMachineCursorsPositionIndentEncodingEndingsLanguage() {
        #expect(status(cursors: 3).segments == [
            "main", "This Mac", "3 cursors", "Ln 12, Col 5", "Spaces: 4", "UTF-8", "LF", "Swift",
        ])
    }

    @Test func aDiskWarningSitsRightAfterTheMachine() {
        var conflicted = status()
        conflicted.warning = .changedOnDisk
        #expect(conflicted.segments.prefix(3) == ["main", "This Mac", "Changed on disk · not saved"])
        var deleted = status(branch: nil)
        deleted.warning = .deletedOnDisk
        #expect(deleted.segments.prefix(2) == ["This Mac", "Deleted on disk · not saved"])
    }

    @Test func warningForTheDiskStateOnlyWhenTheBufferHoldsEdits() {
        #expect(LeoEditorStatus.Warning(isChangedOnDisk: true, isDeletedOnDisk: false, isDirty: true) == .changedOnDisk)
        #expect(LeoEditorStatus.Warning(isChangedOnDisk: false, isDeletedOnDisk: true, isDirty: true) == .deletedOnDisk)
        // A clean buffer follows the disk (changed) or has nothing unsaved to lose (deleted).
        #expect(LeoEditorStatus.Warning(isChangedOnDisk: false, isDeletedOnDisk: true, isDirty: false) == nil)
        #expect(LeoEditorStatus.Warning(isChangedOnDisk: false, isDeletedOnDisk: false, isDirty: true) == nil)
    }

    @Test func noWarningLeavesTheSegmentsAlone() {
        #expect(status().segments == ["main", "This Mac", "Ln 12, Col 5", "Spaces: 4", "UTF-8", "LF", "Swift"])
    }

    @Test func oneCursorIsNotShown() {
        #expect(!status(cursors: 1).segments.contains { $0.contains("cursor") })
    }

    @Test func noBranchOmitsTheSegment() {
        #expect(status(branch: nil).segments.first == "This Mac")
    }

    @Test func positionIsOneBasedLineAndColumn() {
        let index = LeoLineIndex("ab\ncd")
        #expect(LeoEditorStatus.position(of: 0, in: index) == (1, 1))
        #expect(LeoEditorStatus.position(of: 4, in: index) == (2, 2))
        #expect(LeoEditorStatus.position(of: 5, in: index) == (2, 3))
    }

    @Test func aTrailingNewlineOpensAnEmptyLastLine() {
        let index = LeoLineIndex("ab\n")
        #expect(LeoEditorStatus.position(of: 3, in: index) == (2, 1))
    }

    @Test func columnCountsFromTheLineStartAcrossCRLF() {
        let index = LeoLineIndex("a\r\nbc")
        #expect(LeoEditorStatus.position(of: 3, in: index) == (2, 1))
        #expect(LeoEditorStatus.position(of: 4, in: index) == (2, 2))
    }

    @Test func positionPastTheEndIsClamped() {
        let index = LeoLineIndex("ab")
        #expect(LeoEditorStatus.position(of: 99, in: index) == (1, 3))
    }
}
