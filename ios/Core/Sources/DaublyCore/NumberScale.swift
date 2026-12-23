import Foundation

/// How large a number is drawn, and when it is worth drawing.
public enum NumberScale {
    /// Largest number, in points on the screen or on paper.
    public static let largest = 17.0
    /// Below this size nobody can read a number, so it stays hidden until the picture is zoomed in.
    public static let smallestVisible = 5.5

    /// Font size in points for a spot at a given scale (points per picture pixel). `preference` is the setting, 0.8 to 1.4.
    /// Fits the digits into the free circle around the spot.
    public static func fontSize(radius: Float, digits: Int, scale: Double, preference: Double = 1) -> Double {
        let perRadius = digits > 1 ? 1.02 : 1.25
        let fitting = Double(radius) * perRadius * scale
        return min(fitting, largest * preference)
    }

    /// Nil when the number should be hidden at this zoom.
    public static func visibleFontSize(radius: Float, digits: Int, scale: Double, preference: Double = 1) -> Double? {
        let size = fontSize(radius: radius, digits: digits, scale: scale, preference: preference)
        return size >= smallestVisible ? size : nil
    }
}

/// How long a picture takes on the phone.
public enum PaintingTime {
    /// A calm pace: about a second and a half per region, a little more for small ones, and a few seconds per colour.
    public static func estimate(canvas: PaintCanvas) -> Double {
        var seconds = Double(canvas.palette.count) * 4
        for area in canvas.areas { seconds += area < 200 ? 1.9 : 1.4 }
        return seconds
    }

    /// Whole minutes, at least one.
    public static func minutes(_ seconds: Double) -> Int { max(1, Int((seconds / 60).rounded())) }
}
