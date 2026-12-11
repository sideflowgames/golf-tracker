import SwiftUI
import WatchKit
import WatchConnectivity
import CoreLocation

@main
struct GolfTrackerWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchRootView().environmentObject(model)
        }
    }
}

final class WatchModel: NSObject, ObservableObject, WCSessionDelegate, CLLocationManagerDelegate {
    @Published var state = WatchState()
    @Published var location: CLLocation?
    /// Club picked by hand for the next shot; nil means use the recommended club.
    @Published var pickedClub: String?
    @Published var showClubs = false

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

    var here: Coord? { location.map { Coord($0.coordinate) } }

    func yards(to c: Coord?) -> Int? {
        guard let c, let h = here else { return nil }
        return Geo.yards(h, c)
    }

    var recommended: ClubDistance? {
        guard let y = yards(to: state.center) else { return nil }
        return recommendClub(for: y, clubs: state.clubs)
    }

    var activeClub: String? { pickedClub ?? recommended?.name }

    func send(_ kind: WatchEvent.Kind, hole: Int? = nil) {
        var ev = WatchEvent(kind: kind, hole: hole ?? state.hole)
        switch kind {
        case .shot:
            ev.club = activeClub
            ev.location = here
            state.strokes += 1
            pickedClub = nil
        case .putt:
            ev.club = "Putter"
            ev.location = here
            state.strokes += 1
            state.putts += 1
        case .penalty:
            state.strokes += 1
        case .undo:
            state.strokes = max(0, state.strokes - 1)
            state.putts = min(state.putts, state.strokes)
        case .setHole:
            state.hole = ev.hole
            state.strokes = 0
            state.putts = 0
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
        DispatchQueue.main.async { self.state = s }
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

// MARK: - Views

struct WatchRootView: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        if m.state.active {
            TabView {
                MainPage()
                MorePage()
            }
            .tabViewStyle(.verticalPage)
            .sheet(isPresented: $m.showClubs) { ClubPicker() }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "figure.golf").font(.largeTitle).foregroundStyle(.green)
                Text("Start a round on your iPhone").multilineTextAlignment(.center)
            }
        }
    }
}

struct MainPage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Text("H\(m.state.hole)").bold()
                Text("Par \(m.state.par)").foregroundStyle(.secondary)
                Spacer()
                Text("\(m.state.strokes)").bold().foregroundStyle(.green)
            }
            .font(.system(size: 15))

            if let c = m.yards(to: m.state.center) {
                Text("\(c)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.green)
                    .minimumScaleFactor(0.6)
                HStack {
                    Text("F \(m.yards(to: m.state.front).map { String($0) } ?? "–")")
                    Spacer()
                    Text("B \(m.yards(to: m.state.back).map { String($0) } ?? "–")")
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            } else {
                Text(m.state.center == nil ? "Green not mapped" : "Finding GPS…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            }

            Button {
                m.showClubs = true
            } label: {
                Text(m.activeClub ?? "Pick club")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.yellow)
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Button {
                    m.send(.shot)
                } label: {
                    Text("Shot").bold().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Button {
                    m.send(.putt)
                } label: {
                    Text("Putt").bold().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct MorePage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        VStack(spacing: 8) {
            Text("Strokes \(m.state.strokes) · Putts \(m.state.putts)").font(.system(size: 14))
            HStack(spacing: 6) {
                Button {
                    m.send(.penalty)
                } label: {
                    Label("Penalty", systemImage: "exclamationmark.triangle").labelStyle(.iconOnly)
                        .frame(maxWidth: .infinity)
                }
                .tint(.orange)
                Button {
                    m.send(.undo)
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 6) {
                Button {
                    m.send(.setHole, hole: m.state.hole - 1)
                } label: {
                    Image(systemName: "chevron.left").frame(maxWidth: .infinity)
                }
                .disabled(m.state.hole <= 1)
                Text("Hole \(m.state.hole)").font(.system(size: 14, weight: .semibold)).fixedSize()
                Button {
                    m.send(.setHole, hole: m.state.hole + 1)
                } label: {
                    Image(systemName: "chevron.right").frame(maxWidth: .infinity)
                }
                .disabled(m.state.hole >= m.state.holeCount)
            }
            Text("Round \(toParText(m.state.toPar))").font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

struct ClubPicker: View {
    @EnvironmentObject var m: WatchModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Button {
                m.pickedClub = nil
                dismiss()
            } label: {
                Text("Auto: \(m.recommended?.name ?? "none")").foregroundStyle(.green)
            }
            ForEach(m.state.clubs) { c in
                Button {
                    m.pickedClub = c.name
                    dismiss()
                } label: {
                    HStack {
                        Text(c.name)
                        Spacer()
                        Text("\(c.yards)").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
