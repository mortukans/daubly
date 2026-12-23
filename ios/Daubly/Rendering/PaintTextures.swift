import CoreGraphics
import DaublyCore
import UIKit

/// The tileable reliefs from the asset catalog. Loaded once, read from any thread.
final class PaintTextures: @unchecked Sendable {
    static let shared = PaintTextures()

    struct Relief {
        let shade: CGImage?
        let light: CGImage?
    }

    /// Strengths from DESIGN_SPEC.md, section 4.
    enum Strength {
        static let rawShade: CGFloat = 0.50
        static let rawLight: CGFloat = 0.50
        static let paintedShade: CGFloat = 0.30
        static let paintedLight: CGFloat = 0.25
        static let strokeShade: CGFloat = 0.62
        static let strokeLight: CGFloat = 0.46
        /// Dark hairline where the paint of one region ends.
        static let edge: CGFloat = 0.10
    }

    /// Side of one tile in picture pixels.
    static let weaveSide: CGFloat = 512
    static let strokeSide: CGFloat = 460
    static let dabSide: CGFloat = 317

    let linen: Relief
    private let horizontal: Relief
    private let diagonal: Relief
    private let vertical: Relief
    private let dabs: Relief

    private init() {
        func relief(_ name: String) -> Relief {
            Relief(shade: PaintTextures.image(name + "_shade"), light: PaintTextures.image(name + "_light"))
        }
        linen = relief("canvas")
        horizontal = relief("stroke_a")
        diagonal = relief("stroke_b")
        vertical = relief("stroke_c")
        dabs = relief("stroke_d")
    }

    /// Always one pixel per point, whatever scale the catalog gives the file.
    private static func image(_ name: String) -> CGImage? { UIImage(named: name)?.cgImage }

    func stroke(_ direction: BrushDirection) -> Relief {
        switch direction {
        case .horizontal: return horizontal
        case .rising, .falling: return diagonal
        case .vertical: return vertical
        case .dabs: return dabs
        }
    }
}
