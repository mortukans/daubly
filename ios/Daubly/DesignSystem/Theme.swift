import SwiftUI

/// Colours, type and measures of the sunlit studio table.
enum Theme {
    static let wall = Color("Wall")
    static let surface = Color("Surface")
    static let line = Color("Line")
    static let ink = Color("Ink")
    static let inkSoft = Color("InkSoft")
    /// Dark ink in both appearances, for text on cadmium and on enamel.
    static let deepInk = Color("DeepInk")
    static let cobalt = Color("Cobalt")
    /// Cobalt text and icons. Lighter at night, where cobalt itself would be too dark to read.
    static let link = Color("Link")
    static let cobaltDeep = Color("CobaltDeep")
    static let onCobalt = Color("OnCobalt")
    static let vermilion = Color("Vermilion")
    static let cadmium = Color("Cadmium")
    static let viridian = Color("Viridian")
    static let linen = Color("Linen")

    static let margin: CGFloat = 20
    static let cardRadius: CGFloat = 18
    static let buttonRadius: CGFloat = 16

    enum Weight: String {
        case medium = "Unbounded-Medium"
        case semibold = "Unbounded-SemiBold"
        case bold = "Unbounded-Bold"
    }

    /// Unbounded for titles and tins. It runs wide, so sizes stay modest. Grows with Dynamic Type.
    static func display(_ size: CGFloat, _ weight: Weight = .semibold, relativeTo style: Font.TextStyle = .title2) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

}

/// White card with a cool shadow, or a hairline at night.
struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var radius: CGFloat = Theme.cardRadius

    func body(content: Content) -> some View {
        content
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 1)
                }
            }
            .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.3).opacity(colorScheme == .dark ? 0 : 0.09), radius: 12, x: 0, y: 6)
    }
}

extension View {
    /// Unbounded with the tight tracking of the design. Runs wide, so long words may shrink a little.
    func displayFont(_ size: CGFloat, _ weight: Theme.Weight = .semibold, relativeTo style: Font.TextStyle = .title2) -> some View {
        font(Theme.display(size, weight, relativeTo: style)).tracking(-0.038 * size).minimumScaleFactor(0.7)
    }

    func titleFont() -> some View { displayFont(28, .bold, relativeTo: .largeTitle) }
    func headingFont() -> some View { displayFont(16, .semibold, relativeTo: .title3) }

    func card(radius: CGFloat = Theme.cardRadius) -> some View { modifier(CardBackground(radius: radius)) }

    /// The sunlit wall, or the studio at night.
    func studioWall() -> some View { background { StudioWall() } }
}

/// Window light by day, lamp light at night.
struct StudioWall: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // An overlay, because a picture that fills would make its container wider than the screen.
        Theme.wall
            .overlay { Image(colorScheme == .dark ? "wall_dark" : "wall_light").resizable().scaledToFill() }
            .clipped()
            .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
