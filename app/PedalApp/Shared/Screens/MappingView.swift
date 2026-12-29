import PedalCore
import SwiftUI

/// One row per physical knob: choose a slot (or none), then a parameter of the effect in
/// that slot. Sends `MAP <knob> <slot> <param>` / `MAP <knob> -`; the pedal's `EV MAP`
/// confirms.
struct MappingView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmReset = false

    private var session: PedalSession { app.session }
    private var model: PedalModel { session.model }

    var body: some View {
        List {
            Section {
                ForEach(model.knobs) { knob in
                    KnobMappingRow(knob: knob, model: model) { mapping in
                        Task {
                            if let m = mapping {
                                await session.mapKnob(knob.number, to: m.slot, param: m.paramIndex)
                            } else {
                                await session.unmapKnob(knob.number)
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            } header: {
                Text("Physical knobs").font(Theme.captionFont)
            } footer: {
                Text("The pedal applies its own default map whenever an effect is loaded (knobs 1–3 → A, knob 4 → B when B is loaded).")
                    .font(Theme.captionFont)
            }

            Section {
                Button(role: .destructive) { confirmReset = true } label: {
                    Label("Reset to pedal defaults", systemImage: "arrow.counterclockwise")
                        .font(Theme.labelFont)
                }
                .listRowBackground(Theme.surface)
            } footer: {
                Text("Re-loads both slots' effects, which is how the protocol restores the default map. The sound restarts briefly.")
                    .font(Theme.captionFont)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Knob mapping")
        .inlineNavigationTitle()
        .disabled(!session.isConnected)
        .confirmationDialog("Reset knob mapping?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset (re-loads effects)", role: .destructive) {
                Task { await session.resetMapToDefault() }
            }
        } message: {
            Text("Both slots are re-loaded with their current effects; the pedal then reports its default map.")
        }
    }
}

struct KnobMappingRow: View {
    let knob: KnobReadout
    let model: PedalModel
    let onChange: (KnobMapping?) -> Void

    private enum SlotChoice: Hashable { case off, slot(PedalCore.Slot) }

    private var slotChoice: Binding<SlotChoice> {
        Binding(
            get: { knob.mapping.map { .slot($0.slot) } ?? SlotChoice.off },
            set: { choice in
                switch choice {
                case .off:
                    onChange(nil)
                case .slot(let s):
                    // Keep the parameter index if the new slot has it, else its first param.
                    let params = model.params(in: s)
                    guard let first = params.first else { return }
                    let idx = knob.mapping.flatMap { m in params.contains(where: { $0.index == m.paramIndex }) ? m.paramIndex : nil } ?? first.index
                    onChange(KnobMapping(slot: s, paramIndex: idx))
                }
            })
    }

    private var paramChoice: Binding<Int> {
        Binding(
            get: { knob.mapping?.paramIndex ?? -1 },
            set: { idx in
                guard let slot = knob.mapping?.slot, idx >= 0 else { return }
                onChange(KnobMapping(slot: slot, paramIndex: idx))
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Knob \(knob.number)").font(Theme.labelFont)
                Spacer()
                Text(knob.label)
                    .font(Theme.captionFont)
                    .foregroundStyle(knob.mapping.map { Theme.color(for: $0.slot) } ?? Theme.textDim)
                Text(knob.percentText).font(Theme.captionFont).foregroundStyle(Theme.textDim).monospacedDigit()
            }
            Picker("Slot", selection: slotChoice) {
                Text("Off").tag(SlotChoice.off)
                ForEach(PedalCore.Slot.allCases) { s in
                    Text("\(s.letter) · \(model.effectName(in: s))")
                        .tag(SlotChoice.slot(s))
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Knob \(knob.number) slot")

            if let m = knob.mapping {
                let params = model.params(in: m.slot)
                if params.isEmpty {
                    Text(model.slot(m.slot).isEmpty ? "Slot \(m.slot.letter) is empty" : "Loading parameters…")
                        .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                } else {
                    Picker("Parameter", selection: paramChoice) {
                        ForEach(params) { p in
                            Text(p.unit == "-" || p.unit.isEmpty ? p.name : "\(p.name) (\(p.unit))").tag(p.index)
                        }
                        if !params.contains(where: { $0.index == m.paramIndex }) {
                            Text("param \(m.paramIndex)").tag(m.paramIndex)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(Theme.bodyFont)
                    .accessibilityLabel("Knob \(knob.number) parameter")
                }
            }
        }
        .padding(.vertical, 6)
    }
}

#Preview {
    NavigationStack { MappingView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
