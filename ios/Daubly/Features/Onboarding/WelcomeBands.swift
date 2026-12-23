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
                brush.position(x: size.width * (paintSeam + 0.115), y: size.height * 0.45)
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
            .minimumScaleFactor(0.7)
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
        0.012, -0.018, 0.021, -0.006, 0.016, -0.024, 0.008, -0.013, 0.026, -0.009, 0.014, -0.021, 0.019, -0.004, 0.023, -0.016, 0.006, -0.026, 0.017, -0.011,
        0.024, -0.007, 0.013, -0.02, 0.01, -0.015, 0.022, -0.005, 0.018, -0.023, 0.009, -0.012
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
