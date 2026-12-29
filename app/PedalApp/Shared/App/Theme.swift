import SwiftUI
import PedalCore
/// Stage-friendly look: near-black background, amber accent, large type, high contrast.
/// Everything visual goes through here so the whole app can be re-tuned in one place.
enum Theme {
    static let background = Color(red: 0.06, green: 0.06, blue: 0.07)
    static let surface = Color(red: 0.12, green: 0.12, blue: 0.14)
    static let surfaceRaised = Color(red: 0.17, green: 0.17, blue: 0.20)
    static let accent = Color(red: 1.0, green: 0.69, blue: 0.0)      // amber
    static let accentDim = Color(red: 0.55, green: 0.38, blue: 0.0)
    static let slotA = Color(red: 0.36, green: 0.78, blue: 1.0)      // sky
    static let slotB = Color(red: 0.75, green: 0.55, blue: 1.0)      // lilac
    static let good = Color(red: 0.35, green: 0.85, blue: 0.45)
    static let bad = Color(red: 1.0, green: 0.35, blue: 0.35)
    static let text = Color.white
    static let textDim = Color.white.opacity(0.62)

    static func color(for slot: PedalCore.Slot) -> Color { slot == .a ? slotA : slotB }

    static let corner: CGFloat = 18

    // Type ramp: readable from a metre away.
    static let titleFont = Font.system(size: 34, weight: .bold, design: .rounded)
    static let bigValueFont = Font.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit()
    static let labelFont = Font.system(size: 20, weight: .semibold, design: .rounded)
    static let bodyFont = Font.system(size: 17, weight: .regular, design: .rounded)
    static let captionFont = Font.system(size: 14, weight: .medium, design: .rounded)
    static let monoFont = Font.system(size: 14, weight: .regular, design: .monospaced)
}

struct CardStyle: ViewModifier {
    var raised = false

    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(raised ? Theme.surfaceRaised : Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

extension View {
    func card(raised: Bool = false) -> some View { modifier(CardStyle(raised: raised)) }

    /// Big, thumb-friendly button body used for the primary action on each screen.
    func bigButton(fill: Color = Theme.accent, foreground: Color = .black) -> some View {
        self
            .font(Theme.labelFont)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 60)
            .background(fill)
            .foregroundStyle(foreground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    /// Hides a view on macOS where the modifier does not exist.
    @ViewBuilder
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func noAutocorrect() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }
}

/// Copy to the system pasteboard on either platform.
enum Pasteboard {
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
