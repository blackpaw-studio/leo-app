import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor @Suite struct LeoChatCodeBlockCopyTests {
    @Test func copyHandsTheExactCodeTextToTheInjectedPasteboard() {
        let code = "  let a = 1\n\tlet b = \"two\"  \n\nlast"
        var copied: [String] = []
        let block = LeoChatCodeBlock(code: code, isMine: false, copy: { copied.append($0) })
        block.copyCode()
        #expect(copied == [code])
    }
}
