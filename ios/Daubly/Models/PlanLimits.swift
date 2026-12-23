import DaublyCore
import Foundation

/// What the free version can do. Every gate asks this type, so the numbers live in one place.
struct PlanLimits: Equatable {
    var isPro: Bool

    static let freePhotos = 3
    static let freeColors = 16
    static let freeDetail = 0.65

    var maximumColors: Int { isPro ? ConversionSettings.colorRange.upperBound : PlanLimits.freeColors }
    var maximumDetail: Double { isPro ? 1 : PlanLimits.freeDetail }

    /// - Parameter extra: photos earned with rewarded ads.
    func canAddPhoto(existing: Int, extra: Int) -> Bool {
        isPro || existing < PlanLimits.freePhotos + extra
    }

    /// - Parameter credits: print kits earned with rewarded ads.
    func canPrint(credits: Int) -> Bool { isPro || credits > 0 }

    func allows(_ brush: BrushStyle) -> Bool { isPro || !brush.needsPro }

    /// Keeps a choice inside the plan, for example after Pro has ended.
    func clamped(_ settings: ConversionSettings) -> ConversionSettings {
        var out = settings
        out.colorCount = min(maximumColors, max(ConversionSettings.colorRange.lowerBound, settings.colorCount))
        out.detail = min(maximumDetail, max(0, settings.detail))
        return out
    }
}
