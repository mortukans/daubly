import SwiftUI

/// The enamel sign: cobalt, a soft gloss on the upper half, a white line inside, and a darker lower edge that gives way when pressed.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let isDown: Bool = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
        return configuration.label
            .displayFont(16, .semibold, relativeTo: .headline)
            .foregroundStyle(Theme.onCobalt)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background {
                shape.fill(Theme.cobalt)
                shape.fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.46)))
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5).padding(4)
            }
            .background(shape.fill(Theme.cobaltDeep).offset(y: isDown ? 0 : 4))
            .shadow(color: Color(red: 0.08, green: 0.15, blue: 0.5).opacity(colorScheme == .dark ? 0 : 0.22), radius: 11, x: 0, y: 10)
            .opacity(isEnabled ? 1 : 0.45)
            .offset(y: isDown ? 4 : 0)
            .contentShape(shape)
            .animation(.easeOut(duration: isDown ? 0.08 : 0.12), value: isDown)
    }
}

/// Surface with a cobalt outline.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
        return configuration.label
            .displayFont(15, .semibold, relativeTo: .headline)
            .foregroundStyle(Theme.link)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.surface, in: shape)
            .overlay { shape.strokeBorder(Theme.cobalt.opacity(0.38), lineWidth: 1.5) }
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .contentShape(shape)
    }
}

/// Text only.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.link)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Icon and text side by side, for the big buttons.
struct ButtonLabel: View {
    let title: LocalizedStringKey
    var icon: String?

    var body: some View {
        HStack(spacing: 10) {
            if let icon { Icon(icon, size: 24) }
            Text(title)
        }
        .padding(.vertical, 6)
    }
}

/// Template icon from the asset catalog, name without "icon_".
struct Icon: View {
    let name: String
    let size: CGFloat

    init(_ name: String, size: CGFloat = 24) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image("icon_" + name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Look of the round 44 pt buttons. Also the label of menus and pickers.
struct CircleIcon: View {
    let icon: String
    var size: CGFloat = 44
    var color: Color = Theme.ink

    var body: some View {
        Icon(icon, size: size * 0.55)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(Theme.surface, in: Circle())
            .overlay { Circle().strokeBorder(Theme.line, lineWidth: 1) }
            .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.3).opacity(0.10), radius: 4.5, x: 0, y: 3)
            .contentShape(Circle())
    }
}

struct CircleButton: View {
    let icon: String
    let label: LocalizedStringKey
    var size: CGFloat = 44
    var color: Color = Theme.ink
    let action: () -> Void

    var body: some View {
        Button(action: action) { CircleIcon(icon: icon, size: size, color: color) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(label))
    }
}

/// Title bar with a round button on the left and anything on the right.
struct TitleBar<Trailing: View>: View {
    let title: String
    var backIcon: String = "back"
    let back: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ZStack {
            Text(verbatim: title)
                .displayFont(15, .semibold, relativeTo: .headline)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 60)
                .accessibilityAddTraits(.isHeader)
            HStack {
                CircleButton(icon: backIcon, label: backIcon == "close" ? "Close" : "Back", action: back)
                    .accessibilityIdentifier("back")
                Spacer()
                trailing()
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
    }
}

extension TitleBar where Trailing == EmptyView {
    init(title: String, backIcon: String = "back", back: @escaping () -> Void) {
        self.init(title: title, backIcon: backIcon, back: back, trailing: { EmptyView() })
    }
}
