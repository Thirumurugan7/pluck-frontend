import Foundation

/// Writes mono float samples as a 16-bit PCM WAV file.
///
/// Hand-rolled rather than routed through AVFoundation so that offline bounces
/// work identically on every platform the package builds for, including in
/// tests, with no audio session or hardware involved.
public enum WAVWriter {

    public static func data(from samples: [Float], sampleRate: Double) -> Data {
        let channels = 1
        let bitsPerSample = 16
        let byteRate = Int(sampleRate) * channels * bitsPerSample / 8
        let blockAlign = channels * bitsPerSample / 8
        let dataBytes = samples.count * bitsPerSample / 8

        var data = Data(capacity: 44 + dataBytes)

        func appendASCII(_ text: String) {
            data.append(contentsOf: Array(text.utf8))
        }
        func appendUInt32(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ value: UInt16) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendUInt32(UInt32(36 + dataBytes))
        appendASCII("WAVE")

        appendASCII("fmt ")
        appendUInt32(16)                      // PCM header size
        appendUInt16(1)                       // format: PCM
        appendUInt16(UInt16(channels))
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(byteRate))
        appendUInt16(UInt16(blockAlign))
        appendUInt16(UInt16(bitsPerSample))

        appendASCII("data")
        appendUInt32(UInt32(dataBytes))

        for sample in samples {
            // Clamp before scaling: a sample above full scale would otherwise
            // wrap to the opposite polarity and click audibly.
            let clamped = max(-1.0, min(1.0, sample))
            appendUInt16(UInt16(bitPattern: Int16(clamped * 32_767)))
        }

        return data
    }

    public static func write(
        _ samples: [Float],
        sampleRate: Double,
        to url: URL
    ) throws {
        try data(from: samples, sampleRate: sampleRate).write(to: url)
    }
}
