import SwiftUI
import UIKit

/// Slider with a thick stripe of paint behind an enamel knob.
struct PaintSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    /// Values above need Pro. The knob stops here and `onLimit` is called once per drag.
    var limit: Double?
    var onLimit: () -> Void = {}
    let label: LocalizedStringKey
    let valueText: String

    @State private var hitLimit = false
    private let knob: CGFloat = 28

    var body: some View {
        GeometryReader { proxy in
            let travel: CGFloat = max(1, proxy.size.width - knob)
            let position: CGFloat = travel * CGFloat(fraction(of: value))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line).frame(height: 8)
                PaintedStripe().frame(width: position + knob / 2, height: 8).clipShape(Capsule())
                lockMark(travel: travel)
                knobView.offset(x: position)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(drag(travel: travel))
        }
        .frame(height: 36)
        .accessibilityElement()
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: valueText))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(value + step)
            case .decrement: set(value - step)
            @unknown default: break
            }
        }
    }

    @ViewBuilder
    private func lockMark(travel: CGFloat) -> some View {
        if let limit, limit < range.upperBound {
            Icon("lock", size: 13)
                .foregroundStyle(Theme.inkSoft)
                .frame(width: 22, height: 22)
                .background(Theme.surface, in: Circle())
                .overlay { Circle().strokeBorder(Theme.line, lineWidth: 1) }
                .offset(x: travel * CGFloat(fraction(of: limit)) + knob + 4)
        }
    }

    private var knobView: some View {
        Circle()
            .fill(Color.white)
            .frame(width: knob, height: knob)
            .overlay { Circle().strokeBorder(Theme.cobalt, lineWidth: 5) }
            .shadow(color: Color.black.opacity(0.22), radius: 3, x: 0, y: 2)
    }

    /// A few points of movement first, so that scrolling the page does not change a value.
    private func drag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { gesture in
                let part: Double = min(1, max(0, Double((gesture.location.x - knob / 2) / travel)))
                set(range.lowerBound + (range.upperBound - range.lowerBound) * part)
            }
            .onEnded { _ in hitLimit = false }
    }

    private func fraction(of value: Double) -> Double {
        min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
    }

    private func set(_ wanted: Double) {
        var next: Double = range.lowerBound + ((wanted - range.lowerBound) / step).rounded() * step
        next = min(range.upperBound, max(range.lowerBound, next))
        var isBeyondLimit = false
        if let limit, next > limit + step * 0.01 {
            next = limit
            isBeyondLimit = true
        }
        if next != value { value = next }
        // After the new value, because a change of the value takes the hint away again.
        if isBeyondLimit && !hitLimit {
            hitLimit = true
            onLimit()
        }
    }
}

/// A stripe of cobalt paint with the same strokes as on the canvas.
struct PaintedStripe: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Theme.cobalt
                // The tile is 512 pt wide, a stripe wants finer bristles: drawn large, then scaled down.
                Group {
                    Image("stroke_a_shade").resizable(resizingMode: .tile).opacity(0.62)
                    Image("stroke_a_light").resizable(resizingMode: .tile).opacity(0.46)
                }
                .frame(width: proxy.size.width / 0.43, height: proxy.size.height / 0.43)
                .scaleEffect(0.43, anchor: .topLeading)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .accessibilityHidden(true)
    }
}

/// Small cadmium yellow label.
struct ProBadge: View {
    var body: some View {
        Text(verbatim: "Pro")
            .displayFont(11, .bold, relativeTo: .caption)
            .foregroundStyle(Theme.deepInk)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.cadmium, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Thin bar of paint with the share that is done.
struct PaintProgressBar: View {
    let fraction: Double
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule().fill(fraction >= 1 ? Theme.viridian : Theme.cobalt)
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * CGFloat(min(1, fraction))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Lets the edge swipe work although the system title bar is hidden.
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        /// Only for the screen this view belongs to.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigation = navigationController, navigation.viewControllers.count > 1 else { return false }
            var node: UIViewController? = self
            while let current = node {
                if current === navigation.topViewController { return true }
                node = current.parent
            }
            return false
        }
    }
}

/// iOS 26 can go back with a swipe from anywhere on the screen. On the easel that swipe is a brush stroke.
struct SwipeBackBlocker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            allowSwipe(false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            allowSwipe(true)
        }

        private func allowSwipe(_ isAllowed: Bool) {
            navigationController?.interactivePopGestureRecognizer?.isEnabled = isAllowed
            if #available(iOS 26.0, *) {
                navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = isAllowed
            }
        }
    }
}

extension View {
    /// Own title bar instead of the system one, with the edge swipe kept alive.
    func hidesSystemBar() -> some View {
        toolbar(.hidden, for: .navigationBar).background(SwipeBackEnabler().frame(width: 0, height: 0))
    }
}

/// System share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Something to share, for `.sheet(item:)`.
struct SharedFile: Identifiable {
    let id = UUID()
    let items: [Any]
}
