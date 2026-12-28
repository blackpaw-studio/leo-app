import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

private let snapshotOutputDirectory = ProcessInfo.processInfo.environment["LEO_ANNOTATE_SNAPSHOTS"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

/// Renders the image editor in the chat pane at its minimum width and over
/// the whole window, in each state, light and dark, to PNGs for a human to
/// inspect. Only runs with `LEO_ANNOTATE_SNAPSHOTS=<output dir>`.
@MainActor @Suite(.enabled(if: snapshotOutputDirectory != nil), .serialized, .timeLimit(.minutes(5)))
struct LeoImageAnnotatorSnapshots {
    private static let alpha = LeoAgentID(host: .local, name: "fernway-web")
    private static let paneSize = CGSize(width: 320, height: 560)
    private static let windowSize = CGSize(width: 1000, height: 660)
    private static let retinaScale = 2

    enum Fixture: String, CaseIterable, Sendable {
        case marked, selected, selectedText, typing, noMarks, failed, sending, update, composerChip, viewer
    }

    private static let label = ImageMark(id: UUID(), color: .red, shape: .text("Cut off", at: CGPoint(x: 0.74, y: 0.3)))
    private static let box = ImageMark(
        id: UUID(), color: .red, shape: .box(CGRect(x: 0.7, y: 0.1, width: 0.27, height: 0.185)))

    /// The mockup's marks: a boxed total, an arrow, a label and a circled row.
    private static let marks: [ImageMark] = {
        let circle = (0...40).map { step -> CGPoint in
            let angle = Double(step) / 40 * 2.1 * .pi - 2
            return CGPoint(x: 0.62 + 0.065 * cos(angle), y: 0.51 + 0.05 * sin(angle))
        }
        return [
            box, ImageMark(id: UUID(), color: .red, shape: .arrow(from: CGPoint(x: 0.6, y: 0.22), to: CGPoint(x: 0.76, y: 0.075))),
            label, ImageMark(id: UUID(), color: .blue, shape: .pen(circle)),
        ]
    }()

    @Test(arguments: Fixture.allCases, [false, true])
    func capture(_ fixture: Fixture, isFullWindow: Bool) async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The chip lives in the pane's composer only.
        guard !(fixture == .composerChip && isFullWindow) else { return }
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let png = try await render(fixture, isFullWindow: isFullWindow, appearance: appearance)
            try png.write(to: directory.appending(path: "\(isFullWindow ? "window" : "pane")-\(fixture.rawValue)-\(name).png"))
        }
    }

    private func render(_ fixture: Fixture, isFullWindow: Bool, appearance: NSAppearance.Name) async throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appending(path: "leo-annotate-snapshots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let attachment = LeoChatAttachment(id: "page", filename: "page.png", mime: "image/png", bytes: 1)
        let client = FakeChatClient()
        await client.setDownload("page", .success(try Self.dashboard()))
        await client.enqueuePage([LeoChatMessage(
            id: "01", agent: Self.alpha.name, direction: .outbound, kind: .text, text: "The new page is up. Here is how it looks.",
            ts: Date(timeIntervalSince1970: 1_800_000_000), attachments: [attachment])])
        let chat = LeoChatPaneModel(clients: [.local: client], recorder: FakeVoiceRecorder(), attachmentDirectory: folder)
        let session = LeoWindowSession(defaults: LeoInMemoryDefaults())
        session.selectedAgent = { Self.alpha }
        session.chatViewer.opensImagesFullWindow = { isFullWindow }
        session.chatViewer.chatOnScreenChanged(to: Self.alpha)
        let window = host(chat: chat, session: session, size: isFullWindow ? Self.windowSize : Self.paneSize, appearance: appearance)
        defer { window.close() }
        await chat.show(Self.alpha)

        switch fixture {
        case .viewer:
            await session.chatViewer.open(attachment, for: Self.alpha, download: { await chat.downloadedFile(attachment) })
        case .composerChip, .update:
            let model = try await annotator(for: attachment, session: session, chat: chat)
            model.edit { editing in Self.marks.reduce(editing) { $0.picking($1.color).adding($1.shape, id: $1.id) } }
            model.caption = "Please fix these two"
            await model.addToMessage()
            let log = folder.appending(path: "log.txt")
            try Data("log".utf8).write(to: log)
            try chat.addFiles([log], to: Self.alpha)
            if fixture == .update {
                let file = try #require(chat.draft(for: Self.alpha).files.first)
                session.reopenAnnotated(file, for: Self.alpha, in: chat)
                _ = try await editor(in: session)
            }
        default:
            let model = try await annotator(for: attachment, session: session, chat: chat)
            if fixture == .noMarks { break }
            model.edit { editing in Self.marks.reduce(editing) { $0.picking($1.color).adding($1.shape, id: $1.id) }.picking(.red).picking(.box) }
            try await finishSetup(fixture, model: model, client: client)
        }
        await Self.settle()
        return try #require(Self.png(of: window))
    }

    private func finishSetup(_ fixture: Fixture, model: LeoImageAnnotatorModel, client: FakeChatClient) async throws {
        switch fixture {
        case .selected:
            model.edit { $0.picking(.select).selecting(at: CGPoint(x: 0.85, y: 0.285), tolerance: 8) }
        case .selectedText:
            let bounds = ImageAnnotationRenderer.bounds(of: Self.label, pixelSize: model.editing.annotation.pixelSize)
            model.edit { $0.picking(.select).selecting(at: CGPoint(x: bounds.midX, y: bounds.midY), tolerance: 8) }
        case .typing:
            model.edit { $0.picking(.text).beginningText(at: CGPoint(x: 0.3, y: 0.75)).typing("Add the driver\u{2019}s name") }
        case .failed:
            await client.failUploads("Check the connection.")
            model.caption = "Fix these two"
            await model.send(refusal: nil)
        case .sending:
            await client.holdSends()
            Task { await model.send(refusal: nil) }
            while await client.sent.isEmpty { await Task.yield() }
        default: break
        }
    }

    private func annotator(
        for attachment: LeoChatAttachment, session: LeoWindowSession, chat: LeoChatPaneModel
    ) async throws -> LeoImageAnnotatorModel {
        session.annotate(attachment, for: Self.alpha, in: chat)
        return try await editor(in: session)
    }

    private func editor(in session: LeoWindowSession) async throws -> LeoImageAnnotatorModel {
        for _ in 0..<200 {
            if let editor = session.chatViewer.editorOnScreen { return editor.model }
            await Self.settle(turns: 1)
        }
        return try #require(session.chatViewer.editorOnScreen).model
    }

    private static func settle(turns: Int = 60) async {
        for _ in 0..<turns {
            await Task.yield()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    // MARK: Window

    private final class KeyableWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private func host(chat: LeoChatPaneModel, session: LeoWindowSession, size: CGSize, appearance: NSAppearance.Name) -> NSWindow {
        let row = LeoAgentRow(host: .local, name: Self.alpha.name, template: nil, status: .running, activity: .idle, actionDetail: nil)
        let content = ZStack {
            LeoChatPane(row: row, chat: chat, session: session, viewer: session.chatViewer, close: {}, start: {})
            LeoChatFullWindowHost(viewer: session.chatViewer, session: session, chat: chat, ignoredEdges: [], refusal: { nil })
        }
        // The test host isn't the active app: without this every control draws as inactive.
        .environment(\.controlActiveState, .key)
        let host = NSHostingView(rootView: content)
        let window = KeyableWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderBack(nil)
        window.makeKey()
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        return window
    }

    private static func png(of window: NSWindow) -> Data? {
        guard let view = window.contentView, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * retinaScale, pixelsHigh: Int(view.bounds.height) * retinaScale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: The image

    /// The mockup's page, with the overlapping button and the cut-off total.
    private static func dashboard() throws -> Data {
        let page = ImageRenderer(content: Dashboard())
        page.scale = 2
        let image = try #require(page.cgImage)
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    private struct Dashboard: View {
        private static let rows = ["Elm Street", "Harbor Road", "Mill Lane", "Station Road", "Park View", "Hill Top", "Canal Walk"]
        private static let green = Color(red: 0.13, green: 0.48, blue: 0.34)

        var body: some View {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Fernway").font(.system(size: 18, weight: .bold)).foregroundStyle(Self.green)
                    ForEach(["Overview", "Deliveries", "Drivers", "Stock", "Reports"], id: \.self) { Text($0).font(.system(size: 13)) }
                    Spacer()
                }
                .padding(18).frame(width: 130, alignment: .leading).background(Color(white: 0.95))
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Deliveries").font(.system(size: 22, weight: .bold))
                        Spacer()
                        Text("New Delivery").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 36).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 5).fill(Self.green))
                    }
                    HStack(spacing: 16) {
                        ForEach([("On time", "94%"), ("Late", "12"), ("Total this month", "$1,048,209.75")], id: \.0) { title, value in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title).font(.system(size: 12)).foregroundStyle(.gray)
                                Text(value).font(.system(size: 30, weight: .bold)).fixedSize()
                            }
                            .padding(10).frame(width: 182, height: 76, alignment: .leading).clipped()
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.88)))
                        }
                    }
                    ForEach(Array(Self.rows.enumerated()), id: \.offset) { index, street in
                        HStack {
                            Text(String(4417 + index)).frame(width: 100, alignment: .leading)
                            Text(street).frame(width: 190, alignment: .leading)
                            Text(index == 2 ? "Late" : "On time").foregroundStyle(index == 2 ? .red : .black)
                            Spacer()
                            Text("\(9 + index):40")
                        }
                        .font(.system(size: 13))
                        Divider()
                    }
                    Spacer(minLength: 0)
                }
                .padding(18)
            }
            .frame(width: 760, height: 506)
            .background(.white)
            .foregroundStyle(.black)
            .environment(\.colorScheme, .light)
        }
    }
}
