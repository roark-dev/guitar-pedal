import PedalCore
import PedalDSP
import SwiftUI

/// Pick a slot (A/B), then an effect for it. `None` empties the slot. Custom (uploaded)
/// effects are marked; the pedal confirms the change with `EV FX`, which is what moves
/// the checkmark.
struct EffectsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var slot: PedalCore.Slot
    @State private var pendingID: Int?
    /// Built-in whose "Audition on this device" card is open inline.
    @State private var auditioningID: Int?
    private let asSheet: Bool

    init(initialSlot: PedalCore.Slot = .a, asSheet: Bool = false) {
        _slot = State(initialValue: initialSlot)
        self.asSheet = asSheet
    }

    private var model: PedalModel { app.session.model }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Slot", selection: $slot) {
                ForEach(PedalCore.Slot.allCases) { s in
                    Text("Slot \(s.letter) · \(model.effectName(in: s))").tag(s)
                }
            }
            .pickerStyle(.segmented)
            .padding(16)

            List {
                Section {
                    ForEach(model.selectableEffects) { fx in
                        row(fx)
                        if auditioningID == fx.id, let target = app.auditionTarget(forBuiltin: fx) {
                            AuditionCard(target: target, compact: true)
                                .listRowBackground(Theme.background)
                                .listRowSeparator(.hidden)
                        }
                    }
                } header: {
                    Text(model.effects.isEmpty ? "No effect list yet — is the pedal connected?" : "Effects on the pedal")
                        .font(Theme.captionFont)
                } footer: {
                    Text("Loading an effect resets that slot's knob map to the pedal's default. Audio runs A → B.")
                        .font(Theme.captionFont)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(Theme.background)
        .navigationTitle("Effects")
        .inlineNavigationTitle()
        .toolbar {
            if asSheet {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row(_ fx: EffectSummary) -> some View {
        let current = model.slot(slot).effectID == fx.id
        let inOtherSlot = model.slot(slot.other).effectID == fx.id && !fx.isNone
        return Button {
            pendingID = fx.id
            Task {
                await app.session.loadEffect(id: fx.id, into: slot)
                pendingID = nil
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: current ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(current ? Theme.color(for: slot) : Theme.textDim)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fx.name).font(Theme.labelFont).foregroundStyle(fx.isNone ? Theme.textDim : Theme.text)
                    HStack(spacing: 8) {
                        if !fx.isNone { Text("\(fx.paramCount) params") }
                        if fx.usesTempo { Label("tempo", systemImage: "metronome").labelStyle(.titleAndIcon) }
                        if fx.isCustom { Text("custom · id \(fx.id)").foregroundStyle(Theme.accent) }
                        if inOtherSlot { Text("also in \(slot.other.letter)") }
                    }
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                }
                Spacer()
                if pendingID == fx.id { ProgressView().controlSize(.small) }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.background)
        .disabled(!app.session.isConnected)
        .accessibilityLabel("\(fx.name)\(current ? ", current" : "")")
        .accessibilityHint("Load into slot \(slot.letter)")
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if app.auditionTarget(forBuiltin: fx) != nil {
                Button { toggleAudition(fx) } label: { Label("Hear", systemImage: "ear") }.tint(Theme.accent)
            }
        }
        .overlay(alignment: .trailing) {
            // Also reachable without swiping (one hand, on a stage).
            if let target = app.auditionTarget(forBuiltin: fx) {
                Button { toggleAudition(fx) } label: {
                    Image(systemName: app.audition.isPlaying(target) ? "ear.fill" : "ear")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .foregroundStyle(auditioningID == fx.id || app.audition.isPlaying(target) ? Theme.accent : Theme.textDim)
                }
                .buttonStyle(.plain)
                .padding(.trailing, pendingID == fx.id ? 28 : 0)
                .accessibilityLabel("Audition \(fx.name) on this device")
            }
        }
    }

    private func toggleAudition(_ fx: EffectSummary) {
        withAnimation(.easeInOut(duration: 0.2)) {
            auditioningID = auditioningID == fx.id ? nil : fx.id
        }
    }
}

#Preview {
    NavigationStack { EffectsView(initialSlot: .b) }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
