// ColorKit/Color.swift
// One colour, wherever it comes from.

import SIMDKit

/// A colour: three numbers, the space that says what they mean, and how much it covers.
///
///     let brand = ColorValue(css: "oklch(70% 0.15 30)")!
///     let soft = brand.mixed(with: .white, by: 0.4)
///     brand.contrast(with: .white)            // 2.8, too little for text
///     brand.converted(to: .displayP3).numbers
public struct ColorValue: Equatable, Sendable {
    public var space: ColorSpace
    /// In the order of the name of its space, such as lightness, chroma and hue.
    public var numbers: SIMD3<Float>
    /// How much of what is behind it covers, from 0 to 1.
    public var alpha: Float

    public init(_ space: ColorSpace, _ numbers: SIMD3<Float>, alpha: Float = 1) { self.space = space; self.numbers = numbers; self.alpha = alpha }
    public init(_ space: ColorSpace, _ a: Float, _ b: Float, _ c: Float, alpha: Float = 1) { self.init(space, SIMD3(a, b, c), alpha: alpha) }
    /// In sRGB, from 0 to 1.
    public init(red: Float, green: Float, blue: Float, alpha: Float = 1) { self.init(.sRGB, SIMD3(red, green, blue), alpha: alpha) }
    /// Such as `0xFF8800`, in sRGB.
    public init(hex: UInt32, alpha: Float = 1) { self.init(.sRGB, SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255, alpha: alpha) }
    public static let white = ColorValue(.sRGB, .one), black = ColorValue(.sRGB, .zero), clear = ColorValue(.sRGB, .zero, alpha: 0)

    /// The same colour with other numbers.
    public func converted(to other: ColorSpace) -> ColorValue { ColorValue(other, ColorTransform(from: space, to: other)(numbers), alpha: alpha) }

    // MARK: Mixing

    /// Which way round a hue goes.
    public enum Path: Sendable { case shorter, longer, increasing, decreasing }
    /// Between this colour and another, as light, paint or hues would do it, depending on the space.
    ///
    /// In ``ColorSpace/oklab`` steps look even. In a space with hues, such as ``ColorSpace/oklch``, the way leads round, and stays colourful. ``Pigment`` mixes as paint does.
    /// - Parameter share: How much of the other one, from 0 to 1.
    public func mixed(with other: ColorValue, by share: Float, in space: ColorSpace = .oklab, path: Path = .shorter) -> ColorValue {
        var a = converted(to: space).numbers, b = other.converted(to: space).numbers
        if let h = space.hueIndex {
            // A grey has no hue of its own. It takes that of the other.
            let (greyA, greyB) = h == 2 ? (a.y < 4e-6 * max(a.x, 1), b.y < 4e-6 * max(b.x, 1)) : (max(a.y, 0) < 1e-6, max(b.y, 0) < 1e-6)
            if greyA { a[h] = b[h] } else if greyB { b[h] = a[h] }
            let d = b[h] - a[h]
            switch path {
            case .shorter: if d > 180 { a[h] += 360 } else if d < -180 { b[h] += 360 }
            case .longer: if d > 0 && d < 180 { a[h] += 360 } else if d > -180 && d <= 0 { b[h] += 360 }
            case .increasing: if d < 0 { b[h] += 360 }
            case .decreasing: if d > 0 { a[h] += 360 }
            }
        }
        // What covers more counts for more. A hue doesn't get weaker.
        let cover = alpha + (other.alpha - alpha) * share, wa = SIMD3<Float>(repeating: alpha * (1 - share)), wb = SIMD3<Float>(repeating: other.alpha * share)
        var m = cover == 0 ? a + (b - a) * share : (a * wa + b * wb) / cover
        if let h = space.hueIndex { m[h] = a[h] + (b[h] - a[h]) * share; m[h] -= (m[h] / 360).rounded(.down) * 360 }
        return ColorValue(space, m, alpha: cover)
    }

    // MARK: Seeing

    /// How bright it is, relative to white.
    public var luminance: Float { ColorTransform(from: space, to: .xyz)(numbers).y }
    /// How well one can be read on the other, from 1 to 21, by WCAG 2. Text needs 4.5, large text and symbols 3.
    public func contrast(with other: ColorValue) -> Float {
        let a = max(luminance, 0) + 0.05, b = max(other.luminance, 0) + 0.05
        return max(a, b) / min(a, b)
    }
    /// How different two colours look. See ``ColorDifference`` for what the numbers mean.
    public func difference(from other: ColorValue, by way: ColorDifference = .ciede2000) -> Float {
        let s = way.space
        return way(ColorBatch(repeating: converted(to: s).numbers), ColorBatch(repeating: other.converted(to: s).numbers))[0]
    }
    /// Whether a screen or a film with these lights can show it.
    public func isInside(_ space: ColorSpace) -> Bool { let c = converted(to: space.lights).numbers; return c.min() >= -1e-4 && c.max() <= 1.0001 }
    /// The nearest colour that they can show.
    public func fitted(to space: ColorSpace, by way: GamutMapping = .keepingHue) -> ColorValue {
        ColorValue(space.lights, way.map(self, into: space.lights), alpha: alpha).converted(to: space)
    }

