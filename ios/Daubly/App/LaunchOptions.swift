import Foundation

/// Launch arguments for UI tests and store screenshots. All of them are ignored in release builds,
/// except `-noAds`, which only ever hides ads and is read by `Ads`.
enum LaunchOptions {
    static let demoData = has("-demoData")
    static let skipOnboarding = has("-skipOnboarding")

    /// Value after `-screen`, for example `-screen easel`.
    static let screen: String? = value(after: "-screen")

    private static func has(_ name: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(name)
        #else
        return false
        #endif
    }

    private static func value(after name: String) -> String? {
        #if DEBUG
        let arguments: [String] = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
        #else
        return nil
        #endif
    }
}
