#if DEBUG
import Foundation

/// What the Quick Open verbs drive: the window's panel.
@MainActor protocol LeoQuickOpenDriving: AnyObject {
    func fixturePresent() async
    func fixtureQuery(_ text: String) async
    func fixtureMove(by delta: Int)
    func fixtureAccept(_ target: LeoQuickOpenController.Target) async
    func fixtureDismiss()
}

extension LeoNavigationFixture {
    /// `quickopen`, `query:<text>`, `move:down|up`, `accept`, `acceptSide`, `reveal`, `escape`
    /// and `machine:off|on`: each calls what ⌘P, typing, the arrows, ↩, ⌥↩, ⌘↩ and Esc call.
    func registerQuickOpenVerbs(driver: any LeoQuickOpenDriving, setMachineEnabled: @escaping @MainActor (Bool) -> Void) {
        register("quickopen") { _ in await driver.fixturePresent(); return true }
        register("query") { text in
            guard let text else { return false }
            await driver.fixtureQuery(text)
            return true
        }
        register("move") { direction in
            switch direction {
            case "down": driver.fixtureMove(by: 1)
            case "up": driver.fixtureMove(by: -1)
            default: return false
            }
            return true
        }
        register("accept") { _ in await driver.fixtureAccept(.editor); return true }
        register("acceptSide") { _ in await driver.fixtureAccept(.side); return true }
        register("reveal") { _ in await driver.fixtureAccept(.reveal); return true }
        register("escape") { _ in driver.fixtureDismiss(); return true }
        register("machine") { state in
            switch state {
            case "off": setMachineEnabled(false)
            case "on": setMachineEnabled(true)
            default: return false
            }
            return true
        }
    }
}
#endif
