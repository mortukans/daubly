import Observation
import UIKit

/// Photo and crop box.
@MainActor
@Observable
final class CropModel {
    let photo: UIImage
    var box: CropBox

    init(photo: UIImage) {
        self.photo = photo
        let ratio: CGFloat = photo.size.width / max(1, photo.size.height)
        box = CropBox(photoRatio: ratio, shape: ratio > 1.12 ? .fiveFour : (ratio < 0.9 ? .fourFive : .square))
    }
}
