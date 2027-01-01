import ColorKit
import ColorKitGPU
import Foundation
import GPU
import GPUMetal
import Shaders
import Testing

private func lines(_ name: String) throws -> [Substring] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Files"))
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
}
private func numbers(_ s: some StringProtocol) -> [Float] { s.split(separator: " ").map { Float($0)! } }
private func vector(_ v: some Collection<Float>) -> SIMD3<Float> { let v = Array(v); return SIMD3(v[0], v[1], v[2]) }
/// How far off, with hues going round.
private func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>, hue: Int?) -> Float {
    var d = a - b
    if let hue { d[hue] = abs(d[hue]) > 180 ? 360 - abs(d[hue]) : d[hue] }
    return max(abs(d.x), abs(d.y), abs(d.z))
}

/// Which number is a hue.
private func hue(_ name: String) -> Int? { ["hsl", "hsv", "hwb"].contains(name) ? 0 : ["oklch", "lch", "lchuv", "jzczhz"].contains(name) ? 2 : nil }

/// What another library, which computes with twice as many digits, says about the same colours.
private let known: [(name: String, space: ColorSpace, off: Float)] = [
    ("srgb", .sRGB, 1e-6), ("srgb-linear", .sRGB.linear, 2e-6), ("display-p3", .displayP3, 3e-5), ("rec2020", .rec2020, 3e-3), ("rec2100-pq", .rec2100PQ, 2e-4), ("rec2100-hlg", .rec2100HLG, 4e-3),
    ("a98-rgb", .adobeRGB, 3e-3), ("prophoto-rgb", .proPhoto, 4e-6), ("xyz-d65", .xyz, 2e-6), ("xyz-d50", .xyzD50, 1e-4), ("oklab", .oklab, 2e-6), ("oklch", .oklch, 2e-3), ("lab", .lab, 1e-2), ("lch", .lch, 2e-2),
    ("luv", .luv, 1e-3), ("lchuv", .lchuv, 1e-2), ("ictcp", .ictcp, 3e-5), ("jzazbz", .jzazbz, 3e-5), ("jzczhz", .jzczhz, 5e-2), ("hsl", .hsl, 1e-4), ("hsv", .hsv, 1e-4), ("hwb", .hwb, 1e-4), ("xyy", .xyY, 1e-5),
    ("aces2065-1", .aces, 1e-4), ("acescg", .acesCG, 1e-4), ("acescct", .acesCCT, 1e-4),
]

