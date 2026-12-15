import Foundation

/// The daemon's layout limits; `LeoSectionLayout.validated()` enforces the
/// same ones so a bad edit never reaches the wire.
public enum LeoSectionLimits {
    public static let maxSections = 20
    public static let maxAgents = 200
    /// Counted in unicode scalars, as the daemon counts runes.
    public static let nameLength = 1...40
}

/// Why a layout or an edit to one is refused. Mirrors the daemon's
/// `invalid_layout` 400s, plus `sectionMissing` for an edit that names a
/// section another client deleted.
public enum LeoSectionError: Error, Equatable, Sendable {
    case sectionMissing(String)
    case invalidID(String)
    case duplicateID(String)
    case invalidName
    case tooManySections
    case tooManyAgents
    case emptyAgentName
    case duplicateAgent(String)
    /// The daemon stores no `style`, so a style beyond Rows and Tiles can't be saved.
    case styleUnsupported
    /// The daemon stores no `hide_stopped`, so the option can't be saved.
    case hideStoppedUnsupported
}

extension LeoSectionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .sectionMissing: "That section no longer exists."
        case .invalidID: "A section has an invalid id."
        case .duplicateID: "Two sections share an id."
        case .invalidName: "A section name must be 1 to \(LeoSectionLimits.nameLength.upperBound) characters (a family emoji counts as several)."
        case .tooManySections: "A machine can have at most \(LeoSectionLimits.maxSections) sections."
        case .tooManyAgents: "A machine can place at most \(LeoSectionLimits.maxAgents) agents in sections."
        case .emptyAgentName: "A section holds an agent with no name."
        case .duplicateAgent(let name): "\(name) is in more than one section."
        case .styleUnsupported: "Update leo on this machine to use this style."
        case .hideStoppedUnsupported: "Update leo on this machine to hide stopped agents."
        }
    }
}
