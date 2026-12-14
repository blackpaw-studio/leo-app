import LeoKit

/// One feature the What's New sheet introduces.
struct LeoWhatsNewCard {
    struct Action {
        let label: String
        /// Runs in place; true when it worked, false when macOS refused it.
        let run: @MainActor () async -> Bool
    }

    let id: String
    /// The first release that ships it: the sheet shows it to users updating
    /// from anything older.
    let introducedIn: LeoAppVersion
    /// SF Symbol name.
    let symbol: String
    let title: String
    let body: String
    let action: Action?
    /// True once the user has what the card offers, so it isn't pitched again.
    let isSatisfied: (@MainActor () -> Bool)?

    @MainActor var candidate: LeoWhatsNewCandidate {
        LeoWhatsNewCandidate(id: id, introducedIn: introducedIn, isSatisfied: isSatisfied?() ?? false)
    }
}
