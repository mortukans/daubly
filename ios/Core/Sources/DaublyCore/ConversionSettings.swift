import Foundation

/// What a person can choose in the studio.
public struct ConversionSettings: Equatable, Hashable, Codable, Sendable {
    public static let colorRange = 8...40
    public static let defaultSeed: UInt64 = 2026

    /// Wanted number of colours. A picture with little variety may end up with fewer.
    public var colorCount: Int
    /// 0 = few large areas, 1 = fine.
    public var detail: Double
    /// Long edge of the working picture.
    public var longEdge: Int
    public var seed: UInt64

    public init(colorCount: Int = 24, detail: Double = 0.5, longEdge: Int = 1000, seed: UInt64 = ConversionSettings.defaultSeed) {
        self.colorCount = colorCount
        self.detail = detail
        self.longEdge = longEdge
        self.seed = seed
    }

    /// The size every stage works in, also the size a `SubjectMask` must have.
    public func workingSize(width: Int, height: Int) -> (width: Int, height: Int) {
        Preparation.workingSize(width: max(1, width), height: max(1, height), longEdge: max(8, longEdge))
    }
}

/// Every constant behind the sliders. Tuned by eye with reference/convert.py; keep both sides equal.
struct ConversionTuning: Equatable, Sendable {
    // Preparation
    var sigmaS: Float
    var sigmaR: Float
    var rounds = 3
    var blur = 2
    var crisp = [2, 2]
    var calm: Float = 0.45
    var vivid: Float = 1.18
    var levels: Float = 0.5
    var local: Float = 0.5
    var localLimit: Float = 0.08
    var localRadius = 16
    // Palette
    var minimumDistance: Float = 0.035
    var restarts = 6
    // Regions
    var beta: Float
    var assignRounds = 6
    var minimumArea: Float
    var minimumRadius: Float
    /// Factor on the size limits in the background and in a face.
    var background: Float = 1.45
    var face: Float = 0.62
    /// Small shapes with at least this contrast grow instead of vanishing.
    var rescue: Float = 0.10
    var corner: Float = 1.2
    // Curves
    var curveSigma = 3.0
    var curveTolerance = 0.5
    var curveLimit = 2.0
    /// Distance between two numbers in one large region.
    var labelSpacing: Float = 150

    init(detail rawDetail: Double) {
        let detail = min(1, max(0, rawDetail))
        func mix(_ calmValue: Double, _ fineValue: Double, _ t: Double) -> Float {
            Float(calmValue + (fineValue - calmValue) * t)
        }
        let size = pow(detail, 0.6)
        sigmaS = mix(16, 5, detail)
        sigmaR = mix(0.45, 0.20, detail)
        beta = mix(0.0012, 0.0004, detail)
        minimumArea = mix(300, 44, size)
        minimumRadius = mix(6.0, 2.6, size)
    }

    /// Factor on the size limits for a region whose mean mask value is `subject`.
    func sizeFactor(_ subject: Float) -> Float {
        SubjectMask.weight(subject, low: background, high: face)
    }
}
