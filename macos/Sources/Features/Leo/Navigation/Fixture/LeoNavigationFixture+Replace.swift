#if DEBUG
import Foundation
import LeoKit

extension LeoNavigationFixture {
    /// `replaceAll`, `confirm`, `undoReplaceAll` and `replaceFile`: what the Replace All button,
    /// the confirmation sheet's Replace, the notice's Undo Replace All and the banner's Replace in
    /// This File call. `replaceAll` stops at the confirmation (the sheet shows), which is the pause
    /// between planning and writing: a file changed behind Leo's back before `confirm` is skipped
    /// and listed. Each waits for what it started.
    func registerReplaceVerbs(session: LeoWindowSession) {
        register("replaceAll") { _ in
            guard let navigator = session.browserPane?.searchNavigator, let replace = navigator.replace else { return false }
            navigator.requestReplaceAll()
            await replace.settled()
            navigator.reloadNow()
            return replace.confirmation != nil
        }
        register("confirm") { _ in
            guard let navigator = session.browserPane?.searchNavigator, let replace = navigator.replace,
                  replace.confirmation != nil else { return false }
            navigator.confirmReplaceAll()
            await replace.settled()
            navigator.reloadNow()
            return true
        }
        register("undoReplaceAll") { _ in
            guard let navigator = session.browserPane?.searchNavigator, let replace = navigator.replace,
                  replace.notice?.canUndo == true else { return false }
            navigator.undoReplaceAll()
            await replace.settled()
            navigator.reloadNow()
            return true
        }
        register("replaceFile") { _ in
            guard let navigator = session.browserPane?.searchNavigator, let replace = navigator.replace,
                  let tab = navigator.opener?.previewed, tab.replacePreview?.canReplace == true else { return false }
            tab.requestReplaceInFile()
            await replace.settled()
            navigator.reloadNow()
            return true
        }
    }
}
#endif
