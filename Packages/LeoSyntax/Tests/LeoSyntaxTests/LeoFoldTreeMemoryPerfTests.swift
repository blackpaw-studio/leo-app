import Foundation
import SwiftTreeSitter
import Testing

@testable import LeoSyntax

/// What the second (fold) tree-sitter tree costs in memory on the ~5 MB Swift fixture
/// (`scripts/ide-fixtures/make-large-swift.sh 5000000`): the process footprint with folding on
/// versus the same document with its folds query stripped. The spec sets no memory budget, so this
/// records the numbers and asserts only a generous ceiling. Release builds on an idle host only
/// (`LEO_PERF=1 swift test -c release --filter LeoFoldTreeMemoryPerfTests`).
@MainActor
@Suite("LeoFoldEngine memory", .enabled(if: ProcessInfo.processInfo.environment["LEO_PERF"] == "1"))
struct LeoFoldTreeMemoryPerfTests {
    /// Why this ceiling: the fixture is 5 MB of text; a parse tree is a small multiple of that. A tree
    /// ten times the text would mean the second tree is retaining something it should not. It is a
    /// tripwire, not a budget.
    private static let ceilingBytes = 150 * 1_000_000

    private static func fixture() throws -> String {
        // Tests/LeoSyntaxTests/<file> → the repo root is five levels up.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("leo-fold-mem-\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: output) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [root.appendingPathComponent("scripts/ide-fixtures/make-large-swift.sh").path, "5000000", output.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return try String(contentsOf: output, encoding: .utf8)
    }

    /// The process's physical footprint (what Activity Monitor calls Memory).
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    private static func megabytes(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_000_000) }

    @Test("the fold tree's footprint on 5 MB, folds on versus off")
    func foldTreeFootprint() async throws {
        let text = try Self.fixture()
        let full = try #require(LeoTreeSitterLanguages.configuration(for: .swift, fileExtension: "swift"))
        var queries = full.queries
        queries[.custom("folds")] = nil
        let stripped = LanguageConfiguration(full.language, name: full.name, queries: queries)
        let length = text.utf16.count

        let baseline = Self.footprint()
        let off = try #require(LeoTreeSitterDocument(configuration: stripped, language: .swift, content: { text }, onInvalidate: { _ in }))
        off.didChange(in: NSRange(location: 0, length: 0), delta: length)
        _ = await off.foldRanges(in: nil)
        let withFoldsOff = Self.footprint()

        let on = try #require(LeoTreeSitterDocument(configuration: full, language: .swift, content: { text }, onInvalidate: { _ in }))
        on.didChange(in: NSRange(location: 0, length: 0), delta: length)
        // A viewport-sized query parses the tree but caches no ranges: the tree and the line index.
        _ = await on.foldRanges(in: 60_000..<60_050)
        let viewportOnly = Self.footprint()
        let whole = await on.foldRanges(in: nil)
        let withFoldsOn = Self.footprint()

        let treeDelta = viewportOnly - withFoldsOff
        let totalDelta = withFoldsOn - withFoldsOff
        print("LEO_PERF fold-tree memory: baseline \(Self.megabytes(baseline)), folds off \(Self.megabytes(withFoldsOff))")
        print("LEO_PERF fold-tree memory: folds on, viewport query only \(Self.megabytes(viewportOnly)) (tree + line index: +\(Self.megabytes(treeDelta)))")
        print("LEO_PERF fold-tree memory: folds on, whole-document ranges cached \(Self.megabytes(withFoldsOn)) (+\(Self.megabytes(totalDelta)) over off; \(whole.count) ranges)")
        #expect(whole.count > 20_000)
        #expect(totalDelta < Self.ceilingBytes)
        withExtendedLifetime((off, on)) {}
    }
}
