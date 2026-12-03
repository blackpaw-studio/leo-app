import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-485 repro: a fleet of flapping agents sends a burst of
/// `agent_state_changed` events every coalescing window. Each burst used to
/// refetch the whole agent list, so the list was refetched continuously.
/// Uses only scheduler inputs and outputs that predate the fix.
struct LeoSidebarFlappingReproTests {
    private static let agentCount = 50
    private static let burstSize = 5

    @Test func fiftyFlappingAgentsRefetchTheListOncePerCooldownNotOncePerWindow() {
        var driver = SchedulerDriver()
        driver.connect()

        // Ten back-to-back 100 ms bursts, five distinct agents each, all
        // inside one cooldown: the cooldown's end is never signalled.
        for burst in 0..<(Self.agentCount / Self.burstSize) {
            for offset in 0..<Self.burstSize {
                let index = burst * Self.burstSize + offset
                driver.send(.sseEvent(.agentStateChanged(
                    seq: index + 2, at: nil, agent: "a\(index)",
                    status: index.isMultiple(of: 2) ? .running : .starting, restarts: nil, wakeOnMessage: nil
                )))
            }
            driver.endWindowIfScheduled()
        }

        #expect(driver.listRefetches == 1, "one refetch serves the whole cooldown, not one per window")
    }
}

/// Plays the feed's part around a `LeoPollScheduler`: runs each refresh to
/// completion at once and ends a coalescing window when one was scheduled.
private struct SchedulerDriver {
    private var scheduler = LeoPollScheduler()
    private var windowScheduled = false
    private(set) var listRefetches = 0

    mutating func connect() {
        send(.sidebarVisibleCountChanged(1))
        send(.sseEvent(.connected))
        listRefetches = 0
    }

    mutating func endWindowIfScheduled() {
        guard windowScheduled else { return }
        windowScheduled = false
        send(.sseRefreshDue)
    }

    mutating func send(_ input: LeoPollScheduler.Input) {
        for output in scheduler.reduce(input) {
            if output == .refreshNow {
                listRefetches += 1
                send(.refreshStarted)
                send(.refreshFinished)
            } else if case .scheduleSSERefresh = output {
                windowScheduled = true
            }
        }
    }
}
