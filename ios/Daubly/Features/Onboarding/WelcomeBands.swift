import SwiftUI

/// One picture in three slanted bands: photo, numbers, painting. There from the first frame, without waiting for the canvas.
struct WelcomeBands: View {
    let picture: BuiltInPicture
    /// 0 = the still picture, 1 = photo and painting have left.
    let wipe: CGFloat

    private var photoSeam: CGFloat { 0.33 - 0.45 * wipe }
    private var paintSeam: CGFloat { 0.68 + 0.45 * wipe }

    var body: some View {
        GeometryReader { proxy in
            let size: CGSize = proxy.size
            ZStack(alignment: .topLeading) {
                layer(picture.numbersName, size)
                layer(picture.imageName, size).mask { BristleBand(seam: paintSeam) }
                layer(picture.photoName, size).mask { PhotoBand(seam: photoSeam) }
                SeamLine(seam: photoSeam).stroke(Color.white, lineWidth: 3)
                // The tip touches the seam at 60 % of the height, the handle leans to the right.
                brush.rotationEffect(.degrees(20)).position(x: size.width * (paintSeam - 0.01) + 19, y: size.height * 0.6 - 52)
                labels(size).opacity(Double(1 - 3 * wipe))
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
    }

    private func layer(_ name: String, _ size: CGSize) -> some View {
        Image(name).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
    }

    /// Loaded with the color of the band it has just painted.
    private var brush: some View {
        ZStack {
            Image("brush_free_mask").renderingMode(.template).resizable().foregroundStyle(Color(red: 0.05, green: 0.52, blue: 0.53))
            Image("brush_free").resizable()
        }
        .frame(width: 72, height: 150)
        .shadow(color: Color.black.opacity(0.25), radius: 5, x: 3, y: 6)
    }

    private func labels(_ size: CGSize) -> some View {
        HStack(spacing: 0) {
            label("Photo").frame(width: size.width / 3)
            label("Numbers").frame(width: size.width / 3)
            label("Painted").frame(width: size.width / 3)
        }
        .frame(height: size.height - 10, alignment: .bottom)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Theme.deepInk.opacity(0.86), in: Capsule())
    }
}

/// Everything left of a slanted seam. `seam` is a share of the width.
private struct PhotoBand: Shape {
    var seam: CGFloat
    var animatableData: CGFloat {
        get { seam }
        set { seam = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - rect.width, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * (seam + 0.05), y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * (seam - 0.05), y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX - rect.width, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The clean white line between photo and numbers.
private struct SeamLine: Shape {
    var seam: CGFloat
    var animatableData: CGFloat {
        get { seam }
        set { seam = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * (seam + 0.05), y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * (seam - 0.05), y: rect.maxY))
        return path
    }
}

/// Everything right of a seam that looks like the end of a brush stroke.
private struct BristleBand: Shape {
    var seam: CGFloat
    var animatableData: CGFloat {
        get { seam }
        set { seam = newValue }
    }

    /// How far each bristle reached, as a share of the width. Uneven on purpose, the same every time.
    private static let bristles: [CGFloat] = [
        -0.0048, 0.0077, 0.0006, 0.0129, 0.0046, 0.0152, 0.0054, 0.0121, 0.0005, 0.0065, -0.0042, 0.0015, -0.0075, 0.006, -0.004, 0.0051,
        -0.0045, 0.0104, -0.0046, 0.0052, -0.0106, -0.0016, -0.0152, -0.0049, -0.0143, -0.0066, -0.0133, 0.0017, -0.0062, 0.0079, -0.0011, 0.0134,
        0.0041, 0.0139, 0.0064, 0.0119, -0.0015, 0.0078, -0.0046, 0.0047, -0.0077, 0.0027, -0.0084, 0.007, -0.0029, 0.0083, -0.0038, 0.0089,
        -0.0079, 0.0012, -0.0144, -0.0048, -0.0154, -0.0034, -0.0135, -0.0018, -0.0075, 0.0062, -0.0038, 0.013, 0.0015, 0.0152, 0.0035, 0.0152,
        0.0005, 0.0095, -0.0062, 0.0075, -0.0075, 0.0044, -0.005, 0.0063, -0.0058, 0.0103, -0.0053, 0.0063, -0.0048, 0.0048, -0.0076, -0.0017,
        -0.0132, -0.0068, -0.0136, -0.0017, -0.0099, 0.0017, -0.0039, 0.0128, 0.0046, 0.0154, 0.0045, 0.0177, 0.0005, 0.0133, -0.0017, 0.0057
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX + rect.width, y: rect.minY))
        let count: Int = Self.bristles.count
        for index in 0 ..< count {
            let share: CGFloat = CGFloat(index) / CGFloat(count - 1)
            let slant: CGFloat = 0.05 - 0.1 * share
            path.addLine(to: CGPoint(x: rect.minX + rect.width * (seam + slant + Self.bristles[index]), y: rect.minY + rect.height * share))
        }
        path.addLine(to: CGPoint(x: rect.maxX + rect.width, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
