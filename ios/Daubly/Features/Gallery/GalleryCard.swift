import SwiftData
import SwiftUI

/// One framed work on the wall. Unfinished ones go back to the easel, finished ones open large.
struct GalleryCard: View {
    let painting: Painting
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var modelContext
    @State private var isAsking = false
    @State private var isRenaming = false
    @State private var newTitle = ""

    var body: some View {
        Button {
            router.open(painting.isFinished ? .finished(painting.id) : .easel(painting.id))
        } label: {
            VStack(spacing: 10) {
                FramedPicture(style: painting.frame, ratio: painting.ratio, thickness: 0.62) { StoredPicture(data: painting.thumbnailData) }
                    .frame(maxHeight: 210)
                    .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.3).opacity(0.26), radius: 10, x: 0, y: 9)
                caption
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: painting.title))
        .accessibilityValue(painting.isFinished ? Text("Finished") : Text("\(painting.percent) percent painted"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("painting")
        .confirmationDialog("Delete this picture?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The canvas and everything you painted on it are removed. The photo in your library stays.")
        }
        .alert("Rename picture", isPresented: $isRenaming) {
            TextField("Title", text: $newTitle)
            Button("Save") { PaintingLibrary(context: modelContext).rename(painting, to: newTitle) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var caption: some View {
        VStack(spacing: 5) {
            Text(verbatim: painting.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            if painting.isFinished {
                HStack(spacing: 4) {
                    Icon("check", size: 14)
                    Text("Finished")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.viridian)
            } else {
                HStack(spacing: 7) {
                    PaintProgressBar(fraction: painting.fraction, height: 5).frame(width: 64)
                    Text(verbatim: Formats.percent(painting.percent)).font(.caption.monospacedDigit()).foregroundStyle(Theme.inkSoft)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var menu: some View {
        Button {
            newTitle = painting.title
            isRenaming = true
        } label: { Label("Rename", image: "icon_rename") }
        Button { router.open(.printKit(painting.id)) } label: { Label("Print kit", image: "icon_print") }
        Button(role: .destructive) { isAsking = true } label: { Label("Delete", image: "icon_trash") }
    }

    /// The card is on screen until the dialog has gone, so the object goes a moment later.
    private func delete() {
        let library = PaintingLibrary(context: modelContext)
        let doomed: Painting = painting
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            library.delete(doomed)
        }
    }
}
