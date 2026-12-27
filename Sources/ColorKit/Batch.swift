// ColorKit/Batch.swift
// Eight colours at once, and the matrices that they go through.

public import SIMDKit

/// Eight colours, with each of their three numbers in a vector of its own.
///
/// All that this library computes, it computes for eight colours at once. A single colour goes the same way, so that it comes out the
/// same to the last bit as it does in a picture.
@frozen public struct ColorBatch: Equatable, BitwiseCopyable, Sendable {
    public var x, y, z: SIMD8<Float>
    @inlinable @inline(__always) public init(_ x: SIMD8<Float>, _ y: SIMD8<Float>, _ z: SIMD8<Float>) { self.x = x; self.y = y; self.z = z }
    /// The same colour eight times.
    @inlinable @inline(__always) public init(repeating c: SIMD3<Float>) { self.init(SIMD8(repeating: c.x), SIMD8(repeating: c.y), SIMD8(repeating: c.z)) }
    /// One of the eight.
    @inlinable public subscript(i: Int) -> SIMD3<Float> {
        @inline(__always) get { SIMD3(x[i], y[i], z[i]) }
        @inline(__always) set { x[i] = newValue.x; y[i] = newValue.y; z[i] = newValue.z }
    }
    @inlinable @inline(__always) public static func + (a: ColorBatch, b: ColorBatch) -> ColorBatch { ColorBatch(a.x + b.x, a.y + b.y, a.z + b.z) }
    @inlinable @inline(__always) public static func - (a: ColorBatch, b: ColorBatch) -> ColorBatch { ColorBatch(a.x - b.x, a.y - b.y, a.z - b.z) }
    @inlinable @inline(__always) public static func * (a: ColorBatch, b: SIMD8<Float>) -> ColorBatch { ColorBatch(a.x * b, a.y * b, a.z * b) }
    /// Each number changed the same way.
    @inlinable @inline(__always) public func map(_ change: (SIMD8<Float>) -> SIMD8<Float>) -> ColorBatch { ColorBatch(change(x), change(y), change(z)) }
    @inlinable @inline(__always) public func clamped(to r: ClosedRange<Float> = 0...1) -> ColorBatch {
        map { $0.greater(SIMD8(repeating: r.lowerBound)).lesser(SIMD8(repeating: r.upperBound)) }
    }
    @inlinable @inline(__always) public func replacing(with o: ColorBatch, where mask: SIMDMask<SIMD8<Int32>>) -> ColorBatch {
        ColorBatch(x.replacing(with: o.x, where: mask), y.replacing(with: o.y, where: mask), z.replacing(with: o.z, where: mask))
    }
    /// Where all three are in a range.
    @inline(__always) func isWithin(_ low: Float, _ high: Float) -> SIMDMask<SIMD8<Int32>> {
        let least = x.lesser(y).lesser(z), most = x.greater(y).greater(z)
        return (least .>= low) .& (most .<= high)
    }
    /// What the lengths of the three make together.
    @inline(__always) var length: SIMD8<Float> { (x * x + y * y + z * z).squareRoot() }
}

/// Three numbers made of three others: `x`, `y` and `z` are the columns, and `offset` is added.
public struct ColorMatrix: Equatable, BitwiseCopyable, Sendable {
    public var x, y, z, offset: SIMD3<Double>
    public init(x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>, offset: SIMD3<Double> = .zero) { self.x = x; self.y = y; self.z = z; self.offset = offset }
    /// From rows, as papers and standards print them.
    public init(rows a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) {
        self.init(x: SIMD3(a.x, b.x, c.x), y: SIMD3(a.y, b.y, c.y), z: SIMD3(a.z, b.z, c.z))
    }
    public init(diagonal d: SIMD3<Double>) { self.init(x: SIMD3(d.x, 0, 0), y: SIMD3(0, d.y, 0), z: SIMD3(0, 0, d.z)) }
    public static let identity = ColorMatrix(diagonal: .one)

    public static func * (m: ColorMatrix, v: SIMD3<Double>) -> SIMD3<Double> { m.x * v.x + m.y * v.y + m.z * v.z + m.offset }
    /// What `b` and then `a` do.
    public static func * (a: ColorMatrix, b: ColorMatrix) -> ColorMatrix {
        func turned(_ v: SIMD3<Double>) -> SIMD3<Double> { a.x * v.x + a.y * v.y + a.z * v.z }
        return ColorMatrix(x: turned(b.x), y: turned(b.y), z: turned(b.z), offset: a * b.offset)
    }
    /// What undoes it.
    public var inverse: ColorMatrix {
        func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
        let a = cross(y, z), b = cross(z, x), c = cross(x, y), d = 1 / (x * a).sum()
        var m = ColorMatrix(rows: a * d, b * d, c * d)
        m.offset = -(m * offset)
        return m
    }
}

/// A matrix, ready to be used.
struct Mixer: Equatable, BitwiseCopyable, Sendable {
    let x, y, z, offset: SIMD3<Float>
    let isIdentity: Bool
    init(_ m: ColorMatrix) {
        func isNear(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool { let d = a - b; return (d * d).sum() < 1e-14 }
        let i = ColorMatrix.identity
        isIdentity = isNear(m.x, i.x) && isNear(m.y, i.y) && isNear(m.z, i.z) && isNear(m.offset, .zero)
        x = SIMD3(m.x); y = SIMD3(m.y); z = SIMD3(m.z); offset = SIMD3(m.offset)
    }
    @inline(__always) func callAsFunction(_ c: ColorBatch) -> ColorBatch {
        if isIdentity { return c }
        @inline(__always) func row(_ a: Float, _ b: Float, _ d: Float, _ o: Float) -> SIMD8<Float> { SIMD8(repeating: o).addingProduct(c.x, a).addingProduct(c.y, b).addingProduct(c.z, d) }
        return ColorBatch(row(x.x, y.x, z.x, offset.x), row(x.y, y.y, z.y, offset.y), row(x.z, y.z, z.z, offset.z))
    }
}
