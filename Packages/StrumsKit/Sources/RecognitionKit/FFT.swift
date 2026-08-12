import Accelerate
import Foundation

/// Real-to-complex FFT over a fixed window size.
///
/// Wraps Accelerate rather than hand-rolling a transform: analysing a
/// three-minute song means several thousand windows, and a Swift radix-2 loop
/// turns that into tens of seconds of staring at a spinner.
///
/// Holds a C setup pointer, so it is a class with a deinit and is used from one
/// thread at a time.
final class FFTProcessor {
    private let setup: FFTSetup
    private let log2n: vDSP_Length
    let size: Int

    private var window: [Float]

    init?(size: Int) {
        guard size > 0, size & (size - 1) == 0 else { return nil }
        let log2n = vDSP_Length(log2(Double(size)).rounded())
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }

        self.setup = setup
        self.log2n = log2n
        self.size = size

        // Hann: the sidelobes of a rectangular window smear energy across
        // neighbouring semitones, which chroma cannot tell apart from a chord
        // tone actually being there.
        self.window = [Float](repeating: 0, count: size)
        vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_DENORM))
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// Magnitude spectrum of one window. Returns `size / 2` bins.
    func magnitudes(of samples: ArraySlice<Float>) -> [Float] {
        var windowed = [Float](repeating: 0, count: size)
        let count = min(size, samples.count)
        _ = windowed.withUnsafeMutableBufferPointer { destination in
            samples.prefix(count).enumerated().forEach { index, value in
                destination[index] = value
            }
        }
        vDSP_vmul(windowed, 1, window, 1, &windowed, 1, vDSP_Length(size))

        let half = size / 2
        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)

        real.withUnsafeMutableBufferPointer { realPointer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                var split = DSPSplitComplex(
                    realp: realPointer.baseAddress!,
                    imagp: imaginaryPointer.baseAddress!
                )
                windowed.withUnsafeBufferPointer { input in
                    input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(half))
            }
        }

        // vDSP's real FFT returns values scaled by two.
        var scale = Float(0.5)
        vDSP_vsmul(magnitudes, 1, &scale, &magnitudes, 1, vDSP_Length(half))
        return magnitudes
    }
}
