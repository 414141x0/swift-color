// ColorKit/Space.swift
// What the three numbers of a colour mean.

import SIMDKit

/// What the three numbers of a colour mean.
///
/// Every space is made of the same few steps, which lead from its numbers to light: unfold them if they go round in a circle, mix them,
/// take each through a curve, and mix them again. ``ColorTransform`` joins the steps of two spaces, and leaves out what cancels.
///
/// - Spaces of screens, cameras and films have numbers from 0 to 1. Outside of that, they stand for colours that the device can't show, and nothing is lost.
/// - Hues are in degrees.
/// - ``lab`` and ``luv`` have a lightness from 0 to 100, ``oklab`` and all others from 0 to 1.
public struct ColorSpace: Equatable, Sendable {
    enum Fold: UInt32, BitwiseCopyable { case none, polar, hsl, hsv, hwb, xyY, luv, polarLuv, jz, polarJz }
    /// Its name in CSS, if it has one.
    public let name: String
    var fold = Fold.none
    /// From what is unfolded to what goes through the curve.
    var inner = ColorMatrix.identity
    var curve = ColorCurve.linear
    /// From light to XYZ under daylight.
    var outer: ColorMatrix
    /// White, for those whose steps need it.
    var white = SIMD2<Float>.zero

    /// The colours that three lights can mix.
    /// - Parameters:
    ///   - white: What all three give together.
    ///   - curve: How numbers stand for their light.
    public static func rgb(red: SIMD2<Double>, green: SIMD2<Double>, blue: SIMD2<Double>, white: SIMD2<Double> = .d65, curve: ColorCurve, name: String = "") -> ColorSpace {
        let m = ColorMatrix(x: red.xyz, y: green.xyz, z: blue.xyz), parts = m.inverse * white.xyz
        return ColorSpace(name: name, curve: curve, outer: .adapting(from: white, to: .d65) * m * ColorMatrix(diagonal: parts))
    }
    /// The same lights with other numbers.
    public func curve(_ c: ColorCurve, name: String = "") -> ColorSpace { var s = self; s.curve = c; s = s.named(name); return s }
    /// Its light, not encoded. For spaces of lights only.
    public var linear: ColorSpace { curve(.linear, name: name == "srgb" ? "srgb-linear" : name == "display-p3" ? "display-p3-linear" : "") }
    private func named(_ n: String) -> ColorSpace { ColorSpace(name: n, fold: fold, inner: inner, curve: curve, outer: outer, white: white) }
    private func folded(_ f: Fold, name: String = "") -> ColorSpace { ColorSpace(name: name, fold: f, inner: inner, curve: curve, outer: outer, white: white) }

    // MARK: Screens and films

    public static let sRGB = rgb(red: [0.64, 0.33], green: [0.30, 0.60], blue: [0.15, 0.06], curve: .sRGB, name: "srgb")
    public static let displayP3 = rgb(red: [0.68, 0.32], green: [0.265, 0.69], blue: [0.15, 0.06], curve: .sRGB, name: "display-p3")
    /// Films in cinemas.
    public static let dciP3 = rgb(red: [0.68, 0.32], green: [0.265, 0.69], blue: [0.15, 0.06], white: [0.314, 0.351], curve: .gamma(2.6))
    /// Television, as a screen shows it. What a camera has written has the curve ``ColorCurve/rec709``.
    public static let rec709 = sRGB.curve(.bt1886), rec2020 = rgb(red: [0.708, 0.292], green: [0.170, 0.797], blue: [0.131, 0.046], curve: .bt1886, name: "rec2020")
    /// Older television, in PAL and SECAM, and in NTSC.
    public static let rec601 = rgb(red: [0.64, 0.33], green: [0.29, 0.60], blue: [0.15, 0.06], curve: .bt1886), smpteC = rgb(red: [0.63, 0.34], green: [0.31, 0.595], blue: [0.155, 0.07], curve: .bt1886)
    /// High range: films, and television.
    public static let rec2100PQ = rec2020.curve(.pq, name: "rec2100-pq"), rec2100HLG = rec2020.curve(.hlg, name: "rec2100-hlg")
    public static let adobeRGB = rgb(red: [0.64, 0.33], green: [0.21, 0.71], blue: [0.15, 0.06], curve: .gamma(563 / 256.0), name: "a98-rgb")
    public static let proPhoto = rgb(red: [0.7347, 0.2653], green: [0.1596, 0.8404], blue: [0.0366, 0.0001], white: .d50, curve: .proPhoto, name: "prophoto-rgb")
    /// What films are kept in, and what effects for them are made in.
    public static let aces = rgb(red: [0.7347, 0.2653], green: [0, 1], blue: [0.0001, -0.0770], white: .d60, curve: .linear)
    public static let acesCG = rgb(red: [0.713, 0.293], green: [0.165, 0.830], blue: [0.128, 0.044], white: .d60, curve: .linear), acesCCT = acesCG.curve(.acesCCT)

