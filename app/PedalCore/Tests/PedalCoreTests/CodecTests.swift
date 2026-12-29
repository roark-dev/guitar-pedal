import Foundation
import XCTest
@testable import PedalCore

/// Unit tests beyond the vectors: edge cases of the assembler, parser, commands, model,
/// mock pedal and the graph machinery.
final class CodecTests: XCTestCase {

    // MARK: LineAssembler

    func testAssemblerSplitsAndJoins() {
        var a = LineAssembler()
        XCTAssertEqual(a.feed("PON"), [])
        XCTAssertEqual(a.pendingBytes, 3)
        XCTAssertEqual(a.feed("G\nEV KNOB 1 5\nEV K"), ["PONG", "EV KNOB 1 5"])
        XCTAssertEqual(a.feed("NOB 2 6\r\n"), ["EV KNOB 2 6"])
        XCTAssertEqual(a.lineCount, 3)
        XCTAssertEqual(a.pendingBytes, 0)
    }

    func testAssemblerDropsBlankLinesAndStripsCR() {
        var a = LineAssembler()
        XCTAssertEqual(a.feed("\r\n\n\r\r\nOK\r\r\n"), ["OK"])
    }

    func testAssemblerOverflowResyncs() {
        var a = LineAssembler(maxBufferedBytes: 8)
        XCTAssertEqual(a.feed(Data(repeating: UInt8(ascii: "x"), count: 18)), [])
        XCTAssertEqual(a.overflowCount, 2)
        XCTAssertEqual(a.feed("PONG\n"), ["PONG"])
    }

    func testAssemblerCountsOverlongButDelivers() {
        var a = LineAssembler()
        let body = String(repeating: "y", count: 70)
        XCTAssertEqual(a.feed(body + "\n"), [body])
        XCTAssertEqual(a.overlongLineCount, 1)
        let exact = String(repeating: "z", count: 63) // 63 + "\n" = 64, the maximum
        XCTAssertEqual(a.feed(exact + "\n"), [exact])
        XCTAssertEqual(a.overlongLineCount, 1)
    }

