// ColorKitGPU/ColorConverter.swift
// Pictures converted by the GPU.

public import ColorKit
public import GPU

/// Converts colours where they are, on the GPU.
///
///     let converter = try ColorConverter(&device)
///     let job = try converter.job(for: pixels, count: 1920 * 1080, ColorTransform(from: .sRGB, to: .displayP3))
///     try device.wait(for: device.submit([job]))
public struct ColorConverter: Sendable {
    /// How pixels are kept: a byte for each of red, green, blue and opacity, or a `Float`.
    public enum Format: UInt32, Sendable { case bytes, floats }
    private let kernels: [GPUKernel]

    public init(_ device: inout some GPUDevice) throws(GPUError) {
        let source = "#include <metal_stdlib>\nusing namespace metal;\n" + ColorTransform.metal + """

            struct Arguments { device void *pixels; ColorSteps steps; };
            kernel void bytes(constant Arguments &a [[buffer(0)]], uint i [[thread_position_in_grid]]) {
                device uchar4 *p = (device uchar4 *)a.pixels;
                p[i].xyz = uchar3(saturate(converted(float3(p[i].xyz) / 255, a.steps)) * 255 + 0.5);
            }
            kernel void floats(constant Arguments &a [[buffer(0)]], uint i [[thread_position_in_grid]]) {
                device float4 *p = (device float4 *)a.pixels;
                p[i].xyz = converted(p[i].xyz, a.steps);
            }
            """
        kernels = [try device.makeKernel(source: source, function: "bytes"), try device.makeKernel(source: source, function: "floats")]
    }
    /// What to submit so that pixels in a buffer are converted.
    /// - Parameter count: How many pixels.
    public func job(for pixels: GPUBuffer, count: Int, as format: Format = .bytes, _ transform: ColorTransform) -> GPUJob {
        var a = GPUArguments()
        a.append(pixels.address)
        a.append(UInt32(0)); a.append(UInt32(0))
        for w in transform.words { a.append(w) }
        return GPUJob(kernels[Int(format.rawValue)], count: count, arguments: a, buffers: [pixels])
    }
}
