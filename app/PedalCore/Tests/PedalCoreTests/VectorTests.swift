import Foundation
import XCTest
@testable import PedalCore

/// Conformance against the firmware's `protocol/vectors.json` (schema "protocol v1 revised").
/// The live file in the repository is used when it can be found next to this source;
/// otherwise the copy bundled in the test resources (`make sync-protocol` refreshes it).
///
/// Mirrors `tools/refcodec.py --check`, which runs the same checks in Python.
final class VectorTests: XCTestCase {

    // MARK: - Schema

    struct Vectors: Decodable {
        struct FactoryState: Decodable {
            let fxA: Int
            let fxB: Int
            let onA: Int
            let onB: Int
            let byp: Int
            let swmode: String
            let tempo_ms: Int
            let knobs: [Int]
            let exp: Int
            let map: [String]
        }
        struct UploadExample: Decodable {
            let id: Int
            let name: String
            let json_compact: String
            let bytes: Int
            let crc32: String
            let chunks: [String]
            let lines: [String]
        }
        struct Request: Decodable {
            let name: String
            let setup: [String]?
            let `in`: String
            let out: String
            let events: [String]?
            let knobs: [Int]?
            let exp: Int?
        }
        struct EventVector: Decodable {
            struct Fields: Decodable {
                let type: String
                let slot: Int?
                let param: Int?
                let knob: Int?
            }
            let line: String
            let fields: Fields
        }
        struct Framing: Decodable {
            let name: String
            let chunks: [String]
            let out: String
        }
        struct Bridge: Decodable {
            let name: String
            let dir: String
            let `in`: String?
            let in_chunks: [String]?
            let rssi: Int?
            let connected: Bool?
            let mtu: Int?
            let uart_out: String
            let ble_out: String
            let ble_packets: [String]?
        }
        let versions: [String: String]
        let knob_count: Int
        let factory_state: FactoryState
        let upload_example: UploadExample
        let requests: [Request]
        let events: [EventVector]
        let framing: [Framing]
        let bridge: [Bridge]
    }

    static func locate(_ name: String, in bundleSubdir: String? = nil) -> URL? {
        // …/bt-pedal/app/PedalCore/Tests/PedalCoreTests/VectorTests.swift → …/bt-pedal/protocol/<name>
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        url.appendPathComponent("protocol/\(name)")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let file = URL(fileURLWithPath: name)
        return Bundle.module.url(forResource: file.deletingPathExtension().lastPathComponent, withExtension: file.pathExtension)
    }

    static func loadVectors() throws -> (Vectors, String) {
        guard let url = locate("vectors.json") else {
            throw XCTSkip("vectors.json not found in protocol/ or the test bundle")
        }
        let v = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        return (v, url.path)
    }

    static func loadCatalogue() throws -> PrimitiveCatalogue {
        if let url = locate("primitives.json") {
            return try JSONDecoder().decode(PrimitiveCatalogue.self, from: Data(contentsOf: url))
        }
        return .bundled
    }

    // MARK: - Helpers

    private func freshPedal(_ v: Vectors, catalogue: PrimitiveCatalogue) -> MockPedal {
        Self.factoryPedal(v, catalogue: catalogue)
    }

    /// A pedal in the vectors' factory state (shared with the TCP transport tests).
    static func factoryPedal(_ v: Vectors, catalogue: PrimitiveCatalogue) -> MockPedal {
        var state = MockPedal.State()
        let f = v.factory_state
        state.slots = [SlotState(effectID: f.fxA, isOn: f.onA != 0), SlotState(effectID: f.fxB, isOn: f.onB != 0)]
        state.bypass = f.byp != 0
        state.switchMode = FootswitchMode(rawValue: f.swmode) ?? .bypassTap
        state.tempoMS = f.tempo_ms
        state.knobs = f.knobs
        state.expression = f.exp
        state.map = f.map.map { KnobMapping.parse(Substring($0)) ?? nil }
        return MockPedal(state: state, seed3Version: v.versions["seed3"] ?? V1Effects.seed3Version, catalogue: catalogue)
    }

