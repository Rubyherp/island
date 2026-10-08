import Foundation
import Accelerate

/// 11 logarithmic bands from real PCM. Silence produces zero, never invented movement.
final class SpectrumAnalyzer {
    static let size = 2048
    static let edges: [Double] = [35, 70, 125, 220, 380, 650, 1100, 1900, 3300, 5700, 10000, 18000]
    private let fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private var window = [Float](repeating: 0, count: size)
    private var pending = [Float]()
    private var smoothed = [Float](repeating: 0, count: 11)
    init() {
        vDSP_hann_window(&window, vDSP_Length(Self.size), Int32(vDSP_HANN_NORM))
        pending.reserveCapacity(Self.size)
    }
    deinit { vDSP_destroy_fftsetup(fft) }
    func consume(_ samples: [Float], sampleRate: Double) -> [Float]? {
        var result: [Float]?
        for sample in samples {
            pending.append(sample.isFinite ? sample : 0)
            if pending.count == Self.size {
                result = analyze(pending, sampleRate: sampleRate)
                pending.removeAll(keepingCapacity: true)
            }
        }
        return result
    }
    private func analyze(_ samples: [Float], sampleRate: Double) -> [Float] {
        var real = zip(samples, window).map(*)
        var imaginary = [Float](repeating: 0, count: Self.size)
        var power = [Float](repeating: 0, count: Self.size)
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zip(fft, &split, 1, 11, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(Self.size))
            }
        }
        for band in 0..<11 {
            let lower = max(1, min(Self.size / 2 - 1, Int(Self.edges[band] * Double(Self.size) / sampleRate)))
            let upper = max(lower + 1, min(Self.size / 2, Int(Self.edges[band + 1] * Double(Self.size) / sampleRate)))
            let peak = power[lower..<upper].max() ?? 0
            let magnitude = sqrt(peak) * 4 / Float(Self.size)
            let db = 20 * log10(max(0.000001, magnitude))
            let target = max(0, min(1, (db + 65) / 55))
            // Fast attack follows transients; short release avoids a jittery display.
            smoothed[band] += (target - smoothed[band]) * (target > smoothed[band] ? 0.85 : 0.35)
            if smoothed[band] < 0.005 { smoothed[band] = 0 }
        }
        return smoothed
    }
}
