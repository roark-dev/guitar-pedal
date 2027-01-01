import PedalCore
import SwiftUI

// MARK: - Toast

struct ToastView: View {
    let toast: Toast
    let dismiss: () -> Void

    private var color: Color {
        switch toast.style {
        case .info: return Theme.surfaceRaised
        case .error: return Theme.bad.opacity(0.9)
        case .success: return Theme.good.opacity(0.85)
        }
    }

    private var icon: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .success: return "checkmark.circle.fill"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
            Text(toast.text).font(Theme.bodyFont).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(toast.style == .info ? Theme.text : .black)
        .padding(14)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(radius: 8)
        .onTapGesture(perform: dismiss)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text((toast.style == .error ? "Error: " : "") + toast.text))
        .accessibilityHint("Tap to dismiss")
    }
}

// MARK: - Knob tile

/// One physical knob: label (slot + parameter), value bar, percent. Values are read-only
/// on purpose — the pedal's knobs set them.
struct KnobTile: View {
    let knob: KnobReadout
    var dimmed = false

    private var color: Color {
        guard let m = knob.mapping else { return Theme.textDim }
        return Theme.color(for: m.slot)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(knob.isExpression ? "EXP" : "\(knob.number)")
                    .font(knob.isExpression ? Theme.captionFont.weight(.bold) : Theme.captionFont)
                    .foregroundStyle(.black)
                    .frame(width: knob.isExpression ? 40 : 24, height: 24)
                    .background(Capsule().fill(color))
                Text(knob.label)
                    .font(Theme.labelFont)
                    .foregroundStyle(knob.isAssigned ? Theme.text : Theme.textDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                if knob.param?.rangeText != nil {
                    // The firmware sent a range, so the big number below is in real units;
                    // keep the percent of travel small for orientation.
                    Text(knob.percentText).font(Theme.captionFont).foregroundStyle(Theme.textDim).monospacedDigit()
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceRaised)
                    Capsule()
                        .fill(knob.isAssigned ? color : Theme.textDim.opacity(0.4))
                        .frame(width: max(8, geo.size.width * knob.fraction))
                        .animation(.linear(duration: 0.08), value: knob.value)
                }
            }
            .frame(height: 16)
            Text(knob.valueText)
                .font(Theme.bigValueFont)
                .foregroundStyle(knob.isAssigned ? Theme.text : Theme.textDim)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .card()
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(knob.title), \(knob.label)")
        .accessibilityValue(knob.valueText == knob.percentText ? knob.percentText : "\(knob.valueText), \(knob.percentText)")
    }
}

// MARK: - Slot card

struct SlotCard: View {
    let slot: PedalCore.Slot
    let state: SlotState
    let effectName: String
    let usesTempo: Bool
    let onToggle: (Bool) -> Void
    let onPick: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(slot.letter)
                .font(Theme.titleFont)
                .foregroundStyle(.black)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.color(for: slot)))
            Button(action: onPick) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(effectName)
                        .font(Theme.labelFont)
                        .foregroundStyle(state.isEmpty ? Theme.textDim : Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        Text(state.isEmpty ? "Tap to choose" : (state.isOn ? "On" : "Off"))
                        if usesTempo { Image(systemName: "metronome") }
                    }
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textDim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Slot \(slot.letter): \(effectName). Choose effect")
            Toggle("", isOn: Binding(get: { state.isOn }, set: onToggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(state.isEmpty)
                .accessibilityLabel("Slot \(slot.letter) on")
        }
        .card()
    }
}

// MARK: - Bypass pill

struct BypassPill: View {
    let bypassed: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle()
                    .fill(bypassed ? Theme.textDim : Theme.good)
                    .frame(width: 14, height: 14)
                    .shadow(color: bypassed ? .clear : Theme.good.opacity(0.8), radius: 6)
                Text(bypassed ? "BYPASSED" : "ACTIVE")
                    .font(Theme.labelFont)
                    .foregroundStyle(bypassed ? Theme.textDim : Theme.text)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 56)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(bypassed ? Theme.surface : Theme.surfaceRaised))
            .overlay(Capsule().stroke(bypassed ? Theme.textDim.opacity(0.4) : Theme.good.opacity(0.6), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel(bypassed ? "Bypassed. Double-tap to activate" : "Active. Double-tap to bypass")
        .accessibilityHint(enabled ? "" : "Bypass is controlled by the slot switches in A/B mode")
    }
}

