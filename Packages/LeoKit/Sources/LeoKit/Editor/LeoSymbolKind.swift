import Foundation

/// What kind of declaration a symbol is, from the tags query's capture suffix
/// (`@definition.struct` -> `"struct"`). It gives the one-letter badge and the group title the
/// jump bar outline and Go to Symbol show. Pure, so iOS builds it too.
public enum LeoSymbolKind: Equatable, Sendable {
    case classType, structType, enumType, protocolType, extensionType, typeAlias, module
    case method, function, property, constant
    /// A capture kind Leo has no badge for; the group is named after it.
    case other(String)

    public static func from(captureKind: String) -> LeoSymbolKind {
        switch captureKind {
        case "class": .classType
        case "struct": .structType
        case "enum": .enumType
        case "interface": .protocolType
        case "extension": .extensionType
        case "type": .typeAlias
        case "module": .module
        case "method": .method
        case "function": .function
        case "property": .property
        case "constant": .constant
        default: .other(captureKind)
        }
    }

    /// `from(captureKind:)`, except that a `function` directly inside a type is a method: Python
    /// and JavaScript tags call every `def` and function a function. A function nested in a
    /// function stays one.
    public static func from(captureKind: String, containerKind: String?) -> LeoSymbolKind {
        if captureKind == "function", let containerKind, memberHolders.contains(containerKind) { return .method }
        return from(captureKind: captureKind)
    }

    /// The capture kinds whose functions are methods.
    private static let memberHolders: Set<String> = ["class", "struct", "enum", "interface", "extension"]

    /// C class, S struct, E enum, P protocol or interface, X extension, T type alias, N module,
    /// M method, F function, V property (variable), K constant, ? anything else.
    public var badge: String {
        switch self {
        case .classType: "C"
        case .structType: "S"
        case .enumType: "E"
        case .protocolType: "P"
        case .extensionType: "X"
        case .typeAlias: "T"
        case .module: "N"
        case .method: "M"
        case .function: "F"
        case .property: "V"
        case .constant: "K"
        case .other: "?"
        }
    }

    public var groupTitle: String {
        switch self {
        case .classType, .structType, .enumType, .protocolType, .extensionType, .typeAlias, .module: "Types"
        case .method: "Methods"
        case .function: "Functions"
        case .property: "Properties"
        case .constant: "Constants"
        case .other(let name): name.capitalized
        }
    }

    /// The outline's section order: types first, then functions, methods, properties, constants;
    /// any other group after them, by name.
    public static let groupOrder = ["Types", "Functions", "Methods", "Properties", "Constants"]
}

extension LeoSymbolKind {
    /// `groupOrder`'s titles that are in `present`, then the others by name.
    public static func orderedGroupTitles(of present: Set<String>) -> [String] {
        groupOrder.filter(present.contains) + present.subtracting(groupOrder).sorted()
    }
}
