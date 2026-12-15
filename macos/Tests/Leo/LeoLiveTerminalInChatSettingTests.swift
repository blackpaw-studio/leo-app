import Foundation
import Testing

@testable import Ghostty

/// "Live terminal in chat": a missing, unknown or wrong-typed stored value is
/// the default, and a write reaches both the store and the next instance.
@MainActor
struct LeoLiveTerminalInChatSettingTests {
    private static let key = LeoLiveTerminalInChatSetting.defaultsKey

    @Test(arguments: [nil, "bogus", "", 3, true] as [Any?])
    func missingUnknownOrWrongTypedValueReadsAsWhenHidden(stored: Any?) {
        let defaults = LeoInMemoryDefaults()
        if let stored { defaults.set(stored, forKey: Self.key) }
        #expect(LeoLiveTerminalInChatSetting(defaults: defaults).mode == .whenHidden)
    }

    @Test(arguments: LeoLiveTerminalMode.allCases)
    func aWrittenModeRoundTrips(mode: LeoLiveTerminalMode) {
        let defaults = LeoInMemoryDefaults()
        let setting = LeoLiveTerminalInChatSetting(defaults: defaults)
        // Writing the mode already in force is a no-op (the next test), so move off it first.
        setting.mode = LeoLiveTerminalMode.allCases.first { $0 != mode } ?? mode
        setting.mode = mode
        #expect(defaults.string(forKey: Self.key) == mode.rawValue)
        #expect(LeoLiveTerminalInChatSetting(defaults: defaults).mode == mode)
    }

    @Test func writingTheCurrentModeLeavesTheStoreUntouched() {
        let defaults = LeoInMemoryDefaults()
        LeoLiveTerminalInChatSetting(defaults: defaults).mode = .whenHidden
        #expect(defaults.object(forKey: Self.key) == nil)
    }
}
