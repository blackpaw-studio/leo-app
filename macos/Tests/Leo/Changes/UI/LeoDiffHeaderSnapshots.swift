import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

private let diffHeaderSnapshotDirectory = ProcessInfo.processInfo.environment["LEO_DIFF_HEADER_SNAPSHOTS"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

/// Renders the diff header's file controls and the changed-file picker, light and dark, to PNGs for a
/// human to inspect. Only runs with `LEO_DIFF_HEADER_SNAPSHOTS=<output dir>`.
@MainActor @Suite(.enabled(if: diffHeaderSnapshotDirectory != nil), .timeLimit(.minutes(2)))
struct LeoDiffHeaderSnapshots {
    private typealias Fx = LeoChangesFixtures
    private static let appearances: [(name: String, appearance: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
    private static let longPath = "macos/Sources/Features/Leo/Changes/UI/LeoChangesDiffHostViewController.swift"

    private func header(width: CGFloat, state: LeoDiffFileNavigationState) -> LeoDiffFileHeaderView {
        let header = LeoDiffFileHeaderView()
        header.show(path: Self.longPath, additions: 42, deletions: 7)
        header.setFileNavigation(state)
        header.widthAnchor.constraint(equalToConstant: width).isActive = true
        return header
    }

    private func caption(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func sheet(width: CGFloat, _ rows: [(String, LeoDiffFileNavigationState)]) -> NSView {
        let stack = NSStackView(views: rows.flatMap { [caption($0.0), header(width: width, state: $0.1)] })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        return stack
    }

    private func state(previous: Bool, next: Bool, files: Bool = true, list: Bool = false) -> LeoDiffFileNavigationState {
        LeoDiffFileNavigationState(hasPrevious: previous, hasNext: next, hasFiles: files, isFileListShown: list, isAvailable: true)
    }

    @Test func headers() throws {
        let directory = try #require(diffHeaderSnapshotDirectory)
        let rows: [(String, LeoDiffFileNavigationState)] = [
            ("middle file", state(previous: true, next: true)),
            ("first file", state(previous: false, next: true)),
            ("one file", state(previous: false, next: false)),
            ("zero files", state(previous: false, next: false, files: false)),
            ("file list on", state(previous: true, next: true, list: true)),
            ("outside Changes", LeoDiffFileNavigationState()),
        ]
        try Self.write(sheet(width: 960, rows), size: NSSize(width: 960, height: 6 * 56 + 16), named: "header", to: directory)
        try Self.write(sheet(width: 640, Array(rows.prefix(2))), size: NSSize(width: 640, height: 2 * 56 + 16), named: "header-narrow", to: directory)
    }

    private static func paths() -> [String] {
        let folders = ["Changes/UI", "Editor", "Sidebar", "Browser", "Integration", "Changes"]
        return (0..<878).map { "macos/Sources/Features/Leo/\(folders[$0 % folders.count])/LeoThing\($0).swift" }
    }

    private func picker(query: String) async throws -> LeoChangedFilePickerViewController {
        let paths = Self.paths()
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(paths.enumerated().map { Fx.listed($1, add: 3 + $0 % 40, del: $0 % 9) })
            for path in paths { state.loaded[path] = Fx.loaded(path) }
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        rig.model.selectedPath = paths[433]
        for path in [paths[2], paths[3], paths[8]] { rig.model.toggleViewed(path) }
        let picker = LeoChangedFilePickerViewController(model: rig.model)
        _ = picker.view
        // Typed, as a reviewer would: the field shows the query that filters the rows.
        picker.searchField.stringValue = query
        picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: picker.searchField))
        return picker
    }

    @Test func pickers() async throws {
        let directory = try #require(diffHeaderSnapshotDirectory)
        let size = LeoChangedFilePickerViewController.size
        try Self.write(try await picker(query: "").view, size: size, named: "picker", to: directory)
        try Self.write(try await picker(query: "leo/changes").view, size: size, named: "picker-filtered", to: directory)
        try Self.write(try await picker(query: "nothing here").view, size: size, named: "picker-empty", to: directory)
    }

    // MARK: Rendering

    private static func firstTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { firstTable(in: $0) }.first
    }

    private static func write(_ view: NSView, size: NSSize, named name: String, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The first display of a view leaves out its selection highlight: a discarded pass comes first.
        for (label, appearance) in [("warm-up", NSAppearance.Name.aqua)] + appearances {
            let window = LeoKeyableSnapshotWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            let container = LeoSnapshotBackground(frame: NSRect(origin: .zero, size: size))
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: container.topAnchor), view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            ])
            if !(view is NSStackView) {
                NSLayoutConstraint.activate([
                    view.trailingAnchor.constraint(equalTo: container.trailingAnchor), view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                ])
            }
            window.contentView = container
            window.orderBack(nil)
            window.makeKey()
            // The list has focus, as arrow keys leave it: the highlight draws in the accent colour.
            window.makeFirstResponder(Self.firstTable(in: container))
            container.layoutSubtreeIfNeeded()
            container.displayIfNeeded()
            // Selection and vibrancy settle on the second pass.
            container.layoutSubtreeIfNeeded()
            container.displayIfNeeded()
            let rep = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = size
            container.cacheDisplay(in: container.bounds, to: rep)
            if label != "warm-up" {
                try #require(rep.representation(using: .png, properties: [:])).write(to: directory.appending(path: "\(name)-\(label).png"))
            }
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = true
            window.close()
        }
    }
}

/// The window's background colour under the view being rendered, in whichever appearance it draws in.
private final class LeoSnapshotBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
}

private final class LeoKeyableSnapshotWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}
