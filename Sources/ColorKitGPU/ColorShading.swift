// ColorKitGPU/ColorShading.swift
// The steps of a transform, in shaders.

public import ColorKit
import ShaderDialect
public import Shaders

extension ColorTransform {
    /// What the transform makes of a colour, in a shader that is made for this one. What it doesn't do isn't in the shader.
    public func converted(_ color: float3) -> float3 { ColorSteps(words.map { uint($0) }).converted(color) }
}

/// A transform that a shader gets as an argument, so that one shader can do any of them.
///
///     let steps = ColorSteps(p)                            // in the shader
///     for w in transform.words { arguments.append(w) }     // in the program
public struct ColorSteps: Sendable {
    private struct Mixer { let x, y, z, offset: float3 }
    private struct Curve { let kind, isMirrored: uint, a, b, c, d, e, f, g, p, s, cut, split: float }
    private let unfold, fold, isDirect: uint, whites: float4, first, middle, last: Mixer, decode, encode: Curve

    public init(_ p: some ShaderInputs) { self.init((0..<88).map { _ in p.value(uint.self) }) }
    /// From ``ColorKit/ColorTransform/words``.
    init(_ w: [uint]) {
        func number(_ i: Int) -> float { float(bitsOf: w[i]) }
        func three(_ i: Int) -> float3 { float3(number(i), number(i + 1), number(i + 2)) }
        func mixer(_ i: Int) -> Mixer { Mixer(x: three(i), y: three(i + 4), z: three(i + 8), offset: three(i + 12)) }
        func curve(_ i: Int) -> Curve {
            let n = (i + 2..<i + 13).map(number)
            return Curve(kind: w[i], isMirrored: w[i + 1], a: n[0], b: n[1], c: n[2], d: n[3], e: n[4], f: n[5], g: n[6], p: n[7], s: n[8], cut: n[9], split: n[10])
        }
        unfold = w[0]; fold = w[1]; isDirect = w[2]; whites = float4(number(4), number(5), number(6), number(7))
        first = mixer(8); middle = mixer(24); last = mixer(40); decode = curve(56); encode = curve(72)
    }

    @OnGPU public func converted(_ color: float3) -> float3 {
        var c = mixed(unfolded(color, unfold, whites.xy), first)
        if isDirect == 0 { c = mixed(encodedLight(mixed(light(of: c, decode), middle), encode), last) }
        return folded(c, fold, whites.zw)
    }

    private func mixed(_ c: float3, _ m: Mixer) -> float3 { m.x * c.x + m.y * c.y + m.z * c.z + m.offset }
    private func cubeRoot(_ v: float3) -> float3 { sign(v) * pow(abs(v), 1.0 / 3) }

    @OnGPU private func light(of all: float3, _ k: Curve) -> float3 {
        let v = abs(all)
        if k.kind == 1 { return sign(all) * select(v <= k.split, v * k.c, pow(v * k.a + k.b, k.g)) }
        if k.kind == 2 { return k.isMirrored != 0 ? all * all * all : select(all <= k.split, (all - k.f) * k.c, all * all * all) }
        if k.kind == 3 {
            let u = k.isMirrored != 0 ? abs(all - k.f) + k.f : all, w = u / k.e
            let low = k.p == 1 ? (u - k.f) / k.e : k.p == 2 ? sqrt(max(w, 0)) + k.s : w * w * w + k.s
            let x = select(u < k.split, low, (exp2((u - k.d) / k.c) - k.b) / k.a)
            return k.isMirrored != 0 ? sign(all - k.f) * x : x
        }
        if k.kind == 4 { let u = pow(v, 1 / k.p); return sign(all) * pow(max(u - 0.8359375, 0) / (18.8515625 - u * 18.6875), 1 / k.g) / k.a }
        if k.kind == 5 { return sign(all) * select(v <= 0.5, v * v / 3, (exp2((v - 0.55991073) * (1.4426950408889634 / 0.17883277)) + 0.28466892) / 12) * k.a }
        return all
    }
    @OnGPU private func encodedLight(_ light: float3, _ k: Curve) -> float3 {
        let x = abs(light)
        if k.kind == 1 { let high = (pow(x, k.p) - k.b) / k.a; return sign(light) * (k.c == 0 ? high : select(x <= k.cut, x / k.c, high)) }
        if k.kind == 2 { return k.isMirrored != 0 ? cubeRoot(light) : select(light <= k.cut, light / k.c + k.f, cubeRoot(light)) }
        if k.kind == 3 {
            let u = k.isMirrored != 0 ? x : light, t = u - k.s, low = k.p == 1 ? u * k.e + k.f : k.p == 2 ? max(t, 0) * max(t, 0) * k.e : cubeRoot(t) * k.e
            let v = select(u < k.cut, low, log2(max(u * k.a + k.b, 1e-30)) * k.c + k.d)
            return k.isMirrored != 0 ? sign(light) * (v - k.f) + k.f : v
        }
        if k.kind == 4 { let y = pow(abs(light * k.a), k.g); return sign(light) * pow((y * 18.8515625 + 0.8359375) / (y * 18.6875 + 1), k.p) }
        if k.kind == 5 { let u = x / k.a; return sign(light) * select(u <= 1.0 / 12, sqrt(u * 3), log2(max(u * 12 - 0.28466892, 1e-9)) * (0.17883277 / 1.4426950408889634) + 0.55991073) }
        return light
    }

