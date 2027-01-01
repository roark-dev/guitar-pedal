import PedalCore
import SwiftUI

/// The one place the knob map is edited (the pedal has no UI for it).
///
/// One row per physical knob: which slot it drives, which parameter of that slot's
/// effect, and an "Unassigned" option. Each change is one `MAP <knob> <slot> <param>` or
/// `MAP <knob> -`; the pedal's `EV MAP` confirms and updates the row.
///
/// Because the firmware re-applies its *default* map after every `FX`, the app lets the
/// user save the map they want for the current pair of effects. The session re-sends a
/// saved map automatically after each effect change (`PedalSession.applyCurrentPreset`).
struct MappingView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmReset = false
    @State private var confirmForget = false

    private var session: PedalSession { app.session }
    private var model: PedalModel { session.model }

    var body: some View {
        List {
            Section {
                ForEach(model.knobs) { knob in
                    KnobMappingRow(knob: knob, model: model) { mapping in send(mapping, forKnob: knob.number) }
                        .listRowBackground(Theme.surface)
                }
            } header: {
                Text("Physical knobs").font(Theme.captionFont)
            } footer: {
                Text("Changes are sent to the pedal immediately. Knob values are never changed by the app — only what each knob controls.")
                    .font(Theme.captionFont)
            }

            // v1.1: the expression pedal is knob 5. The row appears only while the pedal
            // reports one plugged in (EV EXP 1 / EXP?) — or while it is still mapped.
            if model.expressionPlugged || model.expressionMap != nil {
                Section {
                    KnobMappingRow(knob: model.expressionKnob, model: model) { mapping in
                        send(mapping, forKnob: PedalProtocol.expressionKnob)
                    }
                    .listRowBackground(Theme.surface)
                } header: {
                    Text("Expression pedal").font(Theme.captionFont)
                } footer: {
                    Text(model.expressionPlugged
                         ? "Plugged in. It starts unassigned and the pedal's default map never touches it; pick any parameter — including a fifth one such as EQ MidFreq or Comp Attack. Loading an effect clears it; a saved map puts it back."
                         : "Unplugged, but still mapped: the parameter keeps its last value until a pedal is plugged in again.")
                        .font(Theme.captionFont)
                }
            }

            presetSection

            Section {
                Button(role: .destructive) { confirmReset = true } label: {
                    Label("Back to pedal defaults", systemImage: "arrow.counterclockwise")
                        .font(Theme.labelFont)
                }
                .listRowBackground(Theme.surface)
                .disabled(model.slot(.a).isEmpty && model.slot(.b).isEmpty)
            } footer: {
                Text("The pedal's default: knobs 1–3 → slot A's first parameters, knob 4 → slot B's first (or A's fourth when B is empty). Restoring it re-loads both effects, so the sound restarts briefly.")
                    .font(Theme.captionFont)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Knob mapping")
        .inlineNavigationTitle()
        .disabled(!session.isConnected)
        .confirmationDialog("Restore the pedal's default map?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Restore (re-loads effects)", role: .destructive) {
                Task { await session.resetMapToDefault() }
            }
        } message: {
            Text(session.currentPreset == nil
                 ? "Both slots are re-loaded with their current effects; the pedal then reports its default map."
                 : "Both slots are re-loaded; your saved map for this pair is then sent again. Forget the saved map first if you want the pedal's defaults to stick.")
        }
        .confirmationDialog("Forget the saved map for \(pairTitle)?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget", role: .destructive) {
                session.forgetCurrentPreset()
                app.toast("Saved map forgotten. The pedal keeps its current map until an effect changes.", .info)
            }
        }
    }

    private func send(_ mapping: KnobMapping?, forKnob knob: Int) {
        Task {
            if let m = mapping {
                await session.mapKnob(knob, to: m.slot, param: m.paramIndex)
            } else {
                await session.unmapKnob(knob)
            }
        }
    }

    // MARK: Saved map

    private var pairTitle: String {
        let a = model.effectName(in: .a), b = model.effectName(in: .b)
        if model.slot(.b).isEmpty { return a }
        if model.slot(.a).isEmpty { return b }
        return "\(a) + \(b)"
    }

    private var mapSummary: String {
        var parts = model.knobs.map { "\($0.number): \($0.label)" }
        if model.expressionMap != nil { parts.append("Exp: \(model.expressionKnob.label)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var presetSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: session.currentPreset == nil ? "bookmark" : (session.currentMapIsSaved ? "bookmark.fill" : "bookmark.circle"))
                    .font(.title2)
                    .foregroundStyle(session.currentPreset == nil ? Theme.textDim : Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(pairTitle).font(Theme.labelFont)
                    Text(presetStatusText)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.textDim)
                }
            }
            .listRowBackground(Theme.surface)
            .accessibilityElement(children: .combine)

            if session.currentPreset == nil || !session.currentMapIsSaved {
                Button {
                    session.saveCurrentMapAsPreset()
                    app.toast("Map saved for \(pairTitle). It is sent again whenever this pair is loaded.", .success)
                } label: {
                    Label(session.currentPreset == nil ? "Save this map for \(pairTitle)" : "Update saved map", systemImage: "square.and.arrow.down")
                        .font(Theme.labelFont)
                }
                .listRowBackground(Theme.surface)
                .disabled(model.slot(.a).isEmpty && model.slot(.b).isEmpty)
            }

            if session.currentPreset != nil {
                if !session.currentMapIsSaved {
                    Button {
                        Task { await session.applyCurrentPreset() }
                    } label: {
                        Label("Send saved map now", systemImage: "arrow.up.circle")
                            .font(Theme.labelFont)
                    }
                    .listRowBackground(Theme.surface)
                }
                Button(role: .destructive) { confirmForget = true } label: {
                    Label("Forget saved map", systemImage: "bookmark.slash")
                        .font(Theme.labelFont)
                }
                .listRowBackground(Theme.surface)
            }
        } header: {
            Text("Saved map").font(Theme.captionFont)
        } footer: {
            Text("The pedal forgets the map every time an effect is loaded. A saved map is re-sent by the app after each effect change, so your knobs stay where you put them.")
                .font(Theme.captionFont)
        }
    }

    private var presetStatusText: String {
        if session.currentPreset == nil {
            return "No saved map for this pair. Current: \(mapSummary)"
        }
        return session.currentMapIsSaved
            ? "Saved map is active: \(mapSummary)"
            : "Differs from the saved map (edited since saving)."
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
            HStack(alignment: .firstTextBaseline) {
                Text(knob.title).font(Theme.labelFont)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(knob.label)
                        .font(Theme.captionFont)
                        .foregroundStyle(knob.mapping.map { Theme.color(for: $0.slot) } ?? Theme.textDim)
                    Text(knob.valueText)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.textDim)
                        .monospacedDigit()
                }
            }
            Picker("Slot", selection: slotChoice) {
                Text("Unassigned").tag(SlotChoice.off)
                ForEach(PedalCore.Slot.allCases) { s in
                    Text("\(s.letter) · \(model.effectName(in: s))")
                        .tag(SlotChoice.slot(s))
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("\(knob.title) slot")

            if let m = knob.mapping {
                let params = model.params(in: m.slot)
                if params.isEmpty {
                    Text(model.slot(m.slot).isEmpty ? "Slot \(m.slot.letter) is empty" : "Loading parameters…")
                        .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                } else {
                    Picker("Parameter", selection: paramChoice) {
                        ForEach(params) { p in
                            Text(p.hasUnit ? "\(p.name) (\(p.unit))" : p.name).tag(p.index)
                        }
                        if !params.contains(where: { $0.index == m.paramIndex }) {
                            Text("param \(m.paramIndex)").tag(m.paramIndex)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(Theme.bodyFont)
                    .accessibilityLabel("\(knob.title) parameter")
                }
            } else {
                Text(knob.isExpression ? "The expression pedal does nothing until you assign it." : "This knob does nothing until you assign it.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(knob.title), \(knob.label), \(knob.valueText)")
    }
}

#Preview {
    NavigationStack { MappingView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
