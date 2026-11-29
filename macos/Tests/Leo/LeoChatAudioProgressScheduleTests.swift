import Foundation
import SwiftUI
import Testing

@testable import Ghostty

/// B-478: every voice-note row redrew its progress bar four times a
/// second even when nothing played.
struct LeoChatAudioProgressScheduleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func dates(playing: Bool, count: Int = 5) -> [Date] {
        Array(LeoChatAudioProgressSchedule(isPlaying: playing).entries(from: start, mode: .normal).prefix(count))
    }

    @Test("an idle voice note schedules no redraws")
    func idleSchedulesNothing() {
        #expect(dates(playing: false).isEmpty)
    }

    @Test("a playing voice note redraws on a steady cadence")
    func playingTicksRegularly() {
        let ticks = dates(playing: true)
        #expect(ticks.count == 5)
        let gaps = zip(ticks, ticks.dropFirst()).map { $1.timeIntervalSince($0) }
        #expect(gaps.allSatisfy { $0 > 0 && $0 <= 0.5 })
    }
}
