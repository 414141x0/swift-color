// ColorKit/Transform.swift
// From one space to another, one colour or millions.

import SIMDKit

/// Turns the numbers of one space into those of another.
///
///     let t = ColorTransform(from: .sRGB, to: .displayP3)
///     let c = t(SIMD3(1, 0.2, 0))
///     t.convert(&pixels)              // a whole picture, eight pixels at a time
///
/// Nothing is cut off: a colour that the other space can't show gets numbers outside of its range. ``GamutMapping`` brings it back in.
public struct ColorTransform: Equatable, Sendable {
    let unfold: ColorSpace.Fold, fold: ColorSpace.Fold
    let decode: ColorCurve, encode: ColorCurve
    let first: Mixer, middle: Mixer, last: Mixer
    let whites: SIMD4<Float>
    /// Whether both ends share their curve and light, so that only numbers are mixed.
    let isDirect: Bool

    public init(from a: ColorSpace, to b: ColorSpace) {
        let isSame = a.fold == b.fold && a.inner == b.inner && a.white == b.white
        isDirect = a.curve == b.curve && a.outer == b.outer
        unfold = isDirect && isSame ? .none : a.fold; fold = isDirect && isSame ? .none : b.fold
        whites = SIMD4(lowHalf: a.white, highHalf: b.white)
        if isDirect {
            decode = .linear; encode = .linear
            first = Mixer(isSame ? .identity : b.inner.inverse * a.inner); middle = Mixer(.identity); last = Mixer(.identity)
        } else {
            // Without a curve, there is nothing between two matrices.
            decode = a.curve; encode = b.curve
            var m = b.outer.inverse * a.outer, before = a.inner, after = b.inner.inverse
            if a.curve == .linear { m = m * before; before = .identity }
            if b.curve == .linear { m = after * m; after = .identity }
            first = Mixer(before); middle = Mixer(m); last = Mixer(after)
        }
    }

    /// One colour.
    public func callAsFunction(_ c: SIMD3<Float>) -> SIMD3<Float> { self(ColorBatch(repeating: c))[0] }
    /// Eight colours.
    @inline(__always) public func callAsFunction(_ c: ColorBatch) -> ColorBatch {
        var c = c
        if unfold != .none { c = Self.unfolded(c, unfold, whites.lowHalf) }
        c = first(c)
        if !isDirect {
            if decode.kind != .linear { c = c.map { decode.light($0) } }
            c = middle(c)
            if encode.kind != .linear { c = c.map { encode.encoded($0) } }
            c = last(c)
        }
        if fold != .none { c = Self.folded(c, fold, whites.highHalf) }
        return c
    }

    // MARK: Pictures

    /// Converts colours where they are. The fourth number of each, which says how much covers what is behind, stays.
    /// - Parameter isPremultiplied: Whether the first three are multiplied by the fourth. They are again afterwards.
    public func convert(_ pixels: inout MutableSpan<SIMD4<Float>>, isPremultiplied: Bool = false) {
        var i = 0
        while i < pixels.count {
            let n = min(pixels.count - i, 8)
            var c = ColorBatch(repeating: .zero), a = SIMD8<Float>(repeating: 1)
            for k in 0..<n { let p = pixels[i + k]; c.x[k] = p.x; c.y[k] = p.y; c.z[k] = p.z; a[k] = p.w }
            if isPremultiplied { c = c * (1 / a).replacing(with: 0, where: a .== 0) }
            c = self(c)
            if isPremultiplied { c = c * a }
            for k in 0..<n { pixels[i + k] = SIMD4(c.x[k], c.y[k], c.z[k], a[k]) }
            i += n
        }
    }
    /// Converts pixels with a byte for each of red, green, blue and opacity. What is out of range is cut off.
    /// - Parameter isPremultiplied: Whether the first three are multiplied by the fourth. They are again afterwards.
    public func convert(_ pixels: inout MutableSpan<SIMD4<UInt8>>, isPremultiplied: Bool = false) {
        // A byte has only 256 values, and all three go through the same curve.
        let isLight = unfold == .none && first.isIdentity && !isDirect && decode.kind != .linear
        var light = InlineArray<256, Float>(repeating: 0)
        if isLight { for i in 0..<32 { let v = decode.light(SIMD8(0, 1, 2, 3, 4, 5, 6, 7) / 255 + Float(i) * 8 / 255); for k in 0..<8 { light[i * 8 + k] = v[k] } } }
        var i = 0
        while i < pixels.count {
            let n = min(pixels.count - i, 8)
            var p = InlineArray<8, SIMD4<UInt8>>(repeating: .zero)
            for k in 0..<n { p[k] = pixels[i + k] }
            var a = SIMD8<Float>(repeating: 255), c = ColorBatch(repeating: .zero)
            for k in 0..<8 { a[k] = Float(p[k].w) }
            let isClear = isPremultiplied && a != SIMD8(repeating: 255)
            if isLight && !isClear {
                for k in 0..<8 { let q = p[k]; c.x[k] = light[Int(q.x)]; c.y[k] = light[Int(q.y)]; c.z[k] = light[Int(q.z)] }
                c = middle(c)
                if encode.kind != .linear { c = c.map { encode.encoded($0) } }
                c = last(c)
                if fold != .none { c = Self.folded(c, fold, whites.highHalf) }
            } else {
                for k in 0..<8 { let q = p[k]; c.x[k] = Float(q.x); c.y[k] = Float(q.y); c.z[k] = Float(q.z) }
                c = c * (isPremultiplied ? (1 / a).replacing(with: 0, where: a .== 0) : SIMD8(repeating: 1 / 255))
                c = self(c)
            }
            c = c.clamped()
            if isPremultiplied { c = c * (a / 255) }
            let x = c.x.unitBytes, y = c.y.unitBytes, z = c.z.unitBytes
            for k in 0..<n { pixels[i + k] = SIMD4(x[k], y[k], z[k], p[k].w) }
            i += n
        }
    }