    /// Spaces that have a hue, or something else that isn't straight.
    private func wheel(_ h: float) -> float3 { let k = fract((h / 60 + float3(0, 4, 2)) / 6) * 6; return saturate(abs(k - 3) - 1) }
    private func isRound(_ f: uint) -> bool { f == 1 || f == 7 || f == 9 }

    @OnGPU private func unfolded(_ color: float3, _ f: uint, _ white: float2) -> float3 {
        var c = color
        if isRound(f) { let h = c.z * 0.017453292519943295; c = float3(c.x, c.y * cos(h), c.y * sin(h)) }
        if f == 2 { let r = c.y * (1 - abs(2 * c.z - 1)); return wheel(c.x) * r + (c.z - r / 2) }
        if f == 3 { let r = c.y * c.z; return wheel(c.x) * r + (c.z - r) }
        if f == 4 { let k = max(c.y + c.z, 1), low = c.y / k; return wheel(c.x) * (1 - low - c.z / k) + low }
        if f == 5 { let k = c.y == 0 ? 0 : c.z / c.y; return float3(c.x * k, c.z, (1 - c.x - c.y) * k) }
        if f == 6 || f == 7 {
            let p = c.yz / (13 * c.x) + white, t = (c.x + 16) / 116, y = c.x <= 8 ? c.x * (27.0 / 24389) : t * t * t, q = y / p.y
            return c.x <= 0 ? float3() : float3(q * p.x * 2.25, y, q * (12 - 3 * p.x - 20 * p.y) / 4)
        }
        if f == 8 || f == 9 { return float3(c.x / (0.44 + 0.56 * c.x), c.y, c.z) }
        return c
    }
    @OnGPU private func folded(_ color: float3, _ f: uint, _ white: float2) -> float3 {
        var c = color
        if f == 2 || f == 3 || f == 4 {
            let high = most(c), low = least(c), r = high - low, isGrey = r <= 1e-6 * abs(high)
            let around = high == c.x ? (c.y - c.z) * 60 / r : high == c.y ? (c.z - c.x) * 60 / r + 120 : (c.x - c.y) * 60 / r + 240
            let h = isGrey ? 0 : around < 0 ? around + 360 : around, l = (high + low) / 2
            if f == 4 { return float3(h, low, 1 - high) }
            if f == 3 { return float3(h, isGrey ? 0 : r / high, high) }
            return float3(h, isGrey ? 0 : r / (1 - abs(2 * l - 1)), l)
        }
        if f == 5 { let sum = c.x + c.y + c.z; return sum <= 0 ? float3(0.3127, 0.3290, c.y) : float3(c.x / sum, c.y / sum, c.y) }
        if f == 6 || f == 7 {
            let d = c.x + 15 * c.y + 3 * c.z, l = c.y <= 216.0 / 24389 ? c.y * (24389.0 / 27) : 116 * pow(c.y, 1.0 / 3) - 16
            let p = 13 * l * (float2(4 * c.x, 9 * c.y) / d - white)
            c = d <= 0 ? float3() : float3(l, p.x, p.y)
        }
        if f == 8 || f == 9 { c.x = 0.44 * c.x / (1 - 0.56 * c.x) }
        if isRound(f) {
            let chroma = length(c.yz), h = chroma < 4e-6 * max(abs(c.x), 1) ? 0 : atan2(c.z, c.y) * 57.29577951308232
            c = float3(c.x, chroma, h < 0 ? h + 360 : h)
        }
        return c
    }
}
