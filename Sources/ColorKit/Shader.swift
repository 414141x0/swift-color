// ColorKit/Shader.swift
// The same steps for a GPU.

extension ColorTransform {
    /// The steps of a transform as a shader gets them: the struct `ColorSteps` of ``metal``, in words of 32 bits.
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

    /// Functions in the Metal shading language: `float3 converted(float3 color, constant ColorSteps &steps)` does what the transform does.
    ///
    /// Put it in front of a shader, and hand over ``words`` as one of its arguments.
    public static let metal = """
        struct ColorCurve { uint kind, isMirrored; float a, b, c, d, e, f, g, p, s, cut, split, unused[3]; };
        struct ColorMixer { float4 x, y, z, offset; };
        struct ColorSteps { uint unfold, fold, isDirect, unused; float4 whites; ColorMixer first, middle, last; ColorCurve decode, encode; };

        static float3 mixed(float3 c, constant ColorMixer &m) { return m.x.xyz * c.x + m.y.xyz * c.y + m.z.xyz * c.z + m.offset.xyz; }
        static float3 cubeRoot(float3 v) { return sign(v) * pow(abs(v), 1.0 / 3); }

        static float3 lightOf(float3 all, constant ColorCurve &k) {
            float3 v = abs(all);
            switch (k.kind) {
            case 1: return sign(all) * select(pow(v * k.a + k.b, k.g), v * k.c, v <= k.split);
            case 2: return select(all * all * all, (all - k.f) * k.c, !k.isMirrored && all <= k.split);
            case 3: {
                if (k.isMirrored) v = abs(all - k.f) + k.f; else v = all;
                float3 low = k.p == 1 ? (v - k.f) / k.e : k.p == 2 ? sqrt(max(v / k.e, 0)) + k.s : (v / k.e) * (v / k.e) * (v / k.e) + k.s;
                float3 x = select((exp2((v - k.d) / k.c) - k.b) / k.a, low, v < k.split);
                return k.isMirrored ? sign(all - k.f) * x : x;
            }
            case 4: { v = pow(v, 1 / k.p); return sign(all) * pow(max(v - 0.8359375, 0) / (18.8515625 - v * 18.6875), 1 / k.g) / k.a; }
            case 5: return sign(all) * select((exp2((v - 0.55991073) * (1.4426950408889634 / 0.17883277)) + 0.28466892) / 12, v * v / 3, v <= 0.5) * k.a;
            default: return all;
            }
        }
        static float3 encodedLight(float3 light, constant ColorCurve &k) {
            float3 x = abs(light);
            switch (k.kind) {
            case 1: { float3 high = (pow(x, k.p) - k.b) / k.a; return sign(light) * (k.c == 0 ? high : select(high, x / k.c, x <= k.cut)); }
            case 2: return select(cubeRoot(light), light / k.c + k.f, !k.isMirrored && light <= k.cut);
            case 3: {
                if (!k.isMirrored) x = light;
                float3 t = x - k.s;
                float3 low = k.p == 1 ? x * k.e + k.f : k.p == 2 ? max(t, 0) * max(t, 0) * k.e : cubeRoot(t) * k.e;
                float3 v = select(log2(max(x * k.a + k.b, 1e-30)) * k.c + k.d, low, x < k.cut);
                return k.isMirrored ? sign(light) * (v - k.f) + k.f : v;
            }
            case 4: { float3 y = pow(abs(light * k.a), k.g); return sign(light) * pow((y * 18.8515625 + 0.8359375) / (y * 18.6875 + 1), k.p); }
            case 5: x /= k.a; return sign(light) * select(log2(max(x * 12 - 0.28466892, 1e-9)) * (0.17883277 / 1.4426950408889634) + 0.55991073, sqrt(x * 3), x <= 1.0 / 12);
            default: return light;
            }
        }

        static float3 wheel(float h) { float3 k = fract((h / 60 + float3(0, 4, 2)) / 6) * 6; return saturate(abs(k - 3) - 1); }
        static float3 unfolded(float3 c, uint f, float2 white) {
            if (f == 1 || f == 7 || f == 9) { float h = c.z * M_PI_F / 180; c = float3(c.x, c.y * cos(h), c.y * sin(h)); }
            switch (f) {
            case 2: { float r = c.y * (1 - abs(2 * c.z - 1)); return wheel(c.x) * r + c.z - r / 2; }
            case 3: return wheel(c.x) * c.y * c.z + c.z - c.y * c.z;
            case 4: { float k = max(c.y + c.z, 1.0), low = c.y / k; return wheel(c.x) * (1 - low - c.z / k) + low; }
            case 5: { float k = c.y == 0 ? 0 : c.z / c.y; return float3(c.x * k, c.z, (1 - c.x - c.y) * k); }
            case 6: case 7: {
                if (c.x <= 0) return 0;
                float2 p = c.yz / (13 * c.x) + white;
                float t = (c.x + 16) / 116, y = c.x <= 8 ? c.x * (27.0 / 24389) : t * t * t, q = y / p.y;
                return float3(q * p.x * 2.25, y, q * (12 - 3 * p.x - 20 * p.y) / 4);
            }
            case 8: case 9: return float3(c.x / (0.44 + 0.56 * c.x), c.yz);
            default: return c;
            }
        }
        static float3 folded(float3 c, uint f, float2 white) {
            switch (f) {
            case 2: case 3: case 4: {
                float high = max3(c.x, c.y, c.z), low = min3(c.x, c.y, c.z), r = high - low;
                bool isGrey = r <= 1e-6 * abs(high);
                float h = isGrey ? 0 : high == c.x ? (c.y - c.z) * 60 / r : high == c.y ? (c.z - c.x) * 60 / r + 120 : (c.x - c.y) * 60 / r + 240;
                if (h < 0) h += 360;
                if (f == 4) return float3(h, low, 1 - high);
                if (f == 3) return float3(h, isGrey ? 0 : r / high, high);
                float l = (high + low) / 2;
                return float3(h, isGrey ? 0 : r / (1 - abs(2 * l - 1)), l);
            }
            case 5: { float sum = c.x + c.y + c.z; return sum <= 0 ? float3(0.3127, 0.3290, c.y) : float3(c.xy / sum, c.y); }
            case 6: case 7: {
                float d = c.x + 15 * c.y + 3 * c.z, l = c.y <= 216.0 / 24389 ? c.y * (24389.0 / 27) : 116 * pow(c.y, 1.0 / 3) - 16;
                c = d <= 0 ? 0 : float3(l, 13 * l * (float2(4 * c.x, 9 * c.y) / d - white));
                break;
            }
            case 8: case 9: c.x = 0.44 * c.x / (1 - 0.56 * c.x); break;
            }
            if (f == 1 || f == 7 || f == 9) {
                float chroma = length(c.yz), h = chroma < 4e-6 * max(abs(c.x), 1.0) ? 0 : atan2(c.z, c.y) * 180 / M_PI_F;
                c = float3(c.x, chroma, h < 0 ? h + 360 : h);
            }
            return c;
        }

        static float3 converted(float3 c, constant ColorSteps &s) {
            c = mixed(unfolded(c, s.unfold, s.whites.xy), s.first);
            if (!s.isDirect) c = mixed(encodedLight(mixed(lightOf(c, s.decode), s.middle), s.encode), s.last);
            return folded(c, s.fold, s.whites.zw);
        }
        """
}
