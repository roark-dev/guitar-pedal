import Foundation
import XCTest
@testable import PedalCore

/// Unit tests beyond the vectors: edge cases of the assembler, parser, commands, model.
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

    func testAssemblerReset() {
        var a = LineAssembler()
        _ = a.feed("PAR")
        a.reset()
        XCTAssertEqual(a.feed("PONG\n"), ["PONG"])
    }

    // MARK: Parser

    func testParserTrimsTerminators() {
        XCTAssertEqual(LineParser.parse("PONG\r\n"), .reply(.pong))
        XCTAssertEqual(LineParser.parse("PONG\n"), .reply(.pong))
    }

    func testParserIsCaseSensitive() {
        XCTAssertEqual(LineParser.parse("pong"), .reply(.unknown(keyword: "pong", args: [])))
        XCTAssertEqual(LineParser.parse("ev KNOB 1 2"), .reply(.unknown(keyword: "ev", args: ["KNOB", "1", "2"])))
    }

    func testParserVersionPairsAnyOrder() {
        XCTAssertEqual(LineParser.parse("VER esp32 0.1.0 seed3 1.0.0"),
                       .reply(.version([VersionEntry(board: "esp32", semver: "0.1.0"),
                                        VersionEntry(board: "seed3", semver: "1.0.0")])))
    }

    func testParserErrorTextKeepsSpaces() {
        XCTAssertEqual(LineParser.parse("ERR BADARG knob must be 1-3"),
                       .reply(.error(code: "BADARG", text: "knob must be 1-3")))
        XCTAssertEqual(LineParser.parse("ERR BUSY"), .reply(.error(code: "BUSY", text: "")))
    }

    func testParserPlusSignAccepted() {
        // Int("+5") parses in Swift; the Python reference matches this.
        XCTAssertEqual(LineParser.parse("EV KNOB 1 +5"), .event(.knob(knob: 1, value: 5)))
    }

    // MARK: Semver

    func testSemver() {
        XCTAssertEqual(Semver("1.2.3")?.major, 1)
        XCTAssertEqual(Semver("1.2.3")?.minor, 2)
        XCTAssertEqual(Semver("1.2.3")?.patch, 3)
        XCTAssertEqual(Semver("v2.0")?.major, 2)
        XCTAssertEqual(Semver("1.0.0-rc.1+build5")?.major, 1)
        XCTAssertEqual(Semver("10")?.major, 10)
        XCTAssertNil(Semver("abc"))
        XCTAssertNil(Semver(""))
        XCTAssertNil(Semver("-1.0"))
    }

    // MARK: Command

    func testCommandLines() throws {
        XCTAssertEqual(Command.ping.line, "PING")
        XCTAssertEqual(Command.map(knob: 2, param: 1).line, "MAP 2 1")
        XCTAssertEqual(String(decoding: try Command.esp.encoded(), as: UTF8.self), "ESP?\n")
    }

    func testCommandValidation() {
        XCTAssertThrowsError(try Command.map(knob: 0, param: 0).encoded())
        XCTAssertThrowsError(try Command.map(knob: 5, param: 0).encoded())
        XCTAssertThrowsError(try Command.map(knob: 1, param: -2).encoded())
        XCTAssertNoThrow(try Command.map(knob: 4, param: -1).encoded())
        XCTAssertThrowsError(try Command.loadEffect(id: -1).encoded())
        XCTAssertThrowsError(try Command.raw("").encoded())
        XCTAssertThrowsError(try Command.raw(String(repeating: "x", count: 64)).encoded())
        XCTAssertNoThrow(try Command.raw(String(repeating: "x", count: 63)).encoded())
        XCTAssertThrowsError(try Command.raw("a\nb").encoded())
        XCTAssertThrowsError(try Command.raw("PÏNG").encoded())
    }

    func testCommandParsingFromConsoleText() {
        XCTAssertEqual(Command(parsing: "PING"), .ping)
        XCTAssertEqual(Command(parsing: "  MAP 2 1 \n"), .map(knob: 2, param: 1))
        XCTAssertEqual(Command(parsing: "MAP 2 -1"), .map(knob: 2, param: -1))
        XCTAssertEqual(Command(parsing: "FX 3"), .loadEffect(id: 3))
        XCTAssertEqual(Command(parsing: "FX?"), .currentEffect)
        XCTAssertEqual(Command(parsing: "PARAMS 2"), .params(effectID: 2))
        XCTAssertEqual(Command(parsing: "FX x"), .raw("FX x"))
        XCTAssertEqual(Command(parsing: "hello there"), .raw("hello there"))
        XCTAssertEqual(Command(parsing: "MAP 1"), .raw("MAP 1"))
    }

    func testExpectations() {
        XCTAssertEqual(Command.effectList.expectation, .multi(itemKeyword: "FXL"))
        XCTAssertEqual(Command.params(effectID: 1).expectation, .multi(itemKeyword: "PRM"))
        XCTAssertEqual(Command.loadEffect(id: 1).expectation, .single(keywords: ["OK"]))
        XCTAssertEqual(Command.raw("x").expectation, .none)
        XCTAssertGreaterThan(Command.effectList.defaultTimeout, Command.ping.defaultTimeout)
    }

    // MARK: ReplyCollector

    func testCollectorMulti() {
        var c = ReplyCollector(command: .effectList)
        XCTAssertEqual(c.accept(.effectListItem(EffectSummary(id: 0, name: "Bypass", paramCount: 0))), .needMore)
        XCTAssertEqual(c.accept(.effectListItem(EffectSummary(id: 1, name: "Delay", paramCount: 4))), .needMore)
        XCTAssertEqual(c.accept(.pong), .unexpected(.pong))
        guard case .complete(.effectList(let list)) = c.accept(.end) else {
            return XCTFail("expected completion")
        }
        XCTAssertEqual(list.map(\.name), ["Bypass", "Delay"])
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
        m.apply(.maps([0, 1, 2, 3]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.knobValues.count, 4)
        m.apply(.maps([0, 1, 2]), for: .mapQuery)
        XCTAssertEqual(m.knobCount, 3)
        XCTAssertEqual(m.knobMap, [0, 1, 2])
    }

    func testModelKnobsInterpretation() {
        var m = PedalModel()
        // 3 knobs known, 4 values → 4th is the expression pedal.
        m.apply(.knobs([1, 2, 3, 4]), for: .knobs)
        XCTAssertEqual(m.knobValues, [1, 2, 3])
        XCTAssertEqual(m.expression, 4)
        // 5 values → four knobs + expression.
        m.apply(.knobs([1, 2, 3, 4, 5]), for: .knobs)
        XCTAssertEqual(m.knobCount, 4)
        XCTAssertEqual(m.knobValues, [1, 2, 3, 4])
        XCTAssertEqual(m.expression, 5)
        // Four knobs known, 4 values → no expression.
        m.apply(.knobs([9, 9, 9, 9]), for: .knobs)
        XCTAssertEqual(m.knobValues, [9, 9, 9, 9])
        XCTAssertNil(m.expression)
    }

    func testModelClampsValues() {
        var m = PedalModel()
        m.apply(.knob(knob: 1, value: 5000))
        XCTAssertEqual(m.value(forKnob: 1), 1000)
        m.apply(.knobs([0, 1001, 500]), for: .knobs)
        XCTAssertEqual(m.knobValues, [0, 1000, 500])
    }

    func testModelReadouts() {
        var m = PedalModel.previewConnected
        m.knobMap = [0, 3, -1]
        let k = m.knobs
        XCTAssertEqual(k.count, 3)
        XCTAssertEqual(k[0].paramName, "Time")
        XCTAssertEqual(k[0].unit, "ms")
        XCTAssertEqual(k[1].paramName, "Tone")
        XCTAssertNil(k[2].paramName)
        XCTAssertFalse(k[2].isAssigned)
        XCTAssertEqual(k[2].label, "Unassigned")
        XCTAssertEqual(KnobReadout(number: 1, paramIndex: 0, paramName: "x", unit: nil, value: 512).percentText, "51%")
        XCTAssertEqual(m.tempoBPM.map { Int($0.rounded()) }, 120)
    }

    func testModelEffectNameFallsBackToList() {
        var m = PedalModel()
        m.apply(.effectList(V1Effects.all.map(\.summary)), for: .effectList)
        m.apply(.effectChanged(id: 4))
        XCTAssertEqual(m.currentEffectName, "Overdrive")
        m.apply(.currentEffect(id: 7, name: "Secret"), for: .currentEffect)
        XCTAssertEqual(m.currentEffectName, "Secret")
        m.apply(.effectChanged(id: 8))
        XCTAssertEqual(m.currentEffectName, "—")
    }

    func testModelOKUsesEcho() {
        var m = PedalModel()
        m.apply(.ok(args: ["FX", "3"]), for: .loadEffect(id: 3))
        XCTAssertEqual(m.currentEffectID, 3)
        m.apply(.ok(args: []), for: .loadEffect(id: 2))
        XCTAssertEqual(m.currentEffectID, 2)
        m.apply(.ok(args: ["MAP", "2", "1"]), for: .map(knob: 2, param: 1))
        XCTAssertEqual(m.knobMap[1], 1)
    }

    func testModelStateDoesNotShrinkFourKnobMap() {
        var m = PedalModel()
        m.apply(.maps([0, 1, 2, 3]), for: .mapQuery)
        m.apply(.state(StateSnapshot(effectID: 1, bypass: true, tempoMS: 400, map: [2, 1, 0])), for: .state)
        XCTAssertEqual(m.knobMap, [2, 1, 0, 3])
        XCTAssertTrue(m.bypass)
        XCTAssertEqual(m.tempoMS, 400)
        XCTAssertTrue(m.hasSnapshot)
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

    func testMockPedalMapResetOnLoad() {
        var p = MockPedal()
        XCTAssertEqual(p.handle(line: "MAP 1 3"), ["OK MAP 1 3", "EV MAP 1 3"])
        XCTAssertEqual(p.handle(line: "FX 3"), ["OK FX 3", "EV FX 3"])
        XCTAssertEqual(p.state.map, [0, 1, 2])
        p.options.emitsMapEventsOnLoad = true
        XCTAssertEqual(p.handle(line: "FX 0"), ["OK FX 0", "EV FX 0", "EV MAP 1 -1", "EV MAP 2 -1", "EV MAP 3 -1"])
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

    func testMockPedalKnobEventsDedupeAndClamp() {
        var p = MockPedal()
        XCTAssertEqual(p.turnKnob(1, to: 2000), ["EV KNOB 1 1000"])
        XCTAssertEqual(p.turnKnob(1, to: 1000), [])
        XCTAssertEqual(p.turnKnob(4, to: 10), [])
        XCTAssertEqual(p.toggleBypass(), ["EV BYPASS 1"])
        XCTAssertEqual(p.tap(tempoMS: 500), ["EV TAP 500"])
    }

    func testEveryV1LineFitsTheLimit() {
        var p = MockPedal()
        var longest = 0
        for cmd in ["PING", "VER?", "FXLIST", "FX?", "STATE?", "MAP?", "KNOBS?", "ESP?"] + V1Effects.all.map { "PARAMS \($0.id)" } {
            for line in p.handle(line: cmd) {
                longest = max(longest, line.utf8.count + 1)
                XCTAssertLessThanOrEqual(line.utf8.count + 1, PedalProtocol.maxLineBytes, line)
            }
        }
        XCTAssertGreaterThan(longest, 0)
        for fx in V1Effects.all {
            XCTAssertTrue(PedalProtocol.isValidName(fx.name), fx.name)
            for prm in fx.params {
                XCTAssertTrue(PedalProtocol.isValidName(prm.name), prm.name)
                XCTAssertTrue(PedalProtocol.isValidName(prm.unit), prm.unit)
            }
        }
    }

    // MARK: Console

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
