import PhotosUI
import SwiftUI

/// Crop box and shapes.
struct CropView: View {
    @Bindable var model: CropModel
    let close: () -> Void
    let choose: (PhotosPickerItem) -> Void
    let next: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var item: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "Choose the part to paint"), backIcon: "close", back: close) {
                PhotosPicker(selection: $item, matching: .images) { CircleIcon(icon: "photo_add") }
                    .accessibilityLabel(Text("Choose another photo"))
            }
            .padding(.bottom, 8)
            CropCanvas(model: model)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, Theme.margin)
            controls
        }
        .onChange(of: item) { _, chosen in
            guard let chosen else { return }
            item = nil
            choose(chosen)
        }
    }

    private var controls: some View {
        VStack(spacing: 18) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CropShape.allCases) { shape in
                        ShapeChip(shape: shape, isOn: model.box.shape == shape) { model.box.select(shape) }
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            Text("Come close. A face or a pet that fills the frame turns out best.")
                .font(.body)
                .foregroundStyle(Theme.inkSoft)
                .multilineTextAlignment(.center)
                // The photo above gives way, the words stay whole.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, typeSize.isAccessibilitySize ? Theme.margin : 60)
            VStack(spacing: 14) {
                Button(action: next) { ButtonLabel(title: "Turn into a canvas", icon: "regions") }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("toStudio")
                Text("Your photo stays on this iPhone")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.margin)
        }
        .padding(.top, 18)
        .padding(.bottom, 14)
    }
}

/// One aspect preset.
private struct ShapeChip: View {
    let shape: CropShape
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn ? Theme.onCobalt : Theme.ink)
                .padding(.horizontal, 15)
                .frame(minHeight: 40)
                .background(isOn ? Theme.cobalt : Theme.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(isOn ? Color.clear : Theme.line, lineWidth: 1) }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var title: Text {
        switch shape {
        case .free: return Text("Free")
        case .fourFive: return Text(verbatim: "4:5")
        case .square: return Text("Square")
        case .fiveFour: return Text(verbatim: "5:4")
        case .original: return Text("Photo")
        }
    }
}

/// The photo with a movable box. Drag inside to move it, drag a corner to resize it.
private struct CropCanvas: View {
    @Bindable var model: CropModel
    @State private var startRect: CGRect?
    @State private var isTouching = false

    var body: some View {
        GeometryReader { proxy in
            let frame: CGRect = photoFrame(in: proxy.size)
            ZStack(alignment: .topLeading) {
                Theme.deepInk.opacity(0.06)
                Image(uiImage: model.photo)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .accessibilityLabel(Text("Your photo"))
                cropOverlay(photo: frame)
            }
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func photoFrame(in box: CGSize) -> CGRect {
        let ratio: CGFloat = model.box.photoRatio
        let width: CGFloat = min(box.width, box.height * ratio)
        let size = CGSize(width: width, height: width / ratio)
        return CGRect(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2, width: size.width, height: size.height)
    }

    private func boxFrame(photo: CGRect) -> CGRect {
        let rect: CGRect = model.box.rect
        return CGRect(
            x: photo.minX + rect.minX * photo.width, y: photo.minY + rect.minY * photo.height, width: rect.width * photo.width,
            height: rect.height * photo.height
        )
    }

    private func cropOverlay(photo: CGRect) -> some View {
        let box: CGRect = boxFrame(photo: photo)
        return ZStack(alignment: .topLeading) {
            Canvas { context, size in
                var shade = Path(CGRect(origin: .zero, size: size))
                shade.addRect(box)
                context.fill(shade, with: .color(Theme.deepInk.opacity(0.55)), style: FillStyle(eoFill: true))
                context.stroke(thirds(of: box), with: .color(.white.opacity(isTouching ? 0.75 : 0.4)), lineWidth: 1)
                context.stroke(Path(box), with: .color(.white), lineWidth: 2)
            }
            .accessibilityHidden(true)
            Color.clear
                .contentShape(Rectangle())
                .frame(width: box.width, height: box.height)
                .offset(x: box.minX, y: box.minY)
                .gesture(moveGesture(photo: photo))
                .accessibilityHidden(true)
            ForEach(CropCorner.allCases, id: \.self) { corner in
                CornerHandle(corner: corner)
                    .position(x: corner.isLeft ? box.minX : box.maxX, y: corner.isTop ? box.minY : box.maxY)
                    .gesture(cornerGesture(corner, photo: photo))
            }
        }
        .coordinateSpace(.named("crop"))
    }

    private func thirds(of box: CGRect) -> Path {
        var path = Path()
        let parts: [CGFloat] = [1.0 / 3, 2.0 / 3]
        for part in parts {
            path.move(to: CGPoint(x: box.minX + box.width * part, y: box.minY))
            path.addLine(to: CGPoint(x: box.minX + box.width * part, y: box.maxY))
            path.move(to: CGPoint(x: box.minX, y: box.minY + box.height * part))
            path.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * part))
        }
        return path
    }

    private func moveGesture(photo: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { gesture in
                let start: CGRect = startRect ?? model.box.rect
                startRect = start
                isTouching = true
                let offset = CGSize(width: gesture.translation.width / photo.width, height: gesture.translation.height / photo.height)
                model.box.move(from: start, by: offset)
            }
            .onEnded { _ in endTouch() }
    }

    private func cornerGesture(_ corner: CropCorner, photo: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
            .onChanged { gesture in
                isTouching = true
                let point = CGPoint(
                    x: (gesture.location.x - photo.minX) / photo.width, y: (gesture.location.y - photo.minY) / photo.height
                )
                model.box.drag(corner, to: point)
            }
            .onEnded { _ in endTouch() }
    }

    private func endTouch() {
        startRect = nil
        isTouching = false
    }
}

/// White angle with a 44 pt touch area.
private struct CornerHandle: View {
    let corner: CropCorner

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 22, y: 46))
            path.addLine(to: CGPoint(x: 22, y: 22))
            path.addLine(to: CGPoint(x: 46, y: 22))
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        .frame(width: 44, height: 44)
        .scaleEffect(x: corner.isLeft ? 1 : -1, y: corner.isTop ? 1 : -1)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}
