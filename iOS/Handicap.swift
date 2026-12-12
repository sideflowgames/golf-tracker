import Foundation

/// Unofficial Handicap Index using the World Handicap System method.
/// Only finished 18-hole rounds with a score on every hole count.
enum Handicap {
    struct Result {
        var index: Double? = nil
        var diffs: [UUID: Double] = [:]
        var used: Set<UUID> = []
        var countedRounds = 0
    }

    /// Rounds on record -> (how many lowest differentials to average, adjustment).
    private static let table: [Int: (Int, Double)] = [
        3: (1, -2), 4: (1, -1), 5: (1, 0), 6: (2, -1), 7: (2, 0), 8: (2, 0),
        9: (3, 0), 10: (3, 0), 11: (3, 0), 12: (4, 0), 13: (4, 0), 14: (4, 0),
        15: (5, 0), 16: (5, 0), 17: (6, 0), 18: (6, 0), 19: (7, 0), 20: (8, 0),
    ]

    static func courseHandicap(index: Double, slope: Int, rating: Double, par: Int) -> Int {
        Int((index * Double(slope) / 113 + (rating - Double(par))).rounded())
    }

    static func strokesReceived(strokeIndex: Int?, holeNumber: Int, courseHandicap ch: Int) -> Int {
        guard ch > 0 else { return 0 }
        let si = strokeIndex ?? holeNumber
        var s = ch / 18
        if si <= ch % 18 { s += 1 }
        return s
    }

    /// Each hole is capped at net double bogey (par + 5 until there is an index).
    static func adjustedGross(_ r: Round, index: Double?) -> Int {
        let ch = index.map { courseHandicap(index: $0, slope: r.slope, rating: r.rating, par: r.par) }
        return r.holes.reduce(0) { total, h in
            let par = r.parOf(h.number)
            let cap: Int
            if let ch {
                cap = par + 2 + strokesReceived(strokeIndex: r.handicapOf(h.number), holeNumber: h.number, courseHandicap: ch)
            } else {
                cap = par + 5
            }
            return total + min(h.strokes, cap)
        }
    }

    static func differential(_ r: Round, index: Double?) -> Double {
        let d = (113.0 / Double(max(r.slope, 1))) * (Double(adjustedGross(r, index: index)) - r.rating)
        return (d * 10).rounded() / 10
    }

    static func compute(_ rounds: [Round]) -> Result {
        var res = Result()
        var history: [(UUID, Double)] = []
        let eligible = rounds.filter { $0.finished && $0.isComplete18 }.sorted { $0.date < $1.date }
        for r in eligible {
            let d = differential(r, index: res.index)
            res.diffs[r.id] = d
            history.append((r.id, d))
            let recent = Array(history.suffix(20))
            if let rule = table[recent.count] {
                let best = recent.sorted { $0.1 < $1.1 }.prefix(rule.0)
                let avg = best.map { $0.1 }.reduce(0, +) / Double(rule.0)
                res.index = min(54, ((avg + rule.1) * 10).rounded() / 10)
                res.used = Set(best.map { $0.0 })
            }
        }
        res.countedRounds = eligible.count
        return res
    }
}

struct RoundStats {
    var avgScore: Double?
    var puttsPerRound: Double?
    var fairwayPct: Double?
    var girPct: Double?
    var parAverages: [Int: Double] = [:]
    var chipsPerRound: Double?
    var sandPerRound: Double?
    var penaltiesPerRound: Double?

    init(rounds: [Round]) {
        let full = rounds.filter(\.isComplete18)
        if !full.isEmpty { avgScore = Double(full.map(\.strokes).reduce(0, +)) / Double(full.count) }

        var holes = 0, putts = 0, fwTries = 0, fwHits = 0, gir = 0, chips = 0, sand = 0, pens = 0
        var byPar: [Int: (Int, Int)] = [:]
        for r in rounds {
            for h in r.holes where h.strokes > 0 {
                let par = r.parOf(h.number)
                holes += 1
                putts += h.putts
                chips += h.chips ?? 0
                sand += h.sand ?? 0
                pens += h.penalties ?? 0
                if r.isGIR(h) { gir += 1 }
                if par >= 4, let f = h.fairway {
                    fwTries += 1
                    if f == .hit { fwHits += 1 }
                }
                let cur = byPar[par] ?? (0, 0)
                byPar[par] = (cur.0 + h.strokes, cur.1 + 1)
            }
        }
        if holes > 0 {
            puttsPerRound = Double(putts) / Double(holes) * 18
            girPct = Double(gir) / Double(holes) * 100
            chipsPerRound = Double(chips) / Double(holes) * 18
            sandPerRound = Double(sand) / Double(holes) * 18
            penaltiesPerRound = Double(pens) / Double(holes) * 18
        }
        if fwTries > 0 { fairwayPct = Double(fwHits) / Double(fwTries) * 100 }
        for (p, v) in byPar where v.1 > 0 { parAverages[p] = Double(v.0) / Double(v.1) }
    }
}
