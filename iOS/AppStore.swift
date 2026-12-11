import Foundation
import SwiftUI

/// Holds all app data and saves it to JSON files in the app's Documents folder.
final class AppStore: ObservableObject {
    @Published var courses: [Course] = [] {
        didSet { save("courses.json", courses); pushToWatch() }
    }
    @Published var rounds: [Round] = [] {
        didSet { save("rounds.json", rounds); pushToWatch() }
    }
    @Published var bag: [Club] = [] {
        didSet { save("bag.json", bag); pushToWatch() }
    }

    init() {
        courses = load("courses.json") ?? Presets.courses
        rounds = load("rounds.json") ?? []
        bag = load("bag.json") ?? Presets.bag

        PhoneSync.shared.onEvent = { [weak self] ev in
            DispatchQueue.main.async { self?.apply(ev) }
        }
        PhoneSync.shared.onActivate = { [weak self] in
            DispatchQueue.main.async { self?.pushToWatch() }
        }
        PhoneSync.shared.activate()
    }

    // MARK: Persistence

    private func url(_ name: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
    }

    private func save<T: Encodable>(_ name: String, _ value: T) {
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url(name), options: .atomic)
        } catch {
            print("Save failed for \(name): \(error)")
        }
    }

    private func load<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: Courses

    func course(_ id: UUID) -> Course? { courses.first { $0.id == id } }

    func addBlankCourse() {
        courses.append(Course(name: "New Course", holes: (1...18).map { HoleInfo(number: $0, par: 4) }))
    }

    func setTee(courseID: UUID, hole: Int, at c: Coord) {
        guard let ci = courses.firstIndex(where: { $0.id == courseID }),
              let hi = courses[ci].holes.firstIndex(where: { $0.number == hole }) else { return }
        courses[ci].holes[hi].tee = c
    }

    func setGreen(courseID: UUID, hole: Int, at c: Coord) {
        guard let ci = courses.firstIndex(where: { $0.id == courseID }),
              let hi = courses[ci].holes.firstIndex(where: { $0.number == hole }) else { return }
        var h = courses[ci].holes[hi]
        h.center = c
        // A tapped green has no outline, so front/back are estimated 12 m (~13 yds) either side.
        if let t = h.tee {
            let b = Geo.bearing(t, c)
            h.front = Geo.offset(c, bearingDeg: b, meters: -12)
            h.back = Geo.offset(c, bearingDeg: b, meters: 12)
        } else {
            h.front = nil
            h.back = nil
        }
        courses[ci].holes[hi] = h
        if courses[ci].location == nil { courses[ci].location = c }
    }

    /// Fills holes 1...max(18, highest number) so every hole exists.
    private func normalized(_ holes: [HoleInfo]) -> [HoleInfo] {
        let top = max(18, holes.map(\.number).max() ?? 18)
        return (1...top).map { n in holes.first { $0.number == n } ?? HoleInfo(number: n, par: 4) }
    }

    /// Adds a course found on OpenStreetMap. Returns an error message, or nil on success.
    @MainActor
    func importCourse(_ o: OSMCourse) async -> String? {
        do {
            let holes = try await OSM.holes(in: o.box)
            courses.append(Course(name: o.name, location: o.center, holes: normalized(holes)))
            return nil
        } catch OSMError.noHoles {
            courses.append(Course(name: o.name, location: o.center, holes: (1...18).map { HoleInfo(number: $0, par: 4) }))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Copies tee and green positions from OpenStreetMap into an existing course, keeping its pars and tees.
    @MainActor
    func mergeOSM(courseID: UUID, _ o: OSMCourse) async -> String? {
        do {
            let found = try await OSM.holes(in: o.box)
            guard let ci = courses.firstIndex(where: { $0.id == courseID }) else { return "Course not found" }
            var c = courses[ci]
            for f in found {
                if let hi = c.holes.firstIndex(where: { $0.number == f.number }) {
                    c.holes[hi].tee = f.tee
                    c.holes[hi].front = f.front
                    c.holes[hi].center = f.center
                    c.holes[hi].back = f.back
                    if c.holes[hi].handicap == nil { c.holes[hi].handicap = f.handicap }
                } else {
                    c.holes.append(f)
                }
            }
            c.holes.sort { $0.number < $1.number }
            c.location = o.center
            courses[ci] = c
            return nil
        } catch OSMError.noHoles {
            return "This course has no hole lines on OpenStreetMap yet. You can map each hole during a round: tap the tee, then the green."
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: Rounds

    var activeIndex: Int? { rounds.firstIndex { !$0.finished } }
    var activeRound: Round? { activeIndex.map { rounds[$0] } }

    func startRound(course: Course, tee: TeeSet?) {
        rounds.removeAll { !$0.finished && $0.strokes == 0 }
        for i in rounds.indices where !rounds[i].finished { rounds[i].finished = true }
        let r = Round(
            courseID: course.id,
            courseName: course.name,
            teeName: tee?.name ?? "Default",
            rating: tee?.rating ?? Double(course.par),
            slope: tee?.slope ?? 113,
            par: course.par,
            holes: course.holes.map { HoleScore(number: $0.number) },
            holePars: course.holes.map(\.par),
            holeHandicaps: course.holes.map(\.handicap)
        )
        rounds.append(r)
    }

    private func updateActive(_ f: (inout Round) -> Void) {
        guard let i = activeIndex else { return }
        f(&rounds[i])
    }

    func addShot(_ kind: ShotKind, club: String?, at loc: Coord?, hole: Int? = nil, id: UUID = UUID()) {
        updateActive { r in
            let n = hole ?? r.currentHole
            guard let hi = r.holes.firstIndex(where: { $0.number == n }),
                  !r.holes[hi].shots.contains(where: { $0.id == id }) else { return }
            r.holes[hi].shots.append(Shot(id: id, kind: kind, club: club, location: loc))
        }
    }

    func undo(hole: Int? = nil) {
        updateActive { r in
            let n = hole ?? r.currentHole
            guard let hi = r.holes.firstIndex(where: { $0.number == n }), !r.holes[hi].shots.isEmpty else { return }
            r.holes[hi].shots.removeLast()
        }
    }

    func setFairway(_ f: Fairway?) {
        updateActive { r in
            guard let hi = r.holes.firstIndex(where: { $0.number == r.currentHole }) else { return }
            r.holes[hi].fairway = f
        }
    }

    func setHole(_ n: Int) {
        updateActive { r in r.currentHole = min(max(1, n), r.holes.count) }
    }

    func finishActive() { updateActive { $0.finished = true } }
    func discardActive() { rounds.removeAll { !$0.finished } }

    func apply(_ ev: WatchEvent) {
        guard let r = activeRound, !r.appliedEvents.contains(ev.id) else { return }
        updateActive { $0.appliedEvents.append(ev.id) }
        switch ev.kind {
        case .shot: addShot(.full, club: ev.club, at: ev.location, hole: ev.hole, id: ev.id)
        case .putt: addShot(.putt, club: "Putter", at: ev.location, hole: ev.hole, id: ev.id)
        case .penalty: addShot(.penalty, club: nil, at: nil, hole: ev.hole, id: ev.id)
        case .undo: undo(hole: ev.hole)
        case .setHole: setHole(ev.hole)
        }
    }

    // MARK: Club distances

    /// Yardages for a club: from where a full shot was tapped to where the next shot was tapped.
    func samples(for club: String) -> [Int] {
        var out: [Int] = []
        for r in rounds.sorted(by: { $0.date > $1.date }) {
            for h in r.holes {
                for (i, s) in h.shots.enumerated() where s.kind == .full && s.club == club {
                    guard let a = s.location, i + 1 < h.shots.count else { continue }
                    let next = h.shots[i + 1]
                    guard next.kind != .penalty, let b = next.location else { continue }
                    let y = Geo.yards(a, b)
                    if y >= 5 && y <= 400 { out.append(y) }
                }
            }
        }
        return Array(out.prefix(20))
    }

    private func median(_ xs: [Int]) -> Double {
        let s = xs.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? Double(s[s.count / 2]) : Double(s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Typical distance once at least 3 shots are tracked; mis-hits under 60% of the median are dropped.
    func learnedYards(_ club: String) -> (yards: Int, count: Int)? {
        let s = samples(for: club)
        guard s.count >= 3 else { return nil }
        let m = median(s)
        let kept = s.filter { Double($0) >= 0.6 * m }
        guard !kept.isEmpty else { return nil }
        return (Int(median(kept).rounded()), kept.count)
    }

    func effectiveYards(_ c: Club) -> Int? {
        learnedYards(c.name)?.yards ?? c.manualYards
    }

    var clubDistances: [ClubDistance] {
        bag.filter { $0.inBag && !$0.isPutter }.compactMap { c in
            effectiveYards(c).map { ClubDistance(name: c.name, yards: $0) }
        }
    }

    // MARK: Watch

    func pushToWatch() {
        var st = WatchState()
        if let r = activeRound {
            let hole = course(r.courseID)?.holes.first { $0.number == r.currentHole }
            let hs = r.holes.first { $0.number == r.currentHole }
            st.active = true
            st.courseName = r.courseName
            st.hole = r.currentHole
            st.holeCount = r.holes.count
            st.par = r.parOf(r.currentHole)
            st.front = hole?.front
            st.center = hole?.center
            st.back = hole?.back
            st.strokes = hs?.strokes ?? 0
            st.putts = hs?.putts ?? 0
            st.toPar = r.toPar
            st.clubs = clubDistances
        }
        st.updated = Date()
        PhoneSync.shared.push(st)
    }
}
