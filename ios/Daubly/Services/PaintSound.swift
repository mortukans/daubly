import AVFoundation

/// Quiet brush sounds, made by tools/make_sounds.py. Mixes with music and obeys the ring switch.
@MainActor
final class PaintSound {
    private var strokes: [AVAudioPlayer] = []
    private var lid: AVAudioPlayer?
    private var finish: AVAudioPlayer?
    private var next = 0
    private var last: Date = .distantPast
    private var isReady = false
    var isOn = true

    func prepare() {
        guard isOn, !isReady else { return }
        isReady = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        // Two of each, so that quick strokes can overlap.
        strokes = ["brush_1", "brush_2", "brush_3", "brush_1", "brush_2", "brush_3"].compactMap { Self.player($0) }
        lid = Self.player("lid")
        finish = Self.player("varnish")
    }

    private static func player(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"), let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.enableRate = true
        player.prepareToPlay()
        return player
    }

    /// Larger regions sound lower and longer.
    func paint(area: Int) {
        guard isOn, !strokes.isEmpty, Date().timeIntervalSince(last) > 0.06 else { return }
        last = Date()
        let player: AVAudioPlayer = strokes[next]
        next = (next + 1) % strokes.count
        let size: Double = min(1, max(0, (log10(Double(max(1, area))) - 1.6) / 2.8))
        player.volume = Float(0.22 + 0.2 * size)
        player.rate = Float(1.25 - 0.45 * size) + Float.random(in: -0.05 ... 0.05)
        player.currentTime = 0
        player.play()
    }

    func closeLid() {
        guard isOn else { return }
        lid?.currentTime = 0
        lid?.volume = 0.45
        lid?.play()
    }

    func varnish() {
        guard isOn else { return }
        finish?.currentTime = 0
        finish?.volume = 0.5
        finish?.play()
    }
}