    // MARK: Cameras

    public static let arriWideGamut3 = rgb(red: [0.684, 0.313], green: [0.221, 0.848], blue: [0.0861, -0.102], curve: .arriLogC3)
    public static let arriWideGamut4 = rgb(red: [0.7347, 0.2653], green: [0.1424, 0.8576], blue: [0.0991, -0.0308], curve: .arriLogC4)
    public static let sGamut3 = rgb(red: [0.730, 0.280], green: [0.140, 0.855], blue: [0.100, -0.050], curve: .sLog3), sGamut3Cine = rgb(red: [0.766, 0.275], green: [0.225, 0.800], blue: [0.089, -0.087], curve: .sLog3)
    public static let cinemaGamut = rgb(red: [0.740, 0.270], green: [0.170, 1.140], blue: [0.080, -0.100], curve: .canonLog3)
    public static let vGamut = rgb(red: [0.730, 0.280], green: [0.165, 0.840], blue: [0.100, -0.030], curve: .vLog)
    public static let redWideGamut = rgb(red: [0.780308, 0.304253], green: [0.121595, 1.493994], blue: [0.095612, -0.084589], curve: .redLog3G10)
    public static let blackmagicWideGamut = rgb(red: [0.7177215, 0.3171181], green: [0.228041, 0.861569], blue: [0.1005841, -0.0820452], white: [0.312717, 0.3290312], curve: .blackmagicFilm5)
    public static let daVinciWideGamut = rgb(red: [0.8000, 0.3130], green: [0.1682, 0.9877], blue: [0.0790, -0.1155], curve: .daVinciIntermediate)
    public static let dGamut = rgb(red: [0.71, 0.31], green: [0.21, 0.88], blue: [0.09, -0.08], curve: .dLog)
    public static let nLog = rec2020.curve(.nLog), fLog2 = rec2020.curve(.fLog2), appleLog = rec2020.curve(.appleLog)

    // MARK: What eyes see

    /// CIE 1931, relative to white paper in daylight, and in the light that prints are looked at in.
    public static let xyz = ColorSpace(name: "xyz-d65", outer: .identity), xyzD50 = ColorSpace(name: "xyz-d50", outer: .adapting(from: .d50, to: .d65))
    /// Which colour it is, as a place in the horseshoe, and how bright.
    public static let xyY = xyz.folded(.xyY)

    /// Lightness, green to red, blue to yellow. Equal steps look equal, and mixtures keep their hue. The best one to mix in.
    public static let oklab = ColorSpace(
        name: "oklab",
        inner: ColorMatrix(rows: [0.2104542683093140, 0.7936177747023054, -0.0040720430116193], [1.9779985324311684, -2.4285922420485799, 0.4505937096174110], [0.0259040424655478, 0.7827717124575296, -0.8086757549230774]).inverse,
        curve: .cube,
        outer: ColorMatrix(rows: [0.8190224379967030, 0.3619062600528904, -0.1288737815209879], [0.0329836539323885, 0.9292868615863434, 0.0361446663506424], [0.0481771893596242, 0.2642395317527308, 0.6335478284694309]).inverse)
    /// ``oklab`` as lightness, chroma and hue. The best one to choose colours in.
    public static let oklch = oklab.folded(.polar, name: "oklch")

    /// CIELAB, in the light that prints are looked at in.
    public static let lab = lab(white: .d50, name: "lab"), lch = lab.folded(.polar, name: "lch")
    public static func lab(white: SIMD2<Double>, name: String = "") -> ColorSpace {
        ColorSpace(name: name, inner: ColorMatrix(rows: [1 / 116, 1 / 500, 0], [1 / 116, 0, 0], [1 / 116, 0, -1 / 200], offset: SIMD3(repeating: 16 / 116)), curve: .lab,
                   outer: .adapting(from: white, to: .d65) * ColorMatrix(diagonal: white.xyz))
    }
    /// CIELUV, for lights and screens.
    public static let luv = ColorSpace(name: "", fold: .luv, outer: .identity, white: SIMD2(SIMD2.d65.uv)), lchuv = luv.folded(.polarLuv)

