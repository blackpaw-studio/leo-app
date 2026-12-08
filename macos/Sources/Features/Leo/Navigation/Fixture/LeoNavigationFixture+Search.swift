#if DEBUG
import Foundation
import LeoKit

extension LeoNavigationFixture {
    /// `search:<query>`, `replace:<text>`, `include:<globs>`, `exclude:<globs>`,
    /// `toggle:regex|case|word|preserve` and `openResult:<n>` (1-based, across files): each
    /// calls what ⇧⌘F, typing into the Search fields, their toggles and clicking a result call.
    /// Steps that change the query wait for its search to finish.
    func registerSearchVerbs(session: LeoWindowSession) {
        register("search") { text in
            guard let text, session.showProjectSearch(), let navigator = session.browserPane?.searchNavigator else { return false }
            navigator.fields.set(.query, text)
            await Self.finish(navigator)
            return true
        }
        register("replace") { text in
            guard let navigator = session.browserPane?.searchNavigator else { return false }
            navigator.fields.set(.replace, text ?? "")
            await navigator.opener?.settled()
            navigator.reloadNow()
            return true
        }
        for (verb, field) in [("include", LeoSearchFieldsView.Field.include), ("exclude", .exclude)] {
            register(verb) { text in
                guard let navigator = session.browserPane?.searchNavigator else { return false }
                navigator.fields.set(field, text ?? "")
                await Self.finish(navigator)
                return true
            }
        }
        register("toggle") { name in
            let toggles: [String: LeoSearchFieldsView.Toggle] = [
                "regex": .regex, "case": .matchCase, "word": .wholeWord, "preserve": .preserveCase,
            ]
            guard let name, let toggle = toggles[name], let navigator = session.browserPane?.searchNavigator else { return false }
            navigator.fields.setToggle(toggle, !navigator.search.input[keyPath: toggle.keyPath])
            await Self.finish(navigator)
            return true
        }
        register("openResult") { text in
            guard let text, let number = Int(text), number > 0, let navigator = session.browserPane?.searchNavigator else { return false }
            return await navigator.openMatch(number: number)
        }
    }

    /// Runs the typed query now and waits for it, then for any replace preview it starts.
    @MainActor private static func finish(_ navigator: LeoSearchNavigatorViewController) async {
        navigator.search.submit()
        await navigator.search.settled()
        await navigator.opener?.settled()
        navigator.reloadNow()
    }
}
#endif
