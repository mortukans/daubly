import DaublyCore
import Foundation

/// Numbers and units the way the painter's country writes them.
enum Formats {
    static func percent(_ value: Int) -> String {
        (Double(value) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    private static var usesInches: Bool { Locale.current.measurementSystem == .us }

    /// "42 × 31 cm", or inches in the US.
    static func size(widthInCentimetres width: Double, heightInCentimetres height: Double) -> String {
        let inches: Bool = usesInches
        let factor: Double = inches ? 1 / 2.54 : 1
        let digits: Int = inches ? 1 : 0
        let first: String = (width * factor).formatted(.number.precision(.fractionLength(0 ... digits)))
        let second: String = (height * factor).formatted(.number.precision(.fractionLength(0 ... digits)))
        return first + " × " + second + (inches ? " in" : " cm")
    }

    /// "2.5 ml"
    static func millilitres(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... 1))) + " ml"
    }

    /// "12 min" or "1 hr, 20 min"
    static func duration(_ seconds: Double) -> String {
        let minutes: Int = max(1, Int((seconds / 60).rounded()))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
