// ColorKit/Shader.swift
// The same steps for a GPU.

extension ColorTransform {
    /// The steps of a transform in words of 32 bits, as a shader gets them: see `ColorSteps` in the module `ColorKitGPU`.
    public var words: [UInt32] {
        var w: [UInt32] = [unfold.rawValue, fold.rawValue, isDirect ? 1 : 0, 0]
        func add(_ v: SIMD4<Float>) { for i in 0..<4 { w.append(v[i].bitPattern) } }
        add(whites)
        for m in [first, middle, last] { for c in [m.x, m.y, m.z, m.offset] { add(SIMD4(c, 0)) } }
        for c in [decode, encode] {
            w += [c.kind.rawValue, c.isMirrored ? 1 : 0]
            w += [c.a, c.b, c.c, c.d, c.e, c.f, c.g, c.p, c.s, c.cut, c.split, 0, 0, 0].map { ($0 as Float).bitPattern }
        }
        return w
    }
}
