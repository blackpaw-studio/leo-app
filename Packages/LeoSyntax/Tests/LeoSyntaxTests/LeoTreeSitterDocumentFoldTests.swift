import Foundation
import Testing

@testable import LeoSyntax

/// Fold ranges come from the parse tree (the grammar's `folds.scm`, Leo's Python one, or a bracket
/// fallback), off the main actor, once per buffer revision.
@MainActor
@Suite("LeoTreeSitterDocument folds")
struct LeoTreeSitterDocumentFoldTests {
    private final class Box {
        var text: String
        init(_ text: String) { self.text = text }
    }

    typealias Fold = LeoTreeSitterDocument.FoldRange

    private func document(_ box: Box, _ language: LeoSyntaxLanguage, _ fileExtension: String) throws -> LeoTreeSitterDocument {
        try #require(LeoTreeSitterDocument(
            language: language, fileExtension: fileExtension, content: { box.text }, onInvalidate: { _ in }))
    }

    private func folds(_ text: String, _ language: LeoSyntaxLanguage, _ fileExtension: String) async throws -> [Fold] {
        await try document(Box(text), language, fileExtension).foldRanges(in: nil)
    }

    @Test("a Swift type, function, array literal and trailing closure each fold from their header line")
    func swiftTypeFuncClosureAndArrayFold() async throws {
        let source = """
        struct A {
            func f() {
                let xs = [
                    1,
                    2,
                ]
                items.map { x in
                    x + 1
                }
            }
        }
        """
        let folds = try await folds(source, .swift, "swift")
        #expect(folds == [
            Fold(startLine: 0, endLine: 10, closingLineText: "}"),
            Fold(startLine: 1, endLine: 9, closingLineText: "}"),
            Fold(startLine: 2, endLine: 5, closingLineText: "]"),
            Fold(startLine: 6, endLine: 8, closingLineText: "}"),
        ])
    }

    @Test("grammars without a folds.scm fold on matching brackets", arguments: [
        (LeoSyntaxLanguage.go, "go", "func main() {\n\tx := 1\n}\n", [Fold(startLine: 0, endLine: 2, closingLineText: "}")]),
        (.typescript, "ts", "function f() {\n  return [\n    1,\n  ]\n}\n", [
            Fold(startLine: 0, endLine: 4, closingLineText: "}"), Fold(startLine: 1, endLine: 3, closingLineText: "]"),
        ]),
        (.json, "json", "{\n  \"a\": [\n    1\n  ]\n}\n", [
            Fold(startLine: 0, endLine: 4, closingLineText: "}"), Fold(startLine: 1, endLine: 3, closingLineText: "]"),
        ]),
    ])
    func bracketFallback(language: LeoSyntaxLanguage, fileExtension: String, source: String, expected: [Fold]) async throws {
        #expect(try await folds(source, language, fileExtension) == expected)
    }

    @Test("a node that only contains a bracket pair, with `{` not its first token, does not fold from its own line")
    func bracketMustBeTheNodesFirstChild() async throws {
        // The switch statement's own children are `switch`, `x`, `{`, the cases and `}`: `{` is
        // not first, so only an unanchored pattern would fold it from line 0.
        let source = "package p\nfunc f(x int) {\n\tswitch\n\tx {\n\tcase 1:\n\t\tg()\n\t}\n}\n"
        let folds = try await folds(source, .go, "go")
        #expect(folds == [Fold(startLine: 1, endLine: 7, closingLineText: "}")])
    }

    @Test("a node that sits on one line never folds")
    func singleLineNodesNeverFold() async throws {
        let source = "struct A { var x = [1, 2] }\nfunc f() { }\nlet t = (1, 2)\n"
        #expect(try await folds(source, .swift, "swift").isEmpty)
        #expect(try await folds("{ \"a\": [1, 2] }\n", .json, "json").isEmpty)
    }

    @Test("a viewport query returns the whole-document ranges that touch those lines")
    func viewportQueryMatchesWholeDocumentSlice() async throws {
        let source = (0..<6).map { "func f\($0)() {\n    work()\n}\n" }.joined()
        let document = try document(Box(source), .swift, "swift")
        let whole = await document.foldRanges(in: nil)
        #expect(whole.count == 6)
        let viewport = await document.foldRanges(in: 4..<9)
        #expect(viewport == whole.filter { $0.startLine < 9 && $0.endLine >= 4 })
        #expect(viewport.map(\.startLine) == [3, 6])
    }

    @Test("a viewport asked before any whole-document pass queries only those lines, and matches the whole set")
    func viewportFirstMatchesWholeDocumentSlice() async throws {
        let source = (0..<6).map { "func f\($0)() {\n    work()\n}\n" }.joined()
        let viewportDocument = try document(Box(source), .swift, "swift")
        let viewport = await viewportDocument.foldResult(in: 4..<9)
        #expect(!viewport.isStale)
        #expect(viewport.ranges.map(\.startLine) == [3, 6])
        #expect(viewportDocument.folds.computationCount == 0)

        let whole = try await document(Box(source), .swift, "swift").foldRanges(in: nil)
        #expect(viewport.ranges == whole.filter { $0.startLine < 9 && $0.endLine >= 4 })
    }

    @Test("after edits the incrementally updated tree gives the ranges a fresh parse of the same text gives")
    func incrementalTreeMatchesFreshParse() async throws {
        let box = Box("struct A {\n    func f() {\n        work()\n    }\n}\n")
        let document = try document(box, .swift, "swift")
        _ = await document.foldRanges(in: nil)
        func replace(_ range: NSRange, with replacement: String) {
            document.willChange(in: range)
            box.text = (box.text as NSString).replacingCharacters(in: range, with: replacement)
            document.didChange(in: range, delta: (replacement as NSString).length - range.length)
        }
        replace(NSRange(location: 0, length: 0), with: "// header\nenum E {\n    case a\n}\n")
        replace(NSRange(location: (box.text as NSString).range(of: "work()").location, length: 6), with: "items.map { x in\n            x\n        }")
        replace((box.text as NSString).range(of: "    case a\n"), with: "")

        let incremental = await document.foldRanges(in: nil)
        let fresh = try await self.document(Box(box.text), .swift, "swift").foldRanges(in: nil)
        #expect(!incremental.isEmpty)
        #expect(incremental == fresh)
        #expect(await document.foldRanges(in: 3..<6) == fresh.filter { $0.startLine < 6 && $0.endLine >= 3 })
    }

    @Test("the ranges are cached per revision and recomputed after an edit")
    func cacheInvalidatesOnReparse() async throws {
        let box = Box("func one() {\n    work()\n}\n")
        let document = try document(box, .swift, "swift")
        let first = await document.foldRanges(in: nil)
        _ = await document.foldRanges(in: 0..<1)
        #expect(document.folds.computationCount == 1)
        let end = (box.text as NSString).length
        let suffix = "func two() {\n    work()\n}\n"
        document.willChange(in: NSRange(location: end, length: 0))
        box.text += suffix
        document.didChange(in: NSRange(location: end, length: 0), delta: (suffix as NSString).length)
        let second = await document.foldRanges(in: nil)
        #expect(first.map(\.startLine) == [0])
        #expect(second.map(\.startLine) == [0, 3])
        #expect(document.folds.computationCount == 2)
    }

    @Test("Python def, class and if/else blocks fold through their last body line")
    func pythonDefClassIfBlocksFold() async throws {
        let source = """
        class A:
            def f(self, x):
                if x:
                    return 1
                else:
                    return 2

        for i in range(3):
            print(i)
        """
        let folds = try await folds(source, .python, "py")
        #expect(folds == [
            Fold(startLine: 0, endLine: 5, closingLineText: ""),
            Fold(startLine: 1, endLine: 5, closingLineText: ""),
            Fold(startLine: 2, endLine: 5, closingLineText: ""),
            Fold(startLine: 4, endLine: 5, closingLineText: ""),
            Fold(startLine: 7, endLine: 8, closingLineText: ""),
        ])
    }
}
