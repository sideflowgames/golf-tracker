import SwiftUI
import WatchKit
import WatchConnectivity
import CoreLocation
import HealthKit

@main
struct GolfTrackerWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @StateObject private var model = WatchModel.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView().environmentObject(model)
        }
    }
}

/// The iPhone opens this app by asking it to start a golf workout.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        WorkoutManager.shared.start()
    }
}

/// A golf workout keeps the app on screen and GPS running for the whole round.
final class WorkoutManager: NSObject, HKWorkoutSessionDelegate {
    static let shared = WorkoutManager()

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    func start() {
        guard session == nil, HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        store.requestAuthorization(toShare: share, read: nil) { _, _ in
            DispatchQueue.main.async { self.begin() }
        }
    }

    private func begin() {
        guard session == nil else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .golf
        config.locationType = .outdoor
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            s.delegate = self
            session = s
            builder = b
            let now = Date()
            s.startActivity(with: now)
            b.beginCollection(withStart: now) { _, _ in }
        } catch {
            print("Workout start failed: \(error.localizedDescription)")
        }
    }

    func end() {
        guard let s = session else { return }
        s.end()
        let b = builder
        b?.endCollection(withEnd: Date()) { _, _ in
            b?.finishWorkout { _, _ in }
        }
        session = nil
        builder = nil
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {}

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.session = nil
            self.builder = nil
        }
    }
}

final class WatchModel: NSObject, ObservableObject, WCSessionDelegate, CLLocationManagerDelegate {
    static let shared = WatchModel()

    @Published var state = WatchState()
    @Published var location: CLLocation?
    /// Club picked by hand for the next tracked shot; nil means the recommended club.
    @Published var pickedClub: String?

    private let lm = CLLocationManager()

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyBest
        lm.requestWhenInUseAuthorization()
        lm.startUpdatingLocation()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: Distances

    var here: Coord? { location.map { Coord($0.coordinate) } }

    func yards(to c: Coord?) -> Int? {
        guard let c, let h = here else { return nil }
        return Geo.yards(h, c)
    }

    /// Today's pin if set, otherwise the middle of the green.
    var aim: Coord? { state.pin ?? state.center }

    var shotBearing: Double {
        guard let a = aim else { return 0 }
        if let h = here, Geo.meters(h, a) > 5 { return Geo.bearing(h, a) }
        if let t = state.tee { return Geo.bearing(t, a) }
        return 0
    }

    var holeBearing: Double {
        guard let c = state.center, let t = state.tee else { return shotBearing }
        return Geo.bearing(t, c)
    }

    var playsLikeYards: Int? {
        guard let y = yards(to: aim), state.wind != nil else { return nil }
        return playsLike(yards: y, shotBearing: shotBearing, wind: state.wind)
    }

    var recommended: ClubDistance? {
        guard let y = playsLikeYards ?? yards(to: aim) else { return nil }
        return recommendClub(for: y, clubs: state.clubs)
    }

    var activeClub: String? { pickedClub ?? recommended?.name }

    /// Live distance from where you tracked your last shot to where you're standing.
    var lastShotLive: Int? {
        guard let l = state.lastShot, let y = yards(to: l), y > 3 else { return nil }
        return y
    }

    // MARK: Sending

    func send(_ kind: WatchEvent.Kind, value: Int? = nil, text: String? = nil, location: Coord? = nil, hole: Int? = nil) {
        var ev = WatchEvent(kind: kind, hole: hole ?? state.hole, value: value, text: text, location: location)
        let current = ev.hole == state.hole
        switch kind {
        case .trackShot:
            guard let h = here else { return }
            ev.club = activeClub
            ev.location = h
            if let last = state.lastShot, !state.shots.isEmpty {
                state.shots[state.shots.count - 1].yards = Geo.yards(last, h)
            }
            state.shots.append(WatchShot(id: ev.id, club: ev.club, yards: nil))
            state.lastShot = h
            pickedClub = nil
        case .undoShot:
            if !state.shots.isEmpty { state.shots.removeLast() }
        case .setHole:
            state.hole = ev.hole
            state.score = nil
            state.putts = nil
            state.shots = []
            state.lastShot = nil
        case .setScore:
            if current { state.score = value }
            if let i = state.holes.firstIndex(where: { $0.number == ev.hole }) { state.holes[i].score = value }
        case .setPutts:
            if current { state.putts = value }
        case .setFairway:
            if current { state.fairway = text }
        case .setGIR:
            if current { state.gir = value.flatMap { $0 < 0 ? nil : $0 == 1 } }
        case .setChips:
            if current { state.chips = value ?? 0 }
        case .setSand:
            if current { state.sand = value ?? 0 }
        case .setPenalties:
            if current { state.penalties = value ?? 0 }
        case .setPin:
            if current { state.pin = location }
        }
        deliver(ev)
        WKInterfaceDevice.current().play(.click)
    }

    private func deliver(_ ev: WatchEvent) {
        guard WCSession.isSupported(), let data = try? JSONEncoder().encode(ev) else { return }
        let payload: [String: Any] = [SyncKey.event: data]
        let s = WCSession.default
        if s.isReachable {
            s.sendMessage(payload, replyHandler: nil) { _ in
                s.transferUserInfo(payload)
            }
        } else {
            s.transferUserInfo(payload)
        }
    }

    private func load(_ ctx: [String: Any]) {
        guard let d = ctx[SyncKey.state] as? Data,
              let s = try? JSONDecoder().decode(WatchState.self, from: d) else { return }
        DispatchQueue.main.async {
            self.state = s
            if s.active { WorkoutManager.shared.start() } else { WorkoutManager.shared.end() }
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        load(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        load(applicationContext)
    }

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        DispatchQueue.main.async { self.location = last }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
