import UIKit

/// A real brush with wet paint on it that shows where the finger paints.
final class BrushCursor: UIView {
    /// Position of the bristle tip in the 72 x 150 pt picture.
    private static let tip = CGPoint(x: 42, y: 128)

    private let paint = UIImageView(image: UIImage(named: "brush_free_mask")?.withRenderingMode(.alwaysTemplate))
    private let handle = UIImageView(image: UIImage(named: "brush_free"))
    /// With Reduce Motion the brush stays away.
    var isStill = false

    var color: CGColor? {
        didSet { paint.tintColor = color.map { UIColor(cgColor: $0) } }
    }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 72, height: 150))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        alpha = 0
        for part in [paint, handle] {
            part.frame = bounds
            part.contentMode = .scaleToFill
            addSubview(part)
        }
        layer.anchorPoint = CGPoint(x: Self.tip.x / 72, y: Self.tip.y / 150)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func follow(_ point: CGPoint) {
        guard !isStill else { return }
        layer.removeAllAnimations()
        center = point
        alpha = 1
        transform = .identity
    }

    /// A tap: the brush dips down and lifts off again.
    func dab(at point: CGPoint) {
        guard !isStill else { return }
        layer.removeAllAnimations()
        center = point
        alpha = 1
        transform = CGAffineTransform(translationX: 0, y: -6)
        UIView.animate(withDuration: 0.1, delay: 0, options: [.curveEaseOut]) {
            self.transform = .identity
        } completion: { _ in
            self.leave()
        }
    }

    func leave() {
        UIView.animate(withDuration: 0.3, delay: 0.12, options: [.beginFromCurrentState, .curveEaseIn]) {
            self.alpha = 0
            self.transform = CGAffineTransform(translationX: 10, y: -14)
        }
    }
}
