import Foundation
import LeoKit

enum LeoWhatsNewCardState: Equatable {
    case idle, running, done
    /// The action ran and macOS refused: the card points at System Settings.
    case needsPermission
}

/// What the What's New sheet shows and what its buttons do.
@MainActor final class LeoWhatsNewSheetModel: ObservableObject, Identifiable {
    struct Item: Identifiable {
        let card: LeoWhatsNewCard
        var state: LeoWhatsNewCardState
        var id: String { card.id }
    }

    let title: String
    @Published private(set) var items: [Item]
    private let openSettings: () -> Void

    init(version: LeoAppVersion, cards: [LeoWhatsNewCard], openSystemSettings: @escaping () -> Void) {
        title = "What's new in Leo \(version)"
        items = cards.map { Item(card: $0, state: ($0.isSatisfied?() ?? false) ? .done : .idle) }
        openSettings = openSystemSettings
    }

    /// Runs the card's action in place: done on success, a permission hint on refusal.
    func perform(_ id: String) async {
        guard let index = items.firstIndex(where: { $0.id == id }), let action = items[index].card.action,
              items[index].state != .running else { return }
        items[index].state = .running
        let worked = await action.run()
        guard let after = items.firstIndex(where: { $0.id == id }) else { return }
        items[after].state = worked ? .done : .needsPermission
    }

    func openSystemSettings() { openSettings() }
}
