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

        case .multi(let itemKeywords):
            if itemKeywords.contains(line.keyword) {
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
        case .currentEffects(let a, let b): return .currentEffects(a: a, b: b)
        case .maps(let m): return .maps(m)
        case .state(let s): return .state(s)
        case .knobs(let k): return .knobs(k)
        case .switchMode(let m): return .switchMode(m)
        case .esp(let v, let r): return .esp(version: v, rssi: r)
        case .expression(let p, let v, let m): return .expression(plugged: p, value: v, mapping: m)
        case .graphInfo(let g): return .graphInfo(g)
        case .error(let c, let t): return .error(code: c, text: t)
        case .unknown(let k, let a): return .unknown(keyword: k, args: a)
        // These only make sense inside a multi-line reply; reaching here means the
        // expectation table and the parser disagree. Surface rather than crash.
        case .effectListItem, .paramItem, .paramValue, .prim, .port, .primParam, .primEnum, .budget, .end:
            return .unknown(keyword: line.keyword, args: [])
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
            // PRM rows in order; PRV rows attach labels to the parameter they name.
            var params: [ParamInfo] = []
            for line in items {
                switch line {
                case .paramItem(let p):
                    params.append(p)
                case .paramValue(let idx, let value, let label):
                    if let i = params.firstIndex(where: { $0.index == idx }) {
                        var values = params[i].values ?? []
                        while values.count <= value { values.append("") }
                        values[value] = label
                        params[i].values = values
                    }
                default:
                    break
                }
            }
            return .params(params)

        case .primitives:
            var prims: [PrimitiveSpec] = []
            var budget = 0
            func index(of type: String) -> Int? { prims.firstIndex(where: { $0.type == type }) }
            for line in items {
                switch line {
                case .prim(let type, let cost, _, _):
                    if index(of: type) == nil { prims.append(PrimitiveSpec(type: type, cost: cost, ports: [], params: [])) }
                case .port(let type, let port):
                    if let i = index(of: type) { prims[i].ports.append(port) }
                case .primParam(let type, let param):
                    if let i = index(of: type) { prims[i].params.append(param) }
                case .primEnum(let type, let name, let values):
                    if let i = index(of: type), let j = prims[i].params.firstIndex(where: { $0.name == name }) {
                        let p = prims[i].params[j]
                        prims[i].params[j] = PrimParamSpec(name: p.name, unit: p.unit, min: p.min, max: p.max,
                                                           defaultValue: p.defaultValue, values: values)
                    }
                case .budget(let b):
                    budget = b
                default:
                    break
                }
            }
            return .primitives(PrimitiveCatalogue(budget: budget, primitives: prims))

        default:
            return .unknown(keyword: "END", args: [])
        }
    }
}
