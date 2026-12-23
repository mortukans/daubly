import DaublyCore
import Foundation

/// Words for things that come out of the engine as ids.
enum PaintText {
    /// "Harbour", "Lemon peel" ... from the string catalog, key "paint.<id>".
    static func name(_ paint: PaintName) -> String { String(localized: String.LocalizationValue("paint." + paint.id)) }

    static func name(_ paint: BasicPaint) -> String { String(localized: String.LocalizationValue("basic." + paint.id)) }

    /// "24 colours"
    static func colors(_ count: Int) -> String { String(localized: "\(count) colors") }

    /// "318 areas"
    static func areas(_ count: Int) -> String { String(localized: "\(count) areas") }

    /// "3 Titanium white + 1 Yellow ochre", or one name when a single paint is close enough.
    static func mixture(_ mixture: PaintMixture) -> String {
        if mixture.parts.count == 1, let only = mixture.parts.first { return name(only.paint) }
        return mixture.parts.map { "\($0.parts) " + name($0.paint) }.joined(separator: " + ")
    }
}
