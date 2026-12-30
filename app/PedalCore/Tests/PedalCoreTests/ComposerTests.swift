import XCTest
@testable import PedalCore

/// The composer without a language model: backend selection and its reporting, the
/// canned backend, the engine's validate-and-retry loop, iteration diffs, and the prompt
/// that the on-device model receives. The FoundationModels backend itself can only be
/// exercised on a device with Apple Intelligence (see SETUP-MAC.md §6).
@MainActor
final class ComposerTests: XCTestCase {

    // MARK: Preference + status

    func testPreferenceParsesLegacyValues() {
        XCTAssertEqual(ComposerPreference(stored: "auto"), .auto)
        XCTAssertEqual(ComposerPreference(stored: "fake"), .canned)
        XCTAssertEqual(ComposerPreference(stored: "canned"), .canned)
        XCTAssertEqual(ComposerPreference(stored: "onDevice"), .onDevice)
        XCTAssertEqual(ComposerPreference(stored: "garbage"), .auto)
        var s = AppSettings()
        s.composerPreference = .canned
        XCTAssertEqual(s.composerBackend, "canned")
    }

    func testCannedPreferenceNeverUsesTheModel() {
        let (backend, status) = ComposerBackends.resolve(.canned)
        XCTAssertTrue(backend is FakeBackend)
        XCTAssertTrue(status.usingCanned)
        XCTAssertFalse(status.usingOnDevice)
        XCTAssertEqual(status.headline, "Canned answers (your choice)")
        XCTAssertTrue(status.detail.hasPrefix("You chose canned answers."))
    }

    func testAutoAlwaysYieldsAUsableBackendAndSaysWhy() {
        let (backend, status) = ComposerBackends.resolve(.auto)
        XCTAssertNil(backend.availabilityNote, "auto must never hand the UI an unusable backend")
        XCTAssertEqual(status.onDevice, ComposerBackends.onDeviceState())
        if status.usingOnDevice {
            XCTAssertEqual(status.headline, backend.name)
        } else {
            XCTAssertTrue(status.usingCanned)
            XCTAssertTrue(status.headline.hasPrefix("Canned answers — "), status.headline)
            XCTAssertTrue(status.detail.contains("Falling back to canned answers"), status.detail)
        }
    }

    func testOnDevicePreferenceDoesNotFallBack() {
        let (backend, status) = ComposerBackends.resolve(.onDevice)
        if status.onDevice.isAvailable {
            XCTAssertTrue(status.usingOnDevice)
        } else {
            XCTAssertTrue(backend is UnavailableBackend)
            XCTAssertFalse(status.usingCanned)
            XCTAssertEqual(backend.availabilityNote, status.onDevice.reason)
            XCTAssertTrue(status.headline.hasPrefix("Composer unavailable"))
        }
    }

    func testEveryUnavailabilityHasPlainWords() {
        let states: [OnDeviceModelState] = [.available, .notCompiledIn, .osTooOld, .appleIntelligenceOff,
                                            .modelDownloading, .deviceNotEligible, .unknown("x")]
        for st in states {
            XCTAssertFalse(st.reason.isEmpty)
            XCTAssertFalse(st.shortReason.isEmpty)
            for pref in ComposerPreference.allCases {
                let status = ComposerStatus(preference: pref, onDevice: st, activeName: "n",
                                            usingOnDevice: st.isAvailable && pref != .canned,
                                            usingCanned: pref == .canned || !st.isAvailable)
                XCTAssertFalse(status.detail.isEmpty)
                XCTAssertFalse(status.headline.isEmpty)
            }
        }
        XCTAssertTrue(OnDeviceModelState.appleIntelligenceOff.reason.contains("Apple Intelligence & Siri"))
    }

    // MARK: Canned backend

    func testFakeBackendPicksByKeywordAndValidates() async throws {
        let backend = FakeBackend(delay: .zero)
        let cat = PrimitiveCatalogue.bundled
        for (text, expectedType) in [("a simple tremolo", "lfo"), ("funky auto-wah", "env"),
                                     ("rockabilly slapback", "delay"), ("a slow chorus into a dark hall", "reverb")] {
            let r = try await backend.compose(ComposeRequest(instruction: text, catalogue: cat))
            XCTAssertTrue(r.graph.nodes.contains { $0.type == expectedType }, "\(text) → \(r.graph.name)")
            XCTAssertTrue(GraphValidator.validate(r.graph, catalogue: cat).isValid, r.graph.name)
        }
    }

    func testFakeBackendEditsWithinCatalogueRanges() async throws {
        let backend = FakeBackend(delay: .zero)
        let cat = PrimitiveCatalogue.bundled
        let base = GraphExamples.wobbleVerb
        let r = try await backend.compose(ComposeRequest(instruction: "more wobble and darker", currentGraph: base, catalogue: cat))
        XCTAssertTrue(r.explanation.hasPrefix("Changed:"), r.explanation)
        XCTAssertNotEqual(r.graph, base)
        XCTAssertTrue(GraphValidator.validate(r.graph, catalogue: cat).isValid)
        let diff = GraphDiff(from: base, to: r.graph)
        XCTAssertFalse(diff.changes.isEmpty)

        let same = try await backend.compose(ComposeRequest(instruction: "make it purple", currentGraph: base, catalogue: cat))
        XCTAssertEqual(same.graph, base)
        XCTAssertTrue(same.explanation.contains("kept the graph"))
    }

