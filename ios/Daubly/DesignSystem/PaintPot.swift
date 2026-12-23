import DaublyCore
import SwiftUI

/// One enamel pot of real paint: the level sinks with the colour, the lid closes when it is used up.
struct PaintPot: View {
    let number: Int
    let color: RGBColor
    /// Share of the colour that is still unpainted, 0 to 1.
    let level: Double
    let isSelected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 72, height: 96)

    private enum Level: String {
        case full, two_thirds, one_third, empty
    }

    private var step: Level {
        if level > 0.8 { return .full }
        if level > 0.45 { return .two_thirds }
        return level > 0 ? .one_third : .empty
    }

    private var paint: Color { Color(cgColor: color.cgColor) }
    private var isDone: Bool { level <= 0 }

    var body: some View {
        ZStack(alignment: .bottom) {
            pot
            if isSelected && !isDone { brush }
            lid
            label
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .bottom)
        .scaleEffect(isSelected ? 1.16 : 1, anchor: .bottom)
        .offset(y: isSelected ? -8 : 0)
        .animation(reduceMotion ? nil : Animation.spring(response: 0.32, dampingFraction: 0.68), value: isSelected)
    }

    private var pot: some View {
        ZStack {
            Image("pot_paint_mask_" + step.rawValue).renderingMode(.template).resizable().foregroundStyle(paint)
            Image("pot_shade_" + step.rawValue).resizable()
            Image("pot_highlight_" + step.rawValue).resizable()
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .id(step)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: step)
    }

    private var brush: some View {
        ZStack {
            Image("brush_paint_mask").renderingMode(.template).resizable().foregroundStyle(paint)
            Image("brush_shade").resizable()
        }
        .frame(width: 72, height: 150)
        // Taller than the pot: it may stick out at the top without moving anything.
        .frame(width: 72, height: Self.size.height, alignment: .bottom)
        .transition(.opacity)
    }

    private var lid: some View {
        ZStack {
            Image("lid_paint_mask").renderingMode(.template).resizable().foregroundStyle(paint)
            Image("lid_shade").resizable()
            Image("lid_highlight").resizable()
            Icon("check", size: 18)
                .foregroundStyle(color.prefersLightText ? Color.white : Theme.deepInk)
                .position(x: 36, y: 34)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .rotationEffect(.degrees(isDone || reduceMotion ? 0 : -14))
        .offset(y: isDone || reduceMotion ? 0 : -34)
        .opacity(isDone ? 1 : 0)
        .animation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.spring(response: 0.36, dampingFraction: 0.62), value: isDone)
    }

    private var label: some View {
        Text(verbatim: String(number))
            .font(.custom(Theme.Weight.bold.rawValue, fixedSize: 17))
            .tracking(-0.85)
            .foregroundStyle(Theme.deepInk)
            .position(x: 36, y: 72)
            .frame(width: Self.size.width, height: Self.size.height)
    }
}
