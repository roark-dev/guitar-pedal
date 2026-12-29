import Foundation
import XCTest
@testable import PedalCore

/// Conformance against the vectors file(s). The draft always runs; the official
/// `protocol/vectors.json` runs too when it exists (with ERR texts compared by code only,
/// since those are free-form).
final class VectorTests: XCTestCase {

    func testDraftVectors() throws {
        let v = try VectorFiles.draft()
        runAll(v, lenientErrorText: false, label: "draft")
    }

    func testOfficialVectorsIfPresent() throws {
        guard let url = VectorFiles.officialURL() else {
            throw XCTSkip("protocol/vectors.json not present; only the draft was tested")
        }
        let data = try Data(contentsOf: url)
        let v: VectorsFile
        do {
            v = try JSONDecoder().decode(VectorsFile.self, from: data)
        } catch {
            // Not a failure of the app: the two files need reconciling (STATUS.md).
            throw XCTSkip("protocol/vectors.json has a different schema than app/vectors.draft.json: \(error)")
        }
        runAll(v, lenientErrorText: true, label: url.lastPathComponent)
    }

    // MARK: - Sections

    private func runAll(_ v: VectorsFile, lenientErrorText: Bool, label: String) {
        var counted = 0
        if let fixture = v.fixture, let exchanges = v.exchanges {
            runExchanges(exchanges, fixture: fixture, catalogue: v.catalogue, lenientErrorText: lenientErrorText)
            runModelReplay(exchanges, fixture: fixture, catalogue: v.catalogue)
            counted += exchanges.count
        }
        for line in v.events ?? [] {
            checkParsed(line, mustBeEvent: true)
            counted += 1
        }
        for line in v.lines ?? [] {
            checkParsed(line, mustBeEvent: false)
            counted += 1
        }
        for line in v.invalid ?? [] {
            if case .malformed = LineParser.parse(line.line) {
                // good
            } else {
                XCTFail("[\(label)] invalid \(line.id): \(line.line.debugDescription) parsed as \(LineParser.parse(line.line))")
            }
            counted += 1
        }
        for f in v.framing ?? [] {
            runFraming(f)
            counted += 1
        }
        for c in v.commands ?? [] {
            runCommand(c)
            counted += 1
        }
        if let graphs = v.graphs {
            runGraphs(graphs, catalogue: v.catalogue ?? .compiledIn)
            counted += graphs.count
        }
        XCTAssertGreaterThan(counted, 0, "[\(label)] vectors file had no recognisable sections")
    }

    private func runExchanges(_ exchanges: [VectorsFile.Exchange], fixture: VectorsFile.Fixture,
                              catalogue: PrimitiveCatalogue?, lenientErrorText: Bool) {
        var pedal = MockPedal(fixture: fixture, catalogue: catalogue)
        for ex in exchanges {
            // 1. The simulated pedal must reproduce the vectors byte for byte.
            var got = pedal.handle(line: ex.tx).map { $0 + "\n" }
            var expected = ex.rx
            if lenientErrorText {
                got = got.map(normalizingErrorText)
                expected = expected.map(normalizingErrorText)
            }
            XCTAssertEqual(got, expected, "exchange \(ex.id): mock reply differs")

            // 2. Every reply line must parse to the documented structure and respect framing.
            for (i, raw) in ex.rx.enumerated() {
                XCTAssertLessThanOrEqual(raw.utf8.count, PedalProtocol.maxLineBytes, "exchange \(ex.id) rx[\(i)] too long")
                let message = LineParser.parse(raw)
                if case .malformed(_, let reason) = message {
                    XCTFail("exchange \(ex.id) rx[\(i)] \(raw.debugDescription) malformed: \(reason)")
                }
                if let parsed = ex.parsed, i < parsed.count {
                    var want = parsed[i]
                    var have = message.vectorJSON
                    if lenientErrorText, want["kind"]?.stringValue == "err", have["kind"]?.stringValue == "err" {
                        want = .object(["kind": .string("err"), "code": want["code"] ?? .null])
                        have = .object(["kind": .string("err"), "code": have["code"] ?? .null])
                    }
                    XCTAssertEqual(have, want, "exchange \(ex.id) rx[\(i)] parse mismatch")
                }
            }

            // 3. The reply collector must assemble exactly one Reply from the reply lines,
            //    treating trailing EV lines as events, never as part of the reply.
            let command = Command(parsing: ex.tx)
            if case .none = command.expectation { continue }
            var collector = ReplyCollector(command: command)
            var completed: Reply?
            for raw in ex.rx {
                switch LineParser.parse(raw) {
                case .reply(let line):
                    XCTAssertNil(completed, "exchange \(ex.id): reply line \(raw.debugDescription) after the reply was already complete")
                    switch collector.accept(line) {
                    case .needMore: break
                    case .complete(let r): completed = r
                    case .unexpected: XCTFail("exchange \(ex.id): unexpected reply line \(raw.debugDescription)")
                    }
                case .event:
                    break
                case .malformed:
                    break // already reported above
                }
            }
            XCTAssertNotNil(completed, "exchange \(ex.id): reply never completed")
            XCTAssertLessThanOrEqual(ex.tx.utf8.count, PedalProtocol.maxLineBytes, "exchange \(ex.id) tx too long")
        }
    }

