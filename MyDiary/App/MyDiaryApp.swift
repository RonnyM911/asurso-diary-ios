import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        NotificationManager.shared.configure()
        BackgroundSyncManager.shared.register()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        BackgroundSyncManager.shared.scheduleNextRefresh()
    }
}

@main
struct MyDiaryApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = DiaryStore()
    @StateObject private var notificationManager = NotificationManager.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(notificationManager)
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        store.reloadFromDisk()
                        if store.isAuthenticated && !store.snapshot.settings.useDemoMode {
                            Task {
                                await store.syncNow()
                            }
                        }
                    } else if newPhase == .background {
                        BackgroundSyncManager.shared.scheduleNextRefresh()
                    }
                }
        }
    }
}
