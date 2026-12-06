import Foundation
import Testing
@testable import LeoKit

struct LeoReviewCommentCodingTests {
    private let legacyJSON = """
        {"id":"9F1C0B7E-4F7B-4E43-9B74-3A5E4A3C2A10","path":"a.swift","side":"new","line":2,"lineText":"B",
         "contextBefore":["A"],"contextAfter":["C"],"body":"why?","createdAt":0,"isOutdated":false}
        """

    @Test func aSavedCommentWithNoStateLoadsAsPending() throws {
        let comment = try? JSONDecoder().decode(LeoReviewComment.self, from: Data(legacyJSON.utf8))

        #expect(comment?.state == .pending, "comments saved before drafts existed were all added to the review")
        #expect(comment?.body == "why?")
    }

    @Test func aSavedStateIsKept() throws {
        let json = legacyJSON.replacingOccurrences(of: "\"body\"", with: "\"state\":\"draft\",\"body\"")

        let comment = try JSONDecoder().decode(LeoReviewComment.self, from: Data(json.utf8))

        #expect(comment.state == .draft)
    }
}
