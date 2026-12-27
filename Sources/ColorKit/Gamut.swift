// ColorKit/Gamut.swift
// Colours that a screen can't show, and light that is too bright for it.

import SIMDKit

/// How colours outside of what a device can show are brought back in.
public enum GamutMapping: Sendable {
    /// Each number is cut off by itself. Quick, but hues turn.
    case clipping
    /// Lightness and hue stay, and there is only as much colour as there is room for, as CSS has it.
    case keepingHue

    /// - Parameter space: One of lights, such as ``ColorSpace/sRGB``.
    /// - Returns: Numbers in that space, all from 0 to 1.
    public func map(_ c: ColorValue, into space: ColorSpace) -> SIMD3<Float> {
        GamutMapper(from: c.space, to: space, by: self)(ColorBatch(repeating: c.numbers))[0]
    }
}

/// Converts colours into a space of lights, and brings all of them into it.
public struct GamutMapper: Sendable {
    private let way: GamutMapping, direct: ColorTransform, polar: ColorTransform, back: ColorTransform, light: ColorTransform, ok: ColorTransform, encode: ColorCurve
    /// - Parameter space: One of lights, such as ``ColorSpace/sRGB``.
    public init(from: ColorSpace, to space: ColorSpace, by way: GamutMapping = .keepingHue) {
        self.way = way; encode = space.curve
        direct = ColorTransform(from: from, to: space); polar = ColorTransform(from: from, to: .oklab)
        light = ColorTransform(from: .oklab, to: space.curve(.linear)); ok = ColorTransform(from: space.curve(.linear), to: .oklab); back = ColorTransform(from: space.curve(.linear), to: space)
    }
    public func callAsFunction(_ c: ColorBatch) -> ColorBatch {
        let there = direct(c), isIn = there.isWithin(-1e-4, 1.0001)
        if way == .clipping || all(isIn) { return there.clamped() }
        // As little less colour as is needed. A cut that nobody can see is as good, and leaves more of it.
        let p = polar(c), step: Float = 0.02
        var low = SIMD8<Float>.zero, high = SIMD8<Float>.one, best = light(p).clamped(), isDone = ColorDifference.ok(ok(best), p) .< step
        var isSure = SIMDMask<SIMD8<Int32>>(repeating: true)
        for _ in 0..<14 {
            if all(isDone) { break }
            let k = (low + high) / 2, now = ColorBatch(p.x, p.y * k, p.z * k), l = light(now), cut = l.clamped()
            let fits = isSure .& l.isWithin(-1e-5, 1.00001), e = ColorDifference.ok(ok(cut), now), isNear = e .< step
            best = best.replacing(with: cut, where: .!isDone)
            isSure = isSure .& (fits .| .!isNear)
            low.replace(with: k, where: fits .| isNear); high.replace(with: k, where: .!fits .& .!isNear)
            isDone = isDone .| (.!fits .& isNear .& (step - e .< 1e-4))
        }
        best = best.replacing(with: ColorBatch(repeating: .one), where: p.x .>= 1).replacing(with: ColorBatch(repeating: .zero), where: p.x .<= 0)
        return back(best).clamped().replacing(with: there.clamped(), where: isIn)
    }
}

/// How light of any brightness fits on a screen.
///
/// All take and give light that is not encoded, with the lights of sRGB, and 1 for white.
public enum ToneMapping: Equatable, Sendable {
    /// Everything above 1 is cut off.
    case none
    /// The brighter it is, the less is left of it. What is as bright as `white` ends up white.
    case reinhard(white: Float)
    /// As films in cameras do: soft shadows, and lights that turn white slowly.
    case filmic
    /// The look of ACES, with much contrast. The usual short version of it.
    case aces
    /// Bright colours fade to white as they do on film, without a change of hue. A look can be stronger or warmer.
    case agx(AgXLook)
    /// Colours of products stay what they are, and only what is too bright is pressed together (Khronos PBR Neutral).
    case neutral
    /// For films made for a screen that reaches `peak`, on one that reaches `target`, both relative to white. It only touches what is too bright (ITU-R BT.2390).
    case bt2390(peak: Float, target: Float)

    public enum AgXLook: Equatable, Sendable { case plain, golden, punchy }

