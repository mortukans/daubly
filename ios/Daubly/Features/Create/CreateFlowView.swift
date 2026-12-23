import DaublyCore
import PhotosUI
import SwiftUI

/// From photo to canvas: load, crop, studio. Covers the gallery until the canvas is saved or the painter leaves.
struct CreateFlowView: View {
    let source: PhotoSource

    private enum Stage {
        case loading
        case crop
        case studio(StudioModel)
        case failed
    }

    @Environment(Router.self) private var router
    @Environment(Store.self) private var store
    @State private var stage: Stage = .loading
    @State private var crop: CropModel?
    @State private var current: PhotoSource?
    @State private var attempt = 0
    /// Attempt that is on screen. Coming back from a full-screen cover must not load the photo again.
    @State private var loadedAttempt: Int?
    /// Slider positions, kept when the painter goes back to the crop.
    @State private var lastChoice: StudioModel.Choice?

    var body: some View {
        ZStack {
            StudioWall()
            switch stage {
            case .loading: loading
            case .crop:
                if let crop {
                    CropView(model: crop, close: { router.creation = nil }, choose: { replace(with: $0) }, next: { openStudio(from: crop) })
                }
            case .studio(let model):
                StudioView(model: model, back: { returnToCrop(from: model) })
            case .failed:
                PhotoErrorView(retry: { attempt += 1 }, choose: { replace(with: $0) }, close: { router.creation = nil })
            }
        }
        .task(id: attempt) { await load() }
    }

    private var loading: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Opening your photo").font(.callout).foregroundStyle(Theme.inkSoft)
            Button("Cancel") { router.creation = nil }.buttonStyle(QuietButtonStyle())
        }
    }

    private func replace(with item: PhotosPickerItem) {
        current = .picked(item)
        lastChoice = nil
        attempt += 1
    }

    private func returnToCrop(from model: StudioModel) {
        lastChoice = model.choice
        model.stop()
        stage = .crop
    }

    private func load() async {
        let wanted: Int = attempt
        guard loadedAttempt != wanted else { return }
        stage = .loading
        do {
            let image: UIImage
            switch current ?? source {
            case .image(let ready): image = ready
            case .picked(let item):
                guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoError.unreadable }
                image = try await Task.detached(priority: .userInitiated) { () throws -> UIImage in try PhotoLoader.downsample(data) }.value
            }
            guard !Task.isCancelled else { return }
            crop = CropModel(photo: image)
            loadedAttempt = wanted
            stage = .crop
        } catch {
            guard !Task.isCancelled else { return }
            loadedAttempt = wanted
            stage = .failed
        }
    }

    private func openStudio(from crop: CropModel) {
        guard let picture = PhotoLoader.crop(crop.photo, to: crop.box.rect) else {
            stage = .failed
            return
        }
        let start: StudioModel.Choice = lastChoice ?? StudioModel.Choice(colors: store.isPro ? 24 : 16)
        stage = .studio(StudioModel(photo: picture, choice: start, limits: PlanLimits(isPro: store.isPro)))
    }
}

/// The photo could not be read.
struct PhotoErrorView: View {
    let retry: () -> Void
    let choose: (PhotosPickerItem) -> Void
    let close: () -> Void
    @State private var item: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "New from photo"), backIcon: "close", back: close)
            MessageView(
                title: "This photo did not open",
                message: "It may still be in iCloud. Connect to the internet and try again, or choose another picture.",
                primary: "Try again", icon: "refresh", action: retry
            )
            PhotosPicker(selection: $item, matching: .images) { ButtonLabel(title: "Choose another photo", icon: "photo_add") }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 32)
        }
        .onChange(of: item) { _, chosen in
            guard let chosen else { return }
            item = nil
            choose(chosen)
        }
    }
}
