#if DEBUG
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The DEBUG-only `LEO_EDITOR_FIXTURE` spec.
struct LeoEditorFixtureSpecTests {
    @Test func parsesSpecRejectsRelativePath() throws {
        let local = try LeoEditorFixtureSpec.parse("local:/tmp/big file.swift?row=scratch&side=1").get()
        #expect(local == LeoEditorFixtureSpec(host: .local, path: "/tmp/big file.swift", row: "scratch", side: 1))
        let remote = try LeoEditorFixtureSpec.parse("Dionysus:/home/e/x.swift").get()
        #expect(remote == LeoEditorFixtureSpec(host: .remote("Dionysus"), path: "/home/e/x.swift", row: nil, side: 0))
        for spec in ["local:a.swift?row=x", "local:?row=x", "local", ":/tmp/a", "local:/tmp/../a", "local:/tmp/a?side=2", "local:/tmp/a?bogus=1"] {
            #expect(throws: LeoEditorFixtureError.self) { try LeoEditorFixtureSpec.parse(spec).get() }
        }
    }
}
#endif