    func testAssemblerSurvivesInvalidUTF8() {
        var a = LineAssembler()
        let lines = a.feed(Data([0xFF, 0xFE]) + Data("PONG\n".utf8))
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].hasSuffix("PONG"))
    }

    // MARK: Parser

    func testParserTrimsTerminators() {
        XCTAssertEqual(LineParser.parse("PONG\r\n"), .reply(.pong))
        XCTAssertEqual(LineParser.parse("PONG\n"), .reply(.pong))
    }

    func testParserIsCaseSensitive() {
        XCTAssertEqual(LineParser.parse("pong"), .reply(.unknown(keyword: "pong", args: [])))
    }

    func testParserMappings() {
        XCTAssertEqual(LineParser.parse("MAPS 0:0 - 1:2 0:3"),
                       .reply(.maps([KnobMapping(slot: .a, paramIndex: 0), nil,
                                     KnobMapping(slot: .b, paramIndex: 2), KnobMapping(slot: .a, paramIndex: 3)])))
        XCTAssertEqual(LineParser.parse("EV MAP 4 1:0"), .event(.mapChanged(knob: 4, mapping: KnobMapping(slot: .b, paramIndex: 0))))
        XCTAssertEqual(LineParser.parse("EV MAP 4 -"), .event(.mapChanged(knob: 4, mapping: nil)))
    }

    func testParserState() {
        let m = LineParser.parse("ST 1 1 3 0 0 AB 500 0:0 0:1 0:2 1:0")
        guard case .reply(.state(let s)) = m else { return XCTFail("\(m)") }
        XCTAssertEqual(s.effectA, 1)
        XCTAssertTrue(s.onA)
        XCTAssertEqual(s.effectB, 3)
        XCTAssertFalse(s.onB)
        XCTAssertFalse(s.bypass)
        XCTAssertEqual(s.switchMode, .ab)
        XCTAssertEqual(s.tempoMS, 500)
        XCTAssertEqual(s.map.count, 4)
        XCTAssertEqual(s.map[3], KnobMapping(slot: .b, paramIndex: 0))
    }

    func testParserErrorTextKeepsSpaces() {
        XCTAssertEqual(LineParser.parse("ERR BADARG knob must be 1-4"),
                       .reply(.error(code: "BADARG", text: "knob must be 1-4")))
        XCTAssertEqual(LineParser.parse("ERR GRAPH BUDGET 75 60"),
                       .reply(.error(code: "GRAPH", text: "BUDGET 75 60")))
    }

    func testParserPrimitiveTokens() {
        let m = LineParser.parse("PRIM lfo 1 out:co rate_hz:Hz:0.05:20 shape:enum:sine|tri")
        guard case .reply(.primitive(let p)) = m else { return XCTFail("\(m)") }
        XCTAssertEqual(p.type, "lfo")
        XCTAssertEqual(p.cost, 1)
        XCTAssertEqual(p.ports, [PortSpec(name: "out", kind: .control, direction: .output)])
        XCTAssertEqual(p.params.count, 2)
        XCTAssertEqual(p.params[0].min, 0.05)
        XCTAssertEqual(p.params[1].options, ["sine", "tri"])
        XCTAssertEqual(p.params[1].token, "shape:enum:sine|tri")
    }

    // MARK: Semver

    func testSemver() {
        XCTAssertEqual(Semver("1.2.3")?.major, 1)
        XCTAssertEqual(Semver("1.2.3")?.minor, 2)
        XCTAssertEqual(Semver("v2.0")?.major, 2)
        XCTAssertEqual(Semver("1.0.0-rc.1+build5")?.major, 1)
        XCTAssertNil(Semver("abc"))
        XCTAssertNil(Semver(""))
    }

    // MARK: Command

    func testCommandLines() throws {
        XCTAssertEqual(Command.ping.line, "PING")
        XCTAssertEqual(Command.map(knob: 2, slot: .b, param: 1).line, "MAP 2 1 1")
        XCTAssertEqual(Command.unmap(knob: 3).line, "MAP 3 -")
        XCTAssertEqual(Command.loadEffect(slot: .a, id: 0).line, "FX 0 0")
        XCTAssertEqual(Command.setOn(slot: .b, on: true).line, "ON 1 1")
        XCTAssertEqual(Command.setSwitchMode(.ab).line, "SWMODE AB")
        XCTAssertEqual(Command.uploadCommit(crc32: 0xCBF4_3926).line, "COMMIT cbf43926")
        XCTAssertEqual(String(decoding: try Command.esp.encoded(), as: UTF8.self), "ESP?\n")
    }

    func testCommandValidation() {
        XCTAssertThrowsError(try Command.map(knob: 0, slot: .a, param: 0).encoded())
        XCTAssertThrowsError(try Command.map(knob: 5, slot: .a, param: 0).encoded())
        XCTAssertThrowsError(try Command.map(knob: 1, slot: .a, param: -1).encoded())
        XCTAssertNoThrow(try Command.map(knob: 4, slot: .b, param: 0).encoded())
        XCTAssertThrowsError(try Command.setTempo(ms: 99).encoded())
        XCTAssertThrowsError(try Command.setTempo(ms: 2001).encoded())
        XCTAssertNoThrow(try Command.setTempo(ms: 100).encoded())
        XCTAssertThrowsError(try Command.uploadBegin(id: 99, name: "X", bytes: 1).encoded())
        XCTAssertThrowsError(try Command.uploadBegin(id: 100, name: "bad name", bytes: 1).encoded())
        XCTAssertThrowsError(try Command.uploadData(String(repeating: "A", count: 49)).encoded())
        XCTAssertThrowsError(try Command.uploadData("AB CD").encoded())
        XCTAssertThrowsError(try Command.raw("").encoded())
        XCTAssertThrowsError(try Command.raw(String(repeating: "x", count: 64)).encoded())
        XCTAssertNoThrow(try Command.raw(String(repeating: "x", count: 63)).encoded())
    }

    func testCommandParsingFromConsoleText() {
        XCTAssertEqual(Command(parsing: "PING"), .ping)
        XCTAssertEqual(Command(parsing: "  MAP 2 0 1 \n"), .map(knob: 2, slot: .a, param: 1))
        XCTAssertEqual(Command(parsing: "MAP 2 -"), .unmap(knob: 2))
        XCTAssertEqual(Command(parsing: "FX 1 3"), .loadEffect(slot: .b, id: 3))
        XCTAssertEqual(Command(parsing: "FX?"), .currentEffects)
        XCTAssertEqual(Command(parsing: "ON 0 1"), .setOn(slot: .a, on: true))
        XCTAssertEqual(Command(parsing: "BYP 0"), .setBypass(false))
        XCTAssertEqual(Command(parsing: "SWMODE AB"), .setSwitchMode(.ab))
        XCTAssertEqual(Command(parsing: "TEMPO 500"), .setTempo(ms: 500))
        XCTAssertEqual(Command(parsing: "UPLOAD ABORT"), .uploadAbort)
        XCTAssertEqual(Command(parsing: "UPLOAD 115 Wob 12"), .uploadBegin(id: 115, name: "Wob", bytes: 12))
        XCTAssertEqual(Command(parsing: "COMMIT deadbeef"), .uploadCommit(crc32: 0xDEAD_BEEF))
        XCTAssertEqual(Command(parsing: "FX x"), .raw("FX x"))
        XCTAssertEqual(Command(parsing: "FX 2 1"), .raw("FX 2 1"))
        XCTAssertEqual(Command(parsing: "hello there"), .raw("hello there"))
    }

    func testExpectations() {
        XCTAssertEqual(Command.effectList.expectation, .multi(itemKeywords: ["FXL"]))
        XCTAssertEqual(Command.primitives.expectation, .multi(itemKeywords: ["PRIM", "BUDGET"]))
        XCTAssertEqual(Command.loadEffect(slot: .a, id: 1).expectation, .single(keywords: ["OK"]))
        XCTAssertEqual(Command.raw("x").expectation, .none)
        XCTAssertGreaterThan(Command.uploadCommit(crc32: 0).defaultTimeout, Command.ping.defaultTimeout)
    }

    // MARK: ReplyCollector

    func testCollectorPrimitivesMergesContinuationLines() {
        var c = ReplyCollector(command: .primitives)
        for raw in ["PRIM lfo 1 out:co rate_hz:Hz:0.05:20", "PRIM lfo 1 phase:-:0:1", "PRIM gain 1 in:ai out:ao gain:-:0:4", "BUDGET 60"] {
            guard case .reply(let line) = LineParser.parse(raw) else { return XCTFail(raw) }
            XCTAssertEqual(c.accept(line), .needMore, raw)
        }
        guard case .complete(.primitives(let cat)) = c.accept(.end) else { return XCTFail("expected catalogue") }
        XCTAssertEqual(cat.budget, 60)
        XCTAssertEqual(cat.types, ["lfo", "gain"])
        XCTAssertEqual(cat.primitive("lfo")?.params.map(\.name), ["rate_hz", "phase"])
    }

    func testCollectorErrorCompletesAnything() {
        var c = ReplyCollector(command: .params(effectID: 9))
        XCTAssertEqual(c.accept(.error(code: "NOFX", text: "no effect 9")), .complete(.error(code: "NOFX", text: "no effect 9")))
        var s = ReplyCollector(command: .ping)
        XCTAssertEqual(s.accept(.error(code: "BUSY", text: "")), .complete(.error(code: "BUSY", text: "")))
    }

    func testCollectorSingleRejectsStale() {
        var c = ReplyCollector(command: .version)
        XCTAssertEqual(c.accept(.pong), .unexpected(.pong))
        XCTAssertEqual(c.accept(.end), .unexpected(.end))
        XCTAssertEqual(c.accept(.version([])), .complete(.version([])))
    }

    // MARK: Model

    func testModelKnobCountFromMaps() {
        var m = PedalModel()
        m.apply(.maps([nil, nil, nil]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 3)
        m.apply(.maps([nil, nil, nil, KnobMapping(slot: .b, paramIndex: 0)]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.knobValues.count, 4)
    }

    func testModelKnobsInterpretation() {
        var m = PedalModel()
        m.apply(.maps([nil, nil, nil]), for: .mapQuery)
        m.apply(.knobs([1, 2, 3, 4]), for: .knobs)          // 3 knobs known → 4th is expression
        XCTAssertEqual(Array(m.knobValues.prefix(3)), [1, 2, 3])
        XCTAssertEqual(m.expression, 4)
        m.apply(.knobs([1, 2, 3, 4, 5]), for: .knobs)       // five → four knobs + expression
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.knobValues, [1, 2, 3, 4])
        XCTAssertEqual(m.expression, 5)
        m.apply(.knobs([9, 9, 9, 9]), for: .knobs)          // four known, four values → no expression
        XCTAssertEqual(m.knobValues, [9, 9, 9, 9])
        XCTAssertNil(m.expression)
    }

    func testModelClampsValues() {
        var m = PedalModel()
        m.apply(.knob(knob: 1, value: 5000))
        XCTAssertEqual(m.value(forKnob: 1), 1000)
    }

    func testModelReadoutsAndSlots() {
        var m = PedalModel.previewConnected
        m.knobMap = [KnobMapping(slot: .a, paramIndex: 0), KnobMapping(slot: .a, paramIndex: 3), nil, KnobMapping(slot: .b, paramIndex: 1)]
        let k = m.knobs
        XCTAssertEqual(k.map(\.label), ["A Time", "A Tone", "Unassigned", "B Decay"])
        XCTAssertEqual(k[0].unit, "ms")
        XCTAssertFalse(k[2].isAssigned)
        XCTAssertEqual(KnobReadout(number: 1, mapping: nil, paramName: nil, unit: nil, value: 512).percentText, "51%")
        XCTAssertEqual(m.tempoBPM.map { Int($0.rounded()) }, 120)
        XCTAssertEqual(m.effectName(in: .a), "Delay")
        XCTAssertEqual(m.effectName(in: .b), "Reverb")
        XCTAssertTrue(m.tempoIsRelevant)
        XCTAssertEqual(m.effectIDsInUse, [1, 3])
        XCTAssertEqual(m.selectableEffects.first?.name, "None")
    }

    func testModelEventsForSlots() {
        var m = PedalModel()
        m.apply(.effectList(V1Effects.all.map(\.summary)), for: .effectList)
        m.apply(.effectChanged(slot: .b, id: 4))
        XCTAssertEqual(m.effectName(in: .b), "Overdrive")
        m.apply(.slotOn(slot: .b, on: true))
        XCTAssertTrue(m.slot(.b).isOn)
        m.apply(.effectChanged(slot: .b, id: 0))
        XCTAssertFalse(m.slot(.b).isOn, "emptying a slot switches it off")
        XCTAssertEqual(m.effectName(in: .b), "None")
        m.apply(.bypass(true))
        m.apply(.switchModeChanged(.ab))
        XCTAssertFalse(m.bypass, "AB mode forces bypass off")
        XCTAssertEqual(m.switchMode, .ab)
        m.apply(.effectChanged(slot: .a, id: 77))
        XCTAssertEqual(m.effectName(in: .a), "Effect 77")
    }

    func testModelOKUsesEcho() {
        var m = PedalModel()
        m.apply(.ok(args: ["FX", "1", "3"]), for: .loadEffect(slot: .b, id: 3))
        XCTAssertEqual(m.slot(.b).effectID, 3)
        XCTAssertTrue(m.slot(.b).isOn)
        m.apply(.ok(args: []), for: .loadEffect(slot: .a, id: 2))
        XCTAssertEqual(m.slot(.a).effectID, 2)
        m.apply(.ok(args: ["MAP", "2", "0:1"]), for: .map(knob: 2, slot: .a, param: 1))
        XCTAssertEqual(m.knobMap[1], KnobMapping(slot: .a, paramIndex: 1))
        m.apply(.ok(args: ["MAP", "2", "-"]), for: .unmap(knob: 2))
        XCTAssertNil(m.knobMap[1])
        m.apply(.ok(args: ["TEMPO", "400"]), for: .setTempo(ms: 400))
        XCTAssertEqual(m.tempoMS, 400)
        m.apply(.ok(args: ["BYP", "1"]), for: .setBypass(true))
        XCTAssertTrue(m.bypass)
        m.apply(.ok(args: ["ON", "0", "0"]), for: .setOn(slot: .a, on: false))
        XCTAssertFalse(m.slot(.a).isOn)
    }

    func testModelCompatibility() {
        var m = PedalModel()
        XCTAssertNil(m.isProtocolCompatible)
        m.apply(.version([VersionEntry(board: "seed3", semver: "1.4.2")]), for: .version)
        XCTAssertEqual(m.isProtocolCompatible, true)
        m.apply(.version([VersionEntry(board: "seed3", semver: "2.0.0")]), for: .version)
        XCTAssertEqual(m.isProtocolCompatible, false)
        m.apply(.version([VersionEntry(board: "esp32", semver: "0.1.0")]), for: .version)
        XCTAssertNil(m.isProtocolCompatible) // no seed3 entry → unknown, not incompatible
    }

    // MARK: MockPedal

    func testMockPedalDefaultMap() {
        var p = MockPedal()
        XCTAssertEqual(p.handle(line: "FX 1 3").prefix(3), ["OK FX 1 3", "EV FX 1 3", "EV ON 1 1"])
        XCTAssertEqual(p.state.map.map { KnobMapping.token(for: $0) }, ["0:0", "0:1", "0:2", "1:0"])
        _ = p.handle(line: "FX 0 0")
        XCTAssertEqual(p.state.map.map { KnobMapping.token(for: $0) }, ["-", "-", "-", "1:0"])
        var three = MockPedal(state: MockPedal.State(slots: [SlotState(effectID: 1, isOn: true), SlotState()],
                                                     bypass: false, switchMode: .bypassTap, tempoMS: 0, knobCount: 3,
                                                     map: [nil, nil, nil], knobs: [1, 2, 3], expression: nil, espRSSI: -60))
        _ = three.handle(line: "FX 1 3")
        XCTAssertEqual(three.state.map.map { KnobMapping.token(for: $0) }, ["0:0", "0:1", "1:0"])
    }

    func testMockPedalModesAndBypass() {
        var p = MockPedal()
        XCTAssertEqual(p.handle(line: "BYP 1"), ["OK BYP 1", "EV BYP 1"])
        XCTAssertEqual(p.handle(line: "SWMODE AB"), ["OK SWMODE AB", "EV BYP 0", "EV SWMODE AB"])
        XCTAssertEqual(p.handle(line: "BYP 1"), ["ERR BADARG bypass unavailable in AB mode"])
        XCTAssertEqual(p.toggleBypass(), [])
        XCTAssertEqual(p.handle(line: "TEMPO 500"), ["OK TEMPO 500", "EV TAP 500"])
        XCTAssertEqual(p.handle(line: "TEMPO 50"), ["ERR BADARG tempo must be 100-2000 ms"])
    }

    func testMockPedalBusyAndAbsent() {
        var p = MockPedal()
        p.options.busy = true
        XCTAssertEqual(p.handle(line: "PING"), ["ERR BUSY try again"])
        XCTAssertEqual(p.handle(line: "ESP?"), ["ESP 0.1.0 -62"])
        p.options.busy = false
        p.options.seed3Absent = true
        XCTAssertEqual(p.handle(line: "PING"), [])
        XCTAssertEqual(p.handle(line: "ESP?"), ["ESP 0.1.0 -62"])
    }

    func testMockPedalUploadRoundTrip() throws {
        var p = MockPedal()
        let data = try GraphExamples.wobbleVerb.wireData()
        XCTAssertEqual(p.handle(line: "UPLOAD 115 WobbleVerb \(data.count)"), ["OK UPLOAD 115"])
        for chunk in PedalSession.base64Chunks(data) {
            XCTAssertLessThanOrEqual(chunk.count, 48)
            XCTAssertTrue(p.handle(line: "DATA \(chunk)").first?.hasPrefix("OK DATA ") ?? false)
        }
        XCTAssertEqual(p.handle(line: "COMMIT \(CRC32.hex(CRC32.checksum(data)))"), ["OK COMMIT 115 35"])
        XCTAssertEqual(p.handle(line: "PARAMS 115"), ["PRM 0 Rate Hz", "PRM 1 Depth ms", "PRM 2 Mix pct", "END"])
        XCTAssertEqual(p.handle(line: "GRAPH? 115"), ["GRAPH 115 \(data.count) \(CRC32.hex(CRC32.checksum(data)))"])
        XCTAssertEqual(p.handle(line: "FX 1 115").prefix(2), ["OK FX 1 115", "EV FX 1 115"])
        XCTAssertEqual(p.handle(line: "DEL 115"), ["ERR BUSY effect 115 is loaded in a slot"])
        _ = p.handle(line: "FX 1 0")
        XCTAssertEqual(p.handle(line: "DEL 115"), ["OK DEL 115"])
    }

    func testMockPedalRejectsBadUploads() throws {
        var p = MockPedal()
        var bad = GraphExamples.wobbleVerb
        bad.nodes[1].type = "lfo2"
        let data = try bad.wireData()
        _ = p.handle(line: "UPLOAD 114 BadNode \(data.count)")
        for chunk in PedalSession.base64Chunks(data) { _ = p.handle(line: "DATA \(chunk)") }
        XCTAssertEqual(p.handle(line: "COMMIT \(CRC32.hex(CRC32.checksum(data)))"), ["ERR GRAPH UNKNOWN_NODE lfo2"])
        _ = p.handle(line: "UPLOAD 114 BadNode \(data.count)")
        for chunk in PedalSession.base64Chunks(data) { _ = p.handle(line: "DATA \(chunk)") }
        XCTAssertEqual(p.handle(line: "COMMIT deadbeef"), ["ERR GRAPH PARSE crc mismatch"])
        XCTAssertEqual(p.handle(line: "DATA QUJD"), ["ERR BADARG no upload in progress"])
    }

    func testEveryV1LineFitsTheLimit() {
        var p = MockPedal()
        for cmd in ["PING", "VER?", "FXLIST", "FX?", "STATE?", "MAP?", "KNOBS?", "ESP?", "SWMODE?", "PRIMS"]
            + V1Effects.all.map({ "PARAMS \($0.id)" }) {
            for line in p.handle(line: cmd) {
                XCTAssertLessThanOrEqual(line.utf8.count + 1, PedalProtocol.maxLineBytes, line)
            }
        }
        for fx in V1Effects.all {
            XCTAssertTrue(PedalProtocol.isValidName(fx.name), fx.name)
            for prm in fx.params {
                XCTAssertTrue(PedalProtocol.isValidName(prm.name), prm.name)
                XCTAssertTrue(PedalProtocol.isValidName(prm.unit), prm.unit)
            }
        }
    }

    // MARK: Graphs

    func testCRC32CheckValue() {
        XCTAssertEqual(CRC32.checksum("123456789"), 0xCBF4_3926)
        XCTAssertEqual(CRC32.hex(0xCBF4_3926), "cbf43926")
        XCTAssertEqual(CRC32.checksum(Data()), 0)
    }

    func testBundledCatalogueMatchesCompiledIn() {
        XCTAssertEqual(PrimitiveCatalogue.bundled, PrimitiveCatalogue.compiledIn)
        for p in PrimitiveCatalogue.compiledIn.primitives {
            for line in p.wireLines() {
                XCTAssertLessThanOrEqual(line.utf8.count + 1, PedalProtocol.maxLineBytes, line)
                guard case .reply(.primitive) = LineParser.parse(line) else { return XCTFail("unparseable \(line)") }
            }
        }
    }

    func testExamplesValidate() {
        for g in GraphExamples.all {
            let r = GraphValidator.validate(g, catalogue: .compiledIn)
            XCTAssertTrue(r.isValid, "\(g.name): \(r.errors.map(\.message))")
            XCTAssertTrue(r.warnings.isEmpty, "\(g.name): \(r.warnings.map(\.message))")
            XCTAssertLessThanOrEqual(r.cost, PrimitiveCatalogue.compiledIn.budget)
        }
        XCTAssertEqual(GraphValidator.validate(GraphExamples.wobbleVerb, catalogue: .compiledIn).cost, 35)
    }

    func testValidatorFindsProblems() {
        let cat = PrimitiveCatalogue.compiledIn
        var g = GraphExamples.wobbleVerb
        g.nodes[1].type = "lfo2"
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "UNKNOWN_NODE lfo2")

        g = GraphExamples.wobbleVerb
        g.connections.append(.init(from: "rv.out", to: "ch.in"))
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "CYCLE")

        g = GraphExamples.wobbleVerb
        g.connections[1] = .init(from: "lfo.out", to: "rv.in")
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "KIND_MISMATCH lfo.out rv.in")

        g = GraphExamples.wobbleVerb
        g.nodes[0].params["base_ms"] = .number(999)
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "BAD_PARAM ch.base_ms")

        g = GraphExamples.wobbleVerb
        g.nodes[1].params["shape"] = .string("triangle")
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "BAD_PARAM lfo.shape")

        g = GraphExamples.wobbleVerb
        g.nodes.append(.init(id: "rv2", type: "reverb"))
        g.nodes.append(.init(id: "p", type: "pitch"))
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "BUDGET 90 60")

        g = GraphExamples.wobbleVerb
        g.connections.removeAll { $0.to == "out" }
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "SCHEMA")

        g = GraphExamples.wobbleVerb
        g.name = "Has Space"
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "SCHEMA")

        g = GraphExamples.wobbleVerb
        g.params[0].targets = [.init(node: "lfo", param: "shape")]
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "BAD_PARAM lfo.shape")

        g = GraphExamples.wobbleVerb
        for i in 0..<12 { g.nodes.append(.init(id: "g\(i)", type: "gain")) }
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "TOO_MANY_NODES")

        g = GraphExamples.tremolo
        g.connections.removeAll { $0.from == "in" }
        let r = GraphValidator.validate(g, catalogue: cat)
        XCTAssertTrue(r.isValid)
        XCTAssertFalse(r.warnings.isEmpty, "silent input should warn")
    }

    func testGraphCodableRoundTripAndWireForm() throws {
        let g = GraphExamples.wobbleVerb
        let file = try g.fileData()
        let back = try EffectGraph.decode(file)
        XCTAssertEqual(back, g)
        let wire = try g.wireData()
        let text = String(decoding: wire, as: UTF8.self)
        XCTAssertFalse(text.contains("title"), "app-only fields must not go to the pedal")
        XCTAssertFalse(text.contains(" "), "wire JSON must be compact")
        XCTAssertTrue(text.hasPrefix("{\"connections\":"), "keys must be sorted: \(text.prefix(40))")
        let wireBack = try EffectGraph.decode(wire)
        XCTAssertEqual(wireBack.nodes, g.nodes)
        XCTAssertEqual(wireBack.params, g.params)
        XCTAssertEqual(wireBack.id, g.id)
        XCTAssertNil(wireBack.title)
        // Lenient decoding: missing id and bool param values.
        let loose = """
        {"name":"X","nodes":[{"id":"g","type":"gain","params":{"gain":true}}],"connections":[{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}],"params":[]}
        """
        let lg = try EffectGraph.decode(Data(loose.utf8))
        XCTAssertEqual(lg.nodes[0].params["gain"], .number(1))
        XCTAssertEqual(lg.schema, 1)
        XCTAssertTrue(GraphValidator.validate(lg, catalogue: .compiledIn).isValid)
    }

    func testBase64Chunking() {
        let data = Data((0..<100).map { UInt8($0) })
        let chunks = PedalSession.base64Chunks(data)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 48 })
        XCTAssertTrue(chunks.dropLast().allSatisfy { $0.count == 48 })
        XCTAssertEqual(Data(base64Encoded: chunks.joined()), data)
    }

    func testGraphDiff() {
        var b = GraphExamples.wobbleVerb
        b.nodes[0].params["depth_ms"] = .number(6)
        b.params[2].defaultValue = 55
        b.nodes.append(.init(id: "t", type: "tone"))
        let diff = GraphDiff(from: GraphExamples.wobbleVerb, to: b)
        XCTAssertFalse(diff.isEmpty)
        XCTAssertTrue(diff.changes.contains { $0.path == "ch.depth_ms" && $0.before == "4" && $0.after == "6" })
        XCTAssertTrue(diff.changes.contains { $0.path == "node t" && $0.after == "tone" })
        XCTAssertTrue(diff.changes.contains { $0.path == "knob Mix" })
        XCTAssertTrue(GraphDiff(from: b, to: b).isEmpty)
    }

    // MARK: Console / policy

    func testConsoleTrimsInBatches() {
        var log = ConsoleLog(limit: 50)
        for i in 0..<200 { log.append(.rx, "line \(i)") }
        XCTAssertLessThanOrEqual(log.entries.count, 150)
        XCTAssertGreaterThanOrEqual(log.entries.count, 50)
        XCTAssertEqual(log.entries.last?.text, "line 199")
        XCTAssertTrue(log.transcript.contains("← line 199"))
    }

    func testReconnectPolicyBackoff() {
        let p = ReconnectPolicy(enabled: true, maxAttempts: 3, initialDelay: 1, maxDelay: 5)
        XCTAssertEqual(p.delay(forAttempt: 1), 1)
        XCTAssertEqual(p.delay(forAttempt: 2), 2)
        XCTAssertEqual(p.delay(forAttempt: 3), 4)
        XCTAssertEqual(p.delay(forAttempt: 4), 5)
        XCTAssertTrue(p.allows(attempt: 3))
        XCTAssertFalse(p.allows(attempt: 4))
        XCTAssertTrue(ReconnectPolicy.default.allows(attempt: 1000))
        XCTAssertFalse(ReconnectPolicy.off.allows(attempt: 1))
    }
}
