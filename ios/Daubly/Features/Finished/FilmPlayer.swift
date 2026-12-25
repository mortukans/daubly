import AVFoundation
import SwiftUI

/// Plays a short film in a loop, with a thin progress line and one button. Without the system controls,
/// which would cover half of such a small picture.
struct FilmPlayer: View {
    let player: AVPlayer
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPlaying = true
    @State private var fraction: Double = 0
    @State private var showsButton = false

    var body: some View {
        ZStack(alignment: .top) {
            FilmLayer(player: player)
            Button(action: toggle) {
                Color.clear.contentShape(Rectangle()).overlay { button }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
            GeometryReader { proxy in
                Capsule().fill(Theme.cobalt).frame(width: max(3, proxy.size.width * CGFloat(fraction)))
            }
            .frame(height: 3)
            .background(Theme.deepInk.opacity(0.16), in: Capsule())
            .padding(12)
            .accessibilityHidden(true)
        }
        // The paywall covers the film, and the sheet pauses it then.
        .onAppear { if isPlaying { player.play() } }
        // iOS pauses a film in the background and may take its decoder away. A film that became ready there never started at all.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Self.wake(player, isPlaying: isPlaying) } }
        .task { await follow() }
    }

    private var button: some View {
        Icon(isPlaying ? "pause" : "play", size: 28)
            .foregroundStyle(Color.white)
            .frame(width: 60, height: 60)
            .background(Theme.deepInk.opacity(0.72), in: Circle())
            .opacity(isPlaying && !showsButton ? 0 : 1)
            .animation(.easeOut(duration: 0.25), value: showsButton)
    }

    /// Brings the film back after the app was away: loads it again when it has failed, and plays on unless the painter paused it.
    static func wake(_ player: AVPlayer, isPlaying: Bool) {
        reloadIfFailed(player)
        if isPlaying { player.play() }
    }

    /// A failed item never recovers by itself, only a new one does.
    @discardableResult
    static func reloadIfFailed(_ player: AVPlayer) -> Bool {
        guard let item = player.currentItem, item.status == .failed || player.status == .failed, let film = item.asset as? AVURLAsset else { return false }
        player.replaceCurrentItem(with: AVPlayerItem(url: film.url))
        return true
    }

    private func toggle() {
        isPlaying.toggle()
        if isPlaying { player.play() } else { player.pause() }
        showsButton = true
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            showsButton = false
        }
    }

    /// Moves the line ten times a second and starts again at the end.
    private func follow() async {
        var reloads = 0
        while !Task.isCancelled {
            // In the background it would only fail again. Three times are enough for a file that cannot be played.
            if reloads < 3, UIApplication.shared.applicationState == .active, Self.reloadIfFailed(player) {
                reloads += 1
                if isPlaying { player.play() }
            }
            if let item = player.currentItem {
                let length: Double = item.duration.seconds, now: Double = item.currentTime().seconds
                if length.isFinite, length > 0 {
                    fraction = min(1, now / length)
                    if now >= length - 0.06 && isPlaying {
                        await player.seek(to: .zero)
                        player.play()
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}

private struct FilmLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.film?.player = player
        view.film?.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: LayerView, context: Context) {
        if uiView.film?.player !== player { uiView.film?.player = player }
    }

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var film: AVPlayerLayer? { layer as? AVPlayerLayer }
    }
}
