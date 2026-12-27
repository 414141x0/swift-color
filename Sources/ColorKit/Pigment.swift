// ColorKit/Pigment.swift
// Colours that are mixed as paint is.

import SIMDKit

/// What gives a material its colour: how much of the light it swallows and how much it throws back on the way through.
///
/// Both add up when pigments are mixed. That is all there is to mixing paint (Kubelka and Munk, 1931), and why the result
/// is so different from the middle of two colours.
public struct Pigment: Equatable, BitwiseCopyable, Sendable {
    public var absorption: Spectrum
    /// The same for all bands.
    public var scattering: Float
    public init(absorption: Spectrum, scattering: Float) { self.absorption = absorption; self.scattering = scattering }

    /// The pigment that has a colour when there is so much of it that nothing shines through: its masstone.
    /// - Parameter color: In linear sRGB.
    public init(masstone color: SIMD3<Float>) {
        let r = Self.reflectance(color)
        // Nothing real is perfectly black or white in a band, and mixtures of such things would be all black.
        absorption = Spectrum((1 - r) * (1 - r) / (2 * r)); scattering = 1
    }

    /// The colour of a thick layer.
    public var masstone: Spectrum {
        let q = absorption.bands / max(scattering, 1e-6)
        return Spectrum(1 + q - (q * q + 2 * q).squareRoot())
    }

    /// Stirred together. Shares can have any sum.
    public static func mix(_ all: [(pigment: Pigment, share: Float)]) -> Pigment {
        var k = SIMD8<Float>.zero, s: Float = 0, sum: Float = 0
        for (p, w) in all { k += p.absorption.bands * w; s += p.scattering * w; sum += w }
        return Pigment(absorption: Spectrum(k / max(sum, 1e-6)), scattering: s / max(sum, 1e-6))
    }

    /// How much a surface of this colour throws back in each band: of all that look right, the smoothest that stays between 0 and 1.
    ///
    /// With r = (tanh z + 1) / 2 it can't leave them, and the slopes of z are made as small as possible (Burns, "Generating reflectance curves
    /// from sRGB triplets"): eight unknowns, and three conditions with a multiplier each.
    public static func reflectance(_ color: SIMD3<Float>) -> SIMD8<Float> {
        // Far from the walls, where Newton's method has nothing to hold on to.
        let want = pointwiseMin(pointwiseMax(color, SIMD3(repeating: 0)), SIMD3(repeating: 1)) * 0.94 + 0.025
        let eye = [Spectrum.red, Spectrum.green, Spectrum.blue], n = 11
        var z = [Double](repeating: 0, count: 8), m = [0.0, 0, 0], r = SIMD8<Float>(repeating: 0.5)
        for _ in 0..<40 {
            var a = [Double](repeating: 0, count: n * (n + 1))
            func at(_ i: Int, _ j: Int) -> Int { i &* (n + 1) &+ j }
            for i in 0..<8 {
                let e = Maths.exp(2 * z[i]), t = (e - 1) / (e + 1), d = (1 - t * t) / 2
                r[i] = Float((t + 1) / 2)
                var pull = 0.0
                for k in 0..<3 {
                    let w = Double(eye[k][i])
                    pull += m[k] * w
                    a[at(i, 8 + k)] = w * d; a[at(8 + k, i)] = w * d
                    a[at(8 + k, n)] += w * (t + 1) / 2
                }
                let inner = i > 0 && i < 7
                a[at(i, i)] = (inner ? 4 : 2) - 2 * t * d * pull
                a[at(i, n)] = (inner ? 4 : 2) * z[i] + d * pull
                if i > 0 { a[at(i, i - 1)] = -2; a[at(i, n)] -= 2 * z[i - 1] }
                if i < 7 { a[at(i, i + 1)] = -2; a[at(i, n)] -= 2 * z[i + 1] }
            }
            for k in 0..<3 { a[at(8 + k, n)] -= Double(want[k]) }
            guard let step = solve(&a, n) else { break }
            let most = step[0..<8].reduce(0) { max($0, $1.magnitude) }, share = min(1, 2 / max(most, 1e-12))
            for i in 0..<8 { z[i] -= step[i] * share }
            for k in 0..<3 { m[k] -= step[8 + k] * share }
            if most < 1e-7 { break }
        }
        return pointwiseMin(pointwiseMax(r, SIMD8(repeating: 0.004)), SIMD8(repeating: 0.996))
    }

    /// Solves `n` equations, each a row with its result at the end.
    private static func solve(_ a: inout [Double], _ n: Int) -> [Double]? {
        let w = n + 1
        for c in 0..<n {
            var p = c
            for i in c..<n where a[i * w + c].magnitude > a[p * w + c].magnitude { p = i }
            if a[p * w + c].magnitude < 1e-14 { return nil }
            if p != c { for j in c..<w { a.swapAt(p * w + j, c * w + j) } }
            for i in 0..<n where i != c {
                let f = a[i * w + c] / a[c * w + c]
                if f != 0 { for j in c..<w { a[i * w + j] -= f * a[c * w + j] } }
            }
        }
        return (0..<n).map { a[$0 * w + n] / a[$0 * w + $0] }
    }
}

extension ColorValue {
    /// What becomes of two paints that are stirred together: blue and yellow give green, not grey. ``mixed(with:by:in:path:)`` mixes them as light or as the eye does.
    /// - Parameter share: How much of the other one, from 0 to 1.
    public func stirred(with other: ColorValue, by share: Float) -> ColorValue {
        func paint(_ c: ColorValue) -> Pigment { Pigment(masstone: ColorTransform(from: c.space, to: ColorSpace.sRGB.linear)(c.numbers)) }
        let m = Pigment.mix([(paint(self), 1 - share), (paint(other), share)]).masstone.linear
        // What was put in to keep away from black and white is taken off again.
        return ColorValue(ColorSpace.sRGB.linear, (m - 0.025) / 0.94, alpha: alpha + (other.alpha - alpha) * share).converted(to: .sRGB)
    }
}
