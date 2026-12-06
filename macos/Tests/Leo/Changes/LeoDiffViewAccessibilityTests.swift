import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// VoiceOver hears which lines changed: each removed or added line on
/// screen is an element whose value says so.
@MainActor
struct LeoDiffViewAccessibilityTests {
    private func statuses(_ side: LeoDiffSide) -> [(label: String, value: String)] {
        (side.container.accessibilityChildren() ?? []).compactMap { child in
            guard let element = child as? NSAccessibilityElement, let value = element.accessibilityValue() as? String else { return nil }
            return (element.accessibilityLabel() ?? "", value)
        }
    }

    @Test func changedLinesTellVoiceOverTheirStatus() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let old = try #require(rig.controller.oldSide)
        let new = try #require(rig.controller.newSide)

        // Old line 10 became the three "ten" lines.
        let removed = statuses(old)
        #expect(removed.contains { $0.value == "Removed" && $0.label.hasPrefix("Line 10,") })
        #expect(!removed.contains { $0.value == "Added" })
        let added = statuses(new)
        #expect(added.filter { $0.value == "Added" }.map(\.label).contains { $0.hasPrefix("Line 11,") })
        #expect(!added.contains { $0.value == "Removed" })
        // An unchanged line has none.
        #expect(!added.contains { $0.label.hasPrefix("Line 9,") })
    }
}
