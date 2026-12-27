// ColorKit/Spectrum.swift
// Light in eight bands.

/// How much light there is, or how much of it something lets through, in eight bands of wavelengths.
///
/// Three numbers for red, green and blue are enough to show a colour, and not to know what becomes of it: blue and yellow paint make green,
/// blue and yellow light make grey. With eight, mixing and layering come out as with 38, less than anybody can see apart.
/// And eight numbers are two registers of a GPU.
public struct Spectrum: Equatable, BitwiseCopyable, Sendable {
    /// Relative to daylight: white is 1 in all of them.
    public var bands: SIMD8<Float>
    public init(_ bands: SIMD8<Float>) { self.bands = bands }
    public init(repeating v: Float) { bands = SIMD8(repeating: v) }

    /// The middle of each band, in nanometres.
    public static let wavelengths = SIMD8<Float>(443, 474, 500, 531, 560, 585, 609, 643)

    /// What an eye makes of each band: red, green and blue. CIE 1931 for daylight (D65), summed up over the bands.
    public static let red = SIMD8<Float>(0.071546, -0.050098, -0.193851, -0.227322, 0.116366, 0.329446, 0.601943, 0.35197)
    public static let green = SIMD8<Float>(-0.081427, 0.025924, 0.198313, 0.423909, 0.359939, 0.103115, 0.001338, -0.031111)
    public static let blue = SIMD8<Float>(0.799622, 0.239053, 0.076119, -0.033791, -0.046062, -0.019395, -0.012297, -0.003249)
    /// The smoothest light that looks like red, green or blue alone. Their sum is 1 everywhere.
    public static let fromRed = SIMD8<Float>(0.05616, -0.042194, -0.131971, -0.101876, 0.143053, 0.482872, 0.765458, 0.876889)
    public static let fromGreen = SIMD8<Float>(-0.061264, 0.334074, 0.78568, 1.05326, 0.916326, 0.536932, 0.188804, 0.044564)
    public static let fromBlue = SIMD8<Float>(1.005104, 0.70812, 0.346291, 0.048616, -0.059379, -0.019804, 0.045738, 0.078547)

    /// Light that looks like a colour, in linear sRGB.
    public init(linear c: SIMD3<Float>) { bands = Self.fromRed * c.x + Self.fromGreen * c.y + Self.fromBlue * c.z }

    /// In linear sRGB. Colours that a screen can't show have parts outside of 0…1.
    public var linear: SIMD3<Float> { SIMD3((bands * Self.red).sum(), (bands * Self.green).sum(), (bands * Self.blue).sum()) }
    public var luminance: Float { (linear * SIMD3(0.2126, 0.7152, 0.0722)).sum() }

    public static func * (a: Spectrum, b: Spectrum) -> Spectrum { Spectrum(a.bands * b.bands) }
    public static func * (a: Spectrum, b: Float) -> Spectrum { Spectrum(a.bands * b) }
    public static func + (a: Spectrum, b: Spectrum) -> Spectrum { Spectrum(a.bands + b.bands) }
}
