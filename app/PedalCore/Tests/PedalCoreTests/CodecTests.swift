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
        // "\r\n" is a single Character in Swift; the parser must still strip it.
        XCTAssertEqual(LineParser.parse("PONG\r\n"), .reply(.pong))
        XCTAssertEqual(LineParser.parse("PONG\n"), .reply(.pong))
        XCTAssertEqual(LineParser.parse("PONG\r"), .reply(.pong))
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
        if case .malformed = LineParser.parse("EV MAP 1 2") {} else { XCTFail("old single-param form must be rejected") }
        if case .malformed = LineParser.parse("MAPS 0 1 2 3") {} else { XCTFail("old form must be rejected") }
    }

    func testParserParamsWithRangesAndEnums() {
        guard case .reply(.paramItem(let p)) = LineParser.parse("PRM 0 Time ms 20 2000 log") else { return XCTFail() }
        XCTAssertEqual(p.unit, "ms")
        XCTAssertEqual(p.min, 20)
        XCTAssertEqual(p.max, 2000)
        XCTAssertEqual(p.curve, "log")
        XCTAssertEqual(p.rangeText, "20–2000 ms")
        XCTAssertEqual(p.displayValue(forKnob: 0), "20.0 ms")
        XCTAssertEqual(p.displayValue(forKnob: 1000), "2000 ms")
        guard case .reply(.paramItem(let pct)) = LineParser.parse("PRM 2 Mix % 0 100 lin") else { return XCTFail() }
        XCTAssertEqual(pct.unit, "%")
        XCTAssertEqual(pct.displayValue(forKnob: 500), "50.0 %")
        guard case .reply(.paramItem(let old)) = LineParser.parse("PRM 1 Feedback pct") else { return XCTFail() }
        XCTAssertNil(old.min)
        XCTAssertNil(old.rangeText)
        XCTAssertEqual(LineParser.parse("PRV 2 1 Tri"), .reply(.paramValue(index: 2, value: 1, label: "Tri")))
        if case .malformed = LineParser.parse("PRM 0 Time ms 20 2000") {} else { XCTFail("5 args is neither form") }
        if case .malformed = LineParser.parse("PRM 0 Time ms 20 2000 wobbly") {} else { XCTFail("unknown curve") }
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

    func testParserErrorText() {
        XCTAssertEqual(LineParser.parse("ERR BADARG knob-must-be-1-to-5"),
                       .reply(.error(code: "BADARG", text: "knob-must-be-1-to-5")))
        XCTAssertEqual(LineParser.parse("ERR GRAPH BUDGET 110 100"),
                       .reply(.error(code: "GRAPH", text: "BUDGET 110 100")))
        XCTAssertEqual(LineParser.parse("ERR BADCMD"), .reply(.error(code: "BADCMD", text: "")))
    }

    func testParserPrimitiveLines() {
        XCTAssertEqual(LineParser.parse("PRIM lfo 1 1 5"), .reply(.prim(type: "lfo", cost: 1, portCount: 1, paramCount: 5)))
        XCTAssertEqual(LineParser.parse("PORT lfo out c out"),
                       .reply(.port(type: "lfo", port: PortSpec(name: "out", kind: .control, direction: .output))))
        guard case .reply(.primParam("delay", let p)) = LineParser.parse("PPAR delay feedback none 0 0.98 0.3") else { return XCTFail() }
        XCTAssertEqual(p.name, "feedback")
        XCTAssertEqual(p.max, 0.98)
        XCTAssertEqual(p.defaultValue, 0.3)
        XCTAssertEqual(LineParser.parse("PENUM lfo shape sine,tri"), .reply(.primEnum(type: "lfo", name: "shape", values: ["sine", "tri"])))
        XCTAssertEqual(LineParser.parse("BUDGET 100"), .reply(.budget(100)))
        if case .malformed = LineParser.parse("PORT gain in x in") {} else { XCTFail("bad port kind") }
    }

    func testParserGraphInfoAcceptsHexForms() {
        guard case .reply(.graphInfo(let g)) = LineParser.parse("GRAPH 100 1034 55654075") else { return XCTFail() }
        XCTAssertEqual(g.crcValue, 0x5565_4075)
        guard case .reply(.graphInfo(let h)) = LineParser.parse("GRAPH 100 1034 0x55654075") else { return XCTFail() }
        XCTAssertTrue(h.crcMatches(0x5565_4075))
        if case .malformed = LineParser.parse("GRAPH 100 1034 xyz") {} else { XCTFail("not hex") }
    }

    func testParserKnobsFiveValues() {
        XCTAssertEqual(LineParser.parse("KN 500 500 500 500 0"), .reply(.knobs([500, 500, 500, 500, 0])))
        if case .malformed = LineParser.parse("KN 1 2") {} else { XCTFail() }
    }

    // MARK: Semver / compatibility

    func testSemverAndCompatibility() {
        XCTAssertEqual(Semver("1.2.3")?.major, 1)
        XCTAssertEqual(Semver("v2.0")?.major, 2)
        XCTAssertEqual(Semver("0.1.0")?.major, 0)
        XCTAssertEqual(Semver("1.0.0-rc.1+build5")?.major, 1)
        XCTAssertNil(Semver("abc"))
        XCTAssertTrue(PedalProtocol.isCompatible(seed3Major: 0), "pre-1.0 firmware (the vectors) must pair")
        XCTAssertTrue(PedalProtocol.isCompatible(seed3Major: 1))
        XCTAssertFalse(PedalProtocol.isCompatible(seed3Major: 2))
    }

    // MARK: Command

    func testCommandLines() throws {
        XCTAssertEqual(Command.ping.line, "PING")
        XCTAssertEqual(Command.map(knob: 2, slot: .b, param: 1).line, "MAP 2 1 1")
        XCTAssertEqual(Command.unmap(knob: 3).line, "MAP 3 -")
        XCTAssertEqual(Command.loadEffect(slot: .a, id: 0).line, "FX 0 0")
        XCTAssertEqual(Command.setOn(slot: .b, on: true).line, "ON 1 1")
        XCTAssertEqual(Command.setSwitchMode(.ab).line, "SWMODE AB")
        XCTAssertEqual(Command.uploadCommit(crc32: 0x5565_4075).line, "COMMIT 55654075")
        XCTAssertEqual(Command.uploadBegin(id: 100, name: "WobbleVerb", bytes: 1034).line, "UPLOAD 100 WobbleVerb 1034")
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
        XCTAssertThrowsError(try Command.uploadBegin(id: 99, name: "X", bytes: 10).encoded())
        XCTAssertThrowsError(try Command.uploadBegin(id: 100, name: "bad name", bytes: 10).encoded())
        XCTAssertThrowsError(try Command.uploadBegin(id: 100, name: "X", bytes: 1).encoded())
        XCTAssertThrowsError(try Command.uploadBegin(id: 100, name: "X", bytes: 5000).encoded())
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
        XCTAssertEqual(Command(parsing: "PING\r\n"), .ping)
        XCTAssertEqual(Command(parsing: "FX x"), .raw("FX x"))
        XCTAssertEqual(Command(parsing: "FX 2 1"), .raw("FX 2 1"))
        XCTAssertEqual(Command(parsing: "hello there"), .raw("hello there"))
    }

    func testExpectations() {
        XCTAssertEqual(Command.effectList.expectation, .multi(itemKeywords: ["FXL"]))
        XCTAssertEqual(Command.params(effectID: 2).expectation, .multi(itemKeywords: ["PRM", "PRV"]))
        XCTAssertEqual(Command.primitives.expectation, .multi(itemKeywords: ["PRIM", "PORT", "PPAR", "PENUM", "BUDGET"]))
        XCTAssertEqual(Command.loadEffect(slot: .a, id: 1).expectation, .single(keywords: ["OK"]))
        XCTAssertEqual(Command.raw("x").expectation, .none)
        XCTAssertGreaterThan(Command.uploadCommit(crc32: 0).defaultTimeout, Command.ping.defaultTimeout)
    }

    // MARK: ReplyCollector

    func testCollectorParamsMergesEnumLabels() {
        var c = ReplyCollector(command: .params(effectID: 2))
        for raw in ["PRM 0 Rate Hz 0.5 15 log", "PRM 1 Depth % 0 100 lin", "PRM 2 Shape none 0 2 enum",
                    "PRV 2 0 Sine", "PRV 2 1 Tri", "PRV 2 2 Square", "PRM 3 Level % 0 200 lin"] {
            guard case .reply(let line) = LineParser.parse(raw) else { return XCTFail(raw) }
            XCTAssertEqual(c.accept(line), .needMore, raw)
        }
        guard case .complete(.params(let params)) = c.accept(.end) else { return XCTFail("expected params") }
        XCTAssertEqual(params.map(\.name), ["Rate", "Depth", "Shape", "Level"])
        XCTAssertEqual(params[2].values, ["Sine", "Tri", "Square"])
        XCTAssertTrue(params[2].isEnum)
        XCTAssertEqual(params[2].rangeText, "Sine / Tri / Square")
        XCTAssertEqual(params[2].displayValue(forKnob: 999), "Square")
        XCTAssertEqual(params[2].displayValue(forKnob: 0), "Sine")
    }

    func testCollectorErrorCompletesAnything() {
        var c = ReplyCollector(command: .params(effectID: 9))
        XCTAssertEqual(c.accept(.error(code: "NOFX", text: "no-such-effect")), .complete(.error(code: "NOFX", text: "no-such-effect")))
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

    func testModelKnobsAndExpression() {
        var m = PedalModel()
        m.apply(.knobs([1, 2, 3, 4, 5]), for: .knobs)
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.knobValues, [1, 2, 3, 4])
        XCTAssertEqual(m.expression, 5)
        m.apply(.knob(knob: 1, value: 5000))
        XCTAssertEqual(m.value(forKnob: 1), 1000)
    }

    func testModelThreeKnobBuildStillWorks() {
        var m = PedalModel()
        m.apply(.maps([nil, nil, nil]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 3)
        m.apply(.knobs([1, 2, 3, 4]), for: .knobs)
        XCTAssertEqual(m.knobCount, 3, "KN = three pots then the expression value")
        XCTAssertEqual(Array(m.knobValues.prefix(3)), [1, 2, 3])
        XCTAssertEqual(m.expression, 4)
        // A four-token MAPS on a three-pot build = three pots + the assigned expression pedal.
        m.apply(.maps([KnobMapping(slot: .a, paramIndex: 0), nil, nil, KnobMapping(slot: .a, paramIndex: 2)]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 3)
        XCTAssertEqual(m.expressionMap, KnobMapping(slot: .a, paramIndex: 2))
    }

    func testModelExpressionPedalV11() {
        var m = PedalModel()
        m.apply(.knobs([500, 500, 500, 500, 0]), for: .knobs)
        XCTAssertFalse(m.expressionPlugged)
        XCTAssertNil(m.expressionMap)
        XCTAssertEqual(m.knobsWithExpression.count, 4, "no fifth row until the pedal is plugged in or mapped")

        // MAPS/ST with a fifth token only while knob 5 is assigned.
        let four: [KnobMapping?] = [KnobMapping(slot: .a, paramIndex: 0), KnobMapping(slot: .a, paramIndex: 1),
                                    KnobMapping(slot: .a, paramIndex: 2), KnobMapping(slot: .a, paramIndex: 3)]
        m.apply(.maps(four + [KnobMapping(slot: .a, paramIndex: 2)]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.knobMap, four)
        XCTAssertEqual(m.expressionMap, KnobMapping(slot: .a, paramIndex: 2))
        XCTAssertEqual(m.mapping(forKnob: 5), KnobMapping(slot: .a, paramIndex: 2))
        m.apply(.maps(four), for: .mapQuery)
        XCTAssertNil(m.expressionMap, "four tokens again = unassigned")

        guard case .reply(.state(let st)) = LineParser.parse("ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3 0:2") else { return XCTFail() }
        m.apply(.state(st), for: .state)
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.expressionMap, KnobMapping(slot: .a, paramIndex: 2))

        // Events: EV EXP 1, EV KNOB 5, EV MAP 5 -, EV EXP 0.
        m.apply(.expressionPlugged(true))
        XCTAssertTrue(m.expressionPlugged)
        m.apply(.knob(knob: 5, value: 350))
        XCTAssertEqual(m.expression, 350)
        XCTAssertEqual(m.value(forKnob: 5), 350)
        XCTAssertEqual(m.knobValues.count, 4, "knob 5 never becomes a fifth pot")
        m.apply(.mapChanged(knob: 5, mapping: nil))
        XCTAssertNil(m.expressionMap)
        XCTAssertEqual(m.knobsWithExpression.count, 5, "plugged in: the fifth row shows")
        m.apply(.expressionPlugged(false))
        XCTAssertFalse(m.expressionPlugged)
        XCTAssertEqual(m.expression, 0)
        XCTAssertEqual(m.knobsWithExpression.count, 4)

        // EXP? reply and the OK to our own MAP 5.
        guard case .reply(.expression(let p, let v, let map)) = LineParser.parse("EXP 1 350 0:2") else { return XCTFail() }
        m.apply(.expression(plugged: p, value: v, mapping: map), for: .expression)
        XCTAssertTrue(m.expressionPlugged)
        XCTAssertEqual(m.expression, 350)
        XCTAssertEqual(m.expressionMap, KnobMapping(slot: .a, paramIndex: 2))
        m.apply(.ok(args: ["MAP", "5", "-"]), for: .unmap(knob: 5))
        XCTAssertNil(m.expressionMap)
        m.apply(.ok(args: ["MAP", "5", "0:4"]), for: .map(knob: 5, slot: .a, param: 4))
        XCTAssertEqual(m.expressionMap, KnobMapping(slot: .a, paramIndex: 4))
        XCTAssertEqual(m.expressionKnob.number, 5)
        XCTAssertTrue(m.expressionKnob.isExpression)
        XCTAssertEqual(m.expressionKnob.title, "Expression pedal")

        // Parser: the new lines and the v1.1 error text.
        XCTAssertEqual(LineParser.parse("EV EXP 0"), .event(.expressionPlugged(false)))
        XCTAssertEqual(LineParser.parse("EV KNOB 5 350"), .event(.knob(knob: 5, value: 350)))
        XCTAssertEqual(LineParser.parse("EV MAP 5 0:4"), .event(.mapChanged(knob: 5, mapping: KnobMapping(slot: .a, paramIndex: 4))))
        XCTAssertEqual(LineParser.parse("EXP 0 0 -"), .reply(.expression(plugged: false, value: 0, mapping: nil)))
        if case .malformed = LineParser.parse("EV KNOB 6 1") {} else { XCTFail("knob 6 does not exist") }
        XCTAssertEqual(Command(parsing: "EXP?"), .expression)
        XCTAssertEqual(Command.expression.line, "EXP?")
        XCTAssertNoThrow(try Command.map(knob: 5, slot: .a, param: 4).encoded())
        XCTAssertThrowsError(try Command.map(knob: 6, slot: .a, param: 0).encoded())
    }

    func testDbCurveDisplaysInDecibels() {
        // Boost's Gain: PRM 0 Gain dB 0 20 db — shown linearly in dB.
        let gain = ParamInfo(index: 0, name: "Gain", unit: "dB", min: 0, max: 20, curve: "db")
        XCTAssertEqual(gain.displayValue(forKnob: 500), "10.0 dB")
        XCTAssertEqual(gain.displayValue(forKnob: 1000), "20.0 dB")
        XCTAssertEqual(gain.rangeText, "0–20 dB")
        // Unknown curves are shown as lin.
        let odd = ParamInfo(index: 0, name: "X", unit: "none", min: 0, max: 10, curve: "sqrt")
        XCTAssertEqual(odd.displayValue(forKnob: 500), "5.00")
        guard case .reply(.paramItem(let p)) = LineParser.parse("PRM 0 Gain dB 0 20 db") else { return XCTFail("db curve must parse") }
        XCTAssertEqual(p.curve, "db")
    }

    func testModelReadoutsAndSlots() {
        var m = PedalModel.previewConnected
        m.knobMap = [KnobMapping(slot: .a, paramIndex: 0), KnobMapping(slot: .a, paramIndex: 3), nil, KnobMapping(slot: .b, paramIndex: 1)]
        let k = m.knobs
        XCTAssertEqual(k.map(\.label), ["A Time", "A Tone", "Unassigned", "B Damp"])
        XCTAssertEqual(k[0].unit, "ms")
        XCTAssertFalse(k[2].isAssigned)
        XCTAssertEqual(k[2].valueText, k[2].percentText)
        XCTAssertEqual(KnobReadout(number: 1, mapping: nil, param: nil, value: 512).percentText, "51%")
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
        XCTAssertTrue(m.slot(.b).isOn, "slot on/off is independent of loading")
        m.apply(.slotOn(slot: .b, on: false))
        XCTAssertFalse(m.slot(.b).isOn)
        m.apply(.effectChanged(slot: .b, id: 0))
        XCTAssertFalse(m.slot(.b).isOn, "emptying a slot leaves its switch alone")
        XCTAssertEqual(m.effectName(in: .b), "None")
        m.apply(.bypass(true))
        m.apply(.switchModeChanged(.ab))
        XCTAssertFalse(m.bypass, "AB mode forces bypass off")
        m.apply(.effectChanged(slot: .a, id: 77))
        XCTAssertEqual(m.effectName(in: .a), "Effect 77")
    }

    func testModelOKUsesEcho() {
        var m = PedalModel()
        m.apply(.ok(args: ["FX", "1", "3"]), for: .loadEffect(slot: .b, id: 3))
        XCTAssertEqual(m.slot(.b).effectID, 3)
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
        m.apply(.version([VersionEntry(board: "seed3", semver: "0.1.0"), VersionEntry(board: "esp32", semver: "0.1.0")]), for: .version)
        XCTAssertEqual(m.isProtocolCompatible, true)
        XCTAssertEqual(m.esp32Version?.raw, "0.1.0")
        m.apply(.version([VersionEntry(board: "seed3", semver: "2.0.0")]), for: .version)
        XCTAssertEqual(m.isProtocolCompatible, false)
        m.apply(.version([VersionEntry(board: "esp32", semver: "0.1.0")]), for: .version)
        XCTAssertNil(m.isProtocolCompatible) // no seed3 entry → unknown, not incompatible
    }

    // MARK: MockPedal / MockBridge beyond the vectors

    func testMockPedalDefaultMapRules() {
        var p = MockPedal()
        _ = p.handle(line: "FX 1 3")
        XCTAssertEqual(p.state.map.map { KnobMapping.token(for: $0) }, ["0:0", "0:1", "0:2", "1:0"])
        _ = p.handle(line: "MAP?") // clears the pending swap
        _ = p.handle(line: "FX 0 0")
        XCTAssertEqual(p.state.map.map { KnobMapping.token(for: $0) }, ["1:0", "1:1", "1:2", "1:3"], "all knobs to the only loaded slot")
        XCTAssertTrue(p.state.slots[0].isOn, "loading does not touch on/off")
    }

    func testMockPedalBusySlotSwitching() {
        var p = MockPedal()
        XCTAssertEqual(p.handle(line: "FX 1 3").first, "OK FX 1 3")
        XCTAssertEqual(p.handle(line: "FX 1 2"), ["ERR BUSY slot-switching"])
        XCTAssertEqual(p.handle(line: "FX 0 2").first, "OK FX 0 2", "other slot is free")
        p.settle()
        XCTAssertEqual(p.handle(line: "FX 1 2").first, "OK FX 1 2")
    }

    func testMockPedalEventsOnlyOnChange() {
        var p = MockPedal()
        XCTAssertEqual(p.handle(line: "ON 1 1"), ["OK ON 1 1"])
        XCTAssertEqual(p.handle(line: "ON 1 0"), ["OK ON 1 0", "EV ON 1 0"])
        XCTAssertEqual(p.handle(line: "BYP 1"), ["OK BYP 1", "EV BYP 1"])
        XCTAssertEqual(p.handle(line: "SWMODE AB"), ["OK SWMODE AB", "EV SWMODE AB", "EV BYP 0"])
        XCTAssertEqual(p.handle(line: "SWMODE AB"), ["OK SWMODE AB"])
        XCTAssertEqual(p.toggleBypass(), [], "no bypass footswitch in AB mode")
        XCTAssertEqual(p.handle(line: "TEMPO 500"), ["OK TEMPO 500", "EV TAP 500"])
    }

    func testMockPedalAbsentAndBusyOptions() {
        var p = MockPedal()
        p.options.busy = true
        XCTAssertEqual(p.handle(line: "PING"), ["ERR BUSY try-again"])
        p.options.busy = false
        p.options.seed3Absent = true
        XCTAssertEqual(p.handle(line: "PING"), [])
    }

    func testMockPedalUploadRoundTripWithOurEncoding() throws {
        var p = MockPedal()
        let data = try GraphExamples.wobbleVerb.wireData()
        XCTAssertEqual(p.handle(line: "UPLOAD 115 WobbleVerb \(data.count)"), ["OK UPLOAD 115"])
        var received = 0
        for chunk in PedalSession.base64Chunks(data) {
            let reply = p.handle(line: "DATA \(chunk)")
            XCTAssertEqual(reply.count, 1)
            XCTAssertTrue(reply[0].hasPrefix("OK DATA "), reply[0])
            received = Int(reply[0].dropFirst("OK DATA ".count)) ?? -1
        }
        XCTAssertEqual(received, data.count)
        XCTAssertEqual(p.handle(line: "COMMIT \(CRC32.hex(CRC32.checksum(data)))"), ["OK COMMIT 115 58"])
        XCTAssertEqual(p.handle(line: "PARAMS 115"), ["PRM 0 Rate Hz 0.1 8 log", "PRM 1 Depth ms 0 10 lin", "PRM 2 Mix % 0 100 lin", "END"])
        XCTAssertEqual(p.handle(line: "GRAPH? 115"), ["GRAPH 115 \(data.count) \(CRC32.hex(CRC32.checksum(data)))"])
        XCTAssertEqual(p.handle(line: "FX 1 115").prefix(2), ["OK FX 1 115", "EV FX 1 115"])
        XCTAssertEqual(p.handle(line: "DEL 115"), ["ERR BUSY effect-loaded-in-a-slot"])
        p.settle()
        _ = p.handle(line: "FX 1 0")
        XCTAssertEqual(p.handle(line: "DEL 115"), ["OK DEL 115"])
    }

    func testMockBridge() {
        var b = MockBridge()
        XCTAssertEqual(b.fromUART("VER seed3 0.1.0"), ["VER seed3 0.1.0 esp32 0.1.0"])
        XCTAssertEqual(b.fromUART("VER seed3 0.1.0 esp32 9.9.9"), ["VER seed3 0.1.0 esp32 9.9.9"], "never append twice")
        let r = b.fromBLE(Data("ESP?\r\nPING\n".utf8))
        XCTAssertEqual(r.toBLE, ["ESP 0.1.0 -61"])
        XCTAssertEqual(r.toUART, ["PING"])
        b.connected = false
        XCTAssertEqual(b.fromUART("EV TAP 500"), [])
        XCTAssertEqual(MockBridge(mtu: 23).packets(for: "0123456789012345678901234\n").map(\.count), [20, 6])
    }

    func testEveryBuiltInLineFitsTheLimit() {
        var p = MockPedal()
        for cmd in ["PING", "VER?", "FXLIST", "FX?", "STATE?", "MAP?", "KNOBS?", "SWMODE?", "PRIMS"]
            + V1Effects.all.map({ "PARAMS \($0.id)" }) {
            for line in p.handle(line: cmd) {
                XCTAssertLessThanOrEqual(line.utf8.count + 1, PedalProtocol.maxLineBytes, line)
                if case .malformed(_, let reason) = LineParser.parse(line) { XCTFail("\(line): \(reason)") }
            }
        }
    }

    // MARK: Graphs

    func testCRC32CheckValue() {
        XCTAssertEqual(CRC32.checksum("123456789"), 0xCBF4_3926)
        XCTAssertEqual(CRC32.hex(0xCBF4_3926), "cbf43926")
        XCTAssertEqual(CRC32.checksum(Data()), 0)
    }

    func testExamplesValidate() {
        for g in GraphExamples.all {
            let r = GraphValidator.validate(g, catalogue: .bundled)
            XCTAssertTrue(r.isValid, "\(g.name): \(r.errors.map(\.message))")
            XCTAssertTrue(r.warnings.isEmpty, "\(g.name): \(r.warnings.map(\.message))")
            XCTAssertLessThanOrEqual(r.cost, PrimitiveCatalogue.bundled.budget)
        }
        XCTAssertEqual(GraphValidator.validate(GraphExamples.wobbleVerb, catalogue: .bundled).cost, 58)
        XCTAssertEqual(GraphValidator.validate(GraphExamples.tremolo, catalogue: .bundled).cost, 3)
        // v1.1 examples; costs as primitives.json's builtin table (Phaser 17, EQ 11, Comp 4, Boost 7).
        XCTAssertEqual(GraphValidator.validate(GraphExamples.phaser, catalogue: .bundled).cost, 17)
        XCTAssertEqual(GraphValidator.validate(GraphExamples.eq3, catalogue: .bundled).cost, 11)
        XCTAssertEqual(GraphValidator.validate(GraphExamples.compressor, catalogue: .bundled).cost, 4)
        XCTAssertEqual(GraphValidator.validate(GraphExamples.boost, catalogue: .bundled).cost, 7)
        XCTAssertEqual(GraphValidator.validate(GraphExamples.wah, catalogue: .bundled).cost, 6)
        XCTAssertEqual(GraphExamples.eq3.params.count, 5, "MidFreq is the fifth knob (MAP / expression pedal only)")
        XCTAssertEqual(GraphExamples.expressionParamName(of: GraphExamples.wah), "Sweep")
        XCTAssertNil(GraphExamples.expressionParamName(of: GraphExamples.boost))
    }

    /// EFFECT_GRAPH.md "Tremolo, the right way": the LFO must stay at or below zero.
    func testTremoloExampleModulatesBelowUnity() {
        let t = GraphExamples.tremolo
        let lfo = t.nodes.first { $0.type == "lfo" }!
        XCTAssertEqual(lfo.params["depth"]?.number, 0.3)
        XCTAssertEqual(lfo.params["offset"]?.number, -0.3)
        let depth = t.params.first { $0.name == "Depth" }!
        XCTAssertEqual(depth.defaultValue, 60)
        XCTAssertEqual(depth.targets.map(\.param), ["depth", "offset"], "one Depth knob, two targets")
        XCTAssertEqual(depth.targets.map { $0.scale ?? 0 }, [0.005, -0.005])
        // Same shape as the firmware doc's JSON (node params, targets), byte for byte on the wire keys.
        let wire = String(decoding: try! t.wireData(), as: UTF8.self)
        XCTAssertTrue(wire.contains(#""depth":0.3"#) && wire.contains(#""offset":-0.3"#))
        XCTAssertTrue(wire.contains(#"{"node":"lfo","param":"depth","scale":0.005},{"node":"lfo","param":"offset","scale":-0.005}"#))
    }

    func testDbCurveAndUnknownCurveInGraphs() throws {
        let cat = PrimitiveCatalogue.bundled
        // Boost's Gain uses db and validates.
        XCTAssertEqual(GraphExamples.boost.params.first?.curve, .db)
        XCTAssertTrue(GraphValidator.validate(GraphExamples.boost, catalogue: cat).isValid)
        // An unknown curve word decodes (kept aside) and fails validation with the firmware's reason.
        let json = #"{"schema":1,"name":"Bad","nodes":[{"id":"g","type":"gain"}],"connections":[{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}],"params":[{"name":"X","min":0,"max":1,"curve":"sqrt","targets":[{"node":"g","param":"gain"}]}]}"#
        let g = try EffectGraph.decode(Data(json.utf8))
        XCTAssertEqual(g.params[0].unknownCurve, "sqrt")
        XCTAssertEqual(g.params[0].curve, .lin)
        let r = GraphValidator.validate(g, catalogue: cat)
        XCTAssertFalse(r.isValid)
        XCTAssertEqual(r.firstErrorReason, "BAD_PARAM X curve")
        XCTAssertTrue(String(decoding: try g.wireData(), as: UTF8.self).contains(#""curve":"sqrt""#), "round-trips as found")
        // An enum knob (values list) does not write a curve word; a values list alone reads as enum.
        let stages = GraphExamples.phaser.params.last!
        XCTAssertEqual(stages.curve, .enum)
        let wire = String(decoding: try GraphExamples.phaser.wireData(), as: UTF8.self)
        XCTAssertFalse(wire.contains(#""curve":"enum""#))
        XCTAssertTrue(wire.contains(#""values":["4","6","8"]"#))
        let back = try EffectGraph.decode(try GraphExamples.phaser.wireData())
        XCTAssertEqual(back.params.last?.curve, .enum)
        // gain up to 10 and filter allpass are accepted (v1.1 catalogue).
        var loud = GraphExamples.boost
        loud.nodes[0].params["gain"] = .number(10)
        XCTAssertTrue(GraphValidator.validate(loud, catalogue: cat).isValid)
        loud.nodes[0].params["gain"] = .number(11)
        XCTAssertFalse(GraphValidator.validate(loud, catalogue: cat).isValid)
        var ap = GraphExamples.wah
        ap.nodes[0].params["type"] = .string("allpass")
        XCTAssertTrue(GraphValidator.validate(ap, catalogue: cat).isValid)
        // The catalogue knows the five new primitives.
        for t in ["phaser", "peq", "shelf", "comp", "gate"] { XCTAssertNotNil(cat.primitive(t), t) }
        XCTAssertEqual(cat.primitive("gain")?.param(named: "gain")?.max, 10)
    }

    func testValidatorFindsProblemsWithFirmwareReasons() {
        let cat = PrimitiveCatalogue.bundled
        var g = GraphExamples.wobbleVerb
        g.nodes[1].type = "warp"
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "UNKNOWN_NODE warp")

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
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "BUDGET 103 100")

        g = GraphExamples.wobbleVerb
        g.name = "Has Space"
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "SCHEMA name")

        g = GraphExamples.wobbleVerb
        g.params[0].targets = [.init(node: "lfo", param: "shape")]
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "BAD_PARAM lfo.shape")

        g = GraphExamples.wobbleVerb
        g.tempo = .init(param: "Mix", divisions: [1])
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "SCHEMA tempo-unit")

        g = GraphExamples.wobbleVerb
        for i in 0..<12 { g.nodes.append(.init(id: "g\(i)", type: "gain")) }
        XCTAssertEqual(GraphValidator.validate(g, catalogue: cat).firstErrorReason, "TOO_MANY_NODES")

        g = GraphExamples.wobbleVerb
        g.connections.removeAll { $0.to == "out" }
        let silent = GraphValidator.validate(g, catalogue: cat)
        XCTAssertTrue(silent.isValid, "the firmware accepts a graph with nothing on out; we only warn")
        XCTAssertTrue(silent.warnings.contains { $0.message.contains("out") })

        g = GraphExamples.tremolo
        g.connections.removeAll { $0.from == "in" }
        let r = GraphValidator.validate(g, catalogue: cat)
        XCTAssertTrue(r.isValid)
        XCTAssertFalse(r.warnings.isEmpty, "silent input should warn")
    }

    func testGraphCodableRoundTripAndWireForm() throws {
        let g = GraphExamples.wobbleVerb
        let file = try g.fileData()
        XCTAssertEqual(try EffectGraph.decode(file), g)
        let wire = try g.wireData()
        let text = String(decoding: wire, as: UTF8.self)
        XCTAssertFalse(text.contains(" "), "wire JSON must be compact")
        XCTAssertTrue(text.hasPrefix("{\"connections\":"), "keys must be sorted: \(text.prefix(40))")
        XCTAssertFalse(text.contains("\"title\"") || text.contains("\"created\""), "wire form carries no phone-side metadata")
        XCTAssertEqual(try EffectGraph.decode(wire).wireData(), wire, "wire form round-trips byte-for-byte")
        XCTAssertEqual(try EffectGraph.decode(wire).nodes, g.nodes)
        // Lenient decoding: missing id and bool param values.
        let loose = """
        {"name":"X","nodes":[{"id":"g","type":"gain","params":{"gain":true}}],"connections":[{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}],"params":[]}
        """
        let lg = try EffectGraph.decode(Data(loose.utf8))
        XCTAssertEqual(lg.nodes[0].params["gain"], .number(1))
        XCTAssertEqual(lg.schema, 1)
        XCTAssertTrue(GraphValidator.validate(lg, catalogue: .bundled).isValid)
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

    // MARK: Console / policy / settings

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

    func testSettingsRoundTripAndTolerance() throws {
        var s = AppSettings()
        s.useSimulator = false
        s.lastDeviceName = "BTPedal-3F2A"
        s.knobMapPresets["1-3"] = ["0:0", "0:1", "1:0", "-"]
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), s)
        // Unknown and missing keys keep defaults.
        let partial = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"useSimulator":false,"future":1}"#.utf8))
        XCTAssertFalse(partial.useSimulator)
        XCTAssertEqual(partial.transport, .bluetooth, "legacy useSimulator=false means Bluetooth")
        XCTAssertEqual(partial.reconnectPolicy, .default)
        // The transport choice and the virtual endpoint round-trip; the legacy key is not written.
        s.transport = .virtual
        s.virtualHost = "192.168.1.20"
        s.virtualPort = 7331
        let json = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
        XCTAssertTrue(json.contains(#""transport":"virtual""#))
        XCTAssertFalse(json.contains("useSimulator"))
        let back = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(back.transport, .virtual)
        XCTAssertEqual(back.virtualHost, "192.168.1.20")
        XCTAssertFalse(back.useSimulator)
        XCTAssertEqual(AppSettings().transport, .demo)
    }

    func testFirmwareErrorsHaveFriendlyText() {
        XCTAssertEqual(SessionError.pedalError(code: "BUSY", text: "slot-switching").errorDescription,
                       "The pedal is still switching that slot's effect — try again in a moment.")
        XCTAssertEqual(PedalErrorText.explain(code: "ZZZ", text: "whatever"), "Pedal says ZZZ: whatever")
        XCTAssertEqual(PedalErrorText.explain(code: "BUSY", text: ""), "Pedal says BUSY")
        XCTAssertTrue(PedalErrorText.explain(code: "GRAPH", text: "BUDGET 110 100").contains("110"))
        XCTAssertEqual(GraphIssue.describe(reason: "UNKNOWN_NODE warp"), "unknown primitive type “warp”")
        XCTAssertEqual(GraphIssue.describe(reason: "SOMETHING_NEW x"), "SOMETHING_NEW x")
    }
}
