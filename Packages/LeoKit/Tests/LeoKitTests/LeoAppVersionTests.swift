import Testing

@testable import LeoKit

struct LeoAppVersionTests {
    private func version(_ string: String) throws -> LeoAppVersion {
        try #require(LeoAppVersion(string))
    }

    @Test func comparesComponentsNumerically() throws {
        #expect(try version("0.41.10") > version("0.41.9"))
        #expect(try version("1.0.0") > version("0.99.99"))
    }

    @Test func missingComponentsCountAsZero() throws {
        #expect(try version("0.42") == version("0.42.0"))
        #expect(try version("0.42") < version("0.42.1"))
    }

    @Test(arguments: ["", "tip", "a1b2c3d", "0.41.x", "0..1", "1.-2"])
    func nonNumericStringsAreNil(raw: String) {
        #expect(LeoAppVersion(raw) == nil)
    }

    @Test func descriptionIsTheNormalizedDottedForm() throws {
        #expect(try version("0.41.4").description == "0.41.4")
        #expect(try version("0.42").description == "0.42")
    }
}
