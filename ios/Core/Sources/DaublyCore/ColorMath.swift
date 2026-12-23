import Foundation

/// An opaque sRGB colour with 8 bits per channel.
public struct RGBColor: Hashable, Codable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// 0xRRGGBB
    public init(hex: UInt32) {
        self.init(red: UInt8((hex >> 16) & 0xFF), green: UInt8((hex >> 8) & 0xFF), blue: UInt8(hex & 0xFF))
    }

    public var hex: UInt32 {
        UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue)
    }
}

/// A colour in OKLab. Lightness runs from 0 to 1.
public struct Lab: Hashable, Sendable {
    public var l: Float
    public var a: Float
    public var b: Float

    public init(l: Float, a: Float, b: Float) {
        self.l = l
        self.a = a
        self.b = b
    }
}

/// Conversions and the one colour distance that every stage uses.
public enum ColorMath {
    /// Differences in hue and strength count more than differences in lightness.
    static let hueWeight: Float = 5

    /// sRGB byte to linear light.
    static let linear: [Double] = (0..<256).map { (index: Int) -> Double in
        let value = Double(index) / 255.0
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    static func lab(linearRed r: Double, green g: Double, blue b: Double) -> Lab {
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let light = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let greenRed = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let blueYellow = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return Lab(l: Float(light), a: Float(greenRed), b: Float(blueYellow))
    }

    public static func lab(_ color: RGBColor) -> Lab {
        lab(linearRed: linear[Int(color.red)], green: linear[Int(color.green)], blue: linear[Int(color.blue)])
    }

    public static func rgb(_ lab: Lab) -> RGBColor {
        let light = Double(lab.l), a = Double(lab.a), b = Double(lab.b)
        let l = light + 0.3963377774 * a + 0.2158037573 * b
        let m = light - 0.1055613458 * a - 0.0638541728 * b
        let s = light - 0.0894841775 * a - 1.2914855480 * b
        let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
        return RGBColor(
            red: byte(4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3),
            green: byte(-1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3),
            blue: byte(-0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3)
        )
    }

    private static func byte(_ linearValue: Double) -> UInt8 {
        let value = min(1.0, max(0.0, linearValue))
        let encoded = value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
        return UInt8(min(255, max(0, (encoded * 255 + 0.5).rounded(.down))))
    }

    /// Squared distance between two colours. The square root is about 0.03 for the smallest step an eye notices easily.
    public static func distanceSquared(_ x: Lab, _ y: Lab) -> Float {
        let l = x.l - y.l, a = x.a - y.a, b = x.b - y.b
        return l * l + hueWeight * (a * a + b * b)
    }

    /// The same for raw planes: three floats per colour.
    @inline(__always)
    static func distanceSquared(_ x: UnsafePointer<Float>, _ y: UnsafePointer<Float>) -> Float {
        let l = x[0] - y[0], a = x[1] - y[1], b = x[2] - y[2]
        return l * l + hueWeight * (a * a + b * b)
    }
}
