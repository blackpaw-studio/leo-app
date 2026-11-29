import SwiftUI

/// Redraw schedule for a voice note's progress bar (B-478). It ticks
/// every `interval` while the note plays and yields no dates otherwise,
/// so a transcript full of idle voice notes costs no view updates.
struct LeoChatAudioProgressSchedule: TimelineSchedule {
    static let interval: TimeInterval = 0.25

    let isPlaying: Bool

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        guard isPlaying else { return AnySequence(EmptyCollection()) }
        return AnySequence(PeriodicTimelineSchedule(from: start, by: Self.interval).entries(from: start, mode: mode))
    }
}
