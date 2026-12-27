// ColorKit/Appearance.swift
// How colours look where they are seen, and to eyes that see fewer of them.

import SIMDKit

/// How a colour looks in given light and with given things around it: CIECAM16.
///
///     let seen = CAM16.screen.appearance(of: ColorValue(css: "tomato")!)
///     seen.hue; seen.colorfulness
public struct CAM16: Sendable {
    /// What is seen. All of it is relative to the light it is seen in, except brightness and colourfulness.
    public struct Appearance: Equatable, BitwiseCopyable, Sendable {
        /// Relative to white, from 0 to 100.
        public var lightness: Float
        public var chroma: Float
        /// In degrees.
        public var hue: Float
        /// What the light adds to it.
        public var brightness: Float, colorfulness: Float, saturation: Float
    }
    /// How dark it is around what is seen: a room, a dim one with a television, or a cinema.
    public enum Surround: Sendable { case average, dim, dark }

    private let cones: Mixer, back: Mixer, fl: Float, n: Float, nbb: Float, z: Float, c: Float, nc: Float, aw: Float

    /// A screen in a room, on a grey page.
    public static let screen = CAM16()
    /// - Parameters:
    ///   - adapting: How bright what the eyes are used to is, in candelas for each square metre. That is about a fifth of white.
    ///   - background: How bright what is behind it is, from 0 to 100, where white is 100.
    public init(white: SIMD2<Double> = .d65, adapting la: Double = 64 / .pi * 0.2, background: Double = 20, surround: Surround = .average) {
        let (f, c, nc): (Double, Double, Double) = switch surround { case .average: (1, 0.69, 1); case .dim: (0.9, 0.59, 0.9); case .dark: (0.8, 0.525, 0.8) }
        let m = ColorMatrix(rows: [0.401288, 0.650173, -0.051461], [-0.250268, 1.204414, 0.045854], [-0.002079, 0.048952, 0.953127])
        let k = 1 / (5 * la + 1), k4 = k * k * k * k, fl = k4 * la + 0.1 * (1 - k4) * (1 - k4) * Maths.cubeRoot(5 * la)
        let d = min(max(f * (1 - 1 / 3.6 * Maths.exp((-la - 42) / 92)), 0), 1), w = m * (white.xyz * 100)
        let gain = d * 100 / w + (1 - d), n = background / 100, nbb = 0.725 * Maths.power(1 / n, 0.2)
        func bent(_ x: Double) -> Double { let p = Maths.power(fl * x / 100, 0.42); return 400 * p / (p + 27.13) }
        let a = w * gain, whole = ColorMatrix(diagonal: gain) * m
        // From light of which 1 is white.
        cones = Mixer(whole * ColorMatrix(diagonal: SIMD3(repeating: 100)) * .adapting(from: .d65, to: white)); back = Mixer((whole * ColorMatrix(diagonal: SIMD3(repeating: 100)) * .adapting(from: .d65, to: white)).inverse)
        self.fl = Float(fl); self.n = Float(n); self.nbb = Float(nbb); z = Float(1.48 + n.squareRoot()); self.c = Float(c); self.nc = Float(nc)
        aw = Float((2 * bent(a.x) + bent(a.y) + bent(a.z) / 20) * nbb)
    }

    public func appearance(of c: ColorValue) -> Appearance {
        let v = self(ColorBatch(repeating: ColorTransform(from: c.space, to: .xyz)(c.numbers)))
        return filled(lightness: v.x[0], chroma: v.y[0], hue: v.z[0])
    }
    /// All that belongs to a lightness, a chroma and a hue.
    public func filled(lightness j: Float, chroma: Float, hue: Float) -> Appearance {
        let root = (max(j, 0) / 100).squareRoot(), f = fl.squareRoot().squareRoot(), q = 4 / c * root * (aw + 4) * f, m = chroma * f
        return Appearance(lightness: j, chroma: chroma, hue: hue, brightness: q, colorfulness: m, saturation: q > 0 ? 100 * (m / q).squareRoot() : 0)
    }
    /// The colour that looks like that.
    public func color(lightness: Float, chroma: Float, hue: Float) -> ColorValue { ColorValue(.xyz, light(ColorBatch(repeating: SIMD3(lightness, chroma, hue)))[0]) }

    /// How different two colours look, by distances in CAM16-UCS.
    public func difference(_ a: ColorValue, _ b: ColorValue) -> Float {
        func even(_ s: Appearance) -> ColorBatch {
            let m = Float(Maths.log(1 + 0.0228 * Double(s.colorfulness)) / 0.0228), (sine, cosine) = Maths.sineAndCosine(Double(s.hue) * .pi / 180)
            return ColorBatch(repeating: SIMD3(1.7 * s.lightness / (1 + 0.007 * s.lightness), m * Float(cosine), m * Float(sine)))
        }
        return (even(appearance(of: a)) - even(appearance(of: b))).length[0]
    }

