import Foundation
import CoreLocation
import Combine

// MARK: - Coordinates & geometry (shared by iPhone and Watch)

struct Coord: Codable, Hashable {
    var lat: Double
    var lon: Double

    init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }

    init(_ c: CLLocationCoordinate2D) {
        self.lat = c.latitude
        self.lon = c.longitude
    }

    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

enum Geo {
    static let metersPerYard = 0.9144

    static func meters(_ a: Coord, _ b: Coord) -> Double {
        CLLocation(latitude: a.lat, longitude: a.lon)
            .distance(from: CLLocation(latitude: b.lat, longitude: b.lon))
    }

    static func yards(_ a: Coord, _ b: Coord) -> Int {
        Int((meters(a, b) / metersPerYard).rounded())
    }

    /// Compass bearing from a to b, in degrees (0 = north).
    static func bearing(_ a: Coord, _ b: Coord) -> Double {
        let p1 = a.lat * .pi / 180
        let p2 = b.lat * .pi / 180
        let dl = (b.lon - a.lon) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Point `meters` away from `c` along `bearingDeg`.
    static func offset(_ c: Coord, bearingDeg: Double, meters: Double) -> Coord {
        let b = bearingDeg * .pi / 180
        let dLat = meters * cos(b) / 110_540
        let dLon = meters * sin(b) / (111_320 * cos(c.lat * .pi / 180))
        return Coord(lat: c.lat + dLat, lon: c.lon + dLon)
    }

    static func centroid(_ pts: [Coord]) -> Coord {
        guard !pts.isEmpty else { return Coord(lat: 0, lon: 0) }
        let lat = pts.map(\.lat).reduce(0, +) / Double(pts.count)
        let lon = pts.map(\.lon).reduce(0, +) / Double(pts.count)
        return Coord(lat: lat, lon: lon)
    }
}

// MARK: - Clubs

struct ClubDistance: Codable, Hashable, Identifiable {
    var name: String
    var yards: Int
    var id: String { name }
}

/// Shortest club that still carries the distance (with a 3-yard cushion), else the longest club.
func recommendClub(for yards: Int, clubs: [ClubDistance]) -> ClubDistance? {
    let sorted = clubs.filter { $0.yards > 0 }.sorted { $0.yards < $1.yards }
    guard !sorted.isEmpty else { return nil }
    return sorted.first(where: { $0.yards >= yards - 3 }) ?? sorted.last
}

func toParText(_ n: Int) -> String {
    n == 0 ? "E" : (n > 0 ? "+\(n)" : "\(n)")
}

// MARK: - Wind

struct Wind: Codable, Hashable {
    var mph: Double
    /// Direction the wind blows FROM, degrees (0 = north).
    var fromDeg: Double
    var gustMph: Double? = nil
}

/// Rule of thumb: +1% per mph of headwind, -0.5% per mph of tailwind. Slope is not included.
func playsLike(yards: Int, shotBearing: Double, wind: Wind?) -> Int {
    guard let w = wind, yards > 0 else { return yards }
    let diff = (w.fromDeg - shotBearing) * .pi / 180
    let head = w.mph * cos(diff)
    let factor = head >= 0 ? 0.01 * head : 0.005 * head
    return Int((Double(yards) * (1 + factor)).rounded())
}

/// Rotation (degrees) for an up-arrow so it shows where the wind blows, with "up" = toward the target.
func windArrowRotation(_ w: Wind, shotBearing: Double) -> Double {
    w.fromDeg + 180 - shotBearing
}

// MARK: - Watch <-> iPhone messages

enum SyncKey {
    static let event = "event"
    static let state = "state"
}

/// Sent from the Watch to the iPhone.
struct WatchEvent: Codable {
    enum Kind: String, Codable {
        case trackShot, undoShot, setHole, setScore, setPutts, setFairway, setGIR, setChips, setSand, setPenalties, setPin
    }

    var id: UUID = UUID()
    var kind: Kind
    var hole: Int
    var value: Int? = nil
    var text: String? = nil
    var club: String? = nil
    var location: Coord? = nil
    var time: Date = Date()
}

struct WatchHole: Codable, Hashable, Identifiable {
    var number: Int
    var par: Int
    var hcp: Int? = nil
    var score: Int? = nil
    var id: Int { number }
}

struct WatchShot: Codable, Hashable, Identifiable {
    var id: UUID
    var club: String? = nil
    var yards: Int? = nil
}

/// Sent from the iPhone to the Watch (application context).
struct WatchState: Codable {
    var active: Bool = false
    var courseName: String = ""
    var hole: Int = 1
    var holeCount: Int = 18
    var par: Int = 4
    var hcp: Int? = nil
    var teeName: String = ""
    var teeYards: Int? = nil
    var tee: Coord? = nil
    var front: Coord? = nil
    var center: Coord? = nil
    var back: Coord? = nil
    var pin: Coord? = nil
    var greenOutline: [Coord]? = nil
    var score: Int? = nil
    var putts: Int? = nil
    var fairway: String? = nil
    var gir: Bool? = nil
    var chips: Int = 0
    var sand: Int = 0
    var penalties: Int = 0
    var shots: [WatchShot] = []
    var lastShot: Coord? = nil
    var holes: [WatchHole] = []
    var gross: Int = 0
    var net: Int? = nil
    var toPar: Int = 0
    var wind: Wind? = nil
    var clubs: [ClubDistance] = []
    var updated: Date = Date()
}

// MARK: - Location

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    @Published var status: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 2
        status = manager.authorizationStatus
    }

    var coord: Coord? { location.map { Coord($0.coordinate) } }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        DispatchQueue.main.async { self.location = last }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        DispatchQueue.main.async { self.status = s }
        if s == .authorizedWhenInUse || s == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }
}
