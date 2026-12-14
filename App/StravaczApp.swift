import SwiftUI
import UserNotifications

@main
struct StravaczApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        #if DEBUG
        DemoServer.prepareIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .backgroundTask(.appRefresh(BackgroundCheck.identifier)) {
            await BackgroundCheck.run()
        }
    }
}

/// Lets notifications show while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
