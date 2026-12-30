import PedalCore
import SwiftUI

/// Raw protocol lines in and out with timestamps, a send box, copy and clear. This is
/// the debugging tool for the whole project: it works in bridge-only mode and against
/// nRF Connect's UART demo too.
struct ConsoleView: View {
    @Environment(AppModel.self) private var app
    @State private var input = ""
    @State private var autoscroll = true
    @FocusState private var inputFocused: Bool

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private var session: PedalSession { app.session }

    var body: some View {
        VStack(spacing: 0) {
            // Which link these lines belong to, so "the firmware answering" is unmistakable.
            HStack(spacing: 8) {
                Text(session.transport.consoleTag)
                    .font(Theme.monoFont.bold())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(session.transport.consoleTag == "TCP" ? Theme.slotB : (session.transport.consoleTag == "BLE" ? Theme.slotA : Theme.textDim)))
                Text(session.transport.displayName).font(Theme.captionFont).foregroundStyle(Theme.textDim)
                Spacer()
                Text(session.connection.label).font(Theme.captionFont).foregroundStyle(session.isConnected ? Theme.good : Theme.textDim)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Theme.surface)
            .accessibilityElement(children: .combine)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(session.console.entries) { entry in
                            row(entry).id(entry.id)
                        }
                    }
                    .padding(12)
                }
                .background(Color.black)
                .onChange(of: session.console.entries.count) { _, _ in
                    if autoscroll, let last = session.console.entries.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            Divider()
            HStack(spacing: 8) {
                TextField("Type a line, e.g. STATE? or MAP 2 0 1", text: $input)
                    .font(Theme.monoFont)
                    .textFieldStyle(.roundedBorder)
                    .noAutocorrect()
                    .focused($inputFocused)
                    .onSubmit(send)
                    .accessibilityLabel("Protocol line to send")
                Button(action: send) {
                    Image(systemName: "paperplane.fill").font(.title3).frame(width: 44, height: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || !session.isConnected)
                .accessibilityLabel("Send")
            }
            .padding(10)
            .background(Theme.surface)

            quickCommands
        }
        .background(Theme.background)
        .navigationTitle("Console")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: $autoscroll) { Image(systemName: "arrow.down.to.line") }
                    .toggleStyle(.button)
                    .accessibilityLabel("Auto-scroll")
                Button {
                    Pasteboard.copy(session.console.transcript)
                    app.toast("Console copied (\(session.console.entries.count) lines).", .success)
                } label: { Image(systemName: "doc.on.doc") }
                    .accessibilityLabel("Copy transcript")
                Button(role: .destructive) { session.clearConsole() } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Clear console")
            }
        }
    }

    private var quickCommands: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(["PING", "VER?", "ESP?", "FX?", "STATE?", "MAP?", "KNOBS?", "SWMODE?", "FXLIST", "PRIMS"], id: \.self) { cmd in
                    Button(cmd) { Task { await session.sendRaw(cmd) } }
                        .font(Theme.monoFont)
                        .buttonStyle(.bordered)
                        .disabled(!session.isConnected)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(Theme.surface)
    }

    private func row(_ entry: ConsoleEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Self.timeFormat.string(from: entry.time))
                .foregroundStyle(Theme.textDim)
            if !entry.tag.isEmpty {
                Text(entry.tag)
                    .foregroundStyle(tagColor(entry.tag))
                    .frame(width: 36, alignment: .leading)
            }
            Text(entry.direction.rawValue)
                .foregroundStyle(color(for: entry.direction))
                .frame(width: 14)
            Text(entry.text)
                .foregroundStyle(color(for: entry.direction))
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(Theme.monoFont)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.tag) \(label(for: entry.direction)) \(entry.text)")
    }

    /// Bluetooth sky, TCP lilac, demo dim — so a glance tells which link answered.
    private func tagColor(_ tag: String) -> Color {
        switch tag {
        case "BLE": return Theme.slotA
        case "TCP": return Theme.slotB
        default: return Theme.textDim
        }
    }

    private func color(for d: ConsoleEntry.Direction) -> Color {
        switch d {
        case .tx: return Theme.accent
        case .rx: return Theme.good
        case .note: return Theme.textDim
        }
    }

    private func label(for d: ConsoleEntry.Direction) -> String {
        switch d {
        case .tx: return "sent"
        case .rx: return "received"
        case .note: return "note"
        }
    }

    private func send() {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        input = ""
        Task { await session.sendRaw(line) }
    }
}

#Preview {
    NavigationStack { ConsoleView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
