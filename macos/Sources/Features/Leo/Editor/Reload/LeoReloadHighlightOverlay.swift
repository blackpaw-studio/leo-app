import AppKit
import LeoKit

/// The lines a reload changed, tinted for a moment (06a): one band per
/// changed block, across the view, fading out over `duration` on the
/// injected clock. Layers over the text view: it never edits the text,
/// regenerates its paragraphs or invalidates its layout, and lays out
/// nothing itself (bands are framed only over lines already in the viewport).
@MainActor
final class LeoReloadHighlightOverlay: NSView {
    static let duration: TimeInterval = 1.5
    /// How often the fade steps.
    static let frameInterval: Duration = .milliseconds(33)

    /// The bands' new-text lines, while the highlight shows.
    private(set) var bandLines: [Range<Int>] = []
    /// The bands' frames in the text view, over the lines laid out in view.
    private(set) var bandFrames: [NSRect] = []
    /// 1 when the reload lands, 0 once the fade ends.
    var opacity: Float { layer?.opacity ?? 0 }
    /// Whether the bands are fading out (a reload's); a preview's hold.
    var isFading: Bool { fade != nil }

    private let clock: LeoReloadClock
    private weak var textView: LeoEditorTextView?
    private var startedAt: Date?
    private var fade: Task<Void, Never>?
    private var bandLayers: [CALayer] = []

    init(clock: LeoReloadClock) {
        self.clock = clock
        super.init(frame: .zero)
        wantsLayer = true
        layer?.opacity = 0
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Clicks go to the text below.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Joins `textView`, over its text.
    func install(in textView: LeoEditorTextView) {
        self.textView = textView
        frame = textView.bounds
        autoresizingMask = [.width, .height]
        textView.addSubview(self)
    }

    /// Tints `lines` (empty ranges, pure deletions, are skipped), replacing
    /// any highlight still showing. A reload's bands fade; with `fades`
    /// false (an editor preview) they hold until `clear`.
    func show(_ lines: [Range<Int>], fades: Bool = true) {
        bandLines = lines.filter { !$0.isEmpty }
        guard !bandLines.isEmpty else { return clear() }
        fade?.cancel()
        fade = nil
        startedAt = fades ? clock.now() : nil
        setOpacity(1)
        layoutBands()
        if fades { startFade() }
    }

    /// Takes the highlight away at once.
    func clear() {
        fade?.cancel()
        fade = nil
        startedAt = nil
        bandLines = []
        setOpacity(0)
        layoutBands()
    }

    /// Frames the bands over the lines in the viewport (on every layout and scroll).
    func layoutBands() {
        if let textView, frame != textView.bounds { frame = textView.bounds }
        bandFrames = bandLines.isEmpty ? [] : visibleFrames()
        while bandLayers.count < bandFrames.count {
            let band = CALayer()
            band.actions = ["position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(band)
            bandLayers.append(band)
        }
        let color = Self.tint(for: effectiveAppearance)
        for (index, band) in bandLayers.enumerated() {
            band.isHidden = index >= bandFrames.count
            guard index < bandFrames.count else { continue }
            band.frame = bandFrames[index]
            band.backgroundColor = color
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layoutBands()
    }

    private static func tint(for appearance: NSAppearance) -> CGColor {
        var color = NSColor.systemYellow.cgColor
        appearance.performAsCurrentDrawingAppearance {
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            color = NSColor.systemYellow.withAlphaComponent(isDark ? 0.16 : 0.24).cgColor
        }
        return color
    }

    private func setOpacity(_ value: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.opacity = value
        CATransaction.commit()
    }

    private func startFade() {
        fade?.cancel()
        let clock = clock
        fade = Task { [weak self] in
            while true {
                do { try await clock.sleep(Self.frameInterval) } catch { return }
                guard let self, !Task.isCancelled, step() else { return }
            }
        }
    }

    /// One step of the fade; false once it is over.
    private func step() -> Bool {
        guard let startedAt else { return false }
        let elapsed = clock.now().timeIntervalSince(startedAt)
        guard elapsed < Self.duration else {
            clear()
            return false
        }
        setOpacity(Float(1 - elapsed / Self.duration))
        return true
    }

    /// Each band clipped to the lines laid out in view: one rectangle from
    /// the top of its first such line to the bottom of its last.
    private func visibleFrames() -> [NSRect] {
        guard let textView, let index = textView.viewStack?.buffer?.lineIndex, let viewport = textView.viewportCharacterRange else { return [] }
        let shown = index.line(at: viewport.location)..<(index.line(at: NSMaxRange(viewport)) + 1)
        return bandLines.compactMap { lines in
            let visible = lines.clamped(to: shown)
            guard !visible.isEmpty, let top = rowFrame(ofLine: visible.lowerBound, in: textView, index: index),
                  let bottom = rowFrame(ofLine: visible.upperBound - 1, in: textView, index: index) else { return nil }
            return NSRect(x: 0, y: top.minY, width: textView.bounds.width, height: bottom.maxY - top.minY)
        }
    }

    /// The laid-out fragment holding the start of `line`, in the text view.
    private func rowFrame(ofLine line: Int, in textView: LeoEditorTextView, index: LeoLineIndex) -> NSRect? {
        guard let start = index.range(ofLine: line)?.lowerBound, let layoutManager = textView.textLayoutManager,
              let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: start),
              let fragment = layoutManager.textLayoutFragment(for: location) else { return nil }
        return fragment.layoutFragmentFrame.offsetBy(dx: 0, dy: textView.textContainerOrigin.y)
    }
}
