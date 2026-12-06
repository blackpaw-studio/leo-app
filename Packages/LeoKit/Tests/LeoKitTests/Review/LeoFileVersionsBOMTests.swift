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

    @Test func aBOMBlobKeepsU_FEFF() {
        #expect(LeoFileBlob(Self.bomData).text?.unicodeScalars.first == "\u{FEFF}")
    }

    @Test func invalidUTF8BlobIsUndecodable() {
        #expect(LeoFileBlob(Data([0xFF, 0xFE])) == .undecodable)
    }
}