// MARK: - Tempo

/// Shows the tempo and offers a tap button. Taps are averaged (last four intervals) and
/// sent as `TEMPO <ms>`; the pedal echoes `EV TAP`, which is what the display follows.
struct TempoView: View {
    let tempoMS: Int
    let relevant: Bool
    let onTempo: (Int) -> Void

    @State private var taps: [Date] = []

    private var bpmText: String {
        guard tempoMS > 0 else { return "—" }
        return String(Int((60_000.0 / Double(tempoMS)).rounded()))
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TEMPO").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bpmText).font(Theme.bigValueFont)
                    Text(tempoMS > 0 ? "BPM · \(tempoMS) ms" : "not set").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                }
            }
            Spacer()
            Button(action: tap) {
                Text("TAP")
                    .font(Theme.labelFont)
                    .frame(width: 96, height: 60)
                    .background(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).fill(Theme.accent))
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tap tempo")
            .accessibilityHint("Tap at least twice in rhythm")
        }
        .card()
        .opacity(relevant ? 1 : 0.7)
        .accessibilityElement(children: .contain)
    }

    private func tap() {
        let now = Date()
        // A pause longer than 2.5 s starts a new measurement.
        if let last = taps.last, now.timeIntervalSince(last) > 2.5 { taps.removeAll() }
        taps.append(now)
        if taps.count > 5 { taps.removeFirst(taps.count - 5) }
        guard taps.count >= 2 else { return }
        var intervals: [TimeInterval] = []
        for i in 1..<taps.count { intervals.append(taps[i].timeIntervalSince(taps[i - 1])) }
        let avg = intervals.reduce(0, +) / Double(intervals.count)
        let ms = min(max(Int((avg * 1000).rounded()), PedalProtocol.tempoRange.lowerBound), PedalProtocol.tempoRange.upperBound)
        onTempo(ms)
    }
}

// MARK: - Status bar

struct LinkStatusBar: View {
    let session: PedalSession
    let isSimulator: Bool
    /// Shown while a reconnect is pending ("Retry now") — e.g. right after starting
    /// `virtual_pedal` instead of waiting out the back-off.
    var onRetryNow: (() -> Void)? = nil

    private var rssi: Int? { session.linkRSSI ?? session.model.espRSSI }

    private var bars: Int {
        guard let r = rssi else { return 0 }
        switch r {
        case ..<(-90): return 1
        case -90 ..< -78: return 2
        case -78 ..< -66: return 3
        default: return 4
        }
    }

