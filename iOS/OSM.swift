import Foundation

/// Free course maps from OpenStreetMap (via the Overpass API).
struct OSMBox: Hashable {
    var minLat: Double
    var minLon: Double
    var maxLat: Double
    var maxLon: Double
}

struct OSMCourse: Identifiable, Hashable {
    let id: Int
    let name: String
    let center: Coord
    let box: OSMBox
}

enum OSMError: LocalizedError {
    case http(Int)
    case noHoles

    var errorDescription: String? {
        switch self {
        case .http(let code): return "OpenStreetMap server error (\(code)). Try again in a minute."
        case .noHoles: return "No holes are mapped for this course on OpenStreetMap."
        }
    }
}

enum OSM {
    private static let endpoint = URL(string: "https://overpass-api.de/api/interpreter")!

    private struct Response: Decodable { let elements: [Element] }
    private struct LatLon: Decodable { let lat: Double; let lon: Double }
    private struct Bounds: Decodable { let minlat: Double; let minlon: Double; let maxlat: Double; let maxlon: Double }
    private struct Element: Decodable {
        let type: String
        let id: Int
        let tags: [String: String]?
        let bounds: Bounds?
        let geometry: [LatLon]?
    }

    private static func run(_ query: String) async throws -> [Element] {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("SideflowGolfTracker/0.1", forHTTPHeaderField: "User-Agent")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        req.httpBody = "data=\(encoded)".data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw OSMError.http(h.statusCode) }
        return try JSONDecoder().decode(Response.self, from: data).elements
    }

    /// Golf courses within `radiusKm` of a point, nearest first.
    static func nearbyCourses(_ c: Coord, radiusKm: Int = 30) async throws -> [OSMCourse] {
        let around = "around:\(radiusKm * 1000),\(c.lat),\(c.lon)"
        let q = "[out:json][timeout:30];(way[\"leisure\"=\"golf_course\"](\(around));relation[\"leisure\"=\"golf_course\"](\(around)););out tags bb;"
        let els = try await run(q)
        var seen = Set<Int>()
        let list: [OSMCourse] = els.compactMap { e in
            guard let b = e.bounds, !seen.contains(e.id) else { return nil }
            seen.insert(e.id)
            let box = OSMBox(minLat: b.minlat, minLon: b.minlon, maxLat: b.maxlat, maxLon: b.maxlon)
            let center = Coord(lat: (b.minlat + b.maxlat) / 2, lon: (b.minlon + b.maxlon) / 2)
            return OSMCourse(id: e.id, name: e.tags?["name"] ?? "Unnamed golf course", center: center, box: box)
        }
        return list.sorted { Geo.meters($0.center, c) < Geo.meters($1.center, c) }
    }

    /// Holes inside a course's bounds: tee = start of the hole line, green from the green outline.
    static func holes(in b: OSMBox) async throws -> [HoleInfo] {
        let pad = 0.003
        let bbox = "\(b.minLat - pad),\(b.minLon - pad),\(b.maxLat + pad),\(b.maxLon + pad)"
        let q = "[out:json][timeout:40];(way[\"golf\"=\"hole\"](\(bbox));way[\"golf\"=\"green\"](\(bbox)););out geom;"
        let els = try await run(q)

        let greens: [[Coord]] = els
            .filter { $0.tags?["golf"] == "green" }
            .compactMap { e in e.geometry?.map { Coord(lat: $0.lat, lon: $0.lon) } }
            .filter { $0.count >= 3 }

        var result: [Int: HoleInfo] = [:]
        for e in els where e.tags?["golf"] == "hole" {
            guard let geom = e.geometry, geom.count >= 2,
                  let ref = e.tags?["ref"],
                  let n = Int(ref.trimmingCharacters(in: .whitespaces)),
                  n >= 1, n <= 36, result[n] == nil else { continue }
            let pts = geom.map { Coord(lat: $0.lat, lon: $0.lon) }
            let end = pts[pts.count - 1]
            let approach = pts[pts.count - 2]

            var h = HoleInfo(
                number: n,
                par: Int(e.tags?["par"] ?? "") ?? 4,
                handicap: Int(e.tags?["handicap"] ?? "")
            )
            h.tee = pts[0]

            let nearest = greens.min { Geo.meters(Geo.centroid($0), end) < Geo.meters(Geo.centroid($1), end) }
            if let poly = nearest, Geo.meters(Geo.centroid(poly), end) < 60 {
                let fcb = frontCenterBack(poly, approach: approach)
                h.front = fcb.0
                h.center = fcb.1
                h.back = fcb.2
                h.greenOutline = poly
            } else {
                let br = Geo.bearing(approach, end)
                h.center = end
                h.front = Geo.offset(end, bearingDeg: br, meters: -12)
                h.back = Geo.offset(end, bearingDeg: br, meters: 12)
            }
            result[n] = h
        }
        if result.isEmpty { throw OSMError.noHoles }
        return result.values.sorted { $0.number < $1.number }
    }

    /// Front and back of a green along the line of play.
    private static func frontCenterBack(_ poly: [Coord], approach: Coord) -> (Coord, Coord, Coord) {
        let c = Geo.centroid(poly)
        let brDeg = Geo.bearing(approach, c)
        let br = brDeg * .pi / 180
        let dx = sin(br), dy = cos(br)
        let k = cos(c.lat * .pi / 180)
        var minP = 0.0, maxP = 0.0
        for p in poly {
            let x = (p.lon - c.lon) * k * 111_320
            let y = (p.lat - c.lat) * 110_540
            let proj = x * dx + y * dy
            minP = min(minP, proj)
            maxP = max(maxP, proj)
        }
        return (Geo.offset(c, bearingDeg: brDeg, meters: minP), c, Geo.offset(c, bearingDeg: brDeg, meters: maxP))
    }
}
