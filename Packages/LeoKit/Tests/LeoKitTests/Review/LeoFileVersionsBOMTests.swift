import Foundation
import Testing

@testable import LeoKit

struct LeoFileVersionsBOMTests {
    static let bomData = Data([0xEF, 0xBB, 0xBF]) + Data("first\nsecond\n".utf8)

    @Test func decoderKeepsALeadingBOMAndFlagsInvalidBytes() {
        let bom = LeoTextDecoding.decode(Self.bomData)
        #expect(bom.text.hasPrefix("\u{FEFF}first"))
        #expect(bom.isValidUTF8)
        let bad = LeoTextDecoding.decode(Data([0x61, 0xFF]))
        #expect(bad.text == "a\u{FFFD}")
        #expect(!bad.isValidUTF8)
    }

    @Test func aBOMBlobKeepsU_FEFFAndEqualsWhatTheEditorLoads() {
        let blob = LeoFileBlob(Self.bomData)
        #expect(blob == .text(LeoTextDecoding.decode(Self.bomData).text))
        #expect(blob.text?.unicodeScalars.first == "\u{FEFF}")
        // Same text as the buffer, so a recompute against it shows no line-1 hunk.
        #expect(blob.text.map { try? LeoHunkBuilder.hunks(old: $0, new: $0) } == .some(.hunks([])))
    }

    @Test func invalidUTF8BlobIsUndecodable() {
        #expect(LeoFileBlob(Data([0xFF, 0xFE])) == .undecodable)
    }
}
