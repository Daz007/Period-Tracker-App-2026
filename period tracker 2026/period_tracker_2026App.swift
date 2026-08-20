//
//  period_tracker_2026App.swift
//  period tracker 2026
//

import SwiftUI
import SwiftData
import UIKit

@main
struct period_tracker_2026App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let container: ModelContainer
    @State private var model: AppModel

    init() {
        let container = Persistence.makeContainer()
        self.container = container
        // `sync` is the seam: pass `MockPartnerSync()` to run the whole
        // app without an iCloud account.
        _model = State(initialValue: AppModel(context: ModelContext(container)))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { url in
                    // Deep link from a scanned QR code.
                    Task { await model.handlePairingURL(url, trackerName: "") }
                }
                .onReceive(NotificationCenter.default.publisher(for: .partnerSignalDidChange)) { _ in
                    Task { await model.refreshReceivedSignal() }
                }
        }
        .modelContainer(container)
    }
}

enum Persistence {
    /// Flip to `true` once the iCloud + Background Modes entitlements are added
    /// to the target. The user's own history then syncs across *their* devices
    /// through their private CloudKit database — a partner never touches it.
    static let usesPrivateCloudSync = false

    static let schema = Schema([
        CycleRecord.self,
        DailyLog.self,
        UserSettings.self,
        PartnerLink.self
    ])

    static func makeContainer() -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: usesPrivateCloudSync ? .automatic : .none
        )
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // A corrupt store must never take health data with it silently —
            // in production this surfaces a recovery screen instead.
            fatalError("Unable to open the local store: \(error)")
        }
    }
}

extension Notification.Name {
    static let partnerSignalDidChange = Notification.Name("partnerSignalDidChange")
}

/// Receives the contentless silent push from CloudKit. It carries no cycle
/// information — it is only a nudge to go and decrypt the latest envelope.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    nonisolated func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        await MainActor.run {
            NotificationCenter.default.post(name: .partnerSignalDidChange, object: nil)
        }
        return .newData
    }
}