    private func runSetup(_ setup: [String], on pedal: inout MockPedal, vectors v: Vectors) {
        for s in setup {
            if s.hasPrefix("@upload ") {
                let id = Int(s.dropFirst("@upload ".count)) ?? 100
                let data = Data(v.upload_example.json_compact.utf8)
                _ = pedal.handle(line: "UPLOAD \(id) \(v.upload_example.name) \(data.count)")
                for chunk in PedalSession.base64Chunks(data) { _ = pedal.handle(line: "DATA \(chunk)") }
                _ = pedal.handle(line: "COMMIT \(CRC32.hex(CRC32.checksum(data)))")
            } else {
                _ = pedal.handle(line: s)
            }
        }
    }

    private func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    // MARK: - Tests

    func testFactoryAssumptions() throws {
        let (v, path) = try Self.loadVectors()
        print("vectors: \(path)")
        XCTAssertEqual(v.knob_count, PedalProtocol.defaultKnobCount)
        XCTAssertEqual(v.factory_state.map.count, 4)
        XCTAssertEqual(MockPedal.State().slots.map(\.effectID), [v.factory_state.fxA, v.factory_state.fxB])
        XCTAssertEqual(MockPedal.State().slots.map(\.isOn), [v.factory_state.onA != 0, v.factory_state.onB != 0])
        XCTAssertEqual(MockPedal.State().knobs, v.factory_state.knobs)
        XCTAssertEqual(V1Effects.seed3Version, v.versions["seed3"])
        XCTAssertEqual(V1Effects.esp32Version, v.versions["esp32"])
    }

    /// Every request: fresh factory pedal, setup lines, then the command; the simulated
    /// Seed3 must answer with exactly the vector's reply + events, and every line it
    /// produces must parse and fit the frame.
    func testRequests() throws {
        let (v, _) = try Self.loadVectors()
        let catalogue = try Self.loadCatalogue()
        for r in v.requests {
            var pedal = freshPedal(v, catalogue: catalogue)
            runSetup(r.setup ?? [], on: &pedal, vectors: v)
            if let knobs = r.knobs { pedal.state.knobs = knobs }
            if let exp = r.exp {
                // 'exp' in a vector = an expression pedal plugged in at that value (v1.1).
                pedal.state.expression = exp
                pedal.state.expressionPlugged = true
            }
            let got = pedal.handle(line: r.in)
            let expected = lines(r.out) + (r.events ?? []).map { String($0.dropLast()) }
            XCTAssertEqual(got, expected, "request '\(r.name)'")
            for line in got {
                XCTAssertLessThanOrEqual(line.utf8.count + 1, PedalProtocol.maxLineBytes, "request '\(r.name)': \(line)")
                if case .malformed(_, let reason) = LineParser.parse(line) {
                    XCTFail("request '\(r.name)': app parser rejects \(line.debugDescription): \(reason)")
                }
            }
            // The reply collector must assemble exactly one Reply from the reply part.
            let command = Command(parsing: r.in)
            if case .none = command.expectation { continue }
            var collector = ReplyCollector(command: command)
            var completed: Reply?
            for raw in lines(r.out) {
                guard case .reply(let line) = LineParser.parse(raw) else { continue }
                switch collector.accept(line) {
                case .needMore: break
                case .complete(let reply): completed = reply
                case .unexpected: XCTFail("request '\(r.name)': unexpected reply line \(raw.debugDescription)")
                }
            }
            XCTAssertNotNil(completed, "request '\(r.name)': reply never completed")
            for raw in r.events ?? [] {
                guard case .event = LineParser.parse(raw) else {
                    return XCTFail("request '\(r.name)': event line is not an event: \(raw.debugDescription)")
                }
            }
        }
    }

