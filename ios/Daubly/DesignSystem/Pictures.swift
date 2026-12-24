import SwiftUI
import UIKit

/// A picture in a real moulding. The opening of the frame asset starts 16 pt from its edge.
struct FramedPicture<Content: View>: View {
    let style: FrameStyle
    /// Width / height of the picture itself.
    let ratio: CGFloat
    /// 1 is the full moulding, smaller values suit small pictures.
    var thickness: CGFloat = 1
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let border: CGFloat = 16 * thickness
            ZStack {
                content()
                    .frame(width: max(1, proxy.size.width - 2 * border + 2), height: max(1, proxy.size.height - 2 * border + 2))
                    .clipped()
                moulding(proxy.size)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(FramedPictureMath.outerRatio(ratio, border: 16 * thickness), contentMode: .fit)
    }

    /// Drawn larger or smaller than its size in points, so that thin frames keep their profile.
    private func moulding(_ size: CGSize) -> some View {
        let cap: CGFloat = FramedPictureMath.cap
        return Image(style.imageName)
            .resizable(capInsets: EdgeInsets(top: cap, leading: cap, bottom: cap, trailing: cap), resizingMode: .stretch)
            .frame(width: size.width / thickness, height: size.height / thickness)
            .scaleEffect(thickness)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

enum FramedPictureMath {
    /// The moulding is 16 pt wide, but its shadow on the picture reaches 40 pt. A smaller cap stretches that shadow over the whole picture.
    static let cap: CGFloat = 44

    /// Width / height including the moulding, close enough for a typical width of 160 to 340 pt.
    static func outerRatio(_ ratio: CGFloat, border: CGFloat) -> CGFloat {
        let width: CGFloat = 200
        return width / ((width - 2 * border) / max(0.1, ratio) + 2 * border)
    }
}

/// JPEG data from the database, decoded away from the main thread.
struct StoredPicture: View {
    let data: Data?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.linen
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: data) {
            guard let data else { return }
            image = await Task.detached(priority: .userInitiated) { UIImage(data: data)?.preparingForDisplay() }.value
        }
        .accessibilityHidden(true)
    }
}
