// ColorKit/Curve.swift
// How numbers in files and on screens stand for light.

import SIMDKit

/// How a number stands for an amount of light.
///
/// Light is counted so that 1 is white as paper is, also where numbers can stand for more, as those of ``pq`` and cameras do.
public struct ColorCurve: Equatable, BitwiseCopyable, Sendable {
    enum Kind: UInt32, BitwiseCopyable { case linear, power, cube, log, pq, hlg }
    var kind: Kind
    /// Whether numbers below zero are treated as those above, with the sign kept.
    var isMirrored = true
    /// For powers: `(a · v + b)` to the power of `g` above `cut`, `c · (v - f)` below.
    /// For logarithms: `c · log2(a · light + b) + d` above `cut`, `e` times `(light - s)` to the power of `p`, plus `f`, below. `split` is the number that belongs to `cut`.
    /// For PQ: the exponents `g` and `p`, and what is white, `a`, as a part of the most there can be.
    var a: Float = 1, b: Float = 0, c: Float = 0, d: Float = 0, e: Float = 0, f: Float = 0, g: Float = 1, p: Float = 1, s: Float = 0, cut: Float = 0, split: Float = 0

    /// Numbers that are light already.
    public static let linear = ColorCurve(kind: .linear)
    /// The curve of sRGB, Display P3 and nearly everything on screens.
    public static let sRGB = parametric(gamma: 2.4, a: 1 / 1.055, b: 0.055 / 1.055, c: 1 / 12.92, cut: 0.04045)
    /// What cameras do for television. Screens show it with ``bt1886``.
    public static let rec709 = parametric(gamma: 1 / 0.45, a: 1 / 1.0992968268094429, b: 0.0992968268094429 / 1.0992968268094429, c: 1 / 4.5, cut: 0.0812428582986315)
    /// How a television shows ``rec709``.
    public static let bt1886 = gamma(2.4)
    public static let proPhoto = parametric(gamma: 1.8, a: 1, b: 0, c: 1 / 16, cut: 0.03125)
    /// SMPTE ST 2084, for films with high range. The most it can say is 10,000 candelas for each square metre.
    /// - Parameter white: How bright white paper is, by BT.2408.
    public static func pq(white: Double = 203) -> ColorCurve { var c = ColorCurve(kind: .pq); c.a = Float(white / 10_000); c.g = 0.1593017578125; c.p = 78.84375; return c }
    public static let pq = pq()
    /// Hybrid log-gamma, for television with high range: the light of the scene, of which three quarters of the signal are white.
    public static let hlg: ColorCurve = { var c = ColorCurve(kind: .hlg); c.a = 1 / 0.26496256042100724; return c }()
    static let cube = ColorCurve(kind: .cube)

    /// Light is a number to the power of `g`.
    public static func gamma(_ g: Double) -> ColorCurve { parametric(gamma: g, a: 1, b: 0, c: 0, cut: 0) }
    /// Light is `(a · v + b)` to the power of `gamma` above `cut`, and `c · v` below it.
    public static func parametric(gamma: Double, a: Double, b: Double, c: Double, cut: Double) -> ColorCurve {
        var k = ColorCurve(kind: .power)
        k.g = Float(gamma); k.p = Float(1 / gamma); k.a = Float(a); k.b = Float(b); k.c = Float(c); k.split = Float(cut); k.cut = Float(c == 0 ? Maths.power(a * cut + b, gamma) : c * cut)
        return k
    }
    /// The curve of CIELAB, whose numbers go on in a straight line below a cut.
    static let lab: ColorCurve = {
        var k = ColorCurve(kind: .cube)
        k.isMirrored = false; k.c = 108 / 841; k.f = 4 / 29; k.split = 6 / 29; k.cut = 216 / 24389
        return k
    }()

