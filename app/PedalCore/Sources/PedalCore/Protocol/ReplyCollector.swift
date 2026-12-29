import Foundation

/// Accumulates the reply line(s) for one in-flight command into a `Reply`.
///
/// The protocol guarantees one reply per command and one command at a time, so this is
/// a tiny state machine: for `.single` expectations the first matching keyword (or
/// `ERR`) completes it; for `.multi` the item lines are collected until `END` (or `ERR`).
/// Any other line is reported as `.unexpected` so the session can log it — typically a
/// stale reply to a command that already timed out.
public struct ReplyCollector: Sendable {
    public let command: Command
    public private(set) var items: [ReplyLine] = []

    public enum Outcome: Equatable, Sendable {
        case needMore
        case complete(Reply)
        case unexpected(ReplyLine)
    }

    public init(command: Command) {
        self.command = command
    }

    public mutating func accept(_ line: ReplyLine) -> Outcome {
        if case .error(let code, let text) = line {
            return .complete(.error(code: code, text: text))
        }
        switch command.expectation {
        case .none:
            return .unexpected(line)

        case .single(let keywords):
            guard keywords.contains(line.keyword) else { return .unexpected(line) }
            return .complete(Self.reply(from: line))

        case .multi(let itemKeyword):
            if line.keyword == itemKeyword {
                items.append(line)
                return .needMore
            }
            if case .end = line {
                return .complete(Self.reply(fromItems: items, command: command))
            }
            return .unexpected(line)
        }
    }

    // MARK: Conversion

    static func reply(from line: ReplyLine) -> Reply {
        switch line {
        case .pong: return .pong
        case .version(let v): return .version(v)
        case .ok(let args): return .ok(args: args)
        case .currentEffect(let id, let name): return .currentEffect(id: id, name: name)
        case .maps(let m): return .maps(m)
        case .state(let s): return .state(s)
        case .knobs(let k): return .knobs(k)
        case .esp(let v, let r): return .esp(version: v, rssi: r)
        case .error(let c, let t): return .error(code: c, text: t)
        case .unknown(let k, let a): return .unknown(keyword: k, args: a)
        // These only make sense inside a multi-line reply; reaching here means the
        // expectation table and the parser disagree. Surface rather than crash.
        case .effectListItem(let e): return .unknown(keyword: "FXL", args: [String(e.id), e.name, String(e.paramCount)])
        case .paramItem(let p): return .unknown(keyword: "PRM", args: [String(p.index), p.name, p.unit])
        case .end: return .unknown(keyword: "END", args: [])
        }
    }

    static func reply(fromItems items: [ReplyLine], command: Command) -> Reply {
        switch command {
        case .effectList:
            return .effectList(items.compactMap { line in
                if case .effectListItem(let e) = line { return e }
                return nil
            })
        case .params:
            return .params(items.compactMap { line in
                if case .paramItem(let p) = line { return p }
                return nil
            })
        default:
            return .unknown(keyword: "END", args: [])
        }
    }
}
