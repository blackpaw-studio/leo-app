/// The one action behind the Back and Forward buttons, menu items and
/// shortcuts: shows the target exactly as clicking its row would.
@MainActor enum LeoHistoryCommands {
    /// False when there is nowhere to go that way.
    @discardableResult
    static func go(
        _ direction: LeoNavigationHistory.Direction, history: LeoWindowHistory,
        model: LeoSidebarModel, terminals: LeoWindowTerminals, from windowID: LeoWindowID
    ) -> Bool {
        let destination = switch direction {
        case .back: history.buttons.back
        case .forward: history.buttons.forward
        }
        guard let item = destination?.item else { return false }
        reveal(item, model: model)
        // The position moves when the show lands, however late.
        LeoShowCause.$current.withValue(.history(origin: windowID, direction)) {
            LeoRowCommands.go(to: item, model: model, terminals: terminals, from: windowID)
        }
        return true
    }

    /// Opens the collapsed section (or machine) holding the target's row.
    private static func reveal(_ item: LeoSidebarItemID, model: LeoSidebarModel) {
        switch item {
        case .agent(let id): model.reveal(id)
        case .dispatch(let ref):
            if let parent = model.dispatchTarget(ref)?.row.id { model.reveal(parent) }
        case .terminal, .inbox: break
        }
    }
}
