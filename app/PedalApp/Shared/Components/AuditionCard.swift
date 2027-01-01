import PedalCore
import PedalDSP
import SwiftUI

/// "Audition on this device": hear a built-in or custom effect through the pedal's own
/// DSP running locally — no hardware needed. Play/Stop, input picker (demo clip / live
/// input), the pedal's cost for the graph, and four knobs that drive ONLY the local
/// engine. Ben's rule stands: the app never sets parameter values on the pedal.
struct AuditionCard: View {
    @Environment(AppModel.self) private var app
    let target: AuditionTarget
    /// The app's own estimate (GraphValidator) to show next to the engine's number.
    var validatorCost: Int?
    var compact = false

    @State private var staticCost: Result<AuditionCost, DSPError>?

    private var engine: AuditionEngine { app.audition }
    private var isThis: Bool { engine.isPlaying(target) }
    private var showsKnobs: Bool { isThis || engine.target == target }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            controls
            soundAndClipControls
            if case .failed(let why) = engine.state, engine.target == target || engine.target == nil {
                Label(why, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.captionFont).foregroundStyle(Theme.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice = engine.notice, isThis || engine.target == target {
                Text(notice).font(Theme.captionFont).foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            costLine
            if !compact || showsKnobs {
                knobsSection
            }
            Text("Audition knobs change only the sound on this device. The pedal's own knobs are never set by the app.")
                .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(raised: isThis)
        .task(id: target) { computeStaticCost() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Audition on this device, \(target.title)")
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "ear")
                .foregroundStyle(isThis ? Theme.accent : Theme.textDim)
                .accessibilityHidden(true)
            Text("Audition on this device").font(Theme.labelFont)
            Spacer()
            if isThis {
                if engine.input == .live {
                    LevelMeter(level: engine.inputPeak)
                        .frame(width: 44, height: 10)
                        .accessibilityLabel("Input level")
                }
                LevelMeter(level: engine.outputPeak)
                    .frame(width: 60, height: 10)
                    .accessibilityLabel("Output level")
            }
            Text(statusText).font(Theme.captionFont).foregroundStyle(isThis ? Theme.good : Theme.textDim)
        }
    }

    private var statusText: String {
        if isThis {
            let sound = engine.bypassed ? "Dry" : "Effect"
            switch engine.phase {
            case .dryPass: return "A/B · dry pass"
            case .effectPass: return "A/B · effect pass"
            case .tail: return "Tail…"
            case .single: return "Once · \(sound)"
            case .loop: return "Loop · \(sound)"
            case .none: return engine.input == .live ? "Live · \(sound)" : "Playing · \(sound)"
            }
        }
        switch engine.state {
        case .starting where engine.target == nil || engine.target == target: return "Starting…"
        default: return "Stopped"
        }
    }

    /// Dry / Effect (the local engine's bypass — click-free, keeps playing), Loop / Play once
    /// for the clip, and the one-tap A/B.
    private var soundAndClipControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Picker("Sound", selection: Binding(
                    get: { engine.bypassed },
                    set: { engine.setDry($0) })) {
                    Text("Dry").tag(true)
                    Text("Effect").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 170)
                .disabled(engine.phase == .dryPass || engine.phase == .effectPass)
                .accessibilityLabel("Dry or effect")
                .accessibilityHint("Switches the local engine's bypass; playback continues")

                if engine.input == .clip {
                    Picker("Clip", selection: Binding(
                        get: { engine.clipMode },
                        set: { engine.setClipMode($0) })) {
                        Text("Loop").tag(AuditionProgram.loop)
                        Text("Play once").tag(AuditionProgram.once)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Demo clip mode")
                }
            }
            if engine.input == .clip {
                Button {
                    Task { await engine.playAB(target) }
                } label: {
                    Label(isThis && engine.program == .abDryThenEffect ? "A/B running — dry, then effect" : "A/B: dry, then effect",
                          systemImage: "arrow.left.arrow.right")
                        .font(Theme.bodyFont)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
                .disabled(engine.state.isBusy)
                .accessibilityHint("Plays the clip dry, half a second of silence, then with the effect, then stops")
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button {
                Task { await engine.toggle(target) }
            } label: {
                Label(isThis ? "Stop" : "Play", systemImage: isThis ? "stop.fill" : "play.fill")
                    .font(Theme.labelFont)
                    .frame(minWidth: 110, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(isThis ? Theme.bad : Theme.accent)
            .disabled(engine.state.isBusy)
            .accessibilityHint(isThis ? "Stops the audition" : "Plays \(target.title) through this device")

            Picker("Input", selection: Binding(
                get: { engine.input },
                set: { newValue in Task { await engine.setInput(newValue) } })) {
                ForEach(AuditionInput.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Audition input")
        }
    }

    @ViewBuilder
    private var costLine: some View {
        if target.isGraph {
            HStack(spacing: 6) {
                Image(systemName: "cpu").foregroundStyle(Theme.textDim).accessibilityHidden(true)
                switch staticCost {
                case .success(let c)?:
                    Text("Pedal engine: cost \(c.cost) of \(c.budget)")
                        .foregroundStyle(c.fits ? Theme.text : Theme.bad)
                    if let v = validatorCost {
                        Text("· app estimate \(v)")
                            .foregroundStyle(v == c.cost ? Theme.textDim : Theme.accent)
                    }
                case .failure(let e)?:
                    Text("Pedal engine refuses this graph: \(e.localizedDescription)")
                        .foregroundStyle(Theme.bad)
                        .fixedSize(horizontal: false, vertical: true)
                case nil:
                    Text("Checking cost…").foregroundStyle(Theme.textDim)
                }
            }
            .font(Theme.captionFont)
        } else {
            Label("Built-in effect · engine \(engine.engineVersion)", systemImage: "cpu")
                .font(Theme.captionFont).foregroundStyle(Theme.textDim)
        }
    }

    private var knobsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Audition knobs (this device only)").font(Theme.captionFont).foregroundStyle(Theme.accent)
                Spacer()
                if showsKnobs {
                    Button("Reset") { Task { await engine.resetKnobs() } }
                        .font(Theme.captionFont)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textDim)
                        .accessibilityLabel("Reset audition knobs to the effect's defaults")
                }
            }
            ForEach(engine.knobs) { knob in
                AuditionKnobRow(knob: knob, enabled: showsKnobs) { v in engine.setKnob(knob.index, value: v) }
            }
            if showsKnobs {
                expressionRow
            } else {
                Text("Press Play to see what each knob drives.").font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        }
    }

    /// A local expression pedal (the firmware's knob 5): plug it in, pick the parameter
    /// it drives — any of the effect's params, including a fifth one — and sweep it.
    private var expressionRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Toggle(isOn: Binding(get: { engine.expressionPlugged }, set: { engine.setExpressionPlugged($0) })) {
                    Text("Expression pedal").font(Theme.bodyFont)
                }
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .accessibilityLabel("Local expression pedal plugged in")
                Spacer()
                Picker("Drives", selection: Binding(
                    get: { engine.expressionParam ?? -1 },
                    set: { engine.setExpressionParam($0 < 0 ? nil : $0) })) {
                    Text("Unassigned").tag(-1)
                    ForEach(engine.availableParams) { p in
                        Text(p.unit.isEmpty || p.unit == "none" ? p.name : "\(p.name) (\(p.unit))").tag(p.index)
                    }
                }
                .pickerStyle(.menu)
                .font(Theme.captionFont)
                .accessibilityLabel("Parameter the expression pedal drives")
            }
            HStack(spacing: 10) {
                Text("heel").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                Slider(value: Binding(get: { Double(engine.expressionValue) }, set: { engine.setExpression(Int($0.rounded())) }),
                       in: 0...1000, step: 1)
                    .disabled(engine.expressionParam == nil)
                    .accessibilityLabel("Expression pedal position")
                    .accessibilityValue(engine.expressionDisplay.isEmpty ? "\(engine.expressionValue / 10) percent" : engine.expressionDisplay)
                Text("toe").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                Text(engine.expressionPlugged ? (engine.expressionDisplay.isEmpty ? "—" : engine.expressionDisplay) : "unplugged")
                    .font(Theme.captionFont.monospacedDigit())
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 72, alignment: .trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if engine.expressionParam == nil {
                Text("Pick a parameter for the pedal to drive — e.g. Sweep on the wah, MidFreq on the EQ.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        }
        .padding(.top, 4)
    }

    private func computeStaticCost() {
        guard case .graph(let json) = target.kind else { return }
        staticCost = AuditionEngine.cost(of: json)
    }
}

/// One local knob: label, value readout, slider.
struct AuditionKnobRow: View {
    let knob: AuditionKnob
    let enabled: Bool
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("\(knob.number)")
                .font(Theme.captionFont)
                .foregroundStyle(.black)
                .frame(width: 22, height: 22)
                .background(Circle().fill(enabled && knob.isAssigned ? Theme.accent : Theme.textDim))
                .accessibilityHidden(true)
            Text(enabled ? knob.label : "Knob \(knob.number)")
                .font(Theme.bodyFont)
                .foregroundStyle(enabled && knob.isAssigned ? Theme.text : Theme.textDim)
                .frame(width: 84, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Slider(value: Binding(get: { Double(knob.value) }, set: { onChange(Int($0.rounded())) }), in: 0...1000, step: 1)
                .disabled(!enabled || !knob.isAssigned)
                .accessibilityLabel("Audition knob \(knob.number), \(knob.label)")
                .accessibilityValue(knob.display.isEmpty ? "\(knob.value / 10) percent" : knob.display)
            Text(enabled ? (knob.display.isEmpty ? "—" : knob.display) : "")
                .font(Theme.captionFont.monospacedDigit())
                .foregroundStyle(Theme.textDim)
                .frame(width: 64, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// A tiny peak meter.
struct LevelMeter: View {
    let level: Float
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceRaised)
                Capsule()
                    .fill(level > 0.98 ? Theme.bad : Theme.good)
                    .frame(width: max(2, geo.size.width * CGFloat(min(1, level))))
                    .animation(.linear(duration: 0.05), value: level)
            }
        }
    }
}

/// Presents one audition card on its own (from the composer's "Hear it"). Starts the
/// A/B program by itself: dry pass, silence, effect pass — the quickest way to judge a
/// proposal. Playback stops when the sheet is dismissed.
struct AuditionSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let target: AuditionTarget
    var validatorCost: Int?
    var autoPlayAB = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(target.title).font(Theme.titleFont)
                    if autoPlayAB {
                        Text("Playing the demo clip dry first, then with the effect.")
                            .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                    }
                    AuditionCard(target: target, validatorCost: validatorCost)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Hear it")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .environment(app)
        .preferredColorScheme(.dark)
        .task {
            if autoPlayAB { await app.audition.playAB(target) }
        }
        .onDisappear {
            if app.audition.target == target { app.audition.stop() }
        }
    }
}

#Preview {
    ScrollView {
        AuditionCard(target: .builtin(1, name: "Delay"))
            .padding()
    }
    .background(Theme.background)
    .environment(AppModel.preview())
    .preferredColorScheme(.dark)
}