    private var scale: Float { Float(Maths.power(1.64 - Maths.power(0.29, Double(n)), 0.73)) }
    /// Lightness, chroma and hue of eight colours in ``ColorSpace/xyz``.
    public func callAsFunction(_ xyz: ColorBatch) -> ColorBatch {
        let v = cones(xyz).map { x in let p = (x.magnitudes * (fl / 100)).power(0.42); return (400 * p / (p + 27.13)).signed(as: x) }
        let a = v.x - v.y * (12 / 11) + v.z * (1 / 11), b = (v.x + v.y - 2 * v.z) / 9, h = SIMD8<Float>.angle(y: b, x: a)
        let j = ((2 * v.x + v.y + v.z / 20) * nbb / aw).power(c * z), et = ((h + 2).sineAndCosine().cosine + 3.8) / 4
        let t = (50000 / 13 * nc * nbb) * et * (a * a + b * b).squareRoot() / (v.x + v.y + 1.05 * v.z + 0.305)
        let turned = h * (180 / .pi)
        return ColorBatch(j * 100, t.power(0.9) * j.squareRoot() * scale, turned.replacing(with: turned + 360, where: turned .< 0))
    }
    /// The light, in ``ColorSpace/xyz``, that looks like that.
    public func light(_ v: ColorBatch) -> ColorBatch {
        let j = v.x / 100, (s, k) = (v.z * (.pi / 180)).sineAndCosine(), root = j.squareRoot()
        let t = (v.y / (root * scale)).replacing(with: 0, where: root .<= 0).power(1 / 0.9)
        let et = ((v.z * (.pi / 180) + 2).sineAndCosine().cosine + 3.8) / 4, p1 = 50000 / 13 * nc * nbb * et, p2 = j.power(1 / (c * z)) * aw / nbb
        let r = 23 * (p2 + 0.305) * t / (23 * p1 + 11 * t * k + 108 * t * s), a = r * k, b = r * s
        let q = ColorBatch(460 * p2 + 451 * a + 288 * b, 460 * p2 - 891 * a - 261 * b, 460 * p2 - 220 * a - 6300 * b).map { $0 / 1403 }
        return back(q.map { x in let m = x.magnitudes; return ((27.13 * m / (400 - m)).greater(.zero).power(1 / 0.42) * (100 / fl)).signed(as: x) })
    }
}

/// Eyes without one of the three kinds of cones, or with one that works less.
///
/// What such eyes can't tell apart, others can't either once it went through this. (Brettel, Viénot and Mollon, 1997.)
public enum ColorVision: Sendable, CaseIterable {
    /// Without red, green or blue. Together, the first two are about one man in twelve.
    case protan, deutan, tritan

    /// - Parameters:
    ///   - c: Light that isn't encoded, with the lights of sRGB.
    ///   - severity: From 0, where all is seen, to 1.
    public func callAsFunction(_ c: ColorBatch, severity: Float = 1) -> ColorBatch {
        let (a, b, n) = switch self { case .protan: Self.red; case .deutan: Self.green; case .tritan: Self.blue }
        let side = c.x * n.x + c.y * n.y + c.z * n.z, seen = b(c).replacing(with: a(c), where: side .>= 0)
        return c + (seen - c) * SIMD8(repeating: severity)
    }
    /// What a colour looks like to them.
    public func seen(_ c: ColorValue, severity: Float = 1) -> ColorValue {
        let there = ColorSpace.sRGB.linear
        return ColorValue(there, self(ColorBatch(repeating: ColorTransform(from: c.space, to: there)(c.numbers)), severity: severity)[0], alpha: c.alpha).converted(to: c.space)
    }
    private typealias Halves = (Mixer, Mixer, SIMD3<Float>)
    private static let red: Halves = (Mixer(ColorMatrix(rows: [0.14980, 1.19548, -0.34528], [0.10764, 0.84864, 0.04372], [0.00384, -0.00540, 1.00156])),
                                      Mixer(ColorMatrix(rows: [0.14570, 1.16172, -0.30742], [0.10816, 0.85291, 0.03892], [0.00386, -0.00524, 1.00139])), [0.00048, 0.00393, -0.00441])
    private static let green: Halves = (Mixer(ColorMatrix(rows: [0.36477, 0.86381, -0.22858], [0.26294, 0.64245, 0.09462], [-0.02006, 0.02728, 0.99278])),
                                        Mixer(ColorMatrix(rows: [0.37298, 0.88166, -0.25464], [0.25954, 0.63506, 0.10540], [-0.01980, 0.02784, 0.99196])), [-0.00281, -0.00611, 0.00892])
    private static let blue: Halves = (Mixer(ColorMatrix(rows: [1.01277, 0.13548, -0.14826], [-0.01243, 0.86812, 0.14431], [0.07589, 0.80500, 0.11911])),
                                       Mixer(ColorMatrix(rows: [0.93678, 0.18979, -0.12657], [0.06154, 0.81526, 0.12320], [-0.37562, 1.12767, 0.24796])), [0.03901, -0.02788, -0.01113])
}
