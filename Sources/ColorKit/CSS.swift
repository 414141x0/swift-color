// ColorKit/CSS.swift
// Colours as they are written on the web.

extension ColorValue {
    /// Reads a colour as CSS writes it: `#f80`, `tomato`, `rgb(255 128 0 / 50%)`, `oklch(70% 0.15 30)`, `color(display-p3 1 0.5 0)` and the others.
    ///
    /// What is `none` counts as zero.
    public init?(css text: String) {
        var r = Reader(Array(text.utf8))
        if r.take("#") { self.init(hexDigits: r.rest); return }
        let name = r.word()
        guard r.take("(") else {
            guard r.isAtEnd, name != "transparent" else { if name == "transparent" { self = .clear; return }; return nil }
            // Names and colours take turns.
            var words = Self.names.utf8.split(separator: 32).makeIterator()
            while let w = words.next(), let hex = words.next() { if w.elementsEqual(name.utf8) { self.init(hexDigits: hex); return } }
            return nil
        }
        // For each number, what 100 % of it are, and what it is divided by.
        var whole = SIMD3<Float>.one, unit = SIMD3<Float>.one, space = ColorSpace.sRGB
        switch name {
        case "rgb", "rgba": whole = SIMD3(repeating: 255); unit = whole
        case "hsl", "hsla": space = .hsl; whole = [360, 100, 100]; unit = [1, 100, 100]
        case "hwb": space = .hwb; whole = [360, 100, 100]; unit = [1, 100, 100]
        case "lab": space = .lab; whole = [100, 125, 125]
        case "lch": space = .lch; whole = [100, 150, 360]
        case "oklab": space = .oklab; whole = [1, 0.4, 0.4]
        case "oklch": space = .oklch; whole = [1, 0.4, 360]
        case "color":
            let n = r.word()
            guard let s = Self.spaces.first(where: { $0.name == (n == "xyz" ? "xyz-d65" : n) }) else { return nil }
            space = s
        default: return nil
        }
        var v = SIMD3<Float>.zero
        for i in 0..<3 {
            guard let n = r.number(whole: whole[i], isAngle: space.hueIndex == i) else { return nil }
            v[i] = n
        }
        var alpha: Float = 1
        if r.take("/") || r.peek != UInt8(ascii: ")") { guard let a = r.number(whole: 1) else { return nil }; alpha = min(max(a, 0), 1) }
        guard r.take(")"), r.isAtEnd else { return nil }
        // No light is less than none, and no colour less than grey.
        if name != "color" { v.x = space.hueIndex == 0 ? v.x : max(v.x, 0); if space.hueIndex == 2 { v.y = max(v.y, 0) } }
        self.init(space, v / unit, alpha: alpha)
    }
    private static let spaces: [ColorSpace] = [.sRGB, .sRGB.linear, .displayP3, .displayP3.linear, .rec2020, .rec2100PQ, .rec2100HLG, .adobeRGB, .proPhoto, .xyz, .xyzD50, .ictcp, .jzazbz, .jzczhz]

    private init?(hexDigits digits: some Collection<UInt8>) {
        var v = 0, n = 0
        for c in digits {
            let c = c | 0x20
            guard let d = c >= 48 && c < 58 ? Int(c) - 48 : c >= 97 && c < 103 ? Int(c) - 87 : nil, n < 8 else { return nil }
            v = v << 4 | d; n += 1
        }
        func part(_ i: Int) -> Float { n < 6 ? Float(v >> (4 * i) & 15) / 15 : Float(v >> (8 * i) & 255) / 255 }
        switch n {
        case 3, 6: self.init(.sRGB, part(2), part(1), part(0))
        case 4, 8: self.init(.sRGB, part(3), part(2), part(1), alpha: part(0))
        default: return nil
        }
    }

    /// As CSS writes it. A space that CSS doesn't know is given as the light it stands for.
    public var css: String {
        guard !space.name.isEmpty else { return converted(to: .xyz).css }
        let end = alpha < 1 ? " / \(css: alpha))" : ")", n = numbers
        switch space.name {
        case "hsl", "hwb": return "\(space.name)(\(css: n.x, 2) \(css: n.y * 100, 2)% \(css: n.z * 100, 2)%" + end
        case "lab", "lch", "oklab", "oklch": return "\(space.name)(\(css: n.x) \(css: n.y) \(css: n.z)" + end
        default: return "color(\(space.name) \(css: n.x) \(css: n.y) \(css: n.z)" + end
        }
    }
    /// Such as `#ff8800`, or `#ff880080` if one can see through it. What sRGB can't show is brought into it.
    public var hex: String {
        let c = SIMD4((isInside(.sRGB) ? converted(to: .sRGB) : fitted(to: .sRGB)).numbers, alpha), digits = Array("0123456789abcdef".utf8)
        var s: [UInt8] = [35]
        for i in 0..<(alpha < 1 ? 4 : 3) { let b = Int((min(max(c[i], 0), 1) * 255).rounded()); s += [digits[b >> 4], digits[b & 15]] }
        return String(decoding: s, as: UTF8.self)
    }
}

