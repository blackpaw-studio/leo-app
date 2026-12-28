import UIKit

/// Follows one finger or Pencil from the moment it touches down, so a stroke
/// starts where it was put rather than after a movement threshold.
///
/// A second finger ends a finger's stroke (it is a zoom or a pan). A Pencil's
/// stroke ignores fingers, and a Pencil landing after a resting palm takes over
/// from it. Reports through `onChange`, synchronously.
final class ImageDrawGestureRecognizer: UIGestureRecognizer {
    enum Change: Equatable {
        /// Every point so far, in the view's coordinates. The first call for a
        /// stroke comes with its touch-down point alone.
        case moved([CGPoint])
        case ended([CGPoint])
        case cancelled
    }

    var onChange: (Change) -> Void = { _ in }
    /// Whether the stroke in progress is a Pencil's.
    var isPencilStroke: Bool { tracked?.type == .pencil }

    private var tracked: UITouch?
    private var points: [CGPoint] = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let pencil = touches.first { $0.type == .pencil }
        guard let current = tracked else {
            guard let touch = pencil ?? touches.first else { return }
            // Two fingers landing together are never a stroke.
            guard pencil != nil || touches.count == 1 else {
                state = .failed
                return
            }
            touches.filter { $0 !== touch }.forEach { ignore($0, for: event) }
            start(touch)
            state = .began
            return
        }
        if current.type == .pencil {
            touches.forEach { ignore($0, for: event) }
        } else if let pencil {
            ignore(current, for: event)
            touches.filter { $0 !== pencil }.forEach { ignore($0, for: event) }
            start(pencil)
            state = .changed
        } else {
            cancel()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        points += (event.coalescedTouches(for: tracked) ?? [tracked]).map { $0.preciseLocation(in: view) }
        onChange(.moved(points))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        let stroke = points + [tracked.preciseLocation(in: view)]
        clear()
        onChange(.ended(stroke))
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        cancel()
    }

    override func reset() {
        super.reset()
        // UIKit resets a recognizer that was disabled or preempted mid-stroke.
        if tracked != nil {
            clear()
            onChange(.cancelled)
        }
    }

    // Two-finger zooming and panning go on beside this recognizer, which bows
    // out by itself when a second finger lands.
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    private func start(_ touch: UITouch) {
        tracked = touch
        points = [touch.preciseLocation(in: view)]
        onChange(.moved(points))
    }

    private func cancel() {
        clear()
        onChange(.cancelled)
        state = .cancelled
    }

    private func clear() {
        tracked = nil
        points = []
    }
}