    /// The one for high range: intensity, blue to yellow, red to green.
    public static let ictcp = ColorSpace(
        name: "ictcp", inner: ColorMatrix(rows: [0.5, 0.5, 0], [6610 / 4096, -13613 / 4096, 7003 / 4096], [17933 / 4096, -17390 / 4096, -543 / 4096]).inverse, curve: .pq,
        outer: rec2020.outer * ColorMatrix(rows: [1688 / 4096, 2146 / 4096, 262 / 4096], [683 / 4096, 2951 / 4096, 462 / 4096], [99 / 4096, 309 / 4096, 3688 / 4096]).inverse)
    /// Jzazbz, which looks even over a high range as well.
    public static let jzazbz = ColorSpace(
        name: "jzazbz", fold: .jz, inner: ColorMatrix(rows: [0.5, 0.5, 0], [3.524, -4.066708, 0.542708], [0.199076, 1.096799, -1.295875]).inverse,
        curve: { var c = ColorCurve.pq; c.p = 134.034375; return c }(),
        outer: (ColorMatrix(rows: [0.41478972, 0.579999, 0.0146480], [-0.2015100, 1.120649, 0.0531008], [-0.0166008, 0.264800, 0.6684799]) * ColorMatrix(rows: [1.15, 0, -0.15], [0.34, 0.66, 0], [0, 0, 1])).inverse)
    public static let jzczhz = jzazbz.folded(.polarJz, name: "jzczhz")

    // MARK: Older ways to choose, and films

    /// Hue, saturation and lightness of sRGB; hue, saturation and value; hue, whiteness and blackness.
    public static let hsl = sRGB.folded(.hsl, name: "hsl"), hsv = sRGB.folded(.hsv), hwb = sRGB.folded(.hwb, name: "hwb")

    /// Brightness from 0 to 1, and how blue and how red it is from -0.5 to 0.5, as films and photos are kept.
    /// - Parameters:
    ///   - red: The part of red in brightness: 0.299 in BT.601 and JPEG, 0.2126 in BT.709, 0.2627 in BT.2020.
    ///   - blue: 0.114, 0.0722 or 0.0593.
    public func ycbcr(red: Double = 0.2126, blue: Double = 0.0722) -> ColorSpace {
        let g = 1 - red - blue, r = 2 * (1 - red), b = 2 * (1 - blue)
        var s = named("")
        s.inner = ColorMatrix(rows: [1, 0, r], [1, -b * blue / g, -r * red / g], [1, b, 0])
        return s
    }

    /// Whether its last or first number is a hue, and which one.
    var hueIndex: Int? {
        switch fold {
        case .polar, .polarLuv, .polarJz: 2
        case .hsl, .hsv, .hwb: 0
        case .none, .xyY, .luv, .jz: nil
        }
    }
    /// The lights that make its colours, or those of sRGB if it isn't made of lights.
    var lights: ColorSpace { fold == .none && inner == .identity && self != .xyz && self != .xyzD50 ? self : fold == .none || hueIndex != 0 ? .sRGB : folded(.none) }
}

extension ColorMatrix {
    init(rows a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>, offset: SIMD3<Double>) { self.init(rows: a, b, c); self.offset = offset }

    /// How eyes get used to other light: colours that look the same with another white.
    public enum Adaptation: Sendable { case bradford, cat02, cat16, vonKries, scaling }
    /// Turns colours seen with one white into those that look the same with another.
    public static func adapting(from a: SIMD2<Double>, to b: SIMD2<Double>, by way: Adaptation = .bradford) -> ColorMatrix {
        if a == b { return .identity }
        let cones = switch way {
        case .bradford: ColorMatrix(rows: [0.8951, 0.2664, -0.1614], [-0.7502, 1.7135, 0.0367], [0.0389, -0.0685, 1.0296])
        case .cat02: ColorMatrix(rows: [0.7328, 0.4296, -0.1624], [-0.7036, 1.6975, 0.0061], [0.0030, 0.0136, 0.9834])
        case .cat16: ColorMatrix(rows: [0.401288, 0.650173, -0.051461], [-0.250268, 1.204414, 0.045854], [-0.002079, 0.048952, 0.953127])
        case .vonKries: ColorMatrix(rows: [0.40024, 0.70760, -0.08081], [-0.22630, 1.16532, 0.04570], [0, 0, 0.91822])
        case .scaling: ColorMatrix.identity
        }
        return cones.inverse * ColorMatrix(diagonal: (cones * b.xyz) / (cones * a.xyz)) * cones
    }
}

/// A colour without its brightness, as a place in the horseshoe of CIE 1931.
extension SIMD2<Double> {
    /// White in daylight, on paper that is looked at, in cinemas, and equal amounts of everything.
    public static let d65 = SIMD2(0.3127, 0.3290), d50 = SIMD2(0.3457, 0.3585), d60 = SIMD2(0.32168, 0.33767), equalEnergy = SIMD2(1 / 3, 1 / 3)
    /// Its light with a brightness of 1.
    public var xyz: SIMD3<Double> { SIMD3(x / y, 1, (1 - x - y) / y) }
    /// Its place in CIE 1976, where distances mean more.
    var uv: SIMD2<Double> { let d = -2 * x + 12 * y + 3; return SIMD2(4 * x / d, 9 * y / d) }
}
