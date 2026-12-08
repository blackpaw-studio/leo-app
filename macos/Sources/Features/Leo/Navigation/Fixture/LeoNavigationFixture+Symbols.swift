#if DEBUG
import Foundation

/// What the Go to Symbol verb drives: the window's panel.
@MainActor protocol LeoSymbolDriving: AnyObject {
    func fixtureShowSymbols() async
}

extension LeoNavigationFixture {
    /// `symbols`: opens Go to Symbol as ⇧⌘O does. Typing after `@` is `query:@…`, and the arrows,
    /// ↩ and Esc are the Quick Open verbs, which act on the symbol list while it shows.
    func registerSymbolVerbs(driver: any LeoSymbolDriving) {
        register("symbols") { _ in await driver.fixtureShowSymbols(); return true }
    }
}
#endif
