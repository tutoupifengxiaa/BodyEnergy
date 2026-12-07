import SwiftUI
import WatchKit
import WidgetKit

@MainActor
final class BodyEnergyWatchDelegate: NSObject, WKApplicationDelegate {
    let manager: WatchConnectivityManager
    let viewModel: WatchEnergyViewModel

    override init() {
        let manager = WatchConnectivityManager()
        self.manager = manager
        self.viewModel = WatchEnergyViewModel(manager: manager)
        super.init()
    }

    func applicationDidFinishLaunching() {
        manager.activate(requestLatest: false)
        if manager.activities.active?.kind == .workout {
            Task { await manager.activities.workoutController.recoverActiveSession() }
        }
        WidgetCenter.shared.reloadAllTimelines()
        scheduleHealthRefresh()
    }

    // watchOS treats the date as a request and may run the refresh later.
    func scheduleHealthRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: .now.addingTimeInterval(15 * 60),
            userInfo: "health" as NSString) { _ in }
    }

    func handleActiveWorkoutRecovery() {
        Task { await manager.activities.workoutController.recoverActiveSession() }
    }
}

@main
struct BodyEnergyWatchApp: App {
    @WKApplicationDelegateAdaptor(BodyEnergyWatchDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(appDelegate.viewModel)
        }
        .backgroundTask(.appRefresh("health")) {
            await appDelegate.scheduleHealthRefresh()
            await appDelegate.manager.refreshInBackground()
        }
        .backgroundTask(.watchConnectivity) {
            await appDelegate.manager.receiveBackgroundUpdates()
        }
    }
}
