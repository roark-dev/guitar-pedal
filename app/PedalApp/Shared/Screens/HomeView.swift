import PedalCore
import SwiftUI

/// The stage screen: link status, both slots with on/off, bypass, tempo + tap, and the
/// four knob tiles. Nothing here sets a parameter value — the knobs do.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var pickingSlot: PedalCore.Slot?

    private var session: PedalSession { app.session }
    private var model: PedalModel { session.model }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                LinkStatusBar(session: session, isSimulator: app.isSimulator) { app.retryNow() }

                if case .degraded(let failed) = session.handshake, failed.contains("PING") {
                    bridgeOnlyNotice
                }

                ForEach(PedalCore.Slot.allCases) { slot in
                    SlotCard(slot: slot,
                             state: model.slot(slot),
                             effectName: model.effectName(in: slot),
                             usesTempo: model.effect(in: slot)?.usesTempo ?? false,
                             onToggle: { on in Task { await session.setSlot(slot, on: on) } },
                             onPick: { pickingSlot = slot })
                }

                HStack(spacing: 12) {
                    BypassPill(bypassed: model.bypass,
                               enabled: model.switchMode == .bypassTap && session.isConnected) {
                        Task { await session.setBypass(!model.bypass) }
                    }
                }

                TempoView(tempoMS: model.tempoMS, relevant: model.tempoIsRelevant) { ms in
                    Task { await session.setTempo(ms: ms) }
                }

                if !model.hasSnapshot, session.isConnected {
                    Text("Waiting for the pedal's state…").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(model.knobs) { knob in
                        KnobTile(knob: knob, dimmed: !model.hasSnapshot)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Knobs")

                // v1.1: the expression pedal, only while one is plugged in.
                if model.expressionPlugged {
                    KnobTile(knob: model.expressionKnob, dimmed: !model.hasSnapshot)
                }

                modeFootnote
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle("BTPedal")
        .inlineNavigationTitle()
        .refreshable { await session.refresh() }
        .sheet(item: $pickingSlot) { slot in
            NavigationStack {
                EffectsView(initialSlot: slot, asSheet: true)
            }
            .environment(app)
            .preferredColorScheme(.dark)
        }
    }

    private var bridgeOnlyNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Bridge only", systemImage: "exclamationmark.triangle.fill").font(Theme.labelFont).foregroundStyle(Theme.accent)
            Text("The ESP32 answers but the Seed3 does not. Check the UART wiring, then tap Retry. The Console still works.")
                .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            Button("Retry handshake") { session.retryHandshake() }.buttonStyle(.bordered)
        }
        .card(raised: true)
    }

    private var modeFootnote: some View {
        HStack {
            Image(systemName: "switch.2")
            Text(model.switchMode == .ab
                 ? "Footswitches: left = A on/off, right = B on/off"
                 : "Footswitches: left = bypass, right = tap tempo")
        }
        .font(Theme.captionFont).foregroundStyle(Theme.textDim)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

#Preview("Home") {
    NavigationStack { HomeView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
