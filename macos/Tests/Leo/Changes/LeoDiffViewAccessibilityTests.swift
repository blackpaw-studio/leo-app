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

    private func lineElements(_ side: LeoDiffSide) -> [NSAccessibilityElement] {
        (side.container.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
    }

    /// VoiceOver keeps its place on an element it was given: asking again,
    /// with nothing changed, hands back the same elements. A re-diff builds
    /// them again, so they say what the lines say now.
    @Test func lineElementsLastUntilTheDiffChanges() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420)) { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let new = try #require(rig.controller.newSide)

        let first = lineElements(new)
        try #require(first.contains { $0.accessibilityLabel() == "Line 11, let tenB = 10" })
        let second = lineElements(new)
        #expect(second.count == first.count && zip(first, second).allSatisfy { $0 === $1 }, "the same elements, asked twice")

        // An edit within an added line: the line keeps its place, its words change.
        new.buffer.setText(new.buffer.text.replacingOccurrences(of: "let tenB = 10\n", with: "let tenB = 11\n"))
        await leoWaitUntil { sleeper.pending == 1 }
        sleeper.fire()
        await rig.controller.settle()
        rig.layOut()
        let labels = lineElements(new).compactMap { $0.accessibilityLabel() }
        #expect(labels.contains("Line 11, let tenB = 11") && !labels.contains("Line 11, let tenB = 10"), "\(labels)")
    }
}
