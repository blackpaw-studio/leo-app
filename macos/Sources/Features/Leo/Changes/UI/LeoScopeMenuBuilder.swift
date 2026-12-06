import AppKit
import LeoKit

/// Turns a `LeoScopeMenuModel` into the Compare menu (05b): both scopes, Commit ▸, Compare with… ▸,
/// Last turn (disabled), then the two toggles. Choosing an item asks the Changes model.
@MainActor final class LeoScopeMenuBuilder: NSObject {
    private let menuModel: LeoScopeMenuModel
    private let model: LeoChangesModel
    private let ageFormatter: RelativeDateTimeFormatter

    init(model menuModel: LeoScopeMenuModel, model changes: LeoChangesModel, ageFormatter: RelativeDateTimeFormatter) {
        self.menuModel = menuModel
        model = changes
        self.ageFormatter = ageFormatter
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Compare")
        menu.autoenablesItems = false
        // The builder is the items' target; the menu keeps it alive for as long as it is shown.
        menu.addItem(Self.header("Compare"))
        menu.addItem(entryItem(menuModel.allChanges, action: #selector(chooseAllChanges)))
        menu.addItem(entryItem(menuModel.uncommitted, action: #selector(chooseUncommitted)))
        menu.addItem(commitsItem())
        menu.addItem(compareWithItem())
        menu.addItem(.separator())
        menu.addItem(entryItem(menuModel.lastTurn, action: nil))
        menu.addItem(.separator())
        menu.addItem(toggle("Hide Whitespace Changes", isOn: menuModel.hideWhitespace, action: #selector(toggleWhitespace)))
        menu.addItem(toggle("Collapse Unchanged Lines", isOn: menuModel.collapsesUnchanged, action: #selector(toggleCollapse)))
        objc_setAssociatedObject(menu, &Self.owner, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return menu
    }

    private static var owner = 0

    // MARK: Items

    private func entryItem(_ entry: LeoScopeMenuModel.Entry, action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: entry.title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = entry.isEnabled && action != nil
        item.state = entry.isSelected ? .on : .off
        item.attributedTitle = Self.twoLines(entry.title, entry.subtitle, badge: entry.badge, isEnabled: item.isEnabled)
        return item
    }

    /// A commit's mark in the graph: a ring with the line passing through it (05b). A template, so it
    /// takes the row's text colour, white on the highlighted row.
    static let commitGlyph: NSImage = {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            NSColor.black.setStroke()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 0, y: rect.midY))
            line.line(to: NSPoint(x: rect.maxX, y: rect.midY))
            line.lineWidth = 1.2
            line.stroke()
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    private func commitsItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Commit", action: nil, keyEquivalent: "")
        item.isEnabled = menuModel.commitsEnabled
        let submenu = NSMenu(title: "Commit")
        submenu.autoenablesItems = false
        submenu.addItem(Self.header(menuModel.commitsHeader))
        if menuModel.commits.isEmpty {
            let none = NSMenuItem(title: "No commits ahead of the base", action: nil, keyEquivalent: "")
            none.isEnabled = false
            submenu.addItem(none)
        }
        for commit in menuModel.commits {
            let age = ageFormatter.localizedString(for: commit.authorTime, relativeTo: Date())
            let row = NSMenuItem(title: commit.subject, action: #selector(chooseCommit(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = commit.sha
            row.state = commit.isSelected ? .on : .off
            row.image = Self.commitGlyph
            row.attributedTitle = Self.twoLines(commit.subject, "\(commit.shortSha) \u{00B7} \(commit.author) \u{00B7} \(age)", badge: nil, isEnabled: true)
            submenu.addItem(row)
        }
        item.submenu = submenu
        return item
    }

    private func compareWithItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Compare with\u{2026}", action: nil, keyEquivalent: "")
        item.isEnabled = menuModel.compareEnabled
        let submenu = NSMenu(title: "Compare with")
        submenu.autoenablesItems = false
        submenu.addItem(Self.header("Branches"))
        for branch in menuModel.branches {
            let row = NSMenuItem(title: branch.name, action: #selector(chooseBase(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = branch.name
            row.state = branch.isCurrentBase ? .on : .off
            row.isEnabled = branch.isEnabled
            submenu.addItem(row)
        }
        if menuModel.branches.isEmpty {
            let none = NSMenuItem(title: "No other branches", action: nil, keyEquivalent: "")
            none.isEnabled = false
            submenu.addItem(none)
        }
        item.submenu = submenu
        return item
    }

    private func toggle(_ title: String, isOn: Bool, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }

    /// A title over a quieter line, with an optional small tag after the title (Last turn's "LATER PHASE").
    static func twoLines(_ title: String, _ subtitle: String, badge: String?, isEnabled: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString(
            string: title, attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: isEnabled ? NSColor.labelColor : NSColor.disabledControlTextColor])
        if let badge {
            result.append(NSAttributedString(
                string: "   \(badge)",
                attributes: [.font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: NSColor.systemPurple, .baselineOffset: 1]))
        }
        if !subtitle.isEmpty {
            result.append(NSAttributedString(
                string: "\n\(subtitle)",
                attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
        }
        return result
    }

    // MARK: Actions

    @objc private func chooseAllChanges() { Task { await model.setScope(.allChanges) } }
    @objc private func chooseUncommitted() { Task { await model.setScope(.uncommitted) } }

    @objc private func chooseCommit(_ sender: NSMenuItem) {
        guard let sha = sender.representedObject as? String else { return }
        Task { await model.setScope(.commit(sha)) }
    }

    @objc private func chooseBase(_ sender: NSMenuItem) {
        guard let ref = sender.representedObject as? String else { return }
        Task { await model.setBase(ref) }
    }

    @objc private func toggleWhitespace() { Task { await model.setHideWhitespace(!model.hideWhitespace) } }
    @objc private func toggleCollapse() { model.setCollapsesUnchanged(!model.collapsesUnchanged) }
}

extension LeoScopeMenuBuilder {
    /// A section header: the system's on macOS 14+, a dimmed disabled item before that.
    static func header(_ title: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return NSMenuItem.sectionHeader(title: title) }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor])
        return item
    }
}
