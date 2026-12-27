// ColorKit/Light.swift
// Light before it is a colour: what glows, and what is in it.

import SIMDKit

/// How warm a white is.
public enum Whiteness {
    /// The colour of something that glows, such as the wire of a lamp, at a temperature in kelvins.
    public static func glowing(at kelvins: Double) -> SIMD2<Double> {
        var sum = SIMD3<Double>.zero
        for (i, eye) in standardEye.enumerated() {
            let l = Double(380 + 5 * i) * 1e-3
            sum += eye * (1 / (l * l * l * l * l * (Maths.exp(14387.76877 / (l * kelvins)) - 1)))
        }
        let all = sum.sum()
        return SIMD2(sum.x, sum.y) / all
    }
    /// The colour of daylight at a temperature from 4000 to 25,000 kelvins.
    public static func daylight(at kelvins: Double) -> SIMD2<Double> {
        let q = 1000 / kelvins
        let x = kelvins <= 7000 ? ((-4.6070 * q + 2.9678) * q + 0.09911) * q + 0.244063 : ((-2.0064 * q + 1.9018) * q + 0.24748) * q + 0.237040
        return SIMD2(x, (-3 * x + 2.87) * x - 0.275)
    }
    /// The temperature of what glows in the most similar colour, and how far off it is: greener if more than zero, more purple if less. Beyond 0.05, it means nothing.
    public static func temperature(of white: SIMD2<Double>) -> (kelvins: Double, offset: Double) {
        func place(_ p: SIMD2<Double>) -> SIMD2<Double> { let q = p.uv; return SIMD2(q.x, q.y * 2 / 3) }
        let w = place(white)
        // Even steps of one over the temperature look about even.
        func distance(_ mired: Double) -> Double { let d = place(glowing(at: 1e6 / mired)) - w; return (d * d).sum() }
        var best = 0
        for i in 0...48 where distance(10 + Double(i) * 20) < distance(10 + Double(best) * 20) { best = i }
        var low = max(10 + Double(best) * 20 - 20, 1), high = low + 40
        let g = 0.6180339887498949
        for _ in 0..<40 {
            let a = high - (high - low) * g, b = low + (high - low) * g
            if distance(a) < distance(b) { high = b } else { low = a }
        }
        let m = (low + high) / 2, d = w - place(glowing(at: 1e6 / m)), far = (d * d).sum().squareRoot()
        return (1e6 / m, d.y >= 0 ? far : -far)
    }

    /// What the light of each wavelength is to an eye, from 380 to 780 nanometres in steps of 5 (CIE 1931, 2 degrees).
    public static let standardEye: [SIMD3<Double>] = [
        [0.001368, 0.000039, 0.00645], [0.002236, 0.000064, 0.01055], [0.004243, 0.00012, 0.02005], [0.00765, 0.000217, 0.03621], [0.01431, 0.000396,
        0.06785], [0.02319, 0.00064, 0.1102], [0.04351, 0.00121, 0.2074], [0.07763, 0.00218, 0.3713], [0.13438, 0.004, 0.6456], [0.21477, 0.0073, 1.03905],
        [0.2839, 0.0116, 1.3856], [0.3285, 0.01684, 1.62296], [0.34828, 0.023, 1.74706], [0.34806, 0.0298, 1.7826], [0.3362, 0.038, 1.77211], [0.3187, 0.048,
        1.7441], [0.2908, 0.06, 1.6692], [0.2511, 0.0739, 1.5281], [0.19536, 0.09098, 1.28764], [0.1421, 0.1126, 1.0419], [0.09564, 0.13902, 0.81295],
        [0.05795, 0.1693, 0.6162], [0.03201, 0.20802, 0.46518], [0.0147, 0.2586, 0.3533], [0.0049, 0.323, 0.272], [0.0024, 0.4073, 0.2123], [0.0093, 0.503,
        0.1582], [0.0291, 0.6082, 0.1117], [0.06327, 0.71, 0.07825], [0.1096, 0.7932, 0.05725], [0.1655, 0.862, 0.04216], [0.22575, 0.91485, 0.02984],
        [0.2904, 0.954, 0.0203], [0.3597, 0.9803, 0.0134], [0.43345, 0.99495, 0.00875], [0.51205, 1, 0.00575], [0.5945, 0.995, 0.0039], [0.6784, 0.9786,
        0.00275], [0.7621, 0.952, 0.0021], [0.8425, 0.9154, 0.0018], [0.9163, 0.87, 0.00165], [0.9786, 0.8163, 0.0014], [1.0263, 0.757, 0.0011], [1.0567,
        0.6949, 0.001], [1.0622, 0.631, 0.0008], [1.0456, 0.5668, 0.0006], [1.0026, 0.503, 0.00034], [0.9384, 0.4412, 0.00024], [0.85445, 0.381, 0.00019],
        [0.7514, 0.321, 0.0001], [0.6424, 0.265, 0.00005], [0.5419, 0.217, 0.00003], [0.4479, 0.175, 0.00002], [0.3608, 0.1382, 0.00001], [0.2835, 0.107, -0],
        [0.2187, 0.0816, 0], [0.1649, 0.061, 0], [0.1212, 0.04458, 0], [0.0874, 0.032, 0], [0.0636, 0.0232, 0], [0.04677, 0.017, 0], [0.0329, 0.01192, 0],
        [0.0227, 0.00821, 0], [0.01584, 0.005723, 0], [0.011359, 0.004102, 0], [0.008111, 0.002929, 0], [0.00579, 0.002091, 0], [0.004109, 0.001484, 0],
        [0.002899, 0.001047, 0], [0.002049, 0.00074, 0], [0.00144, 0.00052, 0], [0.001, 0.000361, 0], [0.00069, 0.000249, 0], [0.000476, 0.000172, 0],
        [0.000332, 0.00012, 0], [0.000235, 0.000085, 0], [0.000166, 0.00006, 0], [0.000117, 0.000042, 0], [0.000083, 0.00003, 0], [0.000059, 0.000021, 0],
        [0.000042, 0.000015, 0]
    ]
}