    func testEvents() throws {
        let (v, _) = try Self.loadVectors()
        for e in v.events {
            let message = LineParser.parse(e.line)
            guard case .event(let event) = message else { return XCTFail("\(e.line.debugDescription) → \(message)") }
            switch (e.fields.type, event) {
            case ("FX", .effectChanged(let slot, _)): XCTAssertEqual(slot.rawValue, e.fields.slot)
            case ("ON", .slotOn(let slot, _)): XCTAssertEqual(slot.rawValue, e.fields.slot)
            case ("BYP", .bypass): break
            case ("SWMODE", .switchModeChanged): break
            case ("MAP", .mapChanged(let knob, let mapping)):
                XCTAssertEqual(knob, e.fields.knob)
                XCTAssertEqual(mapping?.slot.rawValue, e.fields.slot)
                XCTAssertEqual(mapping?.paramIndex, e.fields.param)
            case ("TAP", .tap): break
            case ("KNOB", .knob(let knob, _)): XCTAssertEqual(knob, e.fields.knob)
            case ("LINK", .link): break
            case ("EXP", .expressionPlugged): break
            default: XCTFail("\(e.line.debugDescription): parsed as \(event), vectors say \(e.fields.type)")
            }
        }
    }

    /// Framing (Seed3 side): the mock's assembler + the 64-byte rejection.
    func testFraming() throws {
        let (v, _) = try Self.loadVectors()
        let catalogue = try Self.loadCatalogue()
        for f in v.framing {
            var pedal = freshPedal(v, catalogue: catalogue)
            var got: [String] = []
            for chunk in f.chunks { got += pedal.feed(Data(chunk.utf8)) }
            XCTAssertEqual(got.map { $0 + "\n" }.joined(), f.out, "framing '\(f.name)'")
        }
        // The app's own assembler must deliver the same lines (it never drops long ones).
        var a = LineAssembler()
        XCTAssertEqual(a.feed("PI") + a.feed("NG\r\n"), ["PING"])
    }

    func testBridge() throws {
        let (v, _) = try Self.loadVectors()
        for b in v.bridge {
            var bridge = MockBridge(esp32Version: v.versions["esp32"] ?? "0.1.0", rssi: b.rssi ?? -61,
                                    connected: b.connected ?? true, mtu: b.mtu ?? 23)
            switch b.dir {
            case "ble->uart", "ble->ble":
                var toUART: [String] = []
                var toBLE: [String] = []
                for chunk in b.in_chunks ?? [b.in ?? ""] {
                    let r = bridge.fromBLE(Data(chunk.utf8))
                    toUART += r.toUART
                    toBLE += r.toBLE
                }
                XCTAssertEqual(toUART.map { $0 + "\n" }.joined(), b.uart_out, "bridge '\(b.name)' uart")
                XCTAssertEqual(toBLE.map { $0 + "\n" }.joined(), b.ble_out, "bridge '\(b.name)' ble")
            case "uart->ble":
                let out = bridge.fromUART(String((b.in ?? "").dropLast()))
                let text = out.map { $0 + "\n" }.joined()
                XCTAssertEqual(text, b.ble_out, "bridge '\(b.name)'")
                if let packets = b.ble_packets {
                    XCTAssertEqual(bridge.packets(for: text).map { String(decoding: $0, as: UTF8.self) }, packets, "bridge '\(b.name)' packets")
                }
            case "link":
                XCTAssertEqual(b.uart_out, "EV LINK \((b.connected ?? false) ? 1 : 0)\n")
            default:
                XCTFail("unknown bridge dir \(b.dir)")
            }
        }
    }

