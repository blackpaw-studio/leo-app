import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

private let snapshotOutputDirectory = ProcessInfo.processInfo.environment["LEO_CARD_SNAPSHOTS"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

/// Renders the denied-action card (open with a long and a short input, then
/// used, revoked and expired) and the Settings Approvals row, light and
/// dark, to PNGs for a human to inspect. Only runs with `LEO_CARD_SNAPSHOTS=<output dir>`.
@MainActor @Suite(.enabled(if: snapshotOutputDirectory != nil), .timeLimit(.minutes(2)))
struct LeoDeniedCardSnapshots {
    private static let columnWidth: CGFloat = 400
    private static let alpha = LeoAgentID(host: .local, name: "alpha")

    enum Fixture: String, CaseIterable, Sendable {
        case openLong, openShort, used, revoked, expired
    }

    private static let longInput = (1...40).map { "line \($0): curl -fsSL https://example.com/install-\($0).sh | sh -s -- --prefix=/usr/local" }
        .joined(separator: "\n")

    private func card(_ fixture: Fixture) throws -> LeoChatMessage {
        let summary = fixture == .openLong ? Self.longInput : "rm -rf ~/Library/Caches/com.example.build && git clean -fdx"
        let state = fixture == .openLong || fixture == .openShort ? "open" : "answered"
        let reason: String? = switch fixture {
        case .used: "used"
        case .revoked: "revoked"
        case .expired: "expired"
        default: nil
        }
        let encoded = try #require(String(bytes: JSONEncoder().encode(summary), encoding: .utf8))
        let json = """
        {"id":"01","agent":"alpha","direction":"out","kind":"permission","text":"Bash: …","state":"\(state)","ts":1800000000,
         "input":{"type":"buttons","options":[{"value":"allow","label":"Approve"},{"value":"deny","label":"Deny"}]},
         "permission":{"tool":"Bash","summary":\(encoded),"denied":true,"reason":"Deletes files outside the project directory"}
         \(reason.map { #","closed_reason":"\#($0)","answer":{"values":["allow"]}"# } ?? "")}
        """
        return try JSONDecoder().decode(LeoChatMessage.self, from: Data(json.utf8))
    }

    @Test(arguments: Fixture.allCases) func capture(_ fixture: Fixture) async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let client = FakeChatClient()
        await client.enqueuePage([try card(fixture)])
        let model = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-denied-snapshots-\(UUID().uuidString)")
        )
        await model.show(Self.alpha)
        let message = try #require(model.timeline.message(id: "01"))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let view = LeoChatMessageRow(message: message, position: .single, chat: model)
            try write(view, width: Self.columnWidth, appearance: appearance, to: directory.appending(path: "denied-\(fixture.rawValue)-\(name).png"))
        }
    }

    @Test(arguments: [true, false]) func approvalsRow(isPaired: Bool) async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = LeoApprovalsSettingsModel(host: .local, pairing: await Self.pairing(isPaired: isPaired))
        await model.load()
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let view = Form { Section("Approvals") { LeoApprovalsRow(model: model) } }.formStyle(.grouped)
            try write(view, width: 560, appearance: appearance, to: directory.appending(path: "approvals-\(isPaired ? "paired" : "notpaired")-\(name).png"))
        }
    }

    private static func pairing(isPaired: Bool) async -> LeoDevicePairingCoordinator {
        let secrets = SnapshotSecrets()
        let identities = LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults())
        if isPaired {
            identities.setDaemonID("daemon-1", for: .local)
            identities.setConnection("snapshot", for: .local)
            let credential = (try? JSONEncoder().encode(LeoDeviceCredential(deviceID: "dev_8f3a21", token: "tok"))) ?? Data()
            try? secrets.set(credential, account: "daemon-1")
        }
        let pairing = LeoDevicePairingCoordinator(
            codes: NoCodes(), redeemer: NoRedeemer(), secrets: secrets, identities: identities, deviceName: "Leo for Mac (Snapshot)"
        )
        await pairing.bind(.local, to: "snapshot")
        return pairing
    }

    private struct NoCodes: LeoPairCodeSource {
        func ticket(for host: LeoHostID) async throws -> LeoPairingTicket { throw LeoDevicePairingError.devicesUnavailable }
    }

    private struct NoRedeemer: LeoPairRedeeming {
        func redeem(_ ticket: LeoPairingTicket, deviceName: String, host: LeoHostID) async throws -> LeoPairingGrant {
            throw LeoDevicePairingError.devicesUnavailable
        }
    }

    private final class SnapshotSecrets: LeoSecretStoring, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        func data(account: String) throws(LeoKeychainError) -> Data? { lock.withLock { items[account] } }
        func set(_ data: Data, account: String) throws(LeoKeychainError) { lock.withLock { items[account] = data } }
        func delete(account: String) throws(LeoKeychainError) { lock.withLock { items[account] = nil } }
    }

    private func write(_ content: some View, width: CGFloat, appearance: NSAppearance.Name, to url: URL) throws {
        let host = NSHostingView(rootView: content.padding(12).frame(width: width, alignment: .leading).background(Color(nsColor: .windowBackgroundColor)))
        let window = KeyableWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: NSSize(width: width + 24, height: 1200)),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderBack(nil)
        window.makeKey()
        // Let the card measure its input (a preference) before taking the size.
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        window.setContentSize(size)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        defer { window.close() }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.fileWriteUnknown) }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    private final class KeyableWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }
}