    /// Shades of one colour with these contrasts to another: the hue stays, and the lightness is what is needed.
    ///
    ///     // A scale for an interface, in which it is known beforehand what can be read on white.
    ///     let blue = ColorValue(css: "#0a6cff")!.shades(withContrasts: [1.1, 1.5, 3, 4.5, 7, 12], to: .white)
    /// - Parameter space: Whose lights have to be able to show them.
    public func shades(withContrasts wanted: [Float], to back: ColorValue, in space: ColorSpace = .sRGB) -> [ColorValue] {
        let c = converted(to: .oklch), isUp = back.luminance < 0.18
        return wanted.map { want in
            var low: Float = isUp ? 0 : 1, high: Float = isUp ? 1 : 0, best = c
            for _ in 0..<18 {
                let l = (low + high) / 2
                best = ColorValue(.oklch, l, c.numbers.y, c.numbers.z, alpha: alpha).fitted(to: space)
                if best.contrast(with: back) < want { low = l } else { high = l }
            }
            return best
        }
    }
}

/// Colours in a row, and all between them: for gradients, and for charts that show numbers as colours.
public struct ColorScale: Equatable, Sendable {
    public let space: ColorSpace
    let stops: [(place: Float, color: SIMD4<Float>)]
    public static func == (a: ColorScale, b: ColorScale) -> Bool { a.space == b.space && a.stops.elementsEqual(b.stops) { $0.place == $1.place && $0.color == $1.color } }

    /// - Parameter colors: At least one, at equal distances.
    public init(_ colors: [ColorValue], in space: ColorSpace = .oklab) {
        self.init(colors.indices.map { (place: Float($0) / Float(max(colors.count - 1, 1)), color: colors[$0]) }, in: space)
    }
    /// - Parameter stops: Colours and their places from 0 to 1, in rising order.
    public init(_ stops: [(place: Float, color: ColorValue)], in space: ColorSpace = .oklab) {
        self.space = space
        var all: [(place: Float, color: SIMD4<Float>)] = []
        for (p, c) in stops {
            var n = c.converted(to: space).numbers
            // Hues go the shorter way, so that they can be mixed as plain numbers.
            if let h = space.hueIndex, let last = all.last?.color { n[h] += ((last[h] - n[h]) / 360).rounded() * 360 }
            all.append((p, SIMD4(n * c.alpha, c.alpha)))
        }
        self.stops = all
    }
    /// The colour at a place from 0 to 1.
    public func color(at t: Float) -> ColorValue {
        guard let first = stops.first, let last = stops.last else { return .clear }
        var c = t <= first.place ? first.color : last.color
        for (a, b) in zip(stops, stops.dropFirst()) where t > a.place && t <= b.place { c = a.color + (b.color - a.color) * ((t - a.place) / max(b.place - a.place, 1e-9)); break }
        var n = c.w > 0 ? SIMD3(c.x, c.y, c.z) / c.w : .zero
        if let h = space.hueIndex { n[h] -= (n[h] / 360).rounded(.down) * 360 }
        return ColorValue(space, n, alpha: c.w)
    }
    /// So many colours, from the first to the last.
    public func colors(_ count: Int) -> [ColorValue] { (0..<count).map { color(at: Float($0) / Float(max(count - 1, 1))) } }

    /// From dark to light, each step as much lighter as the one before, also for those who see fewer hues.
    public static let dusk = ColorScale([(0.16, 0.05, 285), (0.32, 0.14, 295), (0.48, 0.17, 340), (0.64, 0.17, 25), (0.80, 0.14, 65), (0.96, 0.10, 100)].map { ColorValue(.oklch, $0.0, $0.1, $0.2) })
    public static let sea = ColorScale([(0.18, 0.05, 270), (0.36, 0.10, 262), (0.54, 0.11, 230), (0.72, 0.11, 190), (0.90, 0.12, 150)].map { ColorValue(.oklch, $0.0, $0.1, $0.2) })
    /// Two directions from a middle, for what is less and what is more.
    public static let coldToWarm = ColorScale([(0.45, 0.15, 258), (0.70, 0.09, 250), (0.96, 0.005, 90), (0.72, 0.11, 45), (0.48, 0.16, 30)].map { ColorValue(.oklch, $0.0, $0.1, $0.2) })
}

/// How different two colours look. For most of them, 1 is about what a careful eye can just see.
public enum ColorDifference: Sendable, CaseIterable {
    /// The distance in CIELAB. Quick, and too large among strong colours.
    case cie76
    /// For textiles, the first with the second as its model.
    case cie94, cmc
    /// The one that everybody compares with.
    case ciede2000
    /// For large steps.
    case hyab
    /// The distance in OKLab. Here, 0.02 can just be seen.
    case ok
    /// For high range, by ITU-R BT.2124.
    case itp

