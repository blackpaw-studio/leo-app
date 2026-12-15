import Foundation
import LeoKit

@MainActor protocol LeoWhatsNewPresenting: AnyObject {
    func present(_ model: LeoWhatsNewSheetModel)
    /// Ends the sheet if one is up; true when it was.
    @discardableResult func dismiss() -> Bool
}

/// Decides when What's New shows and builds the sheet's model. At launch it
/// waits for setup's verdict on what kind of install this is, so it never
/// competes with first-run setup.
@MainActor final class LeoWhatsNewController {
    private let store: LeoWhatsNewStore
    private let current: LeoAppVersion?
    private let cards: [LeoWhatsNewCard]
    private let presenter: any LeoWhatsNewPresenting
    private let openSystemSettings: () -> Void
    private var hasDecided = false

    init(
        store: LeoWhatsNewStore, current: LeoAppVersion?, cards: [LeoWhatsNewCard], presenter: any LeoWhatsNewPresenting,
        openSystemSettings: @escaping () -> Void
    ) {
        self.store = store
        self.current = current
        self.cards = cards
        self.presenter = presenter
        self.openSystemSettings = openSystemSettings
    }

    /// Setup has worked out whether this is a fresh or an existing install.
    /// Runs once per launch; the version is recorded whether or not a sheet shows.
    func installDecided(_ install: LeoInstallKind) {
        guard !hasDecided, let current else { return }
        hasDecided = true
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: store.lastSeen, install: install, current: current, cards: cards.map(\.candidate))
        store.record(launch.record)
        let shown = launch.show.compactMap { id in cards.first { $0.id == id } }
        guard !shown.isEmpty else { return }
        presenter.present(makeModel(for: shown, current: current))
    }

    /// Help ▸ What's New…: every card, newest first; satisfied ones show as done.
    func showAll() {
        guard let current else { return }
        let order = LeoWhatsNewSelection.all(cards.map(\.candidate)).map(\.id)
        presenter.present(makeModel(for: order.compactMap { id in cards.first { $0.id == id } }, current: current))
    }

    /// A quit is on its way. AppKit refuses `terminate:` while a sheet is
    /// attached, before the app delegate is asked, so the sheet goes first.
    /// True when one was up, so the quit has to look again once it is gone.
    func endSheetForQuit() -> Bool { presenter.dismiss() }

    private func makeModel(for cards: [LeoWhatsNewCard], current: LeoAppVersion) -> LeoWhatsNewSheetModel {
        LeoWhatsNewSheetModel(version: current, cards: cards, openSystemSettings: openSystemSettings)
    }
}
