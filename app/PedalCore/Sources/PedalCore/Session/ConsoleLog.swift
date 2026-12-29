import Foundation

/// One line of the protocol console. `note` entries are the app talking to itself
/// (timeouts, malformed lines, state changes) and are visually distinct in the UI.
public struct ConsoleEntry: Identifiable, Hashable, Sendable {
    public enum Direction: String, Sendable {
        case tx = "→"
        case rx = "←"
        case note = "·"
    }

    public let id: Int
    public let time: Date
    public let direction: Direction
    public let text: String

    public init(id: Int, time: Date, direction: Direction, text: String) {
        self.id = id
        self.time = time
        self.direction = direction
        self.text = text
    }
}

/// Bounded log of everything on the wire. The Console screen is the debugging tool for
/// the whole project (firmware included), so it keeps raw text, not parsed messages.
public struct ConsoleLog: Sendable, Equatable {
    public private(set) var entries: [ConsoleEntry] = []
    public var limit: Int
    private var nextID = 0

    public init(limit: Int = 1000) {
        self.limit = limit
    }

    public mutating func append(_ direction: ConsoleEntry.Direction, _ text: String, at time: Date = Date()) {
        entries.append(ConsoleEntry(id: nextID, time: time, direction: direction, text: text))
        nextID += 1
        // Trim in batches: knob events arrive 20/s and removeFirst on every append is
        // quadratic.
        if entries.count > limit + 100 {
            entries.removeFirst(entries.count - limit)
        }
    }

    public mutating func clear() {
        entries.removeAll()
    }

    /// Plain-text transcript for the copy button / bug reports.
    public var transcript: String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullTime, .withFractionalSeconds]
        return entries.map { e in
            "\(f.string(from: e.time)) \(e.direction.rawValue) \(e.text)"
        }.joined(separator: "\n")
    }
}