    private static let acesIn = Mixer(ColorMatrix(rows: [0.59719, 0.35458, 0.04823], [0.07600, 0.90834, 0.01566], [0.02840, 0.13383, 0.83777]))
    private static let acesOut = Mixer(ColorMatrix(rows: [1.60475, -0.53108, -0.07367], [-0.10208, 1.10813, -0.00605], [-0.00327, -0.07276, 1.07602]))
    private static let agxIn = Mixer(ColorMatrix(x: [0.842479062253094, 0.0423282422610123, 0.0423756549057051], y: [0.0784335999999992, 0.878468636469772, 0.0784336], z: [0.0792237451477643, 0.0791661274605434, 0.879142973793104]))
    private static let agxOut = Mixer(ColorMatrix(x: [1.19687900512017, -0.0528968517574562, -0.0529716355144438], y: [-0.0980208811401368, 1.15190312990417, -0.0980434501171241], z: [-0.0990297440797205, -0.0989611768448433, 1.15107367264116]))
    private static func brightness(_ c: ColorBatch) -> SIMD8<Float> { c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722 }

    public func callAsFunction(_ c: SIMD3<Float>) -> SIMD3<Float> { self(ColorBatch(repeating: c))[0] }
    public func callAsFunction(_ c: ColorBatch) -> ColorBatch {
        switch self {
        case .none: return c.clamped()
        case .reinhard(let white):
            let l = Self.brightness(c)
            return (c * ((1 + l / (white * white)) / (1 + l))).clamped()
        case .filmic:
            @inline(__always) func f(_ x: SIMD8<Float>) -> SIMD8<Float> { (x * (0.15 * x + 0.05) + 0.004) / (x * (0.15 * x + 0.5) + 0.06) - 0.02 / 0.3 }
            let k = 1 / f(SIMD8(repeating: 11.2))
            return c.map { f($0.greater(.zero) * 2) * k }.clamped()
        case .aces:
            return Self.acesOut(Self.acesIn(c).map { v in (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081) }).clamped()
        case .agx(let look):
            var v = Self.agxIn(c).map { x in ((x.greater(SIMD8(repeating: 1e-10)).log2() + 12.47393) / 16.5).greater(.zero).lesser(.one) }
            v = v.map { x in
                let x2 = x * x, x4 = x2 * x2
                let high = 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4
                return high - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232
            }
            if look != .plain {
                let isGolden = look == .golden, power: Float = isGolden ? 0.8 : 1.35, much: Float = isGolden ? 0.8 : 1.4, l = Self.brightness(v)
                let p = ColorBatch(v.x, isGolden ? v.y * 0.9 : v.y, isGolden ? v.z * 0.5 : v.z).map { $0.power(power) }
                v = p.map { l + ($0 - l) * much }
            }
            return Self.agxOut(v).map { $0.power(2.2) }.clamped()
        case .neutral:
            let start: Float = 0.76, low = c.x.lesser(c.y).lesser(c.z)
            let offset = (low - 6.25 * low * low).replacing(with: 0.04, where: low .>= 0.08), v = c.map { $0 - offset }
            let peak = v.x.greater(v.y).greater(v.z), d = 1 - start, less = 1 - d * d / (peak + d - start), g = 1 / (0.15 * (peak - less) + 1)
            return (v * (less / peak)).map { less + ($0 - less) * g }.replacing(with: v, where: peak .< start).clamped()
        case .bt2390(let peak, let target):
            // In steps that look even, everything up to a knee stays, and the rest bends smoothly.
            let most = ColorCurve.pq.encoded(peak), t = ColorCurve.pq.encoded(target) / most, knee = 1.5 * t - 0.5
            let l = c.x.greater(c.y).greater(c.z).greater(SIMD8(repeating: 1e-6)), e = (ColorCurve.pq.encoded(l) / most).lesser(.one)
            let q = (e - knee) / (1 - knee), q2 = q * q, q3 = q2 * q
            let bent = (2 * q3 - 3 * q2 + 1) * knee + (q3 - 2 * q2 + q) * (1 - knee) + (3 * q2 - 2 * q3) * t
            return c * (ColorCurve.pq.light(e.replacing(with: bent, where: e .> knee) * most) / l)
        }
    }
}
