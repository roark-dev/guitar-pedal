import Foundation

/// The scripted demo from the brief: connect → list → load Delay → map knob 2 to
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
            narrate("Loading Tremolo first…")
            await session.loadEffect(id: tremolo.id)
            try await waitUntil("Tremolo", stepTimeout) { session.model.currentEffectID == tremolo.id }
        }

        narrate("Loading Delay (FX)…")
        guard let delay = session.model.effects.first(where: { $0.name == "Delay" }) else {
            throw DemoError.unexpected("Delay disappeared")
        }
        await session.loadEffect(id: delay.id)
        try await waitUntil("Delay loaded + params + map", stepTimeout) {
            session.model.currentEffectID == delay.id
                && session.model.paramsByEffect[delay.id] != nil
                && session.model.knobMap.prefix(3).elementsEqual([0, 1, 2])
        }
        narrate("Delay loaded; default map is knob1→Time, knob2→Feedback, knob3→Mix")

        narrate("Mapping knob 2 → Feedback (MAP 2 …)…")
        guard let feedback = session.model.currentParams.first(where: { $0.name == "Feedback" }) else {
            throw DemoError.unexpected("Delay has no Feedback param")
        }
        // Move it away first so the MAP is observable, then back.
        if let mix = session.model.currentParams.first(where: { $0.name == "Mix" }) {
            await session.mapKnob(2, toParam: mix.index)
            try await waitUntil("knob 2 → Mix", stepTimeout) { session.model.knobMap[1] == mix.index }
        }
        await session.mapKnob(2, toParam: feedback.index)
        try await waitUntil("knob 2 → Feedback", stepTimeout) { session.model.knobMap[1] == feedback.index }
        narrate("Knob 2 now drives Feedback")

        narrate("Turning knobs on the pedal (EV KNOB)…")
        await mock.simulate(.turnKnob(2, to: 800))
        await mock.simulate(.turnKnob(1, to: 120))
        try await waitUntil("knob 2 = 800", stepTimeout) { session.model.value(forKnob: 2) == 800 }
        try await waitUntil("knob 1 = 120", stepTimeout) { session.model.value(forKnob: 1) == 120 }

        narrate("Footswitch 1: bypass (EV BYPASS)…")
        let bypassBefore = session.model.bypass
        await mock.simulate(.toggleBypass)
        try await waitUntil("bypass toggled", stepTimeout) { session.model.bypass != bypassBefore }

        narrate("Footswitch 2: tap tempo 120 BPM (EV TAP 500)…")
        await mock.simulate(.tap(tempoMS: 500))
        try await waitUntil("tempo 500 ms", stepTimeout) { session.model.tempoMS == 500 }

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
