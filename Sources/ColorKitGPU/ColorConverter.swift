// ColorKitGPU/ColorConverter.swift
// Pictures converted by the GPU.

public import ColorKit
public import GPU
import Shaders

/// Converts colours where they are, on the GPU.
///
///     let converter = try ColorConverter(device)
///     let job = converter.job(for: pixels, count: 1920 * 1080, ColorTransform(from: .sRGB, to: .displayP3))
///     try await device.run(job)
///
/// It can do every transform. If you need the same one again and again, a ``FixedColorConverter`` takes less than half as long.
///
/// In a shader of your own, ``ColorKit/ColorTransform/converted(_:)`` does the same with one colour.
public struct ColorConverter: Sendable {
    /// How pixels are kept: a byte for each of red, green, blue and opacity, or a `Float`.
    public enum Format: UInt32, Sendable { case bytes, floats }
    private let bytes: GPUKernel, floats: GPUKernel

    public init(_ device: some GPUDevice) throws(GPUError) {
        bytes = try device.makeKernel(.kernel("bytes") { p in
            let pixels = p.writes(uchar4.self), steps = ColorSteps(p)
            convert(pixels, p.own) { steps.converted($0) }
        })
        floats = try device.makeKernel(.kernel("floats") { p in
            let pixels = p.writes(float4.self), steps = ColorSteps(p)
            convert(pixels, p.own) { steps.converted($0) }
        })
    }
    /// What to submit so that pixels in a buffer are converted.
    /// - Parameter count: How many pixels.
    public func job(for pixels: GPUArray<UInt8>, count: Int, as format: Format = .bytes, _ transform: ColorTransform) -> GPUJob {
        var a = format == .bytes ? GPUArguments(pixels.bound(to: SIMD4<UInt8>.self)) : GPUArguments(pixels.bound(to: SIMD4<Float>.self))
        for w in transform.words { a.append(w) }
        return GPUJob(format == .bytes ? bytes : floats, count: count, a)
    }
}

/// Converts colours with one transform, by a shader that has nothing in it but what that takes.
///
///     let converter = try FixedColorConverter(device, ColorTransform(from: .sRGB, to: .displayP3))
///     try await device.run(converter.job(for: pixels, count: 1920 * 1080))
///
/// To make one takes some milliseconds, so keep it.
public struct FixedColorConverter: Sendable {
    public let transform: ColorTransform, format: ColorConverter.Format
    private let kernel: GPUKernel

    public init(_ device: some GPUDevice, _ transform: ColorTransform, as format: ColorConverter.Format = .bytes) throws(GPUError) {
        (self.transform, self.format) = (transform, format)
        kernel = switch format {
        case .bytes: try device.makeKernel(.kernel("bytes") { p in convert(p.writes(uchar4.self), p.own) { transform.converted($0) } })
        case .floats: try device.makeKernel(.kernel("floats") { p in convert(p.writes(float4.self), p.own) { transform.converted($0) } })
        }
    }
    /// What to submit so that pixels in a buffer are converted.
    public func job(for pixels: GPUArray<UInt8>, count: Int) -> GPUJob {
        GPUJob(kernel, count: count, format == .bytes ? GPUArguments(pixels.bound(to: SIMD4<UInt8>.self)) : GPUArguments(pixels.bound(to: SIMD4<Float>.self)))
    }
}

/// The opacity stays as it is.
private func convert(_ pixels: Writes<SIMD4<UInt8>>, _ own: Own, _ f: (float3) -> float3) {
    let c = pixels[own]
    pixels[own] = uchar4(uchar3(saturate(f(float3(c.xyz) / 255)) * 255 + 0.5), c.w)
}
private func convert(_ pixels: Writes<SIMD4<Float>>, _ own: Own, _ f: (float3) -> float3) {
    let c = pixels[own]
    pixels[own] = float4(f(c.xyz), c.w)
}
