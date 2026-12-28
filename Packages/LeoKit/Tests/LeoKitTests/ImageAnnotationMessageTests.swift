import Testing

@testable import LeoKit

struct ImageAnnotationMessageTests {
    @Test(arguments: [
        ("", ["a.png"], "Marked up a.png"),
        (" \n ", ["a.png", "b.jpg"], "Marked up 2 images"),
        ("look here", ["a.png"], "look here"),
        ("", ["a.png", nil], ""),
        ("", [nil], ""),
        ("", [], ""),
    ] as [(String, [String?], String)])
    func namesWhatWasMarkedUpOnlyWhenThereIsNothingElseToSay(typed: String, originals: [String?], expected: String) {
        #expect(ImageAnnotationMessage.text(typed, originals: originals) == expected)
    }

    @Test(arguments: [
        ("too low", "", "too low"),
        ("too low", "   ", "too low"),
        ("too low", "See this", "See this\ntoo low"),
        ("too low", "See this\n", "See this\ntoo low"),
        ("  ", "See this", "See this"),
        ("", "", ""),
    ])
    func aCaptionIsAppendedOnItsOwnLine(caption: String, text: String, expected: String) {
        #expect(ImageAnnotationMessage.appending(caption: caption, to: text) == expected)
    }
}
