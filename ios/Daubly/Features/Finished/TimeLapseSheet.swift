import AVFoundation
import DaublyCore
import Photos
import SwiftUI

/// Makes the film, shows it, and hands it over. Closing the sheet stops the work.
struct TimeLapseSheet: View {
    let painting: Painting
    let art: CanvasArt
    let order: [Int]
    let frame: FrameStyle

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Store.self) private var store
    @State private var progress: Double = 0
    @State private var film: URL?
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var attempt = 0
    @State private var madeAttempt: Int?
    @State private var shared: SharedFile?
    @State private var saveState: SaveState = .ready
    @State private var showsPaywall = false
    /// iOS stops the video encoder of an app that is not in front.
    @State private var wasInterrupted = false

    private enum SaveState { case ready, saving, saved, denied, failed }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Your time-lapse").displayFont(21, .bold, relativeTo: .title2).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                CircleButton(icon: "close", label: "Close") { dismiss() }
            }
            stage
            if failed {
                retry
            } else {
                Text("Ten seconds from the first stroke to the last").font(.subheadline).foregroundStyle(Theme.inkSoft)
                if film != nil { buttons }
            }
        }
        .padding(Theme.margin)
        .background(Theme.wall.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationCornerRadius(26)
        .presentationDragIndicator(.visible)
        .task(id: attempt) { await make() }
        .onDisappear { player?.pause() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && film == nil { wasInterrupted = true }
            if phase == .active && failed && wasInterrupted { attempt += 1 }
        }
        .sheet(item: $shared) { file in ShareSheet(items: file.items).presentationDetents([.medium, .large]) }
        .fullScreenCover(isPresented: $showsPaywall, onDismiss: { if store.isPro { attempt += 1 } }) { PaywallView() }
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface)
            if let player {
                FilmPlayer(player: player)
            } else if failed {
                Image("illus_error").resizable().scaledToFit().padding(40).accessibilityHidden(true)
            } else {
                making
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.3).opacity(0.22), radius: 16, x: 0, y: 10)
        .aspectRatio(9.0 / 16, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var making: some View {
        VStack(spacing: 18) {
            StoredPicture(data: painting.thumbnailData)
                .aspectRatio(CGFloat(painting.ratio), contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(.horizontal, 34)
            PaintProgressBar(fraction: progress, height: 8).padding(.horizontal, 34)
            Text(verbatim: Formats.percent(Int(progress * 100))).displayFont(16).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Making the film"))
        .accessibilityValue(Text(verbatim: Formats.percent(Int(progress * 100))))
    }

    private var buttons: some View {
        VStack(spacing: 14) {
            Button { if let film { shared = SharedFile(items: [film]) } } label: { ButtonLabel(title: "Share the film", icon: "share") }
                .buttonStyle(PrimaryButtonStyle())
            Button(action: save) { saveLabel }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(saveState == .saving || saveState == .saved)
            if saveState == .denied {
                Text("Allow Daubly to add photos in the Settings app.").font(.footnote).foregroundStyle(Theme.inkSoft)
            }
            if !store.isPro {
                Button { showsPaywall = true } label: {
                    HStack(spacing: 7) {
                        ProBadge()
                        Text("Remove the small Daubly mark")
                    }
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
    }

    @ViewBuilder
    private var saveLabel: some View {
        switch saveState {
        case .ready, .denied: ButtonLabel(title: "Save to Photos", icon: "save_image")
        case .saving: ProgressView()
        case .saved: ButtonLabel(title: "Saved", icon: "check")
        case .failed: ButtonLabel(title: "Not saved. Try again", icon: "warning")
        }
    }

    private var retry: some View {
        VStack(spacing: 12) {
            Text("The film could not be made. Free up some space and try again.").font(.callout).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
            Button("Try again") { attempt += 1 }.buttonStyle(SecondaryButtonStyle())
        }
    }

    // MARK: Work

    private func make() async {
        let wanted: Int = attempt
        guard madeAttempt != wanted else { return }
        failed = false
        wasInterrupted = false
        progress = 0
        if let film { try? FileManager.default.removeItem(at: film) }
        film = nil
        player = nil
        saveState = .ready
        let request = TimeLapseRequest(
            art: art, order: order, brush: painting.brush, frame: frame.resizableImage, wall: UIImage(named: "wall_light"),
            mark: store.isPro ? nil : String(localized: "Made with Daubly")
        )
        let report: @Sendable (Double) -> Void = { value in
            Task { @MainActor in progress = max(progress, value) }
        }
        let work = Task.detached(priority: .userInitiated) { () throws -> URL in
            try await TimeLapseWriter(request).write(progress: report)
        }
        do {
            let url: URL = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: url)
                return
            }
            madeAttempt = wanted
            film = url
            let ready = AVPlayer(url: url)
            ready.isMuted = true
            player = ready
            ready.play()
        } catch {
            guard !Task.isCancelled else { return }
            // Leaving the app is no lack of space: start again, now or when the painter is back.
            if wasInterrupted && UIApplication.shared.applicationState == .active { attempt += 1 } else { failed = true }
        }
    }

    private func save() {
        guard let film else { return }
        saveState = .saving
        Task {
            let status: PHAuthorizationStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saveState = .denied
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: film)
                }
                saveState = .saved
            } catch {
                saveState = .failed
            }
        }
    }
}
