import Foundation

/// Minimal RIFF/WAVE reader for the bundled demo clip (and anything similar the user
/// might drop in): PCM 8/16/24/32-bit and IEEE float 32/64, any channel count (mixed to
/// mono), WAVE_FORMAT_EXTENSIBLE accepted. No dependency on AVFoundation so the decoder
/// (and the audition state machine) are testable anywhere.
public struct WAVFile: Equatable, Sendable {
    public let sampleRate: Double
    public let channels: Int
    /// Mono mix, -1…1.
    public let samples: [Float]

    public var duration: TimeInterval { Double(samples.count) / sampleRate }

    public enum DecodeError: Error, Equatable, LocalizedError {
        case notRIFF, noFormat, noData, unsupportedFormat(String)
        public var errorDescription: String? {
            switch self {
            case .notRIFF: return "Not a WAV file."
            case .noFormat: return "WAV file has no fmt chunk."
            case .noData: return "WAV file has no data chunk."
            case .unsupportedFormat(let what): return "Unsupported WAV format: \(what)."
            }
        }
    }

    public init(sampleRate: Double, channels: Int, samples: [Float]) {
        self.sampleRate = sampleRate
        self.channels = channels
        self.samples = samples
    }

    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard bytes.count >= 12, bytes[0..<4].elementsEqual([0x52, 0x49, 0x46, 0x46]), bytes[8..<12].elementsEqual([0x57, 0x41, 0x56, 0x45]) else {
            throw DecodeError.notRIFF
        }
        var offset = 12
        var format: (tag: Int, channels: Int, rate: Int, bits: Int)?
        var dataRange: Range<Int>?
        while offset + 8 <= bytes.count {
            let id = String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
            let size = u32(offset + 4)
            let body = offset + 8
            let end = min(body + size, bytes.count)
            if id == "fmt " && end - body >= 16 {
                var tag = u16(body)
                let channels = u16(body + 2)
                let rate = u32(body + 4)
                let bits = u16(body + 14)
                if tag == 0xFFFE, end - body >= 26 {      // EXTENSIBLE: real tag in the sub-format GUID
                    tag = u16(body + 24)
                }
                format = (tag, channels, rate, bits)
            } else if id == "data" {
                dataRange = body..<end
            }
            offset = body + size + (size & 1)
        }
        guard let f = format else { throw DecodeError.noFormat }
        guard let range = dataRange else { throw DecodeError.noData }
        guard f.channels >= 1, f.rate > 0 else { throw DecodeError.unsupportedFormat("\(f.channels) ch @ \(f.rate) Hz") }
        let bytesPerSample = f.bits / 8
        guard bytesPerSample > 0 else { throw DecodeError.unsupportedFormat("\(f.bits)-bit") }
        let frameBytes = bytesPerSample * f.channels
        let frames = (range.count) / frameBytes
        var mono = [Float](repeating: 0, count: frames)
        let scale = 1 / Float(f.channels)

        func sample(at o: Int) throws -> Float {
            switch (f.tag, f.bits) {
            case (1, 8):
                return (Float(bytes[o]) - 128) / 128
            case (1, 16):
                return Float(Int16(bitPattern: UInt16(u16(o)))) / 32768
            case (1, 24):
                let raw = Int32(bytes[o]) | Int32(bytes[o + 1]) << 8 | Int32(bytes[o + 2]) << 16
                let signed = raw >= 1 << 23 ? raw - (1 << 24) : raw
                return Float(signed) / 8_388_608
            case (1, 32):
                return Float(Int32(bitPattern: UInt32(u32(o)))) / 2_147_483_648
            case (3, 32):
                return Float(bitPattern: UInt32(u32(o)))
            case (3, 64):
                let lo = UInt64(UInt32(u32(o))), hi = UInt64(UInt32(u32(o + 4)))
                return Float(Double(bitPattern: lo | hi << 32))
            default:
                throw DecodeError.unsupportedFormat("tag \(f.tag), \(f.bits)-bit")
            }
        }

        for i in 0..<frames {
            var acc: Float = 0
            let base = range.lowerBound + i * frameBytes
            for c in 0..<f.channels {
                acc += try sample(at: base + c * bytesPerSample)
            }
            mono[i] = acc * scale
        }
        self.init(sampleRate: Double(f.rate), channels: f.channels, samples: mono)
    }

    /// Linear-interpolation resample to another rate (good enough for a demo clip; the
    /// engine itself runs at whatever the audio hardware does).
    public func resampled(to rate: Double) -> WAVFile {
        guard abs(rate - sampleRate) > 0.5, !samples.isEmpty else { return self }
        let ratio = sampleRate / rate
        let n = Int(Double(samples.count) / ratio)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let pos = Double(i) * ratio
            let j = Int(pos)
            let frac = Float(pos - Double(j))
            let a = samples[min(j, samples.count - 1)]
            let b = samples[min(j + 1, samples.count - 1)]
            out[i] = a + (b - a) * frac
        }
        return WAVFile(sampleRate: rate, channels: channels, samples: out)
    }

    /// The firmware's demo clip shipped with the package (48 kHz mono, 6 s).
    public static func bundledDryClip() throws -> WAVFile {
        guard let url = Bundle.module.url(forResource: "dry", withExtension: "wav") else {
            throw DecodeError.noData
        }
        return try WAVFile(contentsOf: url)
    }
}