    /// The numbers are `c · log10(a · light + b) + d` above `cut`, and `e · light + f` below it.
    /// - Parameter split: The number at which it changes, if it isn't the one that belongs to `cut`.
    public static func log10(a: Double, b: Double, c: Double, d: Double, e: Double, f: Double, cut: Double, split: Double? = nil) -> ColorCurve {
        var k = ColorCurve(kind: .log)
        k.isMirrored = false
        k.a = Float(a); k.b = Float(b); k.c = Float(c * 0.30102999566398120); k.d = Float(d); k.e = Float(e); k.f = Float(f); k.cut = Float(cut); k.split = Float(split ?? e * cut + f)
        return k
    }
    private static func ln(a: Double = 1, b: Double, c: Double, d: Double, e: Double, f: Double, cut: Double, split: Double? = nil) -> ColorCurve {
        log10(a: a, b: b, c: c * 2.302585092994046, d: d, e: e, f: f, cut: cut, split: split)
    }
    private static func log2(a: Double = 1, b: Double = 0, c: Double, d: Double, e: Double, f: Double, cut: Double, split: Double? = nil) -> ColorCurve {
        log10(a: a, b: b, c: c * 3.321928094887362, d: d, e: e, f: f, cut: cut, split: split)
    }

    // MARK: Cameras

    public static let arriLogC3 = log10(a: 5.555556, b: 0.052272, c: 0.247190, d: 0.385537, e: 5.367655, f: 0.092809, cut: 0.010591)
    public static let arriLogC4 = log2(a: 2231.8263090676883, b: 64, c: 0.9071358748778103 / 14, d: 0.09286412512218964 - 6 * 0.9071358748778103 / 14, e: 1 / 0.1135972086105891, f: 0.01805699611991131 / 0.1135972086105891, cut: -0.01805699611991131)
    /// Sony. Light is counted as for a grey card of 18 %.
    public static let sLog2 = log10(a: 155 / (0.9 * 219), b: 0.037584, c: 0.432699 * legal, d: 0.646596 * legal + black, e: 155 / (0.9 * 219) * 5 * legal, f: 0.030001222851889303 * legal + black, cut: 0)
    public static let sLog3 = log10(a: 1 / 0.19, b: 0.01 / 0.19, c: 261.5 / 1023, d: 420 / 1023, e: (171.2102946929 - 95) / 0.01125 / 1023, f: 95 / 1023, cut: 0.01125)
    public static let canonLog2 = log10(a: 87.09937546 / 0.9, b: 1, c: 0.24136077, d: 0.092864125, e: 0.24136077 * 87.09937546 / 0.9 / 2.302585092994046, f: 0.092864125, cut: 0)
    public static let canonLog3: ColorCurve = {
        var k = log10(a: 14.98325 / 0.9, b: 1, c: 0.36726845, d: 0.12240537, e: 1.9754798 / 0.9, f: 0.12512219, cut: 0.014 * 0.9, split: 0.15277891)
        k.isMirrored = true
        return k
    }()
    public static let vLog = log10(a: 1, b: 0.00873, c: 0.241514, d: 0.598206, e: 5.6, f: 0.125, cut: 0.01)
    public static let nLog: ColorCurve = {
        var k = ln(b: 0, c: 0.1466275659824047, d: 0.6050830889540567, e: 0.635386119257087, f: 0, cut: 0.328, split: 0.4418377321603128)
        k.p = 1 / 3; k.s = -0.0075
        return k
    }()
    public static let fLog = log10(a: 0.555556, b: 0.009468, c: 0.344676, d: 0.790453, e: 8.735631, f: 0.092864, cut: 0.00089)
    public static let fLog2 = log10(a: 5.555556, b: 0.064829, c: 0.245281, d: 0.384316, e: 8.799461, f: 0.092864, cut: 0.000889)
    public static let redLog3G10 = log10(a: 155.975327, b: 155.975327 * 0.01 + 1, c: 0.224282, d: 0, e: 15.1927, f: 0.151927, cut: -0.01)
    public static let blackmagicFilm5 = ln(b: 0.005494072432257808, c: 0.08692876065491224, d: 0.5300133392291939, e: 8.283605932402494, f: 0.09246575342465753, cut: 0.005)
    public static let daVinciIntermediate = log2(b: 0.0075, c: 0.07329248, d: 0.07329248 * 7, e: 10.44426855, f: 0, cut: 0.00262409)
    public static let dLog = log10(a: 0.9892, b: 0.0108, c: 0.256663, d: 0.584555, e: 6.025, f: 0.0929, cut: 0.0078, split: 0.14)
    public static let lLog = log10(a: 1.3, b: 0.0115, c: 0.27, d: 0.6, e: 8, f: 0.09, cut: 0.006, split: 0.138)
    public static let appleLog: ColorCurve = {
        var k = log2(b: 0.00964052, c: 0.08550479, d: 0.69336945, e: 47.28711236, f: 0, cut: 0.01, split: 0.20855531595464202)
        k.p = 2; k.s = -0.05641088
        return k
    }()
    public static let acesCCT = log2(c: 1 / 17.52, d: 9.72 / 17.52, e: 10.5402377416545, f: 0.0729055341958355, cut: 0.0078125)
    private static let legal = 0.856304985337243, black = 0.062561094819159

