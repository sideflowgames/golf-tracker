import Foundation

// New fields are Optional so files saved by older versions still load.

struct TeeSet: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var rating: Double
    var slope: Int
    /// Yardage per hole (empty if unknown).
    var yards: [Int] = []
}

struct HoleInfo: Codable, Hashable, Identifiable {
    var number: Int
    var par: Int
    /// Stroke index (1 = hardest).
    var handicap: Int? = nil
    var tee: Coord? = nil
    var front: Coord? = nil
    var center: Coord? = nil
    var back: Coord? = nil
    /// Green outline from OpenStreetMap, if mapped.
    var greenOutline: [Coord]? = nil

    var id: Int { number }
    var isMapped: Bool { tee != nil && center != nil }
}

struct Course: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var location: Coord? = nil
    var holes: [HoleInfo]
    var tees: [TeeSet] = []

    var par: Int { holes.reduce(0) { $0 + $1.par } }
    var mappedCount: Int { holes.filter(\.isMapped).count }
}

enum ShotKind: String, Codable {
    case full, putt, penalty
}

/// A GPS-tracked shot: where the ball was hit from, and with what club.
struct Shot: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: ShotKind
    var club: String? = nil
    var location: Coord? = nil
    var time = Date()
}

enum Fairway: String, Codable, CaseIterable, Identifiable {
    case hit, left, right, short
    var id: String { rawValue }
    var label: String {
        switch self {
        case .hit: return "Hit"
        case .left: return "Left"
        case .right: return "Right"
        case .short: return "Short"
        }
    }
}

struct HoleScore: Codable, Hashable, Identifiable {
    var number: Int
    var shots: [Shot] = []
    var fairway: Fairway? = nil
    var score: Int? = nil
    var puttCount: Int? = nil
    var chips: Int? = nil
    var sand: Int? = nil
    var penalties: Int? = nil
    var girOverride: Bool? = nil
    var pin: Coord? = nil

    var id: Int { number }
    var strokes: Int { score ?? 0 }
    var putts: Int { puttCount ?? 0 }
    var tracked: [Shot] { shots.filter { $0.kind == .full && $0.location != nil } }
}

struct Round: Codable, Hashable, Identifiable {
    var id = UUID()
    var courseID: UUID
    var courseName: String
    var teeName: String
    var rating: Double
    var slope: Int
    var par: Int
    var date = Date()
    var holes: [HoleScore]
    var holePars: [Int]
    var holeHandicaps: [Int?]
    var finished = false
    var currentHole = 1
    var appliedEvents: [UUID] = []

    func parOf(_ hole: Int) -> Int {
        guard let i = holes.firstIndex(where: { $0.number == hole }), i < holePars.count else { return 4 }
        return holePars[i]
    }

    func handicapOf(_ hole: Int) -> Int? {
        guard let i = holes.firstIndex(where: { $0.number == hole }), i < holeHandicaps.count else { return nil }
        return holeHandicaps[i]
    }

    var strokes: Int { holes.reduce(0) { $0 + $1.strokes } }
    var putts: Int { holes.reduce(0) { $0 + $1.putts } }
    var holesPlayed: Int { holes.filter { $0.strokes > 0 }.count }
    var playedPar: Int { holes.filter { $0.strokes > 0 }.reduce(0) { $0 + parOf($1.number) } }
    var toPar: Int { strokes - playedPar }
    var isComplete18: Bool { holes.count == 18 && holes.allSatisfy { $0.strokes > 0 } }

    func isGIR(_ h: HoleScore) -> Bool {
        if let o = h.girOverride { return o }
        guard h.strokes > 0, h.puttCount != nil else { return false }
        return (h.strokes - h.putts) <= parOf(h.number) - 2
    }

    /// Net score on played holes, using the given course handicap.
    func net(courseHandicap ch: Int?) -> Int? {
        guard let ch else { return nil }
        let received = holes.filter { $0.strokes > 0 }.reduce(0) {
            $0 + Handicap.strokesReceived(strokeIndex: handicapOf($1.number), holeNumber: $1.number, courseHandicap: ch)
        }
        return strokes - received
    }
}

struct Club: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var manualYards: Int? = nil
    var inBag = true
    var brand: String? = nil

    var isPutter: Bool { name.lowercased() == "putter" }
}