    private var statusText: String {
        switch session.connection {
        case .connected:
            switch session.handshake {
            case .running(let step): return "Connected · \(step)…"
            case .degraded(let failed) where failed.contains("PING"): return "Bridge only — pedal not answering"
            case .degraded: return "Connected (some queries failed)"
            case .incompatible(let v): return "Incompatible firmware \(v)"
            case .idle, .complete: return isSimulator ? "Demo pedal" : session.transport.displayName
            }
        case .connecting: return "Connecting…"
        case .disconnected(let reason):
            if let at = session.reconnectScheduledAt {
                return "Reconnecting in \(max(0, Int(at.timeIntervalSinceNow.rounded()))) s"
            }
            return reason.map { "Disconnected — \($0)" } ?? "Disconnected"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(session.isConnected ? Theme.good : (session.connection.isConnecting ? Theme.accent : Theme.bad))
                .frame(width: 10, height: 10)
            Text(statusText).font(Theme.captionFont).foregroundStyle(Theme.textDim).lineLimit(1)
            Spacer()
            if !session.isConnected, session.reconnectScheduledAt != nil, let onRetryNow {
                Button("Retry now", action: onRetryNow)
                    .font(Theme.captionFont)
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
            }
            if session.isConnected {
                HStack(spacing: 2) {
                    ForEach(1...4, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(i <= bars ? Theme.text : Theme.textDim.opacity(0.3))
                            .frame(width: 5, height: CGFloat(5 + i * 3))
                    }
                }
                .accessibilityLabel("Signal \(bars) of 4")
                if let r = rssi {
                    Text("\(r) dBm").font(Theme.captionFont).foregroundStyle(Theme.textDim).monospacedDigit()
                }
                if session.busyCommand != nil || session.isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Graph diagram

/// Left-to-right node boxes with straight connections — enough to see what feeds what.
struct GraphDiagram: View {
    let graph: EffectGraph
    var catalogue: PrimitiveCatalogue = .bundled

    private struct Placed: Identifiable {
        let id: String
        let label: String
        let column: Int
        let row: Int
        let isControl: Bool
    }

    /// Longest-path layering from `in`: column = 1 + max column of audio/control sources.
    private func layout() -> [Placed] {
        var column: [String: Int] = [:]
        let ids = graph.nodes.map(\.id)
        var incoming: [String: [String]] = [:]
        for c in graph.connections {
            let src = c.from.split(separator: ".").first.map(String.init) ?? c.from
            let dst = c.to.split(separator: ".").first.map(String.init) ?? c.to
            guard ids.contains(dst) else { continue }
            incoming[dst, default: []].append(src == "in" ? "in" : src)
        }
        func col(_ id: String, depth: Int) -> Int {
            if let c = column[id] { return c }
            if depth > 20 { return 1 }
            let sources = (incoming[id] ?? []).filter { $0 != "in" && ids.contains($0) }
            let c = 1 + (sources.map { col($0, depth: depth + 1) }.max() ?? 0)
            column[id] = c
            return c
        }
        var byColumn: [Int: [String]] = [:]
        for id in ids { byColumn[col(id, depth: 0), default: []].append(id) }
        var placed: [Placed] = []
        for (c, list) in byColumn {
            for (r, id) in list.enumerated() {
                let node = graph.node(id)!
                let isControl = catalogue.primitive(node.type)?.audioOutputs.isEmpty == true
                placed.append(Placed(id: id, label: "\(id)\n\(node.type)", column: c, row: r, isControl: isControl))
            }
        }
        return placed
    }

    var body: some View {
        let placed = layout()
        let columns = (placed.map(\.column).max() ?? 1) + 2
        let rows = max(1, placed.map(\.row).max().map { $0 + 1 } ?? 1)
        Canvas { ctx, size in
            let cellW = size.width / CGFloat(columns)
            let cellH = max(56, size.height / CGFloat(rows))
            func center(_ col: Int, _ row: Int) -> CGPoint {
                CGPoint(x: cellW * (CGFloat(col) + 0.5), y: cellH * (CGFloat(row) + 0.5))
            }
            var points: [String: CGPoint] = ["in": center(0, 0), "out": center(columns - 1, 0)]
            for p in placed { points[p.id] = center(p.column, p.row) }
            // Edges
            for c in graph.connections {
                let s = String(c.from.split(separator: ".").first ?? Substring(c.from))
                let d = String(c.to.split(separator: ".").first ?? Substring(c.to))
                guard let a = points[s], let b = points[d] else { continue }
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                let control = c.to.hasSuffix(".mod")
                ctx.stroke(path, with: .color(control ? Theme.slotB : Theme.accent),
                           style: StrokeStyle(lineWidth: 2, dash: control ? [5, 4] : []))
            }
            // Boxes
            func box(_ label: String, at p: CGPoint, fill: Color) {
                let rect = CGRect(x: p.x - cellW * 0.42, y: p.y - 22, width: cellW * 0.84, height: 44)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(fill))
                ctx.draw(Text(label).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(.black),
                         in: rect.insetBy(dx: 2, dy: 2))
            }
            box("in", at: points["in"]!, fill: Theme.good)
            box("out", at: points["out"]!, fill: Theme.good)
            for p in placed {
                box(p.label, at: points[p.id]!, fill: p.isControl ? Theme.slotB : Theme.slotA)
            }
        }
        .frame(height: CGFloat(rows) * 64)
        .accessibilityLabel("Signal diagram: \(graph.nodes.map { "\($0.id) \($0.type)" }.joined(separator: ", "))")
    }
}

#Preview("Knob tiles") {
    VStack {
        KnobTile(knob: PedalModel.previewConnected.knobs[0])
        KnobTile(knob: KnobReadout(number: 3, mapping: nil, param: nil, value: 0))
        TempoView(tempoMS: 500, relevant: true) { _ in }
        BypassPill(bypassed: false, enabled: true) {}
        GraphDiagram(graph: GraphExamples.wobbleVerb)
    }
    .padding()
    .background(Theme.background)
    .preferredColorScheme(.dark)
}
