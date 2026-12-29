import Foundation

/// Turns an arbitrary byte stream into protocol lines.
///
/// BLE notifications split lines wherever the MTU falls, and several short lines can
/// share one packet, so the receiver must buffer until `\n` (PROTOCOL.md "Transport").
/// This is a value type with no I/O so it is trivially testable; `PedalSession` owns one
/// per connection and resets it on reconnect.
public struct LineAssembler: Sendable {
    /// Guard against a stream that never sends `\n` (wrong baud rate on the UART side
    /// shows up exactly like that). When exceeded, the partial buffer is discarded and
    /// `overflowCount` incremented; parsing resumes at the next byte.
    public var maxBufferedBytes: Int

    /// Lines longer than the protocol maximum are *delivered anyway* (be liberal in
    /// what you accept — an ERR text that runs long should still reach the Console)
    /// but counted here so tests and the Console can flag them.
    public private(set) var overlongLineCount = 0
    public private(set) var overflowCount = 0
    /// Number of complete lines delivered so far (diagnostics only).
    public private(set) var lineCount = 0

    private var buffer: [UInt8] = []

    public init(maxBufferedBytes: Int = 512) {
        self.maxBufferedBytes = maxBufferedBytes
    }

    /// Bytes still waiting for a terminator (diagnostics / tests).
    public var pendingBytes: Int { buffer.count }

    /// Feed one packet. Returns every *complete* line it contained, in order, with the
    /// terminator and any trailing `\r` removed. Empty lines are dropped: `\r\n\n` and
    /// serial-terminal keepalives would otherwise produce `malformed` noise.
    public mutating func feed(_ data: Data) -> [String] {
        var lines: [String] = []
        for byte in data {
            if byte == 0x0A { // "\n"
                var slice = buffer[...]
                while let last = slice.last, last == 0x0D { slice = slice.dropLast() }
                // +1 accounts for the "\n" that the 64-byte limit includes.
                if slice.count + 1 > PedalProtocol.maxLineBytes { overlongLineCount += 1 }
                if !slice.isEmpty {
                    // Lossy decode on purpose: a stray high byte from a glitchy UART
                    // must not take down the whole line.
                    lines.append(String(decoding: slice, as: UTF8.self))
                    lineCount += 1
                }
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer.append(byte)
                if buffer.count > maxBufferedBytes {
                    buffer.removeAll(keepingCapacity: true)
                    overflowCount += 1
                }
            }
        }
        return lines
    }

    /// Convenience for tests and the mock: feed a string as UTF-8.
    public mutating func feed(_ text: String) -> [String] {
        feed(Data(text.utf8))
    }

    /// Drop any partial line, e.g. after a reconnect where the first notification may be
    /// the tail of an old line.
    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
    }
}
