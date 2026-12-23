import DaublyCore
import SwiftUI

/// The signature: a wooden tray with one enamel pot per number. Paint sinks as it is used, lids close when a colour is done.
/// The plate on the wood names the paint on the brush.
struct PaintBox: View {
    static let height: CGFloat = 140
    /// The pots stand this far above the lower edge of the tray.
    private static let floor: CGFloat = 48

    let model: EaselModel
    let bottomInset: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            tray("paintbox_back")
            pots
            tray("paintbox_front").allowsHitTesting(false)
            NamePlate(number: model.selected + 1, name: PaintText.name(model.art.names[model.selected]), left: model.left(model.selected))
                .padding(.bottom, 13)
        }
        .frame(height: Self.height, alignment: .bottom)
        .frame(height: Self.height + bottomInset, alignment: .top)
        .background(alignment: .bottom) { Color("Tray").frame(height: bottomInset + 1).accessibilityHidden(true) }
    }

    private func tray(_ name: String) -> some View {
        Image(colorScheme == .dark ? name + "_dark" : name)
            .resizable(capInsets: EdgeInsets(top: 0, leading: 40, bottom: 0, trailing: 40), resizingMode: .stretch)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .accessibilityHidden(true)
    }

    private var pots: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(model.art.canvas.palette.indices, id: \.self) { index in
                        PotButton(model: model, index: index).id(index)
                    }
                }
                .padding(.horizontal, 14)
            }
            // Brushes and the selected pot rise above the tray.
            .scrollClipDisabled()
            .frame(height: PaintPot.size.height)
            .padding(.bottom, Self.floor)
            .onAppear { reader.scrollTo(model.selected, anchor: .center) }
            .onChange(of: model.selected) { _, selected in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(selected, anchor: .center) }
            }
        }
    }
}

/// Enamel plate with a cobalt line: number, paint and what is left of it.
private struct NamePlate: View {
    let number: Int
    let name: String
    let left: Int

    var body: some View {
        HStack(spacing: 9) {
            Text(verbatim: String(number)).font(.custom(Theme.Weight.bold.rawValue, fixedSize: 15)).tracking(-0.6)
            Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text("\(left) left").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.deepInk.opacity(0.68))
        }
        .foregroundStyle(Theme.deepInk)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            shape.fill(LinearGradient(colors: [.white, Color(red: 0.93, green: 0.94, blue: 0.96)], startPoint: .top, endPoint: .bottom))
            // The same cobalt day and night, like the rims of the pots.
            shape.strokeBorder(Color(red: 0.14, green: 0.27, blue: 0.85), lineWidth: 2)
        }
        .shadow(color: Color.black.opacity(0.24), radius: 3, x: 0, y: 2)
        .contentTransition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: number)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One pot with everything VoiceOver needs to know.
private struct PotButton: View {
    let model: EaselModel
    let index: Int

    var body: some View {
        Button { model.select(index) } label: {
            PaintPot(number: index + 1, color: model.art.canvas.palette[index], level: model.level(index), isSelected: model.selected == index)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .zIndex(model.selected == index ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Number \(index + 1), \(PaintText.name(model.art.names[index]))"))
        .accessibilityValue(model.left(index) == 0 ? Text("Done") : Text("\(model.left(index)) areas left"))
        .accessibilityAddTraits(model.selected == index ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("pot_\(index + 1)")
    }
}

/// Four ways the bristles can show. Changes the whole picture at once.
struct BrushSheet: View {
    let model: EaselModel
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    @State private var showsPaywall = false

    private var limits: PlanLimits { PlanLimits(isPro: store.isPro) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Brushes").displayFont(21, .bold, relativeTo: .title2).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                CircleButton(icon: "close", label: "Close") { dismiss() }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(BrushStyle.allCases) { style in
                    BrushTile(style: style, color: model.art.canvas.palette[model.selected], isOn: model.brush == style, isLocked: !limits.allows(style)) { choose(style) }
                }
            }
            Text("A brush changes the strokes of the whole picture. You can switch at any time.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Theme.margin)
        .background(Theme.wall.ignoresSafeArea())
        .presentationDetents([.height(470)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(26)
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView() }
    }

    private func choose(_ style: BrushStyle) {
        if limits.allows(style) { model.setBrush(style) } else { showsPaywall = true }
    }
}

/// A swatch of real strokes in the current colour.
private struct BrushTile: View {
    let style: BrushStyle
    let color: RGBColor
    let isOn: Bool
    let isLocked: Bool
    let action: () -> Void
    @State private var sample: UIImage?

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Color(cgColor: color.cgColor)
                        .overlay { if let sample { Image(uiImage: sample).resizable().scaledToFill() } }
                        .frame(height: 88)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    if isLocked { ProBadge().padding(8) }
                }
                Text(style.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            }
            .padding(10)
            .card(radius: 16)
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(isOn ? Theme.cobalt : Color.clear, lineWidth: 2.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .task(id: color) { sample = await BrushSample.make(style: style, color: color) }
    }
}
