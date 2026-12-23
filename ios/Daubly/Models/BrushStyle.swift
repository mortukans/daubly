import DaublyCore
import SwiftUI

/// Changes how the bristles show in the paint. One choice per painting.
enum BrushStyle: String, CaseIterable, Identifiable, Sendable {
    /// Follows the shape of every region.
    case round
    /// Straight, calm strokes.
    case flat
    /// Short dabs everywhere.
    case dabs
    /// Almost smooth, only the weave shows.
    case enamel

    var id: String { rawValue }
    /// The round brush is free.
    var needsPro: Bool { self != .round }

    var title: LocalizedStringKey {
        switch self {
        case .round: return "Round brush"
        case .flat: return "Flat brush"
        case .dabs: return "Dabbing brush"
        case .enamel: return "Enamel brush"
        }
    }

    func direction(_ natural: BrushDirection) -> BrushDirection {
        switch self {
        case .round, .enamel: return natural
        case .flat: return natural == .vertical ? .vertical : .horizontal
        case .dabs: return .dabs
        }
    }

    var reliefStrength: CGFloat { self == .enamel ? 0.18 : 1 }
}
