import Testing

@testable import LeoKit

struct LeoQuickOpenQueryTests {
    @Test func nameColonLine() {
        #expect(LeoQuickOpenQuery.parse("tabs:42") == .files("tabs", line: 42))
        #expect(LeoQuickOpenQuery.parse("  Leo Tabs :7 ") == .files("Leo Tabs", line: 7))
    }

    @Test func bareColonLine() {
        #expect(LeoQuickOpenQuery.parse(":42") == .line(42))
    }

    @Test func atSymbol() {
        #expect(LeoQuickOpenQuery.parse("@outline") == .symbols("outline"))
        #expect(LeoQuickOpenQuery.parse("@") == .symbols(""))
        #expect(LeoQuickOpenQuery.parse("  @ init") == .symbols("init"))
    }

    @Test func colonWithoutDigitsIsText() {
        #expect(LeoQuickOpenQuery.parse("tabs:") == .files("tabs:", line: nil))
        #expect(LeoQuickOpenQuery.parse("tabs:x1") == .files("tabs:x1", line: nil))
        #expect(LeoQuickOpenQuery.parse(":") == .files(":", line: nil))
        #expect(LeoQuickOpenQuery.parse("a:1:2") == .files("a:1:2", line: nil))
    }

    @Test func plainTextAndEmpty() {
        #expect(LeoQuickOpenQuery.parse("") == .files("", line: nil))
        #expect(LeoQuickOpenQuery.parse("  tabs ") == .files("tabs", line: nil))
    }

    @Test func absurdLineNumbersAreText() {
        #expect(LeoQuickOpenQuery.parse("a:99999999999999999999") == .files("a:99999999999999999999", line: nil))
        #expect(LeoQuickOpenQuery.parse("a:0") == .files("a:0", line: nil))
    }
}
