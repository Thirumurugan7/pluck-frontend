import Foundation
import Testing
@testable import AudioEngineKit

@Suite("WAV output")
struct WAVWriterTests {
    private func uint32(_ data: Data, at offset: Int) -> UInt32 {
        data[offset..<(offset + 4)].reduce(UInt32(0)) { result, byte in
            (result >> 8) | (UInt32(byte) << 24)
        }
    }

    private func ascii(_ data: Data, at offset: Int, length: Int) -> String {
        String(decoding: data[offset..<(offset + length)], as: UTF8.self)
    }

    @Test("The header identifies a PCM WAVE file")
    func header() {
        let data = WAVWriter.data(from: [0, 0.5, -0.5, 0], sampleRate: 44_100)
        #expect(ascii(data, at: 0, length: 4) == "RIFF")
        #expect(ascii(data, at: 8, length: 4) == "WAVE")
        #expect(ascii(data, at: 12, length: 4) == "fmt ")
        #expect(ascii(data, at: 36, length: 4) == "data")
    }

    @Test("Sizes account for a 44-byte header and 16-bit samples")
    func sizes() {
        let samples = [Float](repeating: 0, count: 100)
        let data = WAVWriter.data(from: samples, sampleRate: 44_100)

        #expect(data.count == 44 + 200)
        #expect(uint32(data, at: 4) == UInt32(36 + 200), "RIFF chunk size")
        #expect(uint32(data, at: 40) == 200, "data chunk size")
        #expect(uint32(data, at: 24) == 44_100, "sample rate")
    }

    @Test("Samples beyond full scale clamp rather than wrapping polarity")
    func clamping() {
        // An unclamped +1.5 would wrap to a large negative value and click.
        let data = WAVWriter.data(from: [1.5, -1.5], sampleRate: 44_100)
        let first = Int16(littleEndian: data[44..<46].withUnsafeBytes { $0.loadUnaligned(as: Int16.self) })
        let second = Int16(littleEndian: data[46..<48].withUnsafeBytes { $0.loadUnaligned(as: Int16.self) })

        #expect(first == 32_767)
        #expect(second == -32_767)
    }

    @Test("A rendered file lands on disk and reads back at the expected size")
    func roundTripToDisk() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wav-test-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        try WAVWriter.write([Float](repeating: 0.1, count: 1_000), sampleRate: 44_100, to: url)
        let written = try Data(contentsOf: url)
        #expect(written.count == 44 + 2_000)
    }
}