    // MARK: Engine

    func testEngineValidatesAndRetriesWithFriendlyNote() async {
        let engine = ComposerEngine(backend: FakeBackend(delay: .zero), catalogue: .bundled)
        XCTAssertEqual(engine.messages.count, 1)
        await engine.send("a tremolo #invalid")
        XCTAssertNil(engine.lastError)
        let statuses = engine.messages.filter { $0.role == .status }.map(\.text)
        XCTAssertTrue(statuses.contains { $0.contains("a node the pedal doesn't have (lfo2)") }, "\(statuses)")
        let proposal = engine.messages.last
        XCTAssertEqual(proposal?.role, .assistant)
        XCTAssertNotNil(proposal?.graph)
        XCTAssertEqual(engine.currentGraph?.nodes.map(\.type).sorted(), ["gain", "lfo"])
    }

    func testEngineIterationCarriesDiff() async {
        let engine = ComposerEngine(backend: FakeBackend(delay: .zero), catalogue: .bundled)
        engine.startEditing(GraphExamples.slapback)
        await engine.send("longer and wetter")
        let last = engine.messages.last
        XCTAssertEqual(last?.role, .assistant)
        XCTAssertNotNil(last?.diff)
        XCTAssertFalse(last?.diff?.changes.isEmpty ?? true)
        XCTAssertEqual(engine.currentGraph?.id, GraphExamples.slapback.id, "edits keep the graph identity")
        engine.reset()
        XCTAssertNil(engine.currentGraph)
        XCTAssertEqual(engine.messages.count, 1)
    }

    func testEngineRefusesWhenBackendUnavailable() async {
        let engine = ComposerEngine(backend: UnavailableBackend(note: "no model"), catalogue: .bundled)
        XCTAssertTrue(engine.messages[0].text.contains("no model"))
        await engine.send("anything")
        XCTAssertEqual(engine.lastError, .unavailable("no model"))
        XCTAssertEqual(engine.messages.count, 1, "nothing is sent")
    }

    func testEngineIgnoresBlankAndSwapsBackend() async {
        let engine = ComposerEngine(backend: FakeBackend(delay: .zero), catalogue: .bundled)
        await engine.send("   ")
        XCTAssertEqual(engine.messages.count, 1)
        engine.setBackend(UnavailableBackend(note: "later"))
        XCTAssertEqual(engine.messages.count, 2)
        XCTAssertEqual(engine.backend.name, "Unavailable")
    }

    // MARK: Prompt

    func testPromptListsTheCatalogueAndNoPitch() {
        let cat = PrimitiveCatalogue.bundled
        let text = ComposerPrompt.instructions(catalogue: cat)
        for type in cat.types { XCTAssertTrue(text.contains(type), type) }
        XCTAssertTrue(text.contains("no pitch") || text.contains("There is no pitch"), "the model must be told pitch does not exist")
        XCTAssertFalse(cat.types.contains("pitch"))
        let req = ComposeRequest(instruction: "darker", currentGraph: GraphExamples.wobbleVerb, catalogue: cat, feedback: ["BUDGET 110 100"])
        let user = ComposerPrompt.userPrompt(req)
        XCTAssertTrue(user.contains("darker"))
        XCTAssertTrue(user.contains("BUDGET 110 100"))
        XCTAssertTrue(user.contains(GraphExamples.wobbleVerb.name))
    }

    #if canImport(FoundationModels) && !BTPEDAL_NO_FM
    @available(iOS 26.0, macOS 26.0, *)
    func testFoundationModelsDecodeAndSanitize() throws {
        let json = """
        {"name":"Wobble Verb","explanation":"wobbly","nodes":[{"id":"l","type":"lfo","params":[{"name":"rate_hz","value":0.8},{"name":"shape","choice":"sine"}]},{"id":"g","type":"gain","params":[]}],
         "connections":[{"from":"in","to":"g.in"},{"from":"l.out","to":"g.gain"},{"from":"g.out","to":"out"}],
         "params":[{"name":"Rate","unit":"Hz","min":0.1,"max":10,"curve":"log","default":0.8,"targets":[{"node":"l","param":"rate_hz"}]}]}
        """
        let r = try FoundationModelsBackend.decode(json)
        XCTAssertEqual(r.graph.name, "WobbleVerb")
        XCTAssertEqual(r.graph.title, "Wobble Verb")
        XCTAssertEqual(r.graph.nodes.count, 2)
        XCTAssertEqual(r.graph.nodes[0].params["shape"]?.string, "sine")
        XCTAssertEqual(r.graph.params.first?.curve, .log)
        XCTAssertEqual(FoundationModelsBackend.sanitizeName("my very long effect name!!"), "myverylongeffect")
        XCTAssertEqual(FoundationModelsBackend.sanitizeName("***"), "Custom")
        XCTAssertNoThrow(try FoundationModelsBackend.makeSchema(catalogue: .bundled))
    }
    #endif
}