@Suite struct SpaceTests {
    @Test func `all spaces have the numbers that others give them`() throws {
        let all = try lines("spaces"), names = all[0].split(separator: ";").map(String.init)
        for k in known {
            let i = try #require(names.firstIndex(of: k.name)), t = ColorTransform(from: .sRGB, to: k.space), hue: Int? = hue(k.name)
            var most: Float = 0
            for l in all.dropFirst() {
                let f = l.split(separator: ";"), want = vector(numbers(f[i])), got = t(vector(numbers(f[0])))
                // A grey can have any hue.
                let isGrey = hue == 2 ? want.y < 1e-3 : hue == 0 && f[0].split(separator: " ").allSatisfy { $0 == f[0].split(separator: " ")[0] }
                most = max(most, isGrey ? distance(SIMD3(got.x, got.y, 0) * (hue == 0 ? SIMD3(0, 1, 0) : .one), SIMD3(want.x, want.y, 0) * (hue == 0 ? SIMD3(0, 1, 0) : .one), hue: nil) : distance(got, want, hue: hue))
            }
            #expect(most < k.off, "\(k.name) \(most)")
        }
    }
    @Test func `there and back is where it was`() {
        let more: [ColorSpace] = [.dciP3, .rec601, .smpteC, .arriWideGamut3, .arriWideGamut4, .sGamut3, .sGamut3Cine, .cinemaGamut, .vGamut, .redWideGamut, .blackmagicWideGamut, .daVinciWideGamut, .dGamut, .nLog, .fLog2, .appleLog, .sRGB.ycbcr(), .sRGB.curve(.sLog2), .sRGB.curve(.canonLog2), .sRGB.curve(.lLog), .sRGB.curve(.fLog), .sRGB.curve(.rec709)]
        for s in known.map(\.space) + more {
            let a = ColorTransform(from: .sRGB, to: s), b = ColorTransform(from: s, to: .sRGB)
            for c: SIMD3<Float> in [[1, 0, 0], [0, 1, 0], [0.1, 0.2, 0.9], [1, 1, 1], [0.5, 0.5, 0.5], [0.03, 0.01, 0.02], [0.9, 0.7, 0.2], [0, 0, 0]] {
                let r = b(a(c))
                #expect(distance(c, r, hue: nil) < 1e-3, "\(s.name) \(c) \(r)")
            }
        }
    }
    @Test func `cameras write middle grey where their makers say`() {
        // The signal for 18 % grey, from the makers' papers.
        for (c, v) in [(.arriLogC3, 0.391), (.arriLogC4, 0.2784), (.sLog3, 0.41056), (.sLog2, 0.3395), (.vLog, 0.4233), (.canonLog2, 0.3980), (.canonLog3, 0.3431), (.nLog, 0.3637), (.fLog2, 0.391), (.redLog3G10, 0.3333), (.blackmagicFilm5, 0.3836), (.daVinciIntermediate, 0.336), (.dLog, 0.3988), (.appleLog, 0.4883), (.acesCCT, 0.4135)] as [(ColorCurve, Float)] {
            #expect(abs(c.encoded(0.18) - v) < 0.0012, "\(v) \(c.encoded(0.18))")
            // No step where it changes from one part to the other, and the way back is the same.
            for i in 0..<400 { let x = Float(i) / 200, back = c.light(c.encoded(x)); #expect(abs(back - x) < 2e-3 * max(x, 0.1), "\(v) \(x) \(back)") }
        }
        #expect(abs(ColorCurve.pq.encoded(1) - 0.58068) < 1e-4 && abs(ColorCurve.hlg.encoded(1) - 0.75) < 1e-4)
    }
}

@Suite struct PictureTests {
    @Test func `a picture comes out as its colours do one by one`() {
        var g = SystemRandomNumberGenerator()
        for (a, b) in [(ColorSpace.sRGB, ColorSpace.displayP3), (.sRGB, .oklch), (.hsl, .sRGB), (.arriWideGamut3, .rec709)] {
            let t = ColorTransform(from: a, to: b), all = (0..<1003).map { _ in SIMD4<Float>.random(in: 0...1, using: &g) }
            var p = all, s = p.mutableSpan
            t.convert(&s)
            for (x, y) in zip(all, p) { #expect(t(SIMD3(x.x, x.y, x.z)) == SIMD3(y.x, y.y, y.z) && x.w == y.w) }
        }
    }
    @Test func `bytes are right to the nearest one`() {
        var g = SystemRandomNumberGenerator()
        for isPremultiplied in [false, true] {
            let t = ColorTransform(from: .displayP3, to: .sRGB)
            let all = (0..<4099).map { _ in var v = SIMD4<UInt8>.random(in: 0...255, using: &g); if isPremultiplied { v = v.replacing(with: v.w, where: v .> v.w) }; return v }
            var p = all, s = p.mutableSpan
            t.convert(&s, isPremultiplied: isPremultiplied)
            for (x, y) in zip(all, p) {
                let a = isPremultiplied ? Float(x.w) : 255, c = a == 0 ? .zero : t(SIMD3(Float(x.x), Float(x.y), Float(x.z)) / a)
                let want = c.clamped(lowerBound: .zero, upperBound: .one) * a, got = SIMD3(Float(y.x), Float(y.y), Float(y.z))
                guard distance(want, got, hue: nil) < 0.51, x.w == y.w else { Issue.record("\(x) \(y) \(want)"); return }
            }
        }
    }
    @Test func `the GPU says the same`() throws {
        guard let gpu = try? MetalDevice() else { return }
        let converter = try ColorConverter(gpu)
        let colors = (0..<512).map { i -> SIMD4<Float> in
            let r = Float(i % 8), g = Float(i / 8 % 8), b = Float(i / 64)
            return SIMD4(r / 7, g / 7, b / 7, 1)
        }
        for k in known {
            for t in [ColorTransform(from: .sRGB, to: k.space), ColorTransform(from: k.space, to: .displayP3)] {
                var a = colors
                if t != ColorTransform(from: .sRGB, to: k.space) { var s = a.mutableSpan; ColorTransform(from: .sRGB, to: k.space).convert(&s) }
                let b = try gpu.makeArray(a.span)
                try gpu.wait(for: gpu.submit { c throws(GPUError) in try c.run(converter.job(for: b.bound(to: UInt8.self), count: 512, as: .floats, t)) })
                let there = try gpu.values(of: b, repeating: SIMD4<Float>.zero)
                var s = a.mutableSpan
                t.convert(&s)
                let size: Float = k.name == "lab" || k.name == "luv" || hue(k.name) != nil ? 100 : 1
                for (x, y) in zip(a, there) {
                    let d = distance(SIMD3(x.x, x.y, x.z), SIMD3(y.x, y.y, y.z), hue: hue(k.name))
                    if !(d < 2e-3 * size), x.y > 1e-2 { Issue.record("\(k.name) \(x) \(y)"); break }
                }
                // A shader that is made for this transform says the same, and has no way to go wrong.
                let own = Shader.kernel("own") { p in let pixels = p.writes(float4.self), c = pixels[p.own]; pixels[p.own] = float4(t.converted(c.xyz), c.w) }
                #expect(!own.program.instructions.contains { $0.op == .branch || $0.op == .choose })
                let d = try gpu.makeArray(colors.span), e = try gpu.makeArray(colors.span), one = try FixedColorConverter(gpu, t, as: .floats)
                try gpu.wait(for: gpu.submit { c throws(GPUError) in try c.run(one.job(for: d.bound(to: UInt8.self), count: 512)); try c.run(converter.job(for: e.bound(to: UInt8.self), count: 512, as: .floats, t)) })
                for (x, y) in zip(try gpu.values(of: d, repeating: SIMD4<Float>.zero), try gpu.values(of: e, repeating: SIMD4<Float>.zero)) { #expect(x == y || distance(SIMD3(x.x, x.y, x.z), SIMD3(y.x, y.y, y.z), hue: hue(k.name)) < 1e-3 * size || x.x.isNaN) }
                gpu.release(b); gpu.release(d); gpu.release(e)
            }
        }
    }
}

@Suite struct ColorTests {
    @Test func `differences are what others measure`() throws {
        let ways: [ColorDifference] = [.cie76, .cie94, .cmc, .ciede2000, .hyab, .ok, .itp]
        for l in try lines("pairs").prefix(while: { $0 != "fit" }) {
            let n = numbers(l), a = ColorValue(.sRGB, vector(n[0..<3])), b = ColorValue(.sRGB, vector(n[3..<6]))
            for (i, w) in ways.enumerated() { let d = a.difference(from: b, by: w); #expect(abs(d - n[6 + i]) < (w == .itp ? 5e-3 : 2e-3) * max(n[6 + i], 1), "\(w) \(d) \(n[6 + i])") }
            let cam = CAM16.screen.difference(a, b)
            #expect(abs(cam - n[13]) < 5e-3 * max(n[13], 1), "\(cam) \(n[13])")
            #expect(abs(a.contrast(with: b) - n[14]) < 1e-3 * n[14])
        }
    }
    @Test func `the hard cases of CIEDE2000`() {
        // Sharma, Wu and Dalal, 2005.
        for (a, b, d) in [([50, 2.6772, -79.7751], [50, 0, -82.7485], 2.0425), ([50, -1.3802, -84.2814], [50, 0, -82.7485], 1.0000), ([50, 0, 0], [50, -1, 2], 2.3669), ([50, 2.4900, -0.0010], [50, -2.4900, 0.0009], 7.1792),
                          ([50, 2.4900, -0.0010], [50, -2.4900, 0.0011], 7.2195), ([50, -0.0010, 2.4900], [50, 0.0011, -2.4900], 4.7461), ([50, 2.5, 0], [73, 25, -18], 27.1492), ([60.2574, -34.0099, 36.2677], [60.4626, -34.1751, 39.4387], 1.2644),
                          ([22.7233, 20.0904, -46.6940], [23.0331, 14.9730, -42.5619], 2.0373), ([2.0776, 0.0795, -1.1350], [0.9033, -0.0636, -0.5514], 0.9082)] as [(SIMD3<Float>, SIMD3<Float>, Float)] {
            #expect(abs(ColorDifference.ciede2000(ColorBatch(repeating: a), ColorBatch(repeating: b))[0] - d) < 2e-4)
        }
    }
    @Test func `how it looks, and back`() {
        for c in [ColorValue(css: "tomato")!, ColorValue(css: "#04f")!, .white, ColorValue(red: 0.2, green: 0.21, blue: 0.2)] {
            let a = CAM16.screen.appearance(of: c), b = CAM16.screen.color(lightness: a.lightness, chroma: a.chroma, hue: a.hue).converted(to: .sRGB)
            #expect(distance(c.numbers, b.numbers, hue: nil) < 2e-3)
        }
        #expect(abs(CAM16.screen.appearance(of: .white).lightness - 100) < 0.01)
    }
    @Test func `colours that don't fit are brought in`() throws {
        for l in try lines("pairs").drop(while: { $0 != "fit" }).dropFirst() {
            let n = numbers(l), c = ColorValue(.oklch, vector(n[0..<3])), f = c.fitted(to: .sRGB)
            // Within what can't be seen of what CSS says, lightness and hue kept.
            #expect(f.difference(from: ColorValue(.sRGB, vector(n[3..<6])), by: .ok) < 0.02, "\(c.numbers) \(f.converted(to: .sRGB).numbers) \(n[3..<6])")
            #expect(f.isInside(.sRGB) && c.fitted(to: .displayP3).isInside(.displayP3))
        }
        #expect(ColorValue(red: 0.3, green: 0.4, blue: 0.5).fitted(to: .sRGB).numbers == SIMD3(0.3, 0.4, 0.5))
    }
    @Test func `mixing`() {
        let blue = ColorValue(css: "blue")!, yellow = ColorValue(css: "yellow")!
        let light = blue.mixed(with: yellow, by: 0.5, in: .sRGB.linear).converted(to: .sRGB).numbers
        #expect(abs(light.x - light.z) < 1e-4)
        // Paint gives green.
        let paint = ColorValue(css: "#1040c0")!.stirred(with: ColorValue(css: "#ffe000")!, by: 0.6).numbers
        #expect(paint.y > paint.x * 1.2 && paint.y > paint.z * 1.2, "\(paint)")
        let a = ColorValue(.oklch, 0.6, 0.1, 350), b = ColorValue(.oklch, 0.6, 0.1, 20)
        #expect(abs(a.mixed(with: b, by: 0.5, in: .oklch).numbers.z - 5) < 1e-3 && abs(a.mixed(with: b, by: 0.5, in: .oklch, path: .longer).numbers.z - 185) < 1e-3)
        #expect(abs(ColorValue.white.mixed(with: a, by: 0.5, in: .oklch).numbers.z - 350) < 1e-3)
        // What can't be seen gives none of its colour.
        #expect(distance(ColorValue(css: "red")!.mixed(with: .clear, by: 0.5, in: .sRGB).numbers, SIMD3(1, 0, 0), hue: nil) < 1e-6)
    }
    @Test func `shades have the contrast that was asked for`() {
        for back in [ColorValue.white, .black, ColorValue(css: "#222")!] {
            let wanted: [Float] = [1.2, 3, 4.5, 7, 12]
            for (w, c) in zip(wanted, ColorValue(css: "#0a6cff")!.shades(withContrasts: wanted, to: back)) { #expect(abs(c.contrast(with: back) - w) < 0.03 && c.isInside(.sRGB)) }
        }
    }
    @Test func `scales get lighter evenly, for all eyes`() {
        for v in [nil] + ColorVision.allCases.map(Optional.some) {
            for s in [ColorScale.dusk, .sea] {
                let l = s.colors(33).map { c in let c = c.fitted(to: .sRGB); return (v?.seen(c) ?? c).converted(to: .oklab).numbers.x }
                #expect(zip(l, l.dropFirst()).allSatisfy { $1 - $0 > 0.005 }, "\(v.map { "\($0)" } ?? "") \(l)")
            }
        }
    }
    @Test func `text and back`() throws {
        for (t, h) in [("tomato", "#ff6347"), ("#F80", "#ff8800"), ("rgb(255 128 0 / 50%)", "#ff800080"), ("rgba(255, 128, 0, 0.5)", "#ff800080"), ("hsl(120deg 100% 25%)", "#008000"), ("hsl(0.5turn, 100%, 50%)", "#00ffff"), ("hwb(90 10% 20%)", "#73cc1a"), ("lab(50% 40 59.5)", "#bf5700"),
                       ("oklch(40.1% 0.123 21.57)", "#7d2429"), ("oklab(59.69% 0.1007 0.1191)", "#c65d07"), ("color(xyz 0.9505 1 1.089)", "#ffffff"), ("color(srgb 1 none 0)", "#ff0000"), ("transparent", "#00000000"), ("lch(1e2 -5 0)", "#ffffff")] {
            let c = try #require(ColorValue(css: t), "\(t)")
            #expect(c.hex == h, "\(t)")
            let again = try #require(ColorValue(css: c.css), "\(c.css)")
            #expect(again.hex == h && again.space == c.space)
        }
        for t in ["", "#12", "#12345g", "rgb(1 2)", "rgb(1 2 3", "blurple", "color(foo 1 2 3)", "rgb(1 2 3) x", "oklch(1 2 3 / )", "hsl(3px 1% 1%)"] { #expect(ColorValue(css: t) == nil, "\(t)") }
        #expect(ColorValue(.oklch, 0.7, 0.15, 30).css == "oklch(0.7 0.15 30)")
    }
    @Test func `the colours of what glows`() {
        #expect(abs(Whiteness.glowing(at: 2856).x - 0.4476) < 2e-4 && abs(Whiteness.glowing(at: 2856).y - 0.4074) < 2e-4)
        let d = Whiteness.daylight(at: 6504), t = Whiteness.temperature(of: .d65)
        #expect(abs(d.x - 0.3127) < 2e-4 && abs(d.y - 0.3290) < 3e-4 && abs(t.kelvins - 6504) < 6 && abs(t.offset - 0.0032) < 2e-4)
        for k in [1500.0, 2700, 4000, 10_000] { let t = Whiteness.temperature(of: Whiteness.glowing(at: k)); #expect(abs(t.kelvins / k - 1) < 1e-3 && abs(t.offset) < 1e-5) }
    }
    @Test func `bright light fits on a screen`() {
        for m in [ToneMapping.none, .reinhard(white: 8), .filmic, .aces, .agx(.plain), .agx(.golden), .agx(.punchy), .neutral, .bt2390(peak: 4.9, target: 1)] {
            var last: Float = -1
            for i in 0...60 { let x = Float(i) / 12, v = m(SIMD3(repeating: x)); #expect(v.y >= last - 1e-3 && v.max() <= 1.001 && v.min() >= 0, "\(m) \(x) \(v)"); last = v.y }
        }
        // It leaves alone what is not too bright.
        for m in [ToneMapping.neutral, .bt2390(peak: 4.9, target: 1)] { let v = m(SIMD3(0.3, 0.2, 0.1)); #expect(abs(v.x / v.y - 1.5) < 0.35 && abs(v.x - 0.28) < 0.03) }
    }
    @Test func `tables`() throws {
        let t = ColorTable(size: 17) { $0.map { $0.power(1.2) } }, again = try #require(ColorTable(cube: t.cube(title: "A look")))
        for i in 0..<200 {
            let c = SIMD3(Float(i % 7) / 6, Float(i % 11) / 10, Float(i % 13) / 12), a = t(c)
            #expect(distance(a, SIMD3(powf(c.x, 1.2), powf(c.y, 1.2), powf(c.z, 1.2)), hue: nil) < 4e-3 && distance(a, again(c), hue: nil) < 2e-6)
        }
        #expect(distance(ColorTable(size: 5) { $0 }(SIMD3(0.31, 0.72, 0.55)), SIMD3(0.31, 0.72, 0.55), hue: nil) < 1e-6)
        #expect(t(SIMD3(.nan, 2, -1)).y == 1)
        #expect(ColorTable(cube: "LUT_3D_SIZE 2\n0 0 0\n") == nil && ColorTable(cube: "") == nil && ColorTable(cube: "LUT_3D_SIZE 99999999999999999999") == nil)
    }
}
