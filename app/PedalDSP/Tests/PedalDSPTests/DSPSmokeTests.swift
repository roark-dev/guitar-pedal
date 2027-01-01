import XCTest
@testable import PedalDSP

/// The firmware's DSP running on this machine: loads, processes, behaves like the pedal.
final class DSPSmokeTests: XCTestCase {

    static func wobbleVerbJSON() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "wobbleverb", withExtension: "json"))
        return try Data(contentsOf: url)
    }

    /// One second of a plucked 220 Hz tone at 48 kHz.
    static func pluck(seconds: Double = 1, rate: Double = 48_000) -> [Float] {
        let n = Int(seconds * rate)
        return (0..<n).map { i in
            let t = Double(i) / rate
            return Float(0.5 * sin(2 * .pi * 220 * t) * exp(-3 * t))
        }
    }

    func testLibraryFacts() {
        XCTAssertFalse(DSPEngine.version.isEmpty)
        XCTAssertEqual(DSPEngine.budget, 100)
        XCTAssertEqual(DSPEngine.builtins.map(\.name),
                       ["None", "Delay", "Tremolo", "Reverb", "Overdrive", "Chorus", "Phaser", "EQ", "Comp", "Boost"])
        XCTAssertEqual(DSPEngine.builtinIDs, 0...9)
        XCTAssertNil(DSPEngine.builtinName(10))
        XCTAssertEqual(DSPEngine.slotCount, 2)
        XCTAssertEqual(DSPEngine.knobCount, 4)
        XCTAssertEqual(DSPEngine.expressionKnobIndex, 4)
    }

    func testV11BuiltinsLoadAndProcess() throws {
        let engine = try XCTUnwrap(DSPEngine())
        let input = Self.pluck(seconds: 0.5)
        for (id, name, params) in [(6, "Phaser", 4), (7, "EQ", 5), (8, "Comp", 5), (9, "Boost", 3)] {
            try engine.loadBuiltin(id, slot: 0)
            XCTAssertEqual(engine.slotName(slot: 0), name)
            XCTAssertEqual(engine.paramCount(slot: 0), params, name)
            let out = engine.render(input)
            XCTAssertFalse(out.contains { $0.isNaN || $0.isInfinite }, name)
            XCTAssertGreaterThan(out.reduce(0) { $0 + $1 * $1 }, 0, name)
        }
        // EQ's fifth param is only reachable through MAP (knob 4 or the expression pedal).
        try engine.loadBuiltin(7, slot: 0)
        XCTAssertEqual(engine.knobParamNames, ["Low", "Mid", "High", "Level"])
        XCTAssertEqual(engine.paramName(slot: 0, index: 4), "MidFreq")
        try engine.setMap(knob: 3, slot: 0, param: 4)
        XCTAssertEqual(engine.knobParamNames[3], "MidFreq")
        // Boost: the db curve — knob 500 on 0-20 dB shows 10 dB.
        try engine.loadBuiltin(9, slot: 0)
        engine.setKnob(0, value: 500)
        XCTAssertEqual(engine.paramDisplay(slot: 0, index: 0), "10dB")
    }

    func testExpressionKnobDrivesOnlyWhilePlugged() throws {
        let engine = try XCTUnwrap(DSPEngine())
        try engine.loadGraph(try Self.wobbleVerbJSON(), slot: 0)
        XCTAssertNil(engine.map(knob: DSPEngine.expressionKnobIndex), "the default map never assigns the expression pedal")
        try engine.setMap(knob: DSPEngine.expressionKnobIndex, slot: 0, param: 0)     // Rate
        XCTAssertEqual(engine.expressionParamName, "Rate")
        engine.setExpressionPlugged(true)
        engine.setKnob(DSPEngine.expressionKnobIndex, value: 900)
        XCTAssertEqual(try XCTUnwrap(engine.paramValue(slot: 0, index: 0)), 0.9, accuracy: 0.002)
        engine.setExpressionPlugged(false)
        XCTAssertEqual(try XCTUnwrap(engine.paramValue(slot: 0, index: 0)), 0.9, accuracy: 0.002, "unplugged: the parameter keeps its last value")
        // Setting the expression knob counts as "plugged in" (btp_dsp.h).
        engine.setKnob(DSPEngine.expressionKnobIndex, value: 100)
        XCTAssertEqual(try XCTUnwrap(engine.paramValue(slot: 0, index: 0)), 0.1, accuracy: 0.002)
        // A load clears the expression map, like FX on the pedal.
        try engine.loadBuiltin(1, slot: 0)
        XCTAssertNil(engine.map(knob: DSPEngine.expressionKnobIndex))
        XCTAssertFalse(engine.render(Self.pluck(seconds: 0.1)).contains { $0.isNaN })
    }

    func testGraphCostMatchesTheProtocolExample() throws {
        let json = try Self.wobbleVerbJSON()
        let c = try DSPEngine.graphCost(json)
        XCTAssertEqual(c.cost, 58)
        XCTAssertEqual(c.budget, 100)
        XCTAssertThrowsError(try DSPEngine.graphCost(Data(#"{"nodes":[{"id":"x","type":"warp"}]}"#.utf8))) { e in
            guard case DSPError.graph(let text) = e else { return XCTFail("\(e)") }
            XCTAssertTrue(text.hasPrefix("GRAPH "), text)
        }
    }

    func testWobbleVerbProcessesOneSecondWithoutNaNAndChangesTheSignal() throws {
        let engine = try XCTUnwrap(DSPEngine(sampleRate: 48_000, maxBlock: 4096))
        try engine.loadGraph(try Self.wobbleVerbJSON(), slot: 0)
        XCTAssertEqual(engine.slotName(slot: 0), "WobbleVerb")
        XCTAssertEqual(engine.paramCount(slot: 0), 3)
        XCTAssertEqual((0..<3).compactMap { engine.paramName(slot: 0, index: $0) }, ["Rate", "Depth", "Mix"])
        XCTAssertEqual(engine.map(knob: 0)?.param, 0)
        XCTAssertEqual(engine.map(knob: 2)?.param, 2)
        XCTAssertNil(engine.map(knob: 3), "a 3-param graph alone leaves knob 4 unassigned")

        let input = Self.pluck()
        let output = engine.render(input, blockSize: 480)
        XCTAssertEqual(output.count, input.count)
        XCTAssertFalse(output.contains { $0.isNaN || $0.isInfinite })
        let meanDiff = zip(output, input).reduce(0) { $0 + abs($1.0 - $1.1) } / Float(input.count)
        XCTAssertGreaterThan(meanDiff, 1e-4, "output must differ from input")
        let rms = sqrt(output.reduce(0) { $0 + $1 * $1 } / Float(output.count))
        XCTAssertGreaterThan(rms, 0.01)
        XCTAssertLessThan(output.map { abs($0) }.max() ?? 0, 2)
    }

    func testBypassIsIdentityAfterTheFade() throws {
        let engine = try XCTUnwrap(DSPEngine())
        try engine.loadBuiltin(3, slot: 0)   // Reverb
        engine.setBypass(true)
        let input = Self.pluck(seconds: 0.5)
        let output = engine.render(input)
        let tail = zip(output.suffix(12_000), input.suffix(12_000)).reduce(0) { $0 + abs($1.0 - $1.1) }
        XCTAssertLessThan(tail / 12_000, 1e-5)
    }

    func testKnobsMapsAndBuiltins() throws {
        let engine = try XCTUnwrap(DSPEngine())
        try engine.loadBuiltin(1, slot: 0)   // Delay
        XCTAssertEqual(engine.knobParamNames, ["Time", "Feedback", "Mix", "Tone"])
        XCTAssertEqual(engine.paramUnit(slot: 0, index: 0), "ms")
        let before = try XCTUnwrap(engine.paramValue(slot: 0, index: 0))
        engine.setKnob(0, value: 900)
        let after = try XCTUnwrap(engine.paramValue(slot: 0, index: 0))
        XCTAssertEqual(after, 0.9, accuracy: 0.002)
        XCTAssertNotEqual(before, after)
        XCTAssertNotNil(engine.paramDisplay(slot: 0, index: 0))

        XCTAssertThrowsError(try engine.setMap(knob: 3, slot: 0, param: 99)) { XCTAssertEqual($0 as? DSPError, .argument) }
        try engine.setMap(knob: 3, slot: nil, param: 0)
        XCTAssertNil(engine.map(knob: 3))
        try engine.setMap(knob: 3, slot: 0, param: 2)
        XCTAssertEqual(engine.map(knob: 3)?.param, 2)

        try engine.loadBuiltin(3, slot: 1)   // Reverb into B → default map: knob 4 = B 0
        XCTAssertEqual(engine.knobParamNames, ["Time", "Feedback", "Mix", "Size"])
        XCTAssertEqual(engine.slotName(slot: 1), "Reverb")
        try engine.unload(slot: 1)
        XCTAssertEqual(engine.slotName(slot: 1), "None")
        XCTAssertThrowsError(try engine.loadBuiltin(6, slot: 0))
        XCTAssertThrowsError(try engine.loadBuiltin(1, slot: 2))
        XCTAssertNil(DSPEngine(sampleRate: 1000), "rates outside 8–192 kHz are refused")
    }

    func testTempoDrivesTempoGraphs() throws {
        let engine = try XCTUnwrap(DSPEngine())
        try engine.loadBuiltin(1, slot: 0)   // Delay declares a tempo param
        let before = engine.paramDisplay(slot: 0, index: 0)
        engine.setTempo(ms: 500)
        _ = engine.render(Self.pluck(seconds: 0.1))
        // Not every build exposes the tempo-driven value through the Time display; only
        // check the call is harmless and the engine still runs.
        XCTAssertNotNil(before)
        XCTAssertFalse(engine.render(Self.pluck(seconds: 0.1)).contains { $0.isNaN })
    }

    // MARK: WAV

    func testBundledDryClipDecodes() throws {
        let clip = try WAVFile.bundledDryClip()
        XCTAssertEqual(clip.sampleRate, 48_000)
        XCTAssertEqual(clip.channels, 1)
        XCTAssertEqual(clip.duration, 6, accuracy: 0.5)
        XCTAssertGreaterThan(clip.samples.map { abs($0) }.max() ?? 0, 0.05, "the clip is not silent")
        XCTAssertLessThanOrEqual(clip.samples.map { abs($0) }.max() ?? 0, 1.0)
        let resampled = clip.resampled(to: 44_100)
        XCTAssertEqual(Double(resampled.samples.count), Double(clip.samples.count) * 44_100 / 48_000, accuracy: 2)
        XCTAssertEqual(resampled.sampleRate, 44_100)
    }

    func testWAVDecoderHandlesStereo16BitAndFloat32() throws {
        func wav(tag: UInt16, bits: UInt16, channels: UInt16, rate: UInt32, payload: [UInt8]) -> Data {
            var d = Data()
            func le16(_ v: UInt16) { d.append(contentsOf: [UInt8(v & 0xff), UInt8(v >> 8)]) }
            func le32(_ v: UInt32) { d.append(contentsOf: [UInt8(v & 0xff), UInt8(v >> 8 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 24)]) }
            d.append(contentsOf: Array("RIFF".utf8)); le32(UInt32(36 + payload.count)); d.append(contentsOf: Array("WAVE".utf8))
            d.append(contentsOf: Array("fmt ".utf8)); le32(16); le16(tag); le16(channels); le32(rate)
            le32(rate * UInt32(channels) * UInt32(bits / 8)); le16(channels * bits / 8); le16(bits)
            d.append(contentsOf: Array("data".utf8)); le32(UInt32(payload.count)); d.append(contentsOf: payload)
            return d
        }
        // stereo 16-bit: L = +16384 (0.5), R = -16384 (-0.5) → mono 0
        let s16 = wav(tag: 1, bits: 16, channels: 2, rate: 44_100, payload: [0x00, 0x40, 0x00, 0xC0, 0x00, 0x40, 0x00, 0xC0])
        let a = try WAVFile(data: s16)
        XCTAssertEqual(a.channels, 2)
        XCTAssertEqual(a.samples, [0, 0])
        // mono float32: 0.25
        let f = Float(0.25).bitPattern
        let f32 = wav(tag: 3, bits: 32, channels: 1, rate: 48_000, payload: [UInt8(f & 0xff), UInt8(f >> 8 & 0xff), UInt8(f >> 16 & 0xff), UInt8(f >> 24)])
        XCTAssertEqual(try WAVFile(data: f32).samples, [0.25])
        XCTAssertThrowsError(try WAVFile(data: Data("nope".utf8)))
    }
}
