import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoViewedSetTests {
    @Test func aMarkHoldsOnlyForTheContentItWasMadeAt() {
        var set = LeoViewedSet()
        set.mark(path: "a.swift", content: "blob:111")

        #expect(set.contains(path: "a.swift", content: "blob:111"))
        #expect(!set.contains(path: "a.swift", content: "blob:222"))
        #expect(!set.contains(path: "b.swift", content: "blob:111"))
    }

    @Test func pruningDropsMarksWhoseContentChangedAndKeepsTheRest() {
        var set = LeoViewedSet()
        set.mark(path: "a", content: "1")
        set.mark(path: "b", content: "1")
        set.mark(path: "gone", content: "1")

        set.prune(current: ["a": "2", "b": "1"])

        #expect(!set.contains(path: "a", content: "1"))
        #expect(!set.contains(path: "a", content: "2"))
        #expect(set.contains(path: "b", content: "1"))
        #expect(set.contains(path: "gone", content: "1"))
    }

    @Test func unmarkRemovesTheMark() {
        var set = LeoViewedSet()
        set.mark(path: "a", content: "1")
        set.unmark(path: "a")
        #expect(!set.contains(path: "a", content: "1"))
    }

    @Test func theContentIdFollowsTheNewSideBlobWhenGitReportsOne() throws {
        let a = LeoChangesFixtures.loaded("f", newBlob: "1234567")
        let b = LeoChangesFixtures.loaded("f", new: ["totally", "different"], newBlob: "1234567")
        let c = LeoChangesFixtures.loaded("f", newBlob: "7654321")

        #expect(try #require(LeoViewedContent.id(for: a, binarySize: nil)) == LeoViewedContent.id(for: b, binarySize: nil))
        #expect(LeoViewedContent.id(for: a, binarySize: nil) != LeoViewedContent.id(for: c, binarySize: nil))
    }

    @Test func withoutABlobTheContentIdHashesTheShownDiff() throws {
        let a = LeoChangesFixtures.loaded("f", new: ["a", "B", "c"], newBlob: "0000000")
        let same = LeoChangesFixtures.loaded("f", new: ["a", "B", "c"], newBlob: nil)
        let edited = LeoChangesFixtures.loaded("f", new: ["a", "BB", "c"], newBlob: nil)

        #expect(LeoViewedContent.id(for: a, binarySize: nil) == LeoViewedContent.id(for: same, binarySize: nil))
        #expect(LeoViewedContent.id(for: a, binarySize: nil) != LeoViewedContent.id(for: edited, binarySize: nil))
        #expect(LeoViewedContent.id(for: a, binarySize: nil) != nil)
    }

    @Test func aFileWhoseDiffIsNotLoadedHasNoContentId() {
        #expect(LeoViewedContent.id(for: LeoChangesFixtures.listed("f"), binarySize: nil) == nil)
    }

    @Test func aBinaryIdIsItsSizeAndIgnoresBlobs() throws {
        let a = LeoChangesFixtures.loaded("img.png", binary: true, newBlob: "1111111")
        let other = LeoChangesFixtures.loaded("img.png", binary: true, newBlob: "2222222")

        #expect(LeoViewedContent.id(for: a, binarySize: 14_000) == LeoViewedContent.id(for: other, binarySize: 14_000))
        #expect(LeoViewedContent.id(for: a, binarySize: 14_000) != LeoViewedContent.id(for: a, binarySize: 14_001))
    }
}
