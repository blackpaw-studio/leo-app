import LeoKit

extension LeoRowPane {
    /// Whether the navigator offers Search: the row browses a workspace it can search.
    var canSearch: Bool { makeSearch != nil && browser.root?.path != nil }

    /// The row's project search for the workspace the browser shows: made the first time it is
    /// asked for, and made again (the old one stopped) when that workspace changes.
    func projectSearch() -> LeoRowSearch? {
        guard let root = browser.root, let path = root.path else { return nil }
        let scope = LeoQuickOpenScope(host: root.host, path: path)
        if let search, search.scope == scope { return search }
        search?.close()
        search = makeSearch?(self)
        return search
    }
}
