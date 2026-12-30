import PedalCore
import PedalDSP
import SwiftUI

/// Chat with the composer. Every assistant turn that carries a graph shows a preview card
/// with its knobs, the diff against the previous graph, and Try / Save / Keep buttons.
struct ComposerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let asSheet: Bool
    var startWith: EffectGraph?

    @State private var input = ""
    @State private var progress: UploadProgress?
    @State private var busyUpload = false
    @State private var keepTarget: EffectGraph?
    @State private var hearing: EffectGraph?
    @FocusState private var inputFocused: Bool

    init(asSheet: Bool = false, startWith: EffectGraph? = nil) {
        self.asSheet = asSheet
        self.startWith = startWith
    }

    private var engine: ComposerEngine { app.composer }
    private var session: PedalSession { app.session }

    var body: some View {
        VStack(spacing: 0) {
            backendBanner
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(engine.messages) { message in
                            messageView(message).id(message.id)
                        }
                        if engine.isThinking {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text(engine.statusLine ?? "Thinking…").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                            }
                            .id("thinking")
                        }
                        if let p = progress {
                            VStack(alignment: .leading, spacing: 4) {
                                ProgressView(value: p.fraction)
                                Text(p.label).font(Theme.captionFont).foregroundStyle(Theme.textDim)
                            }
                            .card()
                        }
                    }
                    .padding(14)
                }
                .onChange(of: engine.messages.count) { _, _ in
                    if let last = engine.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
                .onChange(of: engine.isThinking) { _, thinking in
                    if thinking { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } }
                }
            }
            composerBar
        }
        .background(Theme.background)
        .navigationTitle("Composer")
        .inlineNavigationTitle()
        .toolbar {
            if asSheet {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { engine.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                    .accessibilityLabel("Start over")
            }
        }
        .task {
            await app.refreshCatalogue()
            if let g = startWith, engine.currentGraph?.id != g.id {
                engine.startEditing(g)
            }
        }
        .sheet(item: $hearing) { g in
            if let target = app.auditionTarget(for: g) {
                AuditionSheet(target: target, validatorCost: GraphValidator.validate(g, catalogue: engine.catalogue).cost)
            }
        }
        .confirmationDialog("Keep on pedal as…", isPresented: Binding(get: { keepTarget != nil }, set: { if !$0 { keepTarget = nil } }), titleVisibility: .visible) {
            ForEach(Array(PedalProtocol.customEffectIDs.dropLast()), id: \.self) { id in
                let taken = session.model.effects.first(where: { $0.id == id })
                Button(taken.map { "id \(id) — replaces \($0.name)" } ?? "id \(id)") {
                    if let g = keepTarget { keep(g, id: id) }
                }
            }
        }
    }

    // MARK: Pieces

    /// Same facts as Settings → AI composer: which model answers, and why, in one line.
    @ViewBuilder
    private var backendBanner: some View {
        let status = app.composerStatus
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: status.usingOnDevice ? "cpu" : (status.usingCanned ? "text.book.closed" : "exclamationmark.triangle"))
                    .foregroundStyle(status.usingOnDevice ? Theme.good : (status.usingCanned ? Theme.textDim : Theme.accent))
                Text(status.headline).font(Theme.captionFont)
                Spacer()
                if let g = engine.currentGraph {
                    Text("editing \(g.name)").font(Theme.captionFont).foregroundStyle(Theme.accent)
                }
            }
            if !status.usingOnDevice {
                Text(status.onDevice.reason)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Theme.textDim)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.surface)
        .accessibilityElement(children: .combine)
        .onAppear { app.refreshComposerBackend() }
    }

    private var composerBar: some View {
        VStack(spacing: 6) {
            if engine.messages.count <= 1 && engine.currentGraph == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["a slow chorus into a dark hall", "a simple tremolo", "an auto-wah", "a rockabilly slapback"], id: \.self) { s in
                            Button(s) { input = s; send() }.buttonStyle(.bordered).font(Theme.captionFont)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }
            HStack(spacing: 8) {
                TextField(engine.currentGraph == nil ? "Describe an effect…" : "What should change?", text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .font(Theme.bodyFont)
                    .textFieldStyle(.roundedBorder)
                    .focused($inputFocused)
                    .onSubmit(send)
                    .disabled(engine.isThinking)
                    .accessibilityLabel("Message to the composer")
                if engine.isThinking {
                    Button { engine.cancel() } label: { Image(systemName: "stop.fill").frame(width: 44, height: 44) }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Stop")
                } else {
                    Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title).frame(width: 44, height: 44) }
                        .buttonStyle(.plain)
                        .foregroundStyle(input.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.textDim : Theme.accent)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel("Send")
                }
            }
            .padding(10)
        }
        .background(Theme.surface)
    }

    @ViewBuilder
    private func messageView(_ m: ChatMessage) -> some View {
        switch m.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(m.text)
                    .font(Theme.bodyFont)
                    .padding(12)
                    .background(Theme.accentDim)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .accessibilityLabel("You: \(m.text)")
        case .status:
            Text(m.text)
                .font(Theme.captionFont)
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Status: \(m.text)")
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                Text(m.text).font(Theme.bodyFont)
                if let g = m.graph { graphCard(g, diff: m.diff, warnings: m.warnings) }
            }
            .padding(12)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func isHearing(_ g: EffectGraph) -> Bool {
        guard let t = app.auditionTarget(for: g) else { return false }
        return app.audition.isPlaying(t)
    }

    private func graphCard(_ g: EffectGraph, diff: GraphDiff?, warnings: [GraphIssue]) -> some View {
        let cost = GraphValidator.validate(g, catalogue: engine.catalogue).cost
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(g.displayTitle).font(Theme.labelFont)
                Spacer()
                Text("\(g.nodes.count) nodes · cost \(cost)").font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
            GraphDiagram(graph: g, catalogue: engine.catalogue)
            ForEach(Array(g.params.enumerated()), id: \.element.name) { i, p in
                Text("Knob \(i + 1): \(p.name) \(PrimParamSpec.format(p.min))–\(PrimParamSpec.format(p.max)) \(p.unit)")
                    .font(Theme.captionFont)
            }
            if let diff, !diff.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Changes").font(Theme.captionFont).foregroundStyle(Theme.accent)
                    ForEach(diff.changes) { c in
                        Text(c.summary).font(Theme.monoFont).foregroundStyle(Theme.textDim)
                    }
                }
            }
            ForEach(warnings) { w in
                Label(w.message, systemImage: "exclamationmark.triangle").font(Theme.captionFont).foregroundStyle(Theme.accent)
            }
            HStack(spacing: 8) {
                Button {
                    hearing = g
                } label: {
                    Label(isHearing(g) ? "Hearing" : "Hear it", systemImage: "ear").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.good)
                .accessibilityHint("Play this graph through this device")
                Button {
                    tryOnPedal(g)
                } label: {
                    Label("Try on pedal", systemImage: "bolt.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busyUpload || !session.isConnected)
                Button {
                    save(g)
                } label: {
                    Label("Save", systemImage: "tray.and.arrow.down").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button {
                    keepTarget = g
                } label: {
                    Label("Keep", systemImage: "internaldrive").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(busyUpload || !session.isConnected)
            }
            .font(Theme.captionFont)
        }
        .padding(10)
        .background(Theme.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Actions

    private func send() {
        let text = input
        input = ""
        Task { await engine.send(text) }
    }

    private func tryOnPedal(_ g: EffectGraph) {
        busyUpload = true
        Task {
            defer { busyUpload = false; progress = nil }
            do {
                try await session.tryGraphOnPedal(g, in: app.settings.settings.composerSlot) { progress = $0 }
                app.toast("\(g.displayTitle) is playing in slot \(app.settings.settings.composerSlot.letter) (scratch id \(PedalProtocol.scratchEffectID)).", .success)
            } catch {
                app.toast(error.localizedDescription, .error)
            }
        }
    }

    private func save(_ g: EffectGraph) {
        do {
            try app.library.save(g)
            engine.adopt(g)
            app.toast("Saved \(g.displayTitle) to the Library.", .success)
        } catch {
            app.toast("Could not save: \(error.localizedDescription)", .error)
        }
    }

    private func keep(_ g: EffectGraph, id: Int) {
        busyUpload = true
        Task {
            defer { busyUpload = false; progress = nil }
            do {
                let cost = try await session.uploadGraph(g, id: id) { progress = $0 }
                try? app.library.save(g)
                app.toast("Kept on the pedal as id \(id) (cost \(cost)) and saved to the Library.", .success)
            } catch {
                app.toast(error.localizedDescription, .error)
            }
        }
    }
}

#Preview {
    NavigationStack { ComposerView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