    // MARK: Folding

    private static let turn: Float = 180 / .pi

    /// Undoes what a space does last: takes hues and the like apart.
    @inline(never) private static func unfolded(_ c: ColorBatch, _ f: ColorSpace.Fold, _ white: SIMD2<Float>) -> ColorBatch {
        @inline(__always) func flat() -> ColorBatch { let (s, k) = (c.z / turn).sineAndCosine(); return ColorBatch(c.x, c.y * k, c.y * s) }
        /// A colour of the wheel with its brightest number 1 and its darkest 0.
        @inline(__always) func wheel(_ n: Float) -> SIMD8<Float> {
            let h = (c.x / 60 + n) / 6, k = (h - h.rounded(.down)) * 6
            return ((k - 3).magnitudes - 1).greater(.zero).lesser(.one)
        }
        switch f {
        case .none: return c
        case .polar: return flat()
        case .hsl:
            let r = c.y * (1 - (2 * c.z - 1).magnitudes), low = c.z - r / 2
            return ColorBatch(wheel(0) * r + low, wheel(4) * r + low, wheel(2) * r + low)
        case .hsv:
            let r = c.y * c.z, low = c.z - r
            return ColorBatch(wheel(0) * r + low, wheel(4) * r + low, wheel(2) * r + low)
        case .hwb:
            // More white and black than there is room for makes a grey.
            let k = (c.y + c.z).greater(.one), low = c.y / k, r = 1 - low - c.z / k
            return ColorBatch(wheel(0) * r + low, wheel(4) * r + low, wheel(2) * r + low)
        case .xyY:
            let k = (c.z / c.y).replacing(with: 0, where: c.y .== 0)
            return ColorBatch(c.x * k, c.z, (1 - c.x - c.y) * k)
        case .luv, .polarLuv:
            let v = f == .luv ? c : flat(), k = 1 / (13 * v.x)
            let up = v.y * k + white.x, vp = v.z * k + white.y, t = (v.x + 16) / 116
            let y = (t * t * t).replacing(with: v.x * (27 / 24389), where: v.x .<= 8), q = y / vp
            return ColorBatch(q * up * 2.25, y, q * (12 - 3 * up - 20 * vp) / 4).replacing(with: ColorBatch(repeating: .zero), where: v.x .<= 0)
        case .jz, .polarJz:
            let v = f == .jz ? c : flat(), j = v.x + 1.6295499532821566e-11
            return ColorBatch(j / (0.44 + 0.56 * j), v.y, v.z)
        }
    }
    @inline(never) private static func folded(_ c: ColorBatch, _ f: ColorSpace.Fold, _ white: SIMD2<Float>) -> ColorBatch {
        @inline(__always) func round(_ c: ColorBatch) -> ColorBatch {
            let chroma = (c.y * c.y + c.z * c.z).squareRoot()
            let h = SIMD8<Float>.angle(y: c.z, x: c.y) * turn, all = h.replacing(with: h + 360, where: h .< 0)
            // A grey has no hue. What rounding leaves of one would only confuse whoever mixes it.
            return ColorBatch(c.x, chroma, all.replacing(with: 0, where: chroma .< 4e-6 * c.x.magnitudes.greater(.one)))
        }
        switch f {
        case .none: return c
        case .polar: return round(c)
        case .hsl, .hsv, .hwb:
            let high = c.x.greater(c.y).greater(c.z), low = c.x.lesser(c.y).lesser(c.z), r = high - low
            let isGrey = r .<= 1e-6 * high.magnitudes, k = 60 / r
            var h = (c.x - c.y) * k + 240
            h.replace(with: (c.z - c.x) * k + 120, where: high .== c.y)
            h.replace(with: (c.y - c.z) * k, where: high .== c.x)
            h.replace(with: h + 360, where: h .< 0)
            h.replace(with: 0, where: isGrey)
            if f == .hwb { return ColorBatch(h, low, 1 - high) }
            if f == .hsv { return ColorBatch(h, (r / high).replacing(with: 0, where: isGrey), high) }
            let l = (high + low) / 2
            return ColorBatch(h, (r / (1 - (2 * l - 1).magnitudes)).replacing(with: 0, where: isGrey), l)
        case .xyY:
            let sum = c.x + c.y + c.z, isBlack = sum .<= 0
            let d = SIMD2<Float>(0.3127, 0.3290)
            return ColorBatch((c.x / sum).replacing(with: d.x, where: isBlack), (c.y / sum).replacing(with: d.y, where: isBlack), c.y)
        case .luv, .polarLuv:
            let d = c.x + 15 * c.y + 3 * c.z, l = (116 * c.y.cubeRoot() - 16).replacing(with: c.y * (24389 / 27), where: c.y .<= 216 / 24389)
            let k = 13 * l
            let v = ColorBatch(l, k * (4 * c.x / d - white.x), k * (9 * c.y / d - white.y)).replacing(with: ColorBatch(repeating: .zero), where: d .<= 0)
            return f == .luv ? v : round(v)
        case .jz, .polarJz:
            let v = ColorBatch(0.44 * c.x / (1 - 0.56 * c.x) - 1.6295499532821566e-11, c.y, c.z)
            return f == .jz ? v : round(v)
        }
    }
}
