import SwiftUI
import LocalAuthentication

/// Routes by role and gates everything behind the lock screen when enabled.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var isObscured = false

    var body: some View {
        NavigationStack {
            Group {
                switch model.settings.role {
                case .tracker: TrackerHomeView()
                case .partner: PartnerDashboardView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(Text("settings.title"))
                }
            }
        }
        // Content is blurred the instant the app leaves the foreground, so the
        // app switcher snapshot shows nothing readable.
        .privacyShield(isObscured || model.isLocked)
        .overlay {
            if model.isLocked { LockScreen() }
        }
        .onChange(of: scenePhase) { _, phase in
            isObscured = (phase != .active)
            if phase == .background && model.settings.requiresBiometricUnlock {
                model.isLocked = true
            }
        }
        .task {
            await NotificationService.shared.requestAuthorization()
        }
    }
}

struct LockScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: Theme.Space.m) {
                Image(systemName: "lock.fill").font(.largeTitle)
                Text("lock.title").font(Theme.Font.title)
                Button("lock.unlock") { authenticate() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .onAppear(perform: authenticate)
    }

    private func authenticate() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            model.isLocked = false
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "lock.reason")) { success, _ in
            Task { @MainActor in
                if success { model.isLocked = false }
            }
        }
    }
}
