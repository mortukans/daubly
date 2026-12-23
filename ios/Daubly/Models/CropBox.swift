import CoreGraphics

/// Shapes offered in the crop screen.
enum CropShape: String, CaseIterable, Identifiable {
    case free, fourFive, square, fiveFour, original
    var id: String { rawValue }

    /// Width / height of the cut-out, nil when anything goes or the photo decides.
    var ratio: CGFloat? {
        switch self {
        case .free, .original: return nil
        case .square: return 1
        case .fourFive: return 4.0 / 5
        case .fiveFour: return 5.0 / 4
        }
    }
}

enum CropCorner: CaseIterable, Hashable {
    case topLeft, topRight, bottomLeft, bottomRight
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var isTop: Bool { self == .topLeft || self == .topRight }
}

/// Crop rectangle in unit coordinates of the photo: 0 to 1, origin top left.
struct CropBox: Equatable {
    static let smallest: CGFloat = 0.12

    /// Width / height of the photo.
    let photoRatio: CGFloat
    private(set) var rect: CGRect
    private(set) var shape: CropShape

    init(photoRatio: CGFloat, shape: CropShape = .square) {
        self.photoRatio = max(0.01, photoRatio)
        self.shape = shape
        rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        fit(scale: 0.92)
    }

    /// Width / height in unit coordinates for the chosen shape.
    private var unitRatio: CGFloat? { shape == .original ? 1 : shape.ratio.map { $0 / photoRatio } }

    mutating func select(_ newShape: CropShape) {
        shape = newShape
        if newShape != .free { fit(scale: 0.92) }
    }

    /// Largest centred rectangle of the current shape, a little smaller than the photo.
    private mutating func fit(scale: CGFloat) {
        var width: CGFloat = scale
        var height: CGFloat = scale
        if let ratio = unitRatio {
            if ratio > 1 { height = scale / ratio } else { width = scale * ratio }
        }
        rect = CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

    /// Moves the box, but never out of the photo.
    mutating func move(from start: CGRect, by offset: CGSize) {
        let x: CGFloat = min(1 - start.width, max(0, start.minX + offset.width))
        let y: CGFloat = min(1 - start.height, max(0, start.minY + offset.height))
        rect = CGRect(x: x, y: y, width: start.width, height: start.height)
    }

    /// Drags one corner while the opposite one stays where it is.
    mutating func drag(_ corner: CropCorner, to point: CGPoint) {
        let anchorX: CGFloat = corner.isLeft ? rect.maxX : rect.minX
        let anchorY: CGFloat = corner.isTop ? rect.maxY : rect.minY
        let roomX: CGFloat = corner.isLeft ? anchorX : 1 - anchorX
        let roomY: CGFloat = corner.isTop ? anchorY : 1 - anchorY
        let wantedX: CGFloat = corner.isLeft ? anchorX - point.x : point.x - anchorX
        let wantedY: CGFloat = corner.isTop ? anchorY - point.y : point.y - anchorY
        var width: CGFloat = min(roomX, max(Self.smallest, wantedX))
        var height: CGFloat = min(roomY, max(Self.smallest, wantedY))
        if let ratio = unitRatio {
            let least: CGFloat = max(Self.smallest, Self.smallest * ratio)
            width = min(roomX, roomY * ratio, max(least, max(wantedX, wantedY * ratio)))
            height = width / ratio
        }
        rect = CGRect(
            x: corner.isLeft ? anchorX - width : anchorX, y: corner.isTop ? anchorY - height : anchorY, width: width, height: height
        )
    }
}
