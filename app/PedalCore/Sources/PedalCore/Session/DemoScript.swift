import Foundation

/// The scripted demo from the brief: connect → list → load Delay into A → map knob 2 to
/// Feedback → knobs move. Runs against `MockTransport` from the app (Settings → Run
/// demo) *and* from the test suite, so "the demo works" is a unit test, not a claim.
@MainActor
public enum DemoScript {

    public enum DemoError: Error, LocalizedError, Equatable {
        case timedOut(waitingFor: String)
        case unexpected(String)

        public var errorDescription: String? {
            switch self {
            case .timedOut(let what): return "Demo timed out waiting for \(what)"
            case .unexpected(let what): return "Demo: \(what)"
            }
        }
    }

    /// `narrate` receives one short line per step for the UI toast / test log.
    public static func run(session: PedalSession,
                           mock: MockTransport,
                           stepTimeout: Duration = .seconds(10),
                           narrate: @MainActor (String) -> Void) async throws {

        // The demo asserts the firmware's *default* map after each FX; a saved map for
        // Delay / Delay+Reverb would be re-applied and break that. Park the presets.
        let savedPresets = session.knobMapPresets
        let savedHook = session.onKnobMapPresetsChanged
        session.onKnobMapPresetsChanged = nil
        session.knobMapPresets = [:]
        defer {
            session.knobMapPresets = savedPresets
            session.onKnobMapPresetsChanged = savedHook
        }

        narrate("Connecting to the simulator…")
        session.connect()
        try await waitUntil("handshake", stepTimeout) { session.handshake.isFinished }
        guard session.isConnected else { throw DemoError.unexpected("not connected after handshake") }

        narrate("Listing effects (FXLIST)…")
        try await waitUntil("effect list", stepTimeout) { !session.model.effects.isEmpty }
        let names = session.model.effects.map(\.name)
        guard names.contains("Delay") else { throw DemoError.unexpected("no Delay in \(names)") }
        narrate("Pedal has \(names.count) effects: \(names.joined(separator: ", "))")

        // Start from a different effect so the load is visible.
        if let tremolo = session.model.effects.first(where: { $0.name == "Tremolo" }) {
            narrate("Loading Tremolo into A first…")
            await session.loadEffect(id: tremolo.id, into: .a)
            try await waitUntil("Tremolo in A", stepTimeout) { session.model.slot(.a).effectID == tremolo.id }
        }

        narrate("Loading Delay into A (FX 0 1)…")
        guard let delay = session.model.effects.first(where: { $0.name == "Delay" }) else {
            throw DemoError.unexpected("Delay disappeared")
        }
        await session.loadEffect(id: delay.id, into: .a)
        try await waitUntil("Delay loaded + params + map", stepTimeout) {
            session.model.slot(.a).effectID == delay.id
                && session.model.paramsByEffect[delay.id] != nil
                && session.model.mapping(forKnob: 1) == KnobMapping(slot: .a, paramIndex: 0)
                && !session.isRefreshing
        }
        narrate("Delay loaded; default map is knob1→A Time, knob2→A Feedback, knob3→A Mix")

        narrate("Loading Reverb into B…")
        if let reverb = session.model.effects.first(where: { $0.name == "Reverb" }) {
            await session.loadEffect(id: reverb.id, into: .b)
            try await waitUntil("Reverb in B + knob 4 → B Size", stepTimeout) {
                session.model.slot(.b).effectID == reverb.id
                    && session.model.paramsByEffect[reverb.id] != nil
                    && session.model.mapping(forKnob: session.model.knobCount) == KnobMapping(slot: .b, paramIndex: 0)
                    && !session.isRefreshing
            }
            narrate("Knob \(session.model.knobCount) now drives B Size")
        }

        narrate("Mapping knob 2 → A Feedback (MAP 2 0 …)…")
        guard let feedback = session.model.params(in: .a).first(where: { $0.name == "Feedback" }) else {
            throw DemoError.unexpected("Delay has no Feedback param")
        }
        // Move it away first so the MAP is observable, then back.
        if let mix = session.model.params(in: .a).first(where: { $0.name == "Mix" }) {
            await session.mapKnob(2, to: .a, param: mix.index)
            try await waitUntil("knob 2 → A Mix", stepTimeout) {
                session.model.mapping(forKnob: 2) == KnobMapping(slot: .a, paramIndex: mix.index)
            }
        }
        await session.mapKnob(2, to: .a, param: feedback.index)
        try await waitUntil("knob 2 → A Feedback", stepTimeout) {
            session.model.mapping(forKnob: 2) == KnobMapping(slot: .a, paramIndex: feedback.index)
        }
        narrate("Knob 2 now drives A Feedback")

        narrate("Turning knobs on the pedal (EV KNOB)…")
        await mock.simulate(.turnKnob(2, to: 800))
        await mock.simulate(.turnKnob(1, to: 120))
        try await waitUntil("knob 2 = 800", stepTimeout) { session.model.value(forKnob: 2) == 800 }
        try await waitUntil("knob 1 = 120", stepTimeout) { session.model.value(forKnob: 1) == 120 }

        // v1.1: expression pedal = knob 5. Plug in → map it in the app → sweep → unplug.
        narrate("Plugging in an expression pedal (EV EXP 1)…")
        await mock.simulate(.plugExpression(true, value: 0))
        try await waitUntil("expression plugged", stepTimeout) { session.model.expressionPlugged }
        if let mix = session.model.params(in: .a).first(where: { $0.name == "Mix" }) {
            narrate("Mapping the expression pedal → A Mix (MAP 5 0 …)…")
            await session.mapKnob(PedalProtocol.expressionKnob, to: .a, param: mix.index)
            try await waitUntil("knob 5 → A Mix", stepTimeout) {
                session.model.expressionMap == KnobMapping(slot: .a, paramIndex: mix.index)
            }
            narrate("Heel → toe (EV KNOB 5 900)…")
            await mock.simulate(.moveExpression(to: 900))
            try await waitUntil("expression = 900", stepTimeout) { session.model.expression == 900 }
            await session.unmapKnob(PedalProtocol.expressionKnob)
            try await waitUntil("knob 5 unassigned", stepTimeout) { session.model.expressionMap == nil }
        }
        narrate("Unplugging the expression pedal (EV EXP 0)…")
        await mock.simulate(.plugExpression(false, value: nil))
        try await waitUntil("expression unplugged", stepTimeout) { !session.model.expressionPlugged }

        narrate("Left footswitch: bypass (EV BYP)…")
        let bypassBefore = session.model.bypass
        await mock.simulate(.toggleBypass)
        try await waitUntil("bypass toggled", stepTimeout) { session.model.bypass != bypassBefore }

        narrate("Right footswitch: tap tempo 120 BPM (EV TAP 500)…")
        await mock.simulate(.tap(tempoMS: 500))
        try await waitUntil("tempo 500 ms", stepTimeout) { session.model.tempoMS == 500 }

        narrate("Switching footswitch mode to A/B (SWMODE AB)…")
        await session.setSwitchMode(.ab)
        try await waitUntil("AB mode, bypass off", stepTimeout) {
            session.model.switchMode == .ab && !session.model.bypass
        }
        await mock.simulate(.toggleSlot(.b))
        try await waitUntil("B toggled off by footswitch", stepTimeout) { !session.model.slot(.b).isOn }
        await session.setSwitchMode(.bypassTap)
        try await waitUntil("back to BYPASS_TAP", stepTimeout) { session.model.switchMode == .bypassTap }

        narrate("Demo complete — knobs keep drifting; watch Home.")
    }

    /// Poll a MainActor condition until true or the timeout elapses.
    public static func waitUntil(_ what: String,
                                 _ timeout: Duration,
                                 _ condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline { throw DemoError.timedOut(waitingFor: what) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
