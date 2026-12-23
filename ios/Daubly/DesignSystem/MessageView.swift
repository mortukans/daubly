import SwiftUI

/// Full screen message with an illustration: errors and dead ends, always with a way out.
struct MessageView: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var art: String = "illus_error"
    let primary: LocalizedStringKey
    var icon: String?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 12)
            Image(art).resizable().scaledToFit().frame(maxWidth: 320, maxHeight: 280).accessibilityHidden(true)
            Text(title)
                .displayFont(21, .bold, relativeTo: .title)
                .foregroundStyle(Theme.ink)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)
            Text(message).font(.callout).lineSpacing(3).foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 12)
            Button(action: action) { ButtonLabel(title: primary, icon: icon) }.buttonStyle(PrimaryButtonStyle())
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
