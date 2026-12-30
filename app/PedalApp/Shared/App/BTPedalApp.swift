import PedalCore
import PedalDSP
import SwiftUI

@main
struct BTPedalApp: App {
    @State private var app = AppModel.live()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                #if os(macOS)
                .frame(minWidth: 480, minHeight: 720)
                #endif
                .onChange(of: scenePhase) { _, phase in
                    // Coming back from System Settings (Apple Intelligence switched on, model
                    // downloaded): re-check the on-device model and switch to it.
                    if phase == .active { app.refreshComposerBackend() }
                    // No background-audio mode: stop the local audition when we leave.
                    if phase == .background { app.audition.stop() }
                }
        }
        #if os(macOS)
        .defaultSize(width: 520, height: 860)
        #endif
    }
}

/// Connect screen until a link exists (or is being made), then the tabs. Toasts and the
/// demo narration float above everything.
struct RootView: View {
    @Environment(AppModel.self) private var app

    private var showConnect: Bool {
        if case .disconnected = app.session.connection, app.session.reconnectScheduledAt == nil {
            return true
        }
        return false
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.background.ignoresSafeArea()
            Group {
                if showConnect {
                    ConnectView()
                } else {
                    MainTabs()
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showConnect)

            VStack(spacing: 8) {
                if let line = app.demoNarration {
                    ToastView(toast: Toast(text: "Demo: " + line, style: .info)) {}
                }
                ForEach(app.toasts) { toast in
                    ToastView(toast: toast) { app.dismiss(toast) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .animation(.spring(duration: 0.3), value: app.toasts)
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("Home", systemImage: "dial.medium") }
            NavigationStack { EffectsView() }
                .tabItem { Label("Effects", systemImage: "waveform") }
            NavigationStack { MappingView() }
                .tabItem { Label("Knobs", systemImage: "slider.horizontal.3") }
            NavigationStack { LibraryView() }
                .tabItem { Label("Library", systemImage: "books.vertical") }
            NavigationStack { ConsoleView() }
                .tabItem { Label("Console", systemImage: "terminal") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

#Preview("Connected") {
    RootView().environment(AppModel.preview()).preferredColorScheme(.dark)
}

#Preview("Disconnected") {
    RootView().environment(AppModel.preview(connection: .disconnected(reason: nil))).preferredColorScheme(.dark)
}