    /// The upload example pins down CRC-32, chunking, our decoder and the validator's cost.
    func testUploadExample() throws {
        let (v, _) = try Self.loadVectors()
        let catalogue = try Self.loadCatalogue()
        let ex = v.upload_example
        let data = Data(ex.json_compact.utf8)
        XCTAssertEqual(data.count, ex.bytes)
        XCTAssertEqual(CRC32.hex(CRC32.checksum(data)), ex.crc32)
        XCTAssertEqual(PedalSession.base64Chunks(data), ex.chunks)
        XCTAssertEqual(ex.lines.first, "UPLOAD \(ex.id) \(ex.name) \(ex.bytes)")
        XCTAssertEqual(ex.lines.last, "COMMIT \(ex.crc32)")
        let graph = try EffectGraph.decode(data)
        XCTAssertEqual(graph.name, ex.name)
        XCTAssertEqual(graph, GraphExamples.wobbleVerb, "GraphExamples.wobbleVerb must match protocol/examples/wobbleverb.json")
        let report = GraphValidator.validate(graph, catalogue: catalogue, jsonBytes: data.count)
        XCTAssertTrue(report.isValid, "\(report.errors.map(\.message))")
        XCTAssertTrue(report.warnings.isEmpty, "\(report.warnings.map(\.message))")
        let commit = v.requests.first(where: { $0.in.hasPrefix("COMMIT") && $0.out.hasPrefix("OK COMMIT") })
        XCTAssertEqual(commit?.out, "OK COMMIT \(ex.id) \(report.cost)\n")
        // Our own wire form differs from the example in key order (sorted) and drops the
        // phone-side metadata (title/notes/created); it must decode to the same audio graph
        // and re-encode byte-for-byte.
        let ours = try graph.wireData()
        let back = try EffectGraph.decode(ours)
        XCTAssertEqual(back.nodes, graph.nodes)
        XCTAssertEqual(back.connections, graph.connections)
        XCTAssertEqual(back.params, graph.params)
        XCTAssertEqual(back.tempo, graph.tempo)
        XCTAssertEqual(try back.wireData(), ours)
        XCTAssertLessThanOrEqual(ours.count, catalogue.limits.maxJSONBytes)
        // The example file on disk, if reachable, is the same graph.
        if let url = Self.locate("examples/wobbleverb.json") ?? Bundle.module.url(forResource: "wobbleverb", withExtension: "json") {
            XCTAssertEqual(try EffectGraph.decode(Data(contentsOf: url)), graph)
        }
    }

    /// The bundled catalogue must be the firmware's file, and PRIMS must round-trip.
    func testCatalogueRoundTrip() throws {
        let official = try Self.loadCatalogue()
        XCTAssertEqual(PrimitiveCatalogue.bundled.primitives, official.primitives)
        XCTAssertEqual(PrimitiveCatalogue.bundled.budget, official.budget)
        XCTAssertEqual(PrimitiveCatalogue.compiledIn.primitives, official.primitives, "compiledIn copy is stale")
        XCTAssertFalse(official.types.contains("pitch"), "pitch is deferred and must not be advertised")
        // PRIMS lines → parser → collector → identical catalogue (minus builtin effects).
        var collector = ReplyCollector(command: .primitives)
        var completed: Reply?
        for raw in official.wireLines() {
            XCTAssertLessThanOrEqual(raw.utf8.count + 1, PedalProtocol.maxLineBytes, raw)
            guard case .reply(let line) = LineParser.parse(raw) else { return XCTFail("unparseable \(raw)") }
            if case .complete(let r) = collector.accept(line) { completed = r }
        }
        guard case .primitives(let parsed)? = completed else { return XCTFail("PRIMS did not complete") }
        XCTAssertEqual(parsed.primitives, official.primitives)
        XCTAssertEqual(parsed.budget, official.budget)
        // The PRIMS vector text must equal our wire lines exactly.
        let (v, _) = try Self.loadVectors()
        if let prims = v.requests.first(where: { $0.in == "PRIMS\n" }) {
            XCTAssertEqual(official.wireLines().map { $0 + "\n" }.joined(), prims.out)
        }
        // Built-in effect table matches the firmware's.
        for b in official.builtinEffects {
            guard let ours = V1Effects.effect(id: b.id) else { return XCTFail("missing built-in \(b.name)") }
            XCTAssertEqual(ours.name, b.name)
            XCTAssertEqual(ours.usesTempo, b.usesTempo)
            XCTAssertEqual(ours.params.map(\.name), b.params.map(\.name), b.name)
            XCTAssertEqual(ours.params.map(\.unit), b.params.map(\.unit), b.name)
            XCTAssertEqual(ours.params.map { $0.min ?? -1 }, b.params.map(\.min), b.name)
            XCTAssertEqual(ours.params.map { $0.max ?? -1 }, b.params.map(\.max), b.name)
            XCTAssertEqual(ours.params.map { $0.values ?? [] }, b.params.map { $0.values ?? [] }, b.name)
        }
    }