    /// The space that the numbers have to be in.
    public var space: ColorSpace { switch self { case .ok: .oklab; case .itp: .ictcp; default: Self.daylight } }
    private static let daylight = ColorSpace.lab(white: .d65)

    /// Of eight pairs. The numbers are those of ``space``.
    public func callAsFunction(_ a: ColorBatch, _ b: ColorBatch) -> SIMD8<Float> {
        let d = a - b
        switch self {
        case .cie76, .ok: return d.length
        case .hyab: return d.x.magnitudes + (d.y * d.y + d.z * d.z).squareRoot()
        case .itp: return 720 * ColorBatch(d.x, d.y * 0.5, d.z).length
        case .cie94, .cmc:
            let c1 = (a.y * a.y + a.z * a.z).squareRoot(), c2 = (b.y * b.y + b.z * b.z).squareRoot(), dc = c1 - c2
            let dh2 = (d.y * d.y + d.z * d.z - dc * dc).greater(.zero)
            if self == .cie94 { let sc = 1 + 0.045 * c1, sh = 1 + 0.015 * c1; return (d.x * d.x + dc * dc / (sc * sc) + dh2 / (sh * sh)).squareRoot() }
            let h = SIMD8<Float>.angle(y: a.z, x: a.y), degrees = (h * (180 / .pi)).replacing(with: h * (180 / .pi) + 360, where: h .< 0)
            let isGreen = (degrees .>= 164) .& (degrees .<= 345)
            let t = (0.36 + (0.4 * (h + 35 * .pi / 180).sineAndCosine().cosine).magnitudes).replacing(with: 0.56 + (0.2 * (h + 168 * .pi / 180).sineAndCosine().cosine).magnitudes, where: isGreen)
            let c4 = c1 * c1 * c1 * c1, f = (c4 / (c4 + 1900)).squareRoot()
            let sl = (0.040975 * a.x / (1 + 0.01765 * a.x)).replacing(with: 0.511, where: a.x .< 16), sc = 0.0638 * c1 / (1 + 0.0131 * c1) + 0.638, sh = sc * (f * t + 1 - f)
            // Twice as much of a difference in lightness is let through.
            return (d.x * d.x / (4 * sl * sl) + dc * dc / (sc * sc) + dh2 / (sh * sh)).squareRoot()
        case .ciede2000:
            let c1 = (a.y * a.y + a.z * a.z).squareRoot(), c2 = (b.y * b.y + b.z * b.z).squareRoot()
            @inline(__always) func seventh(_ c: SIMD8<Float>) -> SIMD8<Float> { let r = c / 25, s = r * r * r, q = s * s * r; return (q / (q + 1)).replacing(with: 1, where: c .> 2000).squareRoot() }
            let g = 1 + 0.5 * (1 - seventh((c1 + c2) / 2)), x1 = a.y * g, x2 = b.y * g
            let p1 = (x1 * x1 + a.z * a.z).squareRoot(), p2 = (x2 * x2 + b.z * b.z).squareRoot(), turn: Float = 2 * .pi
            let r1 = SIMD8<Float>.angle(y: a.z, x: x1), r2 = SIMD8<Float>.angle(y: b.z, x: x2)
            let h1 = r1.replacing(with: r1 + turn, where: r1 .< 0), h2 = r2.replacing(with: r2 + turn, where: r2 .< 0), isGrey = p1 * p2 .== 0
            var dh = h2 - h1
            dh.replace(with: dh - turn, where: dh .> .pi); dh.replace(with: dh + turn, where: h2 - h1 .< -Float.pi); dh.replace(with: 0, where: isGrey)
            let dl = b.x - a.x, dc = p2 - p1, dH = 2 * (p1 * p2).squareRoot() * (dh / 2).sineAndCosine().sine
            let l = (a.x + b.x) / 2 - 50, c = (p1 + p2) / 2, isFar = (h1 - h2).magnitudes .> .pi
            var h = (h1 + h2) / 2
            h.replace(with: h + .pi, where: isFar .& (h1 + h2 .< turn)); h.replace(with: h - .pi, where: isFar .& (h1 + h2 .>= turn)); h.replace(with: h1 + h2, where: isGrey)
            @inline(__always) func wave(_ k: Float, _ degrees: Float) -> SIMD8<Float> { (h * k + degrees * .pi / 180).sineAndCosine().cosine }
            let t = 1 - 0.17 * wave(1, -30) + 0.24 * wave(2, 0) + 0.32 * wave(3, 6) - 0.20 * wave(4, -63)
            let q = (h * (180 / .pi) - 275) / 25, tilt = -2 * seventh(c) * ((-q * q * 1.4426950408889634).exp2() * (60 * Float.pi / 180)).sineAndCosine().sine
            let sl = 1 + 0.015 * l * l / (20 + l * l).squareRoot(), sc = 1 + 0.045 * c, sh = 1 + 0.015 * c * t
            let u = dl / sl, v = dc / sc, w = dH / sh
            return (u * u + v * v + w * w + tilt * v * w).greater(.zero).squareRoot()
        }
    }
}
