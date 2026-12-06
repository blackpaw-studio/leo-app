import SwiftTreeSitter
import Testing

@testable import LeoSyntax

@Suite("LeoSyntaxCaptureMap")
struct LeoSyntaxCaptureMapTests {
    /// Every grammar the editor loads, including TSX and Markdown's inline half.
    private static var configurations: [(name: String, configuration: LanguageConfiguration)] {
        var result = LeoSyntaxLanguage.allCases.compactMap { language in
            LeoTreeSitterLanguages.configuration(for: language, fileExtension: nil).map { (language.rawValue, $0) }
        }
        if let tsx = LeoTreeSitterLanguages.configuration(for: .typescript, fileExtension: "tsx") { result.append(("tsx", tsx)) }
        if let inline = LeoTreeSitterLanguages.markdownInlineConfiguration() { result.append(("markdownInline", inline)) }
        return result
    }

    @Test("every capture in every highlights query maps or is deliberately plain")
    func everyCaptureInEveryHighlightsQueryMapsOrIsDeliberatelyPlain() throws {
        #expect(Self.configurations.count == 14)
        var unmapped: [String] = []
        for (name, configuration) in Self.configurations {
            let query = try #require(configuration.queries[.highlights], "\(name) has no highlights query")
            for id in 0..<query.captureCount {
                let capture = try #require(query.captureName(for: id))
                if LeoSyntaxCaptureMap.resolve(capture) == .unmapped { unmapped.append("\(name): @\(capture)") }
            }
        }
        #expect(unmapped.isEmpty, "unmapped captures:\n\(unmapped.joined(separator: "\n"))")
    }

    @Test("a dotted capture falls back to its parent")
    func dottedCaptureFallsBackToParent() {
        #expect(LeoSyntaxCaptureMap.resolve("keyword.control.return") == .token(.keyword))
        #expect(LeoSyntaxCaptureMap.resolve("string.special.url") == .token(.string))
    }

    @Test("an invented capture is unmapped")
    func inventedCaptureIsUnmapped() {
        #expect(LeoSyntaxCaptureMap.resolve("definitely.not.a.capture") == .unmapped)
    }

    @Test("spell-check hints are ignored, not drawn plain")
    func spellHintsAreIgnored() {
        #expect(LeoSyntaxCaptureMap.resolve("spell") == .ignored)
        #expect(LeoSyntaxCaptureMap.resolve("nospell") == .ignored)
    }
}
