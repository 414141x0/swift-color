// ColorKit/Table.swift
// Looks: a colour for each colour, as they are made for films and photos.

/// A table that says for each colour which one becomes of it. What is between its places is mixed of the four nearest ones.
///
///     let look = ColorTable(cube: text)!      // a .cube file
///     let after = look(before)
public struct ColorTable: Equatable, Sendable {
    /// How many steps each of red, green and blue has.
    public let size: Int
    /// Red changes fastest, then green, then blue.
    public let values: [SIMD4<Float>]
    /// The colours at the first and the last place.
    public let low: SIMD3<Float>, high: SIMD3<Float>

    /// Asks for the colour at each place. Whatever takes long is quick from then on.
    /// - Parameter size: 33 are enough for most.
    public init(size: Int = 33, from low: SIMD3<Float> = .zero, to high: SIMD3<Float> = .one, _ change: (ColorBatch) -> ColorBatch) {
        precondition(size > 1, "A table needs two steps at least")
        self.size = size; self.low = low; self.high = high
        let count = size * size * size
        var all: [SIMD4<Float>] = []
        all.reserveCapacity(count)
        while all.count < count {
            var c = ColorBatch(repeating: .zero)
            for k in 0..<8 { let i = all.count + k; c[k] = low + (high - low) * SIMD3(Float(i % size), Float(i / size % size), Float(i / size / size)) / Float(size - 1) }
            c = change(c)
            for k in 0..<min(8, count - all.count) { all.append(SIMD4(c[k], 0)) }
        }
        values = all
    }
    /// Reads a table with three dimensions from a `.cube` file.
    public init?(cube text: String) {
        var size = 0, low = SIMD3<Float>.zero, high = SIMD3<Float>.one, all: [SIMD4<Float>] = []
        for line in text.utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            var r = Reader(Array(line))
            guard let first = r.peek, first != UInt8(ascii: "#") else { continue }
            if first.isLetter {
                let word = r.word()
                switch word {
                case "lut_3d_size": guard let n = r.number(), n >= 2, n <= 256 else { return nil }; size = Int(n)
                case "domain_min", "domain_max":
                    guard let a = r.number(), let b = r.number(), let c = r.number() else { return nil }
                    if word == "domain_min" { low = SIMD3(a, b, c) } else { high = SIMD3(a, b, c) }
                case "lut_1d_size": return nil
                default: break
                }
            } else {
                guard let a = r.number(), let b = r.number(), let c = r.number(), all.count < size * size * size else { return nil }
                all.append(SIMD4(a, b, c, 0))
            }
        }
        guard size > 1, all.count == size * size * size, (high - low).min() > 0 else { return nil }
        self.size = size; self.low = low; self.high = high; values = all
    }
    /// The table as a `.cube` file.
    public func cube(title: String = "") -> String {
        func row(_ c: SIMD3<Float>) -> String { "\(css: c.x, 6) \(css: c.y, 6) \(css: c.z, 6)\n" }
        var s = title.isEmpty ? "" : "TITLE \"\(title)\"\n"
        s += "LUT_3D_SIZE \(size)\n"
        if low != .zero || high != .one { s += "DOMAIN_MIN " + row(low) + "DOMAIN_MAX " + row(high) }
        for v in values { s += row(SIMD3(v.x, v.y, v.z)) }
        return s
    }

    /// What becomes of a colour. One outside of the table counts as the nearest one in it.
    public func callAsFunction(_ c: SIMD3<Float>) -> SIMD3<Float> { let v = look(c, values.span); return SIMD3(v.x, v.y, v.z) }
    /// Changes colours where they are. The fourth number of each stays.
    public func convert(_ pixels: inout MutableSpan<SIMD4<Float>>) {
        let all = values.span
        for i in pixels.indices { let p = pixels[i]; var v = look(SIMD3(p.x, p.y, p.z), all); v.w = p.w; pixels[i] = v }
    }
    @inline(__always) private func look(_ c: SIMD3<Float>, _ all: borrowing Span<SIMD4<Float>>) -> SIMD4<Float> {
        let most = Float(size - 1)
        var p = (c - low) / (high - low) * most
        p = p.replacing(with: 0, where: .!(p .> 0)).replacing(with: most, where: p .> most)
        let whole = p.rounded(.down).replacing(with: most - 1, where: p .>= most), f = p - whole
        let steps = SIMD3(1, size, size * size), at = Int(whole.x) + Int(whole.y) * size + Int(whole.z) * size * size
        // From one corner of the cell to the other, first along what there is most of.
        let isXY = f.x >= f.y, isYZ = f.y >= f.z, isXZ = f.x >= f.z
        let first = isXY && isXZ ? 0 : isYZ ? 1 : 2
        let last = first == 0 ? isYZ ? 2 : 1 : first == 1 ? isXZ ? 2 : 0 : isXY ? 1 : 0
        let middle = 3 - first - last
        let a = all[at], b = all[at + steps[first]], d = all[at + steps[first] + steps[middle]], e = all[at + steps.wrappedSum()]
        return a + (b - a) * f[first] + (d - b) * f[middle] + (e - d) * f[last]
    }
}
