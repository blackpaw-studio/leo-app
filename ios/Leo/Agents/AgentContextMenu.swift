import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit

/// The long-press menu for an agent row, shared by the Agents tab and the Chats
/// list: Move To ▸, Copy To ▸ and Duplicate… (B-324), then Appearance… on a
/// daemon that can resolve it. Every action goes through the app store.
enum AgentContextMenu {
    /// Which entries a row offers; pure so the policy is testable.
    struct Offering: Equatable {
        var moveHosts: [String]
        var offersDuplicate: Bool
        var offersAppearance: Bool
        /// "Move to Section ▸" and "Remove from Section"; empty on a daemon without sections.
        var sections: AgentSectionMenu

        var isEmpty: Bool { !offersDuplicate && !offersAppearance && sections.isEmpty }

        /// `agent` is nil when the daemon no longer reports the agent (an
        /// orphaned chat thread): nothing applies to it.
        init(agent: Agent?, availability: MoveAvailability, supportsAppearance: Bool, layout: LeoSectionLayout? = nil, isConnected: Bool = true) {
            let moves = agent?.canMove == true && availability.offersDuplicate
            moveHosts = moves ? availability.hosts : []
            offersDuplicate = moves
            offersAppearance = agent != nil && supportsAppearance
            sections = AgentSectionMenu(agent: agent, layout: layout, isConnected: isConnected)
        }
    }

    @MainActor
    static func offering(for ref: AgentRef, store: StoreOf<AppFeature>) -> Offering {
        let session = store.fleet.sessions[id: ref.daemonID]
        return Offering(
            agent: session?.agents[id: ref.name],
            availability: store.withState { $0.moveAvailability(for: ref.daemonID) },
            supportsAppearance: session?.supportsAppearance == true,
            layout: session?.layout,
            isConnected: session?.connection.isConnected == true
        )
    }

    /// Nil when the daemon no longer reports the agent or there is nothing to offer.
    @MainActor
    static func configuration(for ref: AgentRef, store: StoreOf<AppFeature>) -> UIContextMenuConfiguration? {
        guard !offering(for: ref, store: store).isEmpty else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak store] _ in
            guard let store else { return nil }
            return UIMenu(children: elements(for: ref, offering: offering(for: ref, store: store), store: store))
        })
    }

    @MainActor
    static func elements(for ref: AgentRef, offering: Offering, store: StoreOf<AppFeature>) -> [UIMenuElement] {
        var elements: [UIMenuElement] = sectionElements(for: ref, menu: offering.sections, store: store)
        if offering.offersDuplicate {
            if !offering.moveHosts.isEmpty {
                let move = UIMenu(
                    title: String(localized: "Move To"),
                    image: UIImage(systemName: "arrow.right.circle"),
                    children: offering.moveHosts.map { host in
                        UIAction(title: host) { [weak store] _ in store?.send(.moveRequested(ref, .move(to: host))) }
                    }
                )
                let copy = UIMenu(
                    title: String(localized: "Copy To"),
                    image: UIImage(systemName: "doc.on.doc"),
                    children: offering.moveHosts.map { host in
                        UIAction(title: host) { [weak store] _ in store?.send(.moveRequested(ref, .copy(to: host))) }
                    }
                )
                move.accessibilityIdentifier = "agent.move.to"
                copy.accessibilityIdentifier = "agent.move.copyTo"
                elements += [move, copy]
            }
            let duplicate = UIAction(
                title: String(localized: "Duplicate…"),
                image: UIImage(systemName: "plus.square.on.square")
            ) { [weak store] _ in
                store?.send(.moveRequested(ref, .duplicate))
            }
            duplicate.accessibilityIdentifier = "agent.move.duplicate"
            elements.append(duplicate)
        }
        if offering.offersAppearance {
            let appearance = UIAction(
                title: String(localized: "Appearance…"),
                image: UIImage(systemName: "paintpalette")
            ) { [weak store] _ in
                store?.send(.appearanceRequested(ref))
            }
            appearance.accessibilityIdentifier = "agent.appearance"
            elements.append(appearance)
        }
        return elements
    }

    /// Move to Section ▸ (a checkmark on the agent's own section) and Remove from Section.
    @MainActor
    private static func sectionElements(for ref: AgentRef, menu: AgentSectionMenu, store: StoreOf<AppFeature>) -> [UIMenuElement] {
        guard !menu.isEmpty else { return [] }
        let move = UIMenu(
            title: String(localized: "Move to Section"),
            image: UIImage(systemName: "rectangle.3.group"),
            children: menu.choices.map { choice in
                UIAction(title: choice.name, attributes: choice.isCurrent ? .disabled : [], state: choice.isCurrent ? .on : .off) { [weak store] _ in
                    store?.send(.fleet(.moveToSection(ref, sectionID: choice.id)))
                }
            }
        )
        move.accessibilityIdentifier = "agent.section.moveTo"
        var elements: [UIMenuElement] = [move]
        if menu.offersRemove {
            let remove = UIAction(title: String(localized: "Remove from Section"), image: UIImage(systemName: "minus.circle")) { [weak store] _ in
                store?.send(.fleet(.moveToSection(ref, sectionID: nil)))
            }
            remove.accessibilityIdentifier = "agent.section.remove"
            elements.append(remove)
        }
        return elements
    }
}
