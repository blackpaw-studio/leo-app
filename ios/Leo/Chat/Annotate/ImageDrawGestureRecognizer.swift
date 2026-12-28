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
    /// Touches that are down but don't draw: a palm, or fingers zooming.
    /// While any is, this recognizer neither fails nor ends, because UIKit
    /// would then keep a Pencil landing beside them from it.
    private var resting: Set<UITouch> = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if isPencilStroke {
            resting.formUnion(touches)
        } else if let pencil = touches.first(where: { $0.type == .pencil }) {
            if let tracked { resting.insert(tracked) }
            resting.formUnion(touches.subtracting([pencil]))
            start(pencil)
        } else if let finger = touches.first, touches.count == 1, tracked == nil, resting.isEmpty {
            start(finger)
        } else {
            // Two or more fingers are never a stroke.
            resting.formUnion(touches)
            guard let tracked else { return }
            resting.insert(tracked)
            clear()
            onChange(.cancelled)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        points += (event.coalescedTouches(for: tracked) ?? [tracked]).map { $0.preciseLocation(in: view) }
        onChange(.moved(points))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let tracked, touches.contains(tracked) {
            let stroke = points + [tracked.preciseLocation(in: view)]
            clear()
            onChange(.ended(stroke))
        }
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if let tracked, touches.contains(tracked) {
            clear()
            onChange(.cancelled)
        }
        lift(touches)
    }

    override func reset() {
        super.reset()
        resting = []
        // UIKit resets a recognizer that was disabled or preempted mid-stroke.
        if tracked != nil {
            clear()
            onChange(.cancelled)
        }
    }

    // Two-finger zooming and panning go on beside this recognizer, which stops
    // drawing by itself when a second finger lands.
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    private func start(_ touch: UITouch) {
        tracked = touch
        points = [touch.preciseLocation(in: view)]
        onChange(.moved(points))
        state = state == .possible ? .began : .changed
    }

    /// Finishes once nothing is down any more.
    private func lift(_ touches: Set<UITouch>) {
        resting.subtract(touches)
        guard tracked == nil, resting.isEmpty else { return }
        state = state == .possible ? .failed : .ended
    }

    private func clear() {
        tracked = nil
        points = []
    }
}