extension DefaultStringInterpolation {
    /// A number with so many digits after the point, and no zeros at the end.
    mutating func appendInterpolation(css v: Float, _ digits: Int = 5) {
        guard v.isFinite, v.magnitude < 1e9 else { return appendLiteral("0") }
        var k = 1.0
        for _ in 0..<digits { k *= 10 }
        let all = Int((Double(v) * k).rounded()), whole = all.magnitude / UInt(k)
        var part = all.magnitude % UInt(k), text: [UInt8] = []
        for _ in 0..<digits { let d = UInt8(part % 10) + 48; part /= 10; if d != 48 || !text.isEmpty { text.insert(d, at: 0) } }
        appendLiteral((all < 0 ? "-" : "") + String(whole) + (text.isEmpty ? "" : "." + String(decoding: text, as: UTF8.self)))
    }
}

/// Reads words and numbers.
struct Reader {
    private let bytes: [UInt8]
    private var i = 0
    init(_ bytes: [UInt8]) { self.bytes = bytes }
    /// The next byte that isn't a blank.
    var peek: UInt8? { mutating get { while i < bytes.count, bytes[i] <= 32 || bytes[i] == UInt8(ascii: ",") { i += 1 }; return i < bytes.count ? bytes[i] : nil } }
    var isAtEnd: Bool { mutating get { peek == nil } }
    var rest: ArraySlice<UInt8> { bytes[i...].prefix { $0 > 32 } }
    mutating func take(_ c: Unicode.Scalar) -> Bool { guard peek == UInt8(ascii: c) else { return false }; i += 1; return true }
    /// Letters, digits, dashes and underscores, in lower case.
    mutating func word() -> String {
        _ = peek
        let start = i
        while i < bytes.count, bytes[i].isLetter || bytes[i].isDigit || bytes[i] == 45 || bytes[i] == 95 { i += 1 }
        return String(decoding: bytes[start..<i].map { $0 >= 65 && $0 < 91 ? $0 | 32 : $0 }, as: UTF8.self)
    }
    /// - Parameters:
    ///   - whole: What 100 % are.
    ///   - isAngle: Whether it can be in other units, and comes out in degrees.
    mutating func number(whole: Float = 1, isAngle: Bool = false) -> Float? {
        guard let first = peek else { return nil }
        if first.isLetter { return word() == "none" ? 0 : nil }
        var v = 0.0, power = 0, digits = 0, isNegative = false
        if first == 45 || first == 43 { isNegative = first == 45; i += 1 }
        while i < bytes.count, bytes[i].isDigit { v = v * 10 + Double(bytes[i] - 48); i += 1; digits += 1 }
        if i < bytes.count, bytes[i] == 46 { i += 1; while i < bytes.count, bytes[i].isDigit { v = v * 10 + Double(bytes[i] - 48); i += 1; digits += 1; power -= 1 } }
        guard digits > 0 else { return nil }
        if i + 1 < bytes.count, bytes[i] | 32 == 101, bytes[i + 1].isDigit || i + 2 < bytes.count && (bytes[i + 1] == 45 || bytes[i + 1] == 43) && bytes[i + 2].isDigit {
            let isLess = bytes[i + 1] == 45
            i += bytes[i + 1].isDigit ? 1 : 2
            var e = 0
            while i < bytes.count, bytes[i].isDigit { e = min(e * 10 + Int(bytes[i] - 48), 999); i += 1 }
            power += isLess ? -e : e
        }
        for _ in 0..<min(power.magnitude, 400) { if power < 0 { v /= 10 } else { v *= 10 } }
        if isNegative { v = -v }
        if i < bytes.count, bytes[i] == 37 { i += 1; return Float(v / 100) * whole }
        if isAngle, i < bytes.count, bytes[i].isLetter {
            switch word() {
            case "deg": break
            case "rad": v *= 180 / .pi
            case "grad": v *= 0.9
            case "turn": v *= 360
            default: return nil
            }
        }
        return Float(v)
    }
}
extension UInt8 {
    var isDigit: Bool { self >= 48 && self < 58 }
    var isLetter: Bool { let c = self | 32; return c >= 97 && c < 123 }
}
