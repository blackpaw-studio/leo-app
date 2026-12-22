import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

private let turnBarSnapshotDirectory = ProcessInfo.processInfo.environment["LEO_TURN_BAR_SNAPSHOTS"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

/// Renders the turn bar's states and the undo sheets, light and dark, to PNGs for a human to inspect.
/// Only runs with `LEO_TURN_BAR_SNAPSHOTS=<output dir>`.
@MainActor @Suite(.enabled(if: turnBarSnapshotDirectory != nil), .timeLimit(.minutes(2)))
struct LeoTurnBarSnapshots {
    private static let appearances: [(name: String, appearance: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
    private static let prompt = "Rename closedTabs to recentlyClosed everywhere and update the docs to match, then run the tests"

    private func bar(_ state: LeoTurnBarState, width: CGFloat) -> LeoTurnBarView {
        let bar = LeoTurnBarView()
        bar.apply(state)
        bar.widthAnchor.constraint(equalToConstant: width).isActive = true
        return bar
    }

    private func sheet(width: CGFloat) -> NSView {
        let states: [LeoTurnBarState] = [
            LeoTurnBarState(seq: 4, title: Self.prompt, canUndo: true),
            LeoTurnBarState(seq: 3, title: "Reopen the last closed tab"),
            LeoTurnBarState(seq: 2, title: Self.prompt, isUndone: true, showsRedo: true, canRedo: true),
            LeoTurnBarState(seq: 1, title: "Why does the tab bar flicker?", canUndo: true, isShared: true),
        ]
        let stack = NSStackView(views: states.map { bar($0, width: width) })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        return stack
    }

    @Test func bars() throws {
        let directory = try #require(turnBarSnapshotDirectory)
        for width in [CGFloat(820), 380] {
            let view = sheet(width: width)
            view.layoutSubtreeIfNeeded()
            try Self.write(view, size: NSSize(width: width, height: view.fittingSize.height), named: "turn-bar-\(Int(width))", to: directory)
        }
    }

    @Test func sheets() throws {
        let directory = try #require(turnBarSnapshotDirectory)
        let paths = (0..<12).map { "macos/Sources/Features/Leo/Changes/UI/LeoChangesDiffHostViewController\($0).swift" }
        let alerts = [
            ("confirm", LeoTurnUndoSheets.confirmation(LeoTurnUndoPrompt(seq: 1, fileCount: paths.count, paths: paths))),
            ("drifted", LeoTurnUndoSheets.alert(try #require(LeoTurnChangeNotice.of(.drifted(Array(paths.prefix(2))), isRedo: false)))),
            ("partial", LeoTurnUndoSheets.alert(try #require(LeoTurnChangeNotice.of(.partial(paths: ["a.swift"], canRedo: true), isRedo: false)))),
        ]
        for (name, alert) in alerts {
            for (label, appearance) in Self.appearances {
                alert.window.appearance = NSAppearance(named: appearance)
                alert.layout()
                let view = try #require(alert.window.contentView)
                // The sheet's material isn't drawn into a cached image: give it the window's colour.
                let background = LeoTurnSnapshotBackground(frame: view.bounds)
                view.addSubview(background, positioned: .below, relativeTo: nil)
                defer { background.removeFromSuperview() }
                view.layoutSubtreeIfNeeded()
                try Self.png(view, to: directory.appending(path: "turn-sheet-\(name)-\(label).png"))
            }
        }
    }

    private static func write(_ view: NSView, size: NSSize, named name: String, to directory: URL) throws {
        for (label, appearance) in appearances {
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            let container = LeoTurnSnapshotBackground(frame: NSRect(origin: .zero, size: size))
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: container.topAnchor), view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            ])
            window.contentView = container
            window.orderBack(nil)
            container.layoutSubtreeIfNeeded()
            try png(container, to: directory.appending(path: "\(name)-\(label).png"))
            view.removeFromSuperview()
            window.close()
        }
    }

    private static func png(_ view: NSView, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        view.displayIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
    }
}

/// The window's background colour under the view being rendered, in whichever appearance it draws in.
private final class LeoTurnSnapshotBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
}
