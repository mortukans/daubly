import DaublyCore
import Foundation
import Observation

/// How large numbers are drawn.
enum NumberSize: String, CaseIterable, Identifiable {
    case small, normal, large
    var id: String { rawValue }

    var factor: Double {
        switch self {
        case .small: return 0.85
        case .normal: return 1
        case .large: return 1.3
        }
    }
}

/// Choices of the painter, kept in UserDefaults.
@MainActor
@Observable
final class UserSettings {
    var hasOnboarded: Bool { didSet { defaults.set(hasOnboarded, forKey: "settings.onboarded") } }
    /// Moves the tools on the easel to the other side.
    var leftHanded: Bool { didSet { defaults.set(leftHanded, forKey: "settings.leftHanded") } }
    var hapticsOn: Bool { didSet { defaults.set(hapticsOn, forKey: "settings.haptics") } }
    var soundOn: Bool { didSet { defaults.set(soundOn, forKey: "settings.sound") } }
    /// Shows a pattern in the regions of the chosen colour, for people who cannot tell the colours apart.
    var helperPatterns: Bool { didSet { defaults.set(helperPatterns, forKey: "settings.patterns") } }
    var numberSize: NumberSize { didSet { defaults.set(numberSize.rawValue, forKey: "settings.numberSize") } }
    var paper: PaperSize { didSet { defaults.set(paper.rawValue, forKey: "settings.paper") } }
    /// Extra photos earned with rewarded ads.
    var extraPhotos: Int { didSet { defaults.set(extraPhotos, forKey: "settings.extraPhotos") } }
    /// Print kits earned with rewarded ads and not used yet.
    var printCredits: Int { didSet { defaults.set(printCredits, forKey: "settings.printCredits") } }
    /// Pro is offered once, after the first own photo has become a canvas.
    var hasSeenFirstOffer: Bool { didSet { defaults.set(hasSeenFirstOffer, forKey: "settings.firstOffer") } }
    /// The easel explains its gestures once.
    var hasSeenEaselTips: Bool { didSet { defaults.set(hasSeenEaselTips, forKey: "settings.easelTips") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasOnboarded = defaults.bool(forKey: "settings.onboarded") || LaunchOptions.skipOnboarding
        leftHanded = defaults.bool(forKey: "settings.leftHanded")
        hapticsOn = defaults.object(forKey: "settings.haptics") as? Bool ?? true
        soundOn = defaults.object(forKey: "settings.sound") as? Bool ?? true
        helperPatterns = defaults.bool(forKey: "settings.patterns")
        numberSize = NumberSize(rawValue: defaults.string(forKey: "settings.numberSize") ?? "") ?? .normal
        let american: Bool = ["US", "CA", "MX"].contains(Locale.current.region?.identifier ?? "")
        paper = PaperSize(rawValue: defaults.string(forKey: "settings.paper") ?? "") ?? (american ? .letter : .a4)
        extraPhotos = defaults.integer(forKey: "settings.extraPhotos")
        printCredits = defaults.integer(forKey: "settings.printCredits")
        hasSeenFirstOffer = defaults.bool(forKey: "settings.firstOffer")
        hasSeenEaselTips = defaults.bool(forKey: "settings.easelTips") || LaunchOptions.screen != nil
    }
}