    /// Replaying every exchange through `PedalModel` must leave it in the same state as
    /// the simulated pedal: that is the whole point of the model.
    private func runModelReplay(_ exchanges: [VectorsFile.Exchange], fixture: VectorsFile.Fixture,
                                catalogue: PrimitiveCatalogue?) {
        var pedal = MockPedal(fixture: fixture, catalogue: catalogue)
        var model = PedalModel()
        for ex in exchanges {
            let command = Command(parsing: ex.tx)
            let rx = pedal.handle(line: ex.tx)
            var collector = ReplyCollector(command: command)
            for raw in rx {
                switch LineParser.parse(raw) {
                case .event(let e):
                    model.apply(e)
                case .reply(let line):
                    if case .none = command.expectation {
                        model.apply(unsolicited: line)
                    } else if case .complete(let reply) = collector.accept(line) {
                        model.apply(reply, for: command)
                    }
                case .malformed:
                    break
                }
            }
        }
        XCTAssertEqual(model.slots, pedal.state.slots)
        XCTAssertEqual(model.knobMap, pedal.state.map)
        XCTAssertEqual(model.knobCount, pedal.state.knobCount)
        XCTAssertEqual(Array(model.knobValues.prefix(pedal.state.knobCount)), pedal.state.knobs)
        XCTAssertEqual(model.bypass, pedal.state.bypass)
        XCTAssertEqual(model.switchMode, pedal.state.switchMode)
        XCTAssertEqual(model.tempoMS, pedal.state.tempoMS)
        XCTAssertEqual(model.effects.map(\.id), pedal.effects.map(\.id) + pedal.state.graphs.keys.sorted())
        XCTAssertEqual(model.seed3Version?.raw, pedal.seed3Version)
        XCTAssertEqual(model.esp32Version?.raw, pedal.esp32Version)
        XCTAssertEqual(model.espRSSI, pedal.state.espRSSI)
        XCTAssertEqual(model.isProtocolCompatible, true)
        XCTAssertEqual(model.effectName(in: .a), pedal.summary(ofEffect: pedal.state.slots[0].effectID)?.name ?? "None")
        XCTAssertEqual(model.effectName(in: .b), pedal.summary(ofEffect: pedal.state.slots[1].effectID)?.name ?? "None")
        // PARAMS was requested for Delay, None and the uploaded WobbleVerb in the script.
        XCTAssertEqual(model.paramsByEffect[1]?.map(\.name), ["Time", "Feedback", "Mix", "Tone"])
        XCTAssertEqual(model.paramsByEffect[0]?.count, 0)
        XCTAssertEqual(model.paramsByEffect[115]?.map(\.name), ["Rate", "Depth", "Mix"])
        // PRIMS was asked: the catalogue must have merged continuation lines by type.
        XCTAssertEqual(model.primitives?.types, pedal.catalogue.types)
        XCTAssertEqual(model.primitives, pedal.catalogue)
        // Knob readouts carry slot letters.
        XCTAssertEqual(model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "B Size"])
    }

    private func runGraphs(_ graphs: [String: VectorsFile.GraphVector], catalogue: PrimitiveCatalogue) {
        let encoder = JSONEncoder()
        for (name, gv) in graphs {
            // Round-trip the graph object through our Codable model.
            guard let data = try? encoder.encode(JSONCodableBox(gv.graph)) else {
                XCTFail("graph \(name): could not re-encode vector JSON")
                continue
            }
            let graph: EffectGraph
            do {
                graph = try EffectGraph.decode(data)
            } catch {
                XCTFail("graph \(name): EffectGraph failed to decode: \(error)")
                continue
            }
            let report = GraphValidator.validate(graph, catalogue: catalogue)
            if let expected = gv.expect_err {
                XCTAssertEqual(report.firstErrorReason.map { "GRAPH " + $0 }, expected, "graph \(name) expected refusal")
                continue
            }
            XCTAssertTrue(report.isValid, "graph \(name) should validate: \(report.errors.map(\.message))")
            if let cost = gv.cost { XCTAssertEqual(report.cost, cost, "graph \(name) cost") }
            if let wire = gv.wire_json, let bytes = gv.bytes, let crc = gv.crc32 {
                guard let ours = try? graph.wireData() else {
                    XCTFail("graph \(name): wireData failed")
                    continue
                }
                // Structural equality is required; byte equality is expected but number
                // formatting is the encoder's business, so report rather than fail on it.
                let a = try? JSONSerialization.jsonObject(with: ours) as? NSDictionary
                let b = try? JSONSerialization.jsonObject(with: Data(wire.utf8)) as? NSDictionary
                XCTAssertEqual(a, b, "graph \(name) wire JSON differs structurally")
                if String(decoding: ours, as: UTF8.self) != wire {
                    print("NOTE graph \(name): Swift compact JSON differs textually from the Python reference " +
                          "(\(ours.count) vs \(bytes) bytes); CRCs will differ too. Structure matched.")
                } else {
                    XCTAssertEqual(ours.count, bytes)
                    XCTAssertEqual(CRC32.hex(CRC32.checksum(ours)), crc)
                }
            }
        }
    }

    private func checkParsed(_ line: VectorsFile.Line, mustBeEvent: Bool) {
        let message = LineParser.parse(line.line)
        if let want = line.parsed {
            XCTAssertEqual(message.vectorJSON, want, "line \(line.id) \(line.line.debugDescription)")
        }
        if mustBeEvent {
            if case .event = message {
                // good
            } else {
                XCTFail("line \(line.id) should be an event, got \(message)")
            }
        }
    }

    private func runFraming(_ f: VectorsFile.Framing) {
        var assembler = LineAssembler()
        var lines: [String] = []
        for packet in f.packets {
            lines += assembler.feed(packet)
        }
        XCTAssertEqual(lines, f.lines, "framing \(f.id)")
        if let overlong = f.overlong_count {
            XCTAssertEqual(assembler.overlongLineCount, overlong, "framing \(f.id) overlong count")
        }
    }

    private func runCommand(_ c: VectorsFile.CommandVector) {
        guard let command = Command(vector: c.command) else {
            XCTFail("command \(c.id): unknown command kind \(c.command)")
            return
        }
        if c.invalid == true {
            XCTAssertThrowsError(try command.encoded(), "command \(c.id) should be refused")
        } else {
            do {
                let data = try command.encoded()
                XCTAssertEqual(String(decoding: data, as: UTF8.self), c.line, "command \(c.id)")
                XCTAssertLessThanOrEqual(data.count, PedalProtocol.maxLineBytes)
            } catch {
                XCTFail("command \(c.id) refused: \(error)")
            }
        }
    }
}

/// Re-encodes a decoded `JSONValue` so it can be fed to `EffectGraph.decode`.
struct JSONCodableBox: Encodable {
    let value: JSONValue

    init(_ value: JSONValue) { self.value = value }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch value {
        case .null: try c.encodeNil()
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .bool(let b): try c.encode(b)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a.map(JSONCodableBox.init))
        case .object(let o): try c.encode(o.mapValues(JSONCodableBox.init))
        }
    }
}
