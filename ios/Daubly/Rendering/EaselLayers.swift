import UIKit

/// All unpainted regions of the chosen colour, breathing softly.
final class PulseLayer: CALayer {
    private let tint = CAShapeLayer()
    private let ghost = CAShapeLayer()

    override init() {
        super.init()
        addSublayer(tint)
        addSublayer(ghost)
    }

    /// Core Animation copies layers with this initialiser.
    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The same glow for another part of the canvas.
    func replace(path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tint.path = path
        if ghost.fillColor != nil { ghost.path = path }
        CATransaction.commit()
    }

    func show(path: CGPath?, color: CGColor?, pattern: UIImage?, reduceMotion: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tint.path = path
        tint.fillColor = color?.copy(alpha: 0.78)
        tint.strokeColor = color
        tint.lineWidth = 2.4
        ghost.path = pattern == nil ? nil : path
        ghost.fillColor = pattern.map { UIColor(patternImage: $0).cgColor }
        opacity = 0.58
        CATransaction.commit()
        guard path != nil, !reduceMotion else {
            removeAnimation(forKey: "pulse")
            return
        }
        // A new stroke must not restart the breath.
        guard animation(forKey: "pulse") == nil else { return }
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 0.38
        breath.toValue = 0.7
        breath.duration = 0.8
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        add(breath, forKey: "pulse")
    }
}

/// Finished paint of one region, uncovered by a growing brush dab, with a wet shine that fades.
final class FlowLayer: CALayer, CAAnimationDelegate {
    private let dab = CALayer()
    private let wet = CALayer()
    /// Not `duration`: every CALayer already has a property of that name.
    private var flowTime: TimeInterval = 0.3
    private var isStill = false
    private var completion: (() -> Void)?

    init(picture: SurfaceImage, origin: CGPoint, zoom: CGFloat, reduceMotion: Bool) {
        super.init()
        frame = picture.rect
        contents = picture.image
        contentsGravity = .resize
        isStill = reduceMotion
        // The start point lies inside the region even when the finger was a little beside it.
        let start = CGPoint(
            x: min(picture.rect.width, max(0, origin.x - picture.rect.minX)), y: min(picture.rect.height, max(0, origin.y - picture.rect.minY))
        )
        let corners: [CGPoint] = [
            .zero, CGPoint(x: bounds.width, y: 0), CGPoint(x: 0, y: bounds.height), CGPoint(x: bounds.width, y: bounds.height)
        ]
        let reach: CGFloat = corners.map { hypot($0.x - start.x, $0.y - start.y) }.max() ?? 1
        flowTime = min(0.62, max(0.24, 0.2 + Double(reach * zoom) / 900))
        guard !reduceMotion else { return }
        prepareWetShine()
        // Solid paint reaches a quarter of the dab's side in every direction.
        let side: CGFloat = max(1, reach * 4.1)
        dab.contents = UIImage(named: "brush_dab_\(Int.random(in: 1 ... 3))")?.cgImage
        dab.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        dab.position = start
        dab.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat.random(in: 0 ..< 2 * .pi)))
        mask = dab
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// A white film in the shape of the region: the same picture as mask.
    private func prepareWetShine() {
        let shape = CALayer()
        shape.frame = bounds
        shape.contents = contents
        wet.frame = bounds
        wet.backgroundColor = UIColor(white: 1, alpha: 0.42).cgColor
        wet.mask = shape
        wet.opacity = 0
        addSublayer(wet)
    }

    func run(completion: @escaping () -> Void) {
        self.completion = completion
        guard !isStill else {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.18
            fade.delegate = self
            add(fade, forKey: "flow")
            return
        }
        let shine = CABasicAnimation(keyPath: "opacity")
        shine.fromValue = 1
        shine.toValue = 0
        shine.duration = flowTime + 0.1
        wet.add(shine, forKey: "shine")
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.06
        grow.toValue = 1
        grow.duration = flowTime
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.6, 0.45, 1)
        grow.delegate = self
        dab.add(grow, forKey: "flow")
    }

    func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        // Runs exactly once, also when the app goes to the background in the middle of a stroke.
        let action: (() -> Void)? = completion
        completion = nil
        action?()
    }
}
