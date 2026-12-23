import UIKit
import UIKit.UIGestureRecognizerSubclass

/// One finger paints. As soon as a second finger comes down, this recogniser gives up and the scroll view moves and zooms.
/// A tap paints on lift, a drag paints after a short way, a long press picks the number under the finger.
final class EaselTouchRecognizer: UIGestureRecognizer {
    enum Event {
        case tap(CGPoint)
        case strokeBegan(from: CGPoint, to: CGPoint)
        case strokeMoved(from: CGPoint, to: CGPoint)
        case strokeEnded
        /// A second finger came down right after the start: this was the beginning of a pinch, not a stroke.
        case strokeCancelled
        case longPress(CGPoint)
    }

    /// Locations are in the coordinates of the view the recogniser belongs to.
    var onEvent: ((Event) -> Void)?

    /// A second finger usually lands within this time. Nothing is painted before.
    private static let patience: TimeInterval = 0.07
    private static let slop: CGFloat = 9
    /// A stroke this young is taken back when a second finger lands.
    private static let youngStroke: TimeInterval = 0.35
    /// In milliseconds.
    private static let holdTime = 500

    private var finger: UITouch?
    private var start: CGPoint = .zero
    private var last: CGPoint = .zero
    private var startTime: TimeInterval = 0
    private var isStroking = false
    private var hold: Task<Void, Never>?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if finger != nil || touches.count > 1 {
            giveUp()
            return
        }
        guard let touch = touches.first else { return }
        finger = touch
        start = touch.location(in: view)
        last = start
        startTime = touch.timestamp
        isStroking = false
        hold = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Self.holdTime))
            if !Task.isCancelled { self?.held() }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        let point: CGPoint = finger.location(in: view)
        if isStroking {
            for touch in event.coalescedTouches(for: finger) ?? [finger] {
                let next: CGPoint = touch.location(in: view)
                onEvent?(.strokeMoved(from: last, to: next))
                last = next
            }
            return
        }
        let way: CGFloat = hypot(point.x - start.x, point.y - start.y)
        guard way > Self.slop, finger.timestamp - startTime > Self.patience else { return }
        stopHold()
        isStroking = true
        state = .began
        onEvent?(.strokeBegan(from: start, to: point))
        last = point
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        stopHold()
        if isStroking {
            onEvent?(.strokeEnded)
            state = .ended
        } else if state == .possible {
            onEvent?(.tap(finger.location(in: view)))
            state = .ended
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        giveUp()
    }

    override func reset() {
        stopHold()
        finger = nil
        isStroking = false
    }

    private func held() {
        guard finger != nil, !isStroking, state == .possible else { return }
        onEvent?(.longPress(start))
        state = .ended
    }

    private func giveUp() {
        stopHold()
        if isStroking {
            let age: TimeInterval = ProcessInfo.processInfo.systemUptime - startTime
            onEvent?(age < Self.youngStroke ? .strokeCancelled : .strokeEnded)
        }
        state = isStroking ? .cancelled : .failed
    }

    private func stopHold() {
        hold?.cancel()
        hold = nil
    }
}
