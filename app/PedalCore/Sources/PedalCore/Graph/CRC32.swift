import Foundation

/// CRC-32 (IEEE 802.3, reflected, poly 0xEDB88320) — the same checksum zlib's `crc32()`
/// produces, so the firmware can verify uploads with its standard library.
public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private static func compute<S: Sequence>(_ bytes: S) -> UInt32 where S.Element == UInt8 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            crc = table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    public static func checksum(_ data: Data) -> UInt32 {
        compute(data)
    }

    public static func checksum(_ bytes: [UInt8]) -> UInt32 {
        compute(bytes)
    }

    public static func checksum(_ text: String) -> UInt32 {
        compute(text.utf8)
    }

    /// Eight lowercase hex digits, the form the app sends in `COMMIT`.
    public static func hex(_ value: UInt32) -> String {
        String(format: "%08x", value)
    }
}
