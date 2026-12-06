import Foundation

/// Default timeouts per kind of command.
public enum LeoCommandTimeout {
    public static let read: Duration = .seconds(15)
    /// Commit runs hooks, so it gets longer.
    public static let commit: Duration = .seconds(120)
    public static let search: Duration = .seconds(30)
}

/// Default stdout caps (bytes) per kind of command.
public enum LeoCommandOutputLimit {
    public static let status = 16 << 20
    public static let diff = 32 << 20
    public static let blob = 8 << 20
    public static let fileList = 64 << 20
    public static let search = 16 << 20
    public static let small = 1 << 20
}