    // MARK: Using it

    /// The light that a number stands for.
    public func light(_ v: Float) -> Float { light(SIMD8(repeating: v))[0] }
    /// The number that stands for light.
    public func encoded(_ light: Float) -> Float { encoded(SIMD8(repeating: light))[0] }

    /// The light that eight numbers stand for.
    @inline(__always) public func light(_ all: SIMD8<Float>) -> SIMD8<Float> {
        switch kind {
        case .linear: return all
        case .cube:
            let q = all * all * all
            return isMirrored ? q : q.replacing(with: (all - f) * c, where: all .<= split)
        case .power:
            let v = all.magnitudes
            return (v * a + b).power(g).replacing(with: v * c, where: v .<= split).signed(as: all)
        case .log:
            let v = isMirrored ? (all - f).magnitudes + f : all
            let high = (((v - d) / c).exp2() - b) / a
            let low = p == 1 ? (v - f) / e : p == 2 ? (v / e).greater(.zero).squareRoot() + s : (v / e) * (v / e) * (v / e) + s
            let x = high.replacing(with: low, where: v .< split)
            return isMirrored ? x.signed(as: all - f) : x
        case .pq:
            let v = all.magnitudes.power(1 / p)
            return ((v - 0.8359375).greater(.zero) / (18.8515625 - v * 18.6875)).power(1 / g).signed(as: all) / a
        case .hlg:
            let v = all.magnitudes
            let high = (((v - 0.55991073) * (1.4426950408889634 / 0.17883277)).exp2() + 0.28466892) / 12
            return high.replacing(with: v * v / 3, where: v .<= 0.5).signed(as: all) * a
        }
    }
    /// The numbers that stand for eight amounts of light.
    @inline(__always) public func encoded(_ light: SIMD8<Float>) -> SIMD8<Float> {
        switch kind {
        case .linear: return light
        case .cube:
            let q = light.cubeRoot()
            return isMirrored ? q : q.replacing(with: light / c + f, where: light .<= cut)
        case .power:
            let x = light.magnitudes, high = (x.power(p) - b) / a
            return c == 0 ? high.signed(as: light) : high.replacing(with: x / c, where: x .<= cut).signed(as: light)
        case .log:
            let x = isMirrored ? light.magnitudes : light
            let high = (x * a + b).log2() * c + d, t = x - s
            let low = p == 1 ? x * e + f : p == 2 ? t.greater(.zero) * t.greater(.zero) * e : t.cubeRoot() * e
            let v = high.replacing(with: low, where: x .< cut)
            return isMirrored ? (v - f).signed(as: light) + f : v
        case .pq:
            let y = (light * a).magnitudes.power(g)
            return ((y * 18.8515625 + 0.8359375) / (y * 18.6875 + 1)).power(p).signed(as: light)
        case .hlg:
            let x = light.magnitudes / a
            let high = (x * 12 - 0.28466892).greater(SIMD8(repeating: 1e-9)).log2() * (0.17883277 / 1.4426950408889634) + 0.55991073
            return high.replacing(with: (x * 3).squareRoot(), where: x .<= 1 / 12).signed(as: light)
        }
    }
}
