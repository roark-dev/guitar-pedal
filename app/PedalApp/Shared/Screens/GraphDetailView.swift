import PedalCore
import PedalDSP
import SwiftUI

/// One custom effect: diagram, nodes, knobs, validation, and the pedal actions
/// (Try on pedal → scratch id 115; Keep on pedal → a permanent id 100–114).
struct GraphDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let graphID: UUID

    @State private var progress: UploadProgress?
    @State private var busy = false
    @State private var pickingKeepID = false
    @State private var confirmDelete = false
    @State private var exportURL: URL?
    @State private var editing = false

    private var graph: EffectGraph? { app.library.graph(id: graphID) }
    private var session: PedalSession { app.session }
    private var catalogue: PrimitiveCatalogue { session.model.primitives ?? .bundled }

    var body: some View {
        if let graph {
            content(graph)
        } else {
            Text("Deleted").foregroundStyle(Theme.textDim)
        }
    }

    private func content(_ graph: EffectGraph) -> some View {
        let report = GraphValidator.validate(graph, catalogue: catalogue)
        let pedalID = session.model.effects.first(where: { $0.isCustom && $0.name == graph.name })?.id
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(graph, report: report, pedalID: pedalID)
                actions(graph, report: report, pedalID: pedalID)
                if let target = app.auditionTarget(for: graph) {
                    AuditionCard(target: target, validatorCost: report.cost)
                }
                if let p = progress {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: p.fraction)
                        Text(p.label).font(Theme.captionFont).foregroundStyle(Theme.textDim)
                    }
                    .card()
                }
                if !report.issues.isEmpty { issues(report) }
                diagram(graph)
                knobs(graph)
                nodes(graph)
                connections(graph)
                if let notes = graph.notes, !notes.isEmpty {
                    Text(notes).font(Theme.bodyFont).foregroundStyle(Theme.textDim).card()
                }
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle(graph.displayTitle)
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let url = exportURL {
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share effect file")
                }
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete from library")
            }
        }
        .onAppear { exportURL = try? app.library.exportURL(for: graph) }
        .confirmationDialog("Delete \(graph.displayTitle) from the library?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                try? app.library.delete(id: graph.id)
                dismiss()
            }
        }
        .confirmationDialog("Keep on pedal as…", isPresented: $pickingKeepID, titleVisibility: .visible) {
            ForEach(Array(PedalProtocol.customEffectIDs.dropLast()), id: \.self) { id in
                let taken = session.model.effects.first(where: { $0.id == id })
                Button(taken.map { "id \(id) — replaces \($0.name)" } ?? "id \(id)") {
                    upload(graph, to: id)
                }
            }
        } message: {
            Text("Ids 100–114 persist on the pedal; 115 is the scratch slot used by “Try”.")
        }
        .sheet(isPresented: $editing) {
            NavigationStack { ComposerView(asSheet: true, startWith: graph) }
                .environment(app)
                .preferredColorScheme(.dark)
        }
    }

    // MARK: Sections

    private func header(_ graph: EffectGraph, report: ValidationReport, pedalID: Int?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(graph.name).font(Theme.monoFont).foregroundStyle(Theme.textDim)
                Spacer()
                if let id = pedalID {
                    Label("on pedal · id \(id)", systemImage: "checkmark.circle.fill").font(Theme.captionFont).foregroundStyle(Theme.good)
                }
            }
            HStack(spacing: 14) {
                stat("\(graph.nodes.count)", "nodes")
                stat("\(graph.params.count)", "knobs")
                stat("\(report.cost)", "cost of \(report.budget)")
                if graph.tempo != nil { stat("♩", "tempo") }
            }
            if let created = graph.createdDate {
                Text("Created \(created.formatted(date: .abbreviated, time: .shortened))")
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        }
        .card()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(Theme.labelFont)
            Text(label).font(Theme.captionFont).foregroundStyle(Theme.textDim)
        }
    }

    private func actions(_ graph: EffectGraph, report: ValidationReport, pedalID: Int?) -> some View {
        VStack(spacing: 10) {
            Button {
                tryOnPedal(graph)
            } label: {
                Label("Try on pedal (slot \(app.settings.settings.composerSlot.letter))", systemImage: "bolt.fill").bigButton()
            }
            .buttonStyle(.plain)
            .disabled(busy || !session.isConnected || !report.isValid)
            HStack(spacing: 10) {
                Button {
                    pickingKeepID = true
                } label: {
                    Label("Keep on pedal", systemImage: "internaldrive").bigButton(fill: Theme.surfaceRaised, foreground: Theme.text)
                }
                .buttonStyle(.plain)
                .disabled(busy || !session.isConnected || !report.isValid)
                Button {
                    editing = true
                } label: {
                    Label("Edit with AI", systemImage: "sparkles").bigButton(fill: Theme.surfaceRaised, foreground: Theme.text)
                }
                .buttonStyle(.plain)
            }
            if let id = pedalID, session.isConnected {
                Button(role: .destructive) {
                    Task {
                        do {
                            try await session.deleteGraphOnPedal(id: id)
                            app.toast("Removed id \(id) from the pedal.", .info)
                        } catch {
                            app.toast(error.localizedDescription, .error)
                        }
                    }
                } label: {
                    Text("Remove from pedal (id \(id))").font(Theme.captionFont)
                }
                .disabled(session.model.effectIDsInUse.contains(id))
            }
            if !session.isConnected {
                Text("Connect to a pedal (or the simulator) to upload.").font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        }
    }

    private func issues(_ report: ValidationReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(report.issues) { issue in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(issue.severity == .error ? Theme.bad : Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(issue.message).font(Theme.bodyFont)
                        Text(issue.path).font(Theme.monoFont).foregroundStyle(Theme.textDim)
                    }
                }
            }
        }
        .card(raised: true)
    }

    private func diagram(_ graph: EffectGraph) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Signal path").font(Theme.labelFont)
            GraphDiagram(graph: graph, catalogue: catalogue)
            Text("Solid: audio · dashed: control").font(Theme.captionFont).foregroundStyle(Theme.textDim)
        }
        .card()
    }

    private func knobs(_ graph: EffectGraph) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Knobs").font(Theme.labelFont)
            if graph.params.isEmpty {
                Text("No knobs exposed.").font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
            ForEach(Array(graph.params.enumerated()), id: \.element.name) { i, p in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(i + 1)").font(Theme.captionFont).foregroundStyle(.black)
                        .frame(width: 22, height: 22).background(Circle().fill(Theme.accent))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(p.name) · \(fmt(p.min))–\(fmt(p.max)) \(p.unit) (\(p.curve.rawValue)), default \(fmt(p.defaultValue))")
                            .font(Theme.bodyFont)
                        Text(p.targets.map { t in
                            var s = "\(t.node).\(t.param)"
                            if let sc = t.scale { s += " ×\(fmt(sc))" }
                            if let o = t.offset { s += " +\(fmt(o))" }
                            return s
                        }.joined(separator: ", "))
                        .font(Theme.monoFont).foregroundStyle(Theme.textDim)
                    }
                }
            }
            if let t = graph.tempo {
                Text("Tap tempo drives \(t.param) (divisions \(t.divisions.map(fmt).joined(separator: ", ")))")
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        }
        .card()
    }

    private func nodes(_ graph: EffectGraph) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nodes").font(Theme.labelFont)
            ForEach(graph.nodes) { n in
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(n.id).font(Theme.monoFont).foregroundStyle(Theme.slotA)
                        Text(n.type).font(Theme.bodyFont)
                        Spacer()
                        if let cost = catalogue.primitive(n.type)?.cost {
                            Text("cost \(cost)").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                        }
                    }
                    if !n.params.isEmpty {
                        Text(n.params.keys.sorted().map { "\($0)=\(n.params[$0]!.description)" }.joined(separator: "  "))
                            .font(Theme.monoFont).foregroundStyle(Theme.textDim)
                    }
                }
            }
        }
        .card()
    }

    private func connections(_ graph: EffectGraph) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Connections").font(Theme.labelFont)
            ForEach(Array(graph.connections.enumerated()), id: \.offset) { _, c in
                Text("\(c.from)  →  \(c.to)").font(Theme.monoFont).foregroundStyle(Theme.textDim)
            }
        }
        .card()
    }

    // MARK: Actions

    private func tryOnPedal(_ graph: EffectGraph) {
        busy = true
        Task {
            defer { busy = false; progress = nil }
            do {
                try await session.tryGraphOnPedal(graph, in: app.settings.settings.composerSlot) { progress = $0 }
                app.toast("\(graph.displayTitle) is playing in slot \(app.settings.settings.composerSlot.letter).", .success)
            } catch {
                app.toast(error.localizedDescription, .error)
            }
        }
    }

    private func upload(_ graph: EffectGraph, to id: Int) {
        busy = true
        Task {
            defer { busy = false; progress = nil }
            do {
                let cost = try await session.uploadGraph(graph, id: id) { progress = $0 }
                app.toast("Stored on the pedal as id \(id) (cost \(cost)).", .success)
            } catch {
                app.toast(error.localizedDescription, .error)
            }
        }
    }

    private func fmt(_ v: Double) -> String { PrimParamSpec.format(v) }
}

#Preview {
    NavigationStack { GraphDetailView(graphID: GraphExamples.wobbleVerb.id) }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
