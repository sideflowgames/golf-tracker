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
    /// Current wind at the course (not saved).
    @Published var wind: Wind? {
        didSet { pushToWatch() }
    }
    private var windFetched: Date?

    init() {
        courses = load("courses.json") ?? Presets.courses
        rounds = load("rounds.json") ?? []
        var loadedBag: [Club] = load("bag.json") ?? Presets.bag
        let defaults = UserDefaults.standard
        if defaults.integer(forKey: "bagPresetVersion") < 2 {
            if Set(loadedBag.map(\.name)).isSubset(of: Presets.oldDefaultNames) { loadedBag = Presets.bag }
            defaults.set(2, forKey: "bagPresetVersion")
        }
        bag = loadedBag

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
        h.greenOutline = nil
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

    private func normalized(_ holes: [HoleInfo]) -> [HoleInfo] {
        let top = max(18, holes.map(\.number).max() ?? 18)
        return (1...top).map { n in holes.first { $0.number == n } ?? HoleInfo(number: n, par: 4) }
    }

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
                    c.holes[hi].greenOutline = f.greenOutline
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
        WatchLauncher.launch()
    }

    private func updateActive(_ f: (inout Round) -> Void) {
        guard let i = activeIndex else { return }
        f(&rounds[i])
    }

    /// Edits one hole of the active round (the current hole when `hole` is nil).
    func editHole(_ hole: Int? = nil, _ f: (inout HoleScore) -> Void) {
        updateActive { r in
            let n = hole ?? r.currentHole
            guard let hi = r.holes.firstIndex(where: { $0.number == n }) else { return }
            f(&r.holes[hi])
        }
    }

    func trackShot(club: String?, at loc: Coord?, hole: Int? = nil, id: UUID = UUID()) {
        guard let loc else { return }
        editHole(hole) { h in
            guard !h.shots.contains(where: { $0.id == id }) else { return }
            h.shots.append(Shot(id: id, kind: .full, club: club, location: loc))
        }
    }

    func undoShot(hole: Int? = nil) {
        editHole(hole) { h in
            if let i = h.shots.lastIndex(where: { $0.kind == .full }) { h.shots.remove(at: i) }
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
        let n = ev.hole
        switch ev.kind {
        case .trackShot: trackShot(club: ev.club, at: ev.location, hole: n, id: ev.id)
        case .undoShot: undoShot(hole: n)
        case .setHole: setHole(n)
        case .setScore: editHole(n) { $0.score = ev.value }
        case .setPutts: editHole(n) { $0.puttCount = ev.value }
        case .setFairway: editHole(n) { $0.fairway = ev.text.flatMap { Fairway(rawValue: $0) } }
        case .setGIR: editHole(n) { h in h.girOverride = ev.value.flatMap { $0 < 0 ? nil : $0 == 1 } }
        case .setChips: editHole(n) { $0.chips = ev.value }
        case .setSand: editHole(n) { $0.sand = ev.value }
        case .setPenalties: editHole(n) { $0.penalties = ev.value }
        case .setPin: editHole(n) { $0.pin = ev.location }
        }
    }

    // MARK: Handicap

    var handicapIndex: Double? { Handicap.compute(rounds).index }

    func courseHandicap(for r: Round) -> Int? {
        handicapIndex.map { Handicap.courseHandicap(index: $0, slope: r.slope, rating: r.rating, par: r.par) }
    }

    // MARK: Club distances

    /// Yards from each tracked shot to the next tracked shot on the same hole.
    func samples(for club: String) -> [Int] {
        var out: [Int] = []
        for r in rounds.sorted(by: { $0.date > $1.date }) {
            for h in r.holes {
                let t = h.tracked
                for i in t.indices where i + 1 < t.count && t[i].club == club {
                    guard let a = t[i].location, let b = t[i + 1].location else { continue }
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

    // MARK: Wind (Open-Meteo, free, no key)

    @MainActor
    func refreshWind(at c: Coord, force: Bool = false) async {
        if !force, let t = windFetched, Date().timeIntervalSince(t) < 600 { return }
        let s = "https://api.open-meteo.com/v1/forecast?latitude=\(c.lat)&longitude=\(c.lon)&current=wind_speed_10m,wind_direction_10m,wind_gusts_10m&wind_speed_unit=mph"
        guard let url = URL(string: s) else { return }
        struct Resp: Decodable {
            struct Cur: Decodable {
                let wind_speed_10m: Double
                let wind_direction_10m: Double
                let wind_gusts_10m: Double?
            }
            let current: Cur
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let r = try JSONDecoder().decode(Resp.self, from: data)
            wind = Wind(mph: r.current.wind_speed_10m, fromDeg: r.current.wind_direction_10m, gustMph: r.current.wind_gusts_10m)
            windFetched = Date()
        } catch {
            print("Wind fetch failed: \(error)")
        }
    }

    // MARK: Watch

    func pushToWatch() {
        var st = WatchState()
        if let r = activeRound {
            let c = course(r.courseID)
            let hole = c?.holes.first { $0.number == r.currentHole }
            let hs = r.holes.first { $0.number == r.currentHole }
            st.active = true
            st.courseName = r.courseName
            st.hole = r.currentHole
            st.holeCount = r.holes.count
            st.par = r.parOf(r.currentHole)
            st.hcp = r.handicapOf(r.currentHole)
            st.teeName = r.teeName
            if let tee = c?.tees.first(where: { $0.name == r.teeName }), r.currentHole - 1 < tee.yards.count {
                st.teeYards = tee.yards[r.currentHole - 1]
            }
            st.tee = hole?.tee
            st.front = hole?.front
            st.center = hole?.center
            st.back = hole?.back
            st.greenOutline = hole?.greenOutline
            st.pin = hs?.pin
            st.score = hs?.score
            st.putts = hs?.puttCount
            st.fairway = hs?.fairway?.rawValue
            st.gir = hs?.girOverride
            st.chips = hs?.chips ?? 0
            st.sand = hs?.sand ?? 0
            st.penalties = hs?.penalties ?? 0
            let t = hs?.tracked ?? []
            st.shots = t.enumerated().map { (i, s) -> WatchShot in
                let next = i + 1 < t.count ? t[i + 1].location : nil
                var y: Int? = nil
                if let a = s.location, let b = next { y = Geo.yards(a, b) }
                return WatchShot(id: s.id, club: s.club, yards: y)
            }
            st.lastShot = t.last?.location
            st.holes = r.holes.map { h in
                WatchHole(number: h.number, par: r.parOf(h.number), hcp: r.handicapOf(h.number), score: h.score)
            }
            st.gross = r.strokes
            st.net = r.net(courseHandicap: courseHandicap(for: r))
            st.toPar = r.toPar
            st.wind = wind
            st.clubs = clubDistances
        }
        st.updated = Date()
        PhoneSync.shared.push(st)
    }
}
