import UIKit

/// Light taps for the fingers. Generators are kept warm, because a stroke can paint many regions a second.
@MainActor
final class Haptics {
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let selection = UISelectionFeedbackGenerator()
    private let notice = UINotificationFeedbackGenerator()
    private var last: Date = .distantPast
    var isOn = true

    func prepare() {
        guard isOn else { return }
        soft.prepare()
        light.prepare()
    }

    /// One region painted. During a fast stroke at most 14 a second, otherwise it turns into a buzz.
    func paint(large: Bool) {
        guard isOn, Date().timeIntervalSince(last) > 0.07 else { return }
        last = Date()
        if large { light.impactOccurred(intensity: 0.8) } else { soft.impactOccurred(intensity: 0.6) }
    }

    func pick() {
        guard isOn else { return }
        selection.selectionChanged()
    }

    func colorDone() {
        guard isOn else { return }
        light.impactOccurred(intensity: 1)
    }

    func finished() {
        guard isOn else { return }
        notice.notificationOccurred(.success)
    }

    /// The finger was on another number.
    func wrong() {
        guard isOn, Date().timeIntervalSince(last) > 0.25 else { return }
        last = Date()
        soft.impactOccurred(intensity: 0.35)
    }
}
