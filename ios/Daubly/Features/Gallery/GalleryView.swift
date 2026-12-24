import PhotosUI
import SwiftData
import SwiftUI

/// Home: the studio wall with everything in progress, the shelf with our own pictures, and the button for a new photo.
struct GalleryView: View {
    @Query(sort: \Painting.updatedAt, order: .reverse) private var paintings: [Painting]
    @Environment(Router.self) private var router
    @State private var visits = 0
    @State private var preview: BuiltInPicture?

    /// Written out, because the private query would make the automatic initialiser private.
    init() {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if paintings.isEmpty { emptyWall } else { wall }
                shelf
            }
            .padding(.bottom, 28)
        }
        .studioWall()
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .hidesSystemBar()
        .sheet(item: $preview) { picture in PicturePreviewSheet(picture: picture) }
        .onAppear { visits += 1 }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Your wall")
                .titleFont()
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            CircleButton(icon: "settings", label: "Settings") { router.open(.settings) }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    private var wall: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .bottom), GridItem(.flexible(), spacing: 16, alignment: .bottom)], spacing: 22) {
            ForEach(paintings) { painting in GalleryCard(painting: painting) }
        }
        .padding(.horizontal, Theme.margin)
    }

    private var emptyWall: some View {
        VStack(spacing: 10) {
            Image("illus_empty").resizable().scaledToFit().frame(maxWidth: 280).accessibilityHidden(true)
            Text("A wall waiting for pictures")
                .displayFont(20, .bold, relativeTo: .title)
                .foregroundStyle(Theme.ink)
            Text("Turn a photo you love into a canvas with numbers, or start with one of ours below.")
                .font(.callout)
                .lineSpacing(3)
                .foregroundStyle(Theme.inkSoft)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.bottom, 8)
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("From our studio")
                    .headingFont()
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("See all") { router.open(.allPictures) }.buttonStyle(QuietButtonStyle())
            }
            .padding(.leading, Theme.margin)
            .padding(.trailing, 8)
            ZStack(alignment: .bottom) {
                Ledge()
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .bottom, spacing: 14) {
                        ForEach(BuiltInPictures.all) { picture in
                            ShelfPicture(picture: picture, height: picture.ratio > 1 ? 126 : 150) { preview = picture }
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .frame(height: 162)
                .padding(.bottom, 29)
            }
        }
        .padding(.top, 26)
    }

    private var bottomBar: some View {
        // 24 pt to the banner, measured from the lower edge of the button, which hangs 4 pt below its frame.
        VStack(spacing: 28) {
            PhotoPickerButton(title: "New from photo").padding(.horizontal, Theme.margin)
            AdBanner(round: visits)
        }
        .padding(.top, 16)
        .padding(.bottom, 10)
        .background {
            LinearGradient(
                stops: [.init(color: Theme.wall.opacity(0), location: 0), .init(color: Theme.wall, location: 0.22)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// Wooden board under the shelf pictures.
struct Ledge: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(colorScheme == .dark ? "ledge_dark" : "ledge")
            .resizable(capInsets: EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24), resizingMode: .stretch)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .accessibilityHidden(true)
    }
}

/// Opens the system photo picker and starts the converter with the chosen picture. No photo permission needed.
struct PhotoPickerButton: View {
    let title: LocalizedStringKey
    @Environment(Router.self) private var router
    @State private var item: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) { ButtonLabel(title: title, icon: "photo_add") }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("newFromPhoto")
            .onChange(of: item) { _, chosen in
                guard let chosen else { return }
                item = nil
                router.start(with: .picked(chosen))
            }
    }
}

/// One of our pictures, leaning on the ledge.
struct ShelfPicture: View {
    let picture: BuiltInPicture
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(picture.imageName)
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 1) }
                .shadow(color: Color.black.opacity(0.24), radius: 6, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: picture.title))
        .accessibilityIdentifier("picture_" + picture.id)
    }
}

/// All built-in pictures.
struct BuiltInListView: View {
    @Environment(Router.self) private var router
    @State private var preview: BuiltInPicture?

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "From our studio"), back: { router.back() })
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .bottom), GridItem(.flexible(), spacing: 16, alignment: .bottom)], spacing: 20) {
                    ForEach(BuiltInPictures.all) { picture in cell(picture) }
                }
                .padding(Theme.margin)
            }
        }
        .studioWall()
        .hidesSystemBar()
        .sheet(item: $preview) { picture in PicturePreviewSheet(picture: picture) }
    }

    private func cell(_ picture: BuiltInPicture) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ShelfPicture(picture: picture, height: picture.ratio > 1 ? 138 : 190) { preview = picture }
            Text(verbatim: picture.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            Text("\(picture.colors) colors · about \(picture.minutes) min").font(.caption).foregroundStyle(Theme.inkSoft)
        }
    }
}

/// A closer look at one of our pictures before it goes on the easel.
struct PicturePreviewSheet: View {
    let picture: BuiltInPicture
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(Router.self) private var router
    @State private var isStarting = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 18) {
            FramedPicture(style: .white, ratio: picture.ratio) {
                Image(picture.imageName).resizable().scaledToFill()
            }
            .frame(maxHeight: .infinity)
            .shadow(color: Color.black.opacity(0.2), radius: 14, x: 0, y: 10)
            .accessibilityHidden(true)
            Text(verbatim: picture.title).displayFont(21, .bold, relativeTo: .title).foregroundStyle(Theme.ink)
            FactRow {
                Fact(icon: "colours", text: "\(picture.colors) colors")
                Fact(icon: "regions", text: "\(picture.regions) areas")
                Fact(icon: "clock", text: "About \(picture.minutes) min")
            }
            Button(action: start) {
                if isStarting { ProgressView().tint(Theme.onCobalt) } else { ButtonLabel(title: "Start painting", icon: "brush") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isStarting)
            .accessibilityIdentifier("startPainting")
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 34)
        .padding(.bottom, 20)
        .frame(maxHeight: .infinity)
        .studioWall()
        .overlay(alignment: .topTrailing) { CircleButton(icon: "close", label: "Close") { dismiss() }.padding(14) }
        .presentationDetents([.large])
        .presentationCornerRadius(26)
        .alert("This picture did not open", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("There may be no free space left on this iPhone.")
        }
    }

    private func start() {
        isStarting = true
        Task {
            do {
                let painting: Painting = try await PaintingLibrary(context: modelContext).start(picture)
                dismiss()
                router.path = [.easel(painting.id)]
            } catch {
                isStarting = false
                failed = true
            }
        }
    }
}

/// Icon with a short fact, several in a row.
struct Fact: View {
    let icon: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 6) {
            Icon(icon, size: 18)
            Text(text).font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Theme.inkSoft)
        .accessibilityElement(children: .combine)
    }
}

/// Two or three facts side by side, or below each other when large text needs the room.
struct FactRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { content() }
            VStack(spacing: 4) { content() }
        }
    }
}
