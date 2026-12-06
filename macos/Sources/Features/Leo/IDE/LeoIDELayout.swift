import Combine
import Foundation

/// How the IDE arranges a row once Files is open (engine spec, layout 1a/1b):
/// `.dock` keeps the agent in a drawer below the editor, `.split` puts it
/// at full height on the right. Global, like `LeoPaneDockLayout`.
enum LeoIDELayout: String, CaseIterable, Equatable {
    case dock
    case split

    var toggled: LeoIDELayout { self == .dock ? .split : .dock }
}

/// What a row looks like right now: today's tree, or one of the IDE layouts.
enum LeoIDEPlacement: Equatable {
    case classic
    case dock
    case split

    /// Pure and platform-neutral. The IDE layouts need Files open on an
    /// agent row (a terminal row keeps today's layout, Q4).
    static func resolve(filesOpen: Bool, isAgentRow: Bool, layout: LeoIDELayout) -> LeoIDEPlacement {
        guard filesOpen, isAgentRow else { return .classic }
        switch layout {
        case .dock: return .dock
        case .split: return .split
        }
    }

    var isIDE: Bool { self != .classic }
}

/// The remembered IDE layout, app-wide. Publishes its own writes (no
/// defaults observer), the same pattern as `LeoPaneDockStore`.
@MainActor final class LeoIDELayoutStore {
    static let key = "leo.ide.layout"

    private let defaults: UserDefaults?
    private let subject: CurrentValueSubject<LeoIDELayout, Never>

    /// `defaults` nil keeps the choice in memory only.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        // A missing or unknown value is `.dock`.
        let stored = (defaults?.object(forKey: Self.key) as? String).flatMap(LeoIDELayout.init(rawValue:))
        subject = CurrentValueSubject(stored ?? .dock)
    }

    var layout: LeoIDELayout { subject.value }

    /// Each change, sent once the store has it.
    var changes: AnyPublisher<LeoIDELayout, Never> { subject.dropFirst().eraseToAnyPublisher() }

    func set(_ layout: LeoIDELayout) {
        guard layout != subject.value else { return }
        defaults?.set(layout.rawValue, forKey: Self.key)
        subject.value = layout
    }

    func toggle() { set(layout.toggled) }
}