    /// Replaying the vectors' state-changing requests through `PedalModel` must leave it
    /// in the same state as the simulated pedal.
    func testModelReplay() throws {
        let (v, _) = try Self.loadVectors()
        let catalogue = try Self.loadCatalogue()
        var pedal = freshPedal(v, catalogue: catalogue)
        var model = PedalModel()
        let script = ["FXLIST", "VER?", "STATE?", "KNOBS?", "PARAMS 1", "FX 1 3", "PARAMS 3", "MAP 2 0 3", "MAP 3 -",
                      "ON 1 0", "BYP 1", "SWMODE AB", "SWMODE BYPASS_TAP", "TEMPO 500", "FX 0 2", "PARAMS 2", "PRIMS",
                      "MAP?", "FX?", "SWMODE?",
                      // v1.1: plug an expression pedal in, map it, move it, read everything back
                      "@plug 350", "MAP 5 1 2", "@exp 640", "EXP?", "KNOBS?", "STATE?", "MAP?"]
        for text in script {
            if text.hasPrefix("@plug ") {
                for raw in pedal.plugExpression(true, value: Int(text.dropFirst(6))) {
                    if case .event(let e) = LineParser.parse(raw) { model.apply(e) }
                }
                continue
            }
            if text.hasPrefix("@exp ") {
                for raw in pedal.turnKnob(PedalProtocol.expressionKnob, to: Int(text.dropFirst(5)) ?? 0) {
                    if case .event(let e) = LineParser.parse(raw) { model.apply(e) }
                }
                continue
            }
            let command = Command(parsing: text)
            var collector = ReplyCollector(command: command)
            for raw in pedal.handle(line: text) {
                switch LineParser.parse(raw) {
                case .event(let e): model.apply(e)
                case .reply(let line):
                    if case .complete(let reply) = collector.accept(line) { model.apply(reply, for: command) }
                case .malformed(_, let reason): XCTFail("\(raw): \(reason)")
                }
            }
        }
        XCTAssertEqual(model.slots, pedal.state.slots)
        XCTAssertEqual(model.knobMap, pedal.state.map)
        XCTAssertEqual(model.knobCount, 4)
        XCTAssertEqual(model.knobValues, pedal.state.knobs)
        XCTAssertEqual(model.expression, pedal.state.expression)
        XCTAssertEqual(model.expression, 640)
        XCTAssertTrue(model.expressionPlugged)
        XCTAssertEqual(model.expressionMap, KnobMapping(slot: .b, paramIndex: 2))
        XCTAssertEqual(model.expressionKnob.label, "B Mix")
        XCTAssertEqual(model.knobsWithExpression.count, 5)
        XCTAssertEqual(model.bypass, pedal.state.bypass)
        XCTAssertEqual(model.switchMode, pedal.state.switchMode)
        XCTAssertEqual(model.tempoMS, pedal.state.tempoMS)
        XCTAssertEqual(model.effects.map(\.id), Array(0...9))
        XCTAssertEqual(model.seed3Version?.raw, pedal.seed3Version)
        XCTAssertEqual(model.isProtocolCompatible, true)
        XCTAssertEqual(model.effectName(in: .a), "Tremolo")
        XCTAssertEqual(model.effectName(in: .b), "Reverb")
        XCTAssertEqual(model.knobs.map(\.label), ["A Rate", "A Depth", "A Shape", "B Size"])
        XCTAssertEqual(model.paramsByEffect[2]?[2].values, ["Sine", "Tri", "Square"])
        XCTAssertEqual(model.paramsByEffect[1]?[0].rangeText, "20–2000 ms")
        XCTAssertEqual(model.primitives?.primitives, catalogue.primitives)
    }
}
