import Foundation
import Testing

@testable import LeoKit

/// Regression guard for shipped apps: a daemon layout carrying a `style` this
/// build knows nothing about must still read as its `density`. Written before
/// the style field existed in LeoKit; it passes on the pre-style decoder and
/// must keep passing.
struct LeoSectionStyleCompatibilityTests {
    @Test func aLayoutWithAStyleStillDecodesAsItsDensity() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/sidebar-layout-style-focus.json")
        let layout = try LeoDaemonEnvelope<LeoSectionLayout>.decode(Data(contentsOf: url)).value()

        #expect(layout.sections.map(\.density) == [.tiles])
        #expect(layout.sections[0].agents == ["home", "health", "trader"])
    }
}
