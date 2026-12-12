import Foundation
import HealthKit

/// Opens the Watch app by asking it to start a golf workout (the way 18 Birdies does).
/// Needs the HealthKit entitlement; if the install was signed without it, this quietly does nothing.
enum WatchLauncher {
    private static let store = HKHealthStore()

    static func launch() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        store.requestAuthorization(toShare: share, read: nil) { _, _ in
            let config = HKWorkoutConfiguration()
            config.activityType = .golf
            config.locationType = .outdoor
            store.startWatchApp(with: config) { _, error in
                if let error { print("Watch launch failed: \(error.localizedDescription)") }
            }
        }
    }
}
