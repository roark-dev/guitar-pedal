import PedalCore
import SwiftUI
import UniformTypeIdentifiers

/// Custom effects stored on this device: open, import, export, delete, compose new.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @State private var importing = false
    @State private var showComposer = false

    private var library: GraphLibrary { app.library }

    /// Which library graphs are also stored on the pedal (by name match in FXLIST).
    private func pedalID(for graph: EffectGraph) -> Int? {
        app.session.model.effects.first(where: { $0.isCustom && $0.name == graph.name })?.id
    }

    var body: some View {
        List {
            if library.graphs.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No custom effects yet.").font(Theme.labelFont)
                        Text("Compose one with the AI composer, or import a .pedalfx.json file.")
                            .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            Section {
                ForEach(library.graphs) { graph in
                    NavigationLink(value: graph.id) {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform.path")
                                .font(.title2)
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(graph.displayTitle).font(Theme.labelFont)
                                HStack(spacing: 8) {
                                    Text(graph.name).font(Theme.monoFont)
                                    Text("\(graph.nodes.count) nodes · \(graph.params.count) knobs")
                                    if let id = pedalID(for: graph) { Text("on pedal · id \(id)").foregroundStyle(Theme.good) }
                                }
                                .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.surface)
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? library.delete(id: library.graphs[i].id)
                    }
                }
            } header: {
                Text(library.graphs.isEmpty ? "" : "\(library.graphs.count) effects")
            } footer: {
                if !library.unreadableFiles.isEmpty {
                    Text("Could not read: \(library.unreadableFiles.joined(separator: ", "))").foregroundStyle(Theme.bad)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Library")
        .inlineNavigationTitle()
        .navigationDestination(for: UUID.self) { id in
            if let graph = library.graph(id: id) {
                GraphDetailView(graphID: graph.id)
            } else {
                Text("This effect was deleted.").foregroundStyle(Theme.textDim)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { importing = true } label: { Image(systemName: "square.and.arrow.down") }
                    .accessibilityLabel("Import effect file")
                Button { showComposer = true } label: { Image(systemName: "sparkles") }
                    .accessibilityLabel("Compose a new effect")
                Button { library.reload() } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Reload library")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                var count = 0
                for url in urls {
                    do {
                        _ = try library.importGraph(from: url)
                        count += 1
                    } catch {
                        app.toast("Could not import \(url.lastPathComponent): \(error.localizedDescription)", .error)
                    }
                }
                if count > 0 { app.toast("Imported \(count) effect\(count == 1 ? "" : "s").", .success) }
            case .failure(let error):
                app.toast(error.localizedDescription, .error)
            }
        }
        .sheet(isPresented: $showComposer) {
            NavigationStack { ComposerView(asSheet: true) }
                .environment(app)
                .preferredColorScheme(.dark)
        }
        .onAppear { library.reload() }
    }
}

#Preview {
    NavigationStack { LibraryView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
