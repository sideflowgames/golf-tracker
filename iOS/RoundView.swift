import SwiftUI
import MapKit

enum MapMode {
    case normal, setTee, setGreen, setPin
}

struct RoundView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var loc: LocationService
    let roundID: UUID

    @State private var target: Coord?
    @State private var mapMode: MapMode = .normal
    @State private var zoomGreen = false
    @State private var showCard = false
    @State private var showScore = false
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var launchedWatch = false

    private var round: Round? { store.rounds.first { $0.id == roundID } }
    private var course: Course? { round.flatMap { store.course($0.courseID) } }
    private var holeNo: Int { round?.currentHole ?? 1 }
    private var holeInfo: HoleInfo? { course?.holes.first { $0.number == holeNo } }
    private var score: HoleScore? { round?.holes.first { $0.number == holeNo } }
    private var par: Int { round?.parOf(holeNo) ?? 4 }
    private var holeCount: Int { round?.holes.count ?? 18 }

    private var teeSet: TeeSet? {
        guard let r = round else { return nil }
        return course?.tees.first { $0.name == r.teeName }
    }
    private var holeYards: Int? {
        guard let t = teeSet, holeNo - 1 < t.yards.count else { return nil }
        return t.yards[holeNo - 1]
    }

    /// Where the pin is today (set by you), or the middle of the green.
    private var aim: Coord? { score?.pin ?? holeInfo?.center }

    /// Where distances are measured from: you, if you're on this hole, otherwise the tee.
    private var origin: Coord? {
        if let me = loc.coord, let a = aim, Geo.meters(me, a) < 650 { return me }
        return holeInfo?.tee ?? loc.coord
    }

    /// Your tapped target, or a layup spot when the green is out of reach.
    private var effectiveTarget: Coord? {
        if let target { return target }
        guard let o = origin, let a = aim else { return nil }
        let total = Geo.yards(o, a)
        let longest = store.clubDistances.map(\.yards).max() ?? 230
        guard total > longest + 10 else { return nil }
        let layYards = min(longest, total - 30)
        return Geo.offset(o, bearingDeg: Geo.bearing(o, a), meters: Double(layYards) * Geo.metersPerYard)
    }

    private func yards(_ a: Coord?, _ b: Coord?) -> Int? {
        guard let a, let b else { return nil }
        return Geo.yards(a, b)
    }

    private var nextShotYards: Int? { yards(origin, effectiveTarget ?? aim) }
    private var shotBearing: Double {
        guard let o = origin, let t = effectiveTarget ?? aim else { return 0 }
        return Geo.bearing(o, t)
    }
    private var recommended: ClubDistance? {
        guard let y = nextShotYards else { return nil }
        let adjusted = playsLike(yards: y, shotBearing: shotBearing, wind: store.wind)
        return recommendClub(for: adjusted, clubs: store.clubDistances)
    }
    private var lastShotYards: Int? { yards(score?.tracked.last?.location, loc.coord) }

    var body: some View {
        ZStack {
            HoleMapView(
                hole: holeInfo,
                shots: score?.tracked ?? [],
                origin: origin,
                target: effectiveTarget,
                aim: aim,
                zoomGreen: zoomGreen,
                onTap: handleTap
            )
            .ignoresSafeArea()

            VStack(spacing: 8) {
                header
                if mapMode != .normal { modeBanner }
                if holeInfo?.isMapped == false && mapMode == .normal {
                    Button("Hole \(holeNo) isn't mapped yet. Tap to map it") { mapMode = .setTee }
                        .font(.subheadline.bold())
                        .padding(10)
                        .background(.orange, in: Capsule())
                        .foregroundStyle(.white)
                }
                Spacer()
                infoRow
                bottomBar
            }
            .padding(.horizontal, 10)
        }
        .sheet(isPresented: $showScore) {
            ScoreEntryView(holeNo: holeNo) { goNext in
                showScore = false
                if goNext && holeNo < holeCount { store.setHole(holeNo + 1) }
            }
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showCard) {
            if let r = round {
                NavigationStack {
                    ScorecardList(round: r, courseHandicap: store.courseHandicap(for: r))
                        .navigationTitle("Scorecard")
                        .toolbar { Button("Done") { showCard = false } }
                }
            }
        }
        .confirmationDialog("Finish this round?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Finish round") { store.finishActive() }
        } message: {
            Text("Complete 18-hole rounds count toward your handicap.")
        }
        .confirmationDialog("Discard this round?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { store.discardActive() }
        }
        .onChange(of: holeNo) { _, _ in
            target = nil
            mapMode = .normal
            zoomGreen = false
        }
        .onChange(of: loc.location) { _, _ in autoAdvance() }
        .task {
            if !launchedWatch {
                launchedWatch = true
                WatchLauncher.launch()
            }
            while !Task.isCancelled {
                if let c = loc.coord ?? course?.location { await store.refreshWind(at: c) }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    // MARK: Header (hole, distance, par, tee yards, handicap)

    private var header: some View {
        HStack(spacing: 0) {
            Menu {
                ForEach(round?.holes ?? []) { h in
                    Button("Hole \(h.number)\(h.score.map { " · \($0)" } ?? "")") { store.setHole(h.number) }
                }
            } label: {
                VStack(spacing: 0) {
                    Text("\(holeNo)").font(.system(size: 38, weight: .bold, design: .rounded))
                    Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9))
                }
                .frame(width: 54)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(score?.pin != nil ? "To Pin" : "Mid Green").font(.caption).opacity(0.75)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(yards(loc.coord, aim).map { "\($0)" } ?? "–")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Yds").font(.caption)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))

            headerStat("Par", "\(par)")
            headerStat(round?.teeName ?? "Tee", holeYards.map { "\($0)" } ?? "–")
            headerStat("Handicap", round?.handicapOf(holeNo).map { "\($0)" } ?? "–")
        }
        .foregroundStyle(.white)
        .padding(6)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
    }

    private func headerStat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(label).font(.caption).opacity(0.75).lineLimit(1)
            Text(value).font(.system(size: 26, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity)
    }

    private var modeBanner: some View {
        HStack {
            Image(systemName: "hand.tap.fill")
            Text(modeText).bold()
            Spacer()
            Button("Cancel") { mapMode = .normal }
        }
        .padding(10)
        .foregroundStyle(.white)
        .background(.orange, in: RoundedRectangle(cornerRadius: 12))
    }

    private var modeText: String {
        switch mapMode {
        case .setTee: return "Tap the TEE for hole \(holeNo)"
        case .setGreen: return "Now tap the CENTER of the green"
        case .setPin: return "Tap where the pin is today"
        case .normal: return ""
        }
    }

    // MARK: Wind, club and last-shot row

    private var infoRow: some View {
        HStack(spacing: 8) {
            if let w = store.wind {
                HStack(spacing: 6) {
                    Image(systemName: "location.north.fill")
                        .rotationEffect(.degrees(windArrowRotation(w, shotBearing: shotBearing)))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Int(w.mph.rounded())) mph").font(.subheadline.bold())
                        if let y = nextShotYards {
                            Text("Plays \(playsLike(yards: y, shotBearing: shotBearing, wind: w))").font(.caption)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white, in: Capsule())
                .foregroundStyle(.black)
            }
            if let rec = recommended {
                Text("\(rec.name) · \(rec.yards)")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .foregroundStyle(.yellow)
            }
            Spacer()
            if let y = lastShotYards, y > 3 {
                Text("Last shot \(y)y")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .foregroundStyle(.white)
            }
        }
    }

    // MARK: Bottom bar

    private var clubNames: [String] { store.bag.filter { $0.inBag && !$0.isPutter }.map(\.name) }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(clubNames, id: \.self) { n in
                        Button(n) { store.trackShot(club: n, at: loc.coord) }
                    }
                    if score?.tracked.isEmpty == false {
                        Button("Undo last tracked shot", role: .destructive) { store.undoShot() }
                    }
                } label: {
                    Label("Track Shot\(recommended.map { " (\($0.name))" } ?? "")", systemImage: "mappin.and.ellipse")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity, minHeight: 50)
                } primaryAction: {
                    store.trackShot(club: recommended?.name, at: loc.coord)
                }
                .foregroundStyle(.blue)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))

                Button {
                    zoomGreen.toggle()
                } label: {
                    Image(systemName: zoomGreen ? "minus.magnifyingglass" : "plus.magnifyingglass")
                        .font(.title2)
                        .frame(width: 54, height: 50)
                }
                .foregroundStyle(.white)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            }

            HStack(spacing: 8) {
                Button {
                    showCard = true
                } label: {
                    VStack(spacing: 2) {
                        Text("Scorecard").font(.subheadline.bold())
                        Text("\(round?.strokes ?? 0) (\(toParText(round?.toPar ?? 0)))").font(.caption)
                    }
                    .frame(width: 86, height: 54)
                }
                .foregroundStyle(.white)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))

                HStack(spacing: 0) {
                    Button {
                        showScore = true
                    } label: {
                        VStack(spacing: 0) {
                            Text("Hole \(holeNo)").font(.title3.bold())
                            Text(score?.score.map { "Score \($0)" } ?? "Enter Score").font(.caption.bold())
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button {
                        if holeNo < holeCount { store.setHole(holeNo + 1) } else { confirmFinish = true }
                    } label: {
                        Image(systemName: holeNo < holeCount ? "chevron.right" : "flag.checkered")
                            .font(.title3.bold())
                            .frame(width: 44, height: 54)
                    }
                }
                .foregroundStyle(.white)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))

                Menu {
                    Button { mapMode = .setPin; zoomGreen = true } label: { Label("Set today's pin", systemImage: "flag") }
                    if score?.pin != nil {
                        Button { store.editHole { $0.pin = nil } } label: { Label("Clear pin (use mid green)", systemImage: "flag.slash") }
                    }
                    Button { mapMode = .setTee } label: { Label("Re-map this hole", systemImage: "mappin.and.ellipse") }
                    if holeNo > 1 {
                        Button { store.setHole(holeNo - 1) } label: { Label("Previous hole", systemImage: "chevron.left") }
                    }
                    Button { confirmFinish = true } label: { Label("Finish round", systemImage: "flag.checkered") }
                    Button(role: .destructive) { confirmDiscard = true } label: { Label("Discard round", systemImage: "trash") }
                } label: {
                    Text("Tools").font(.subheadline.bold()).frame(width: 70, height: 54)
                }
                .foregroundStyle(.white)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(.bottom, 4)
    }

    // MARK: Actions

    private func handleTap(_ c: Coord) {
        guard let cid = round?.courseID else { return }
        switch mapMode {
        case .setTee:
            store.setTee(courseID: cid, hole: holeNo, at: c)
            mapMode = .setGreen
        case .setGreen:
            store.setGreen(courseID: cid, hole: holeNo, at: c)
            mapMode = .normal
        case .setPin:
            store.editHole { $0.pin = c }
            mapMode = .normal
        case .normal:
            if let t = target, Geo.meters(t, c) < 15 {
                target = nil
            } else {
                target = c
            }
        }
    }

    /// Moves to the next hole once a score is in and you're standing near the next tee.
    private func autoAdvance() {
        guard let me = loc.coord, score?.score != nil, holeNo < holeCount,
              let nextTee = course?.holes.first(where: { $0.number == holeNo + 1 })?.tee,
              Geo.meters(me, nextTee) < 35 else { return }
        store.setHole(holeNo + 1)
    }
}

// MARK: - Map

struct HoleMapView: View {
    let hole: HoleInfo?
    let shots: [Shot]
    let origin: Coord?
    let target: Coord?
    let aim: Coord?
    let zoomGreen: Bool
    var onTap: (Coord) -> Void

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    private var shotPoints: [Coord] { shots.compactMap(\.location) }

    private func mid(_ a: Coord, _ b: Coord) -> Coord {
        Coord(lat: (a.lat + b.lat) / 2, lon: (a.lon + b.lon) / 2)
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                UserAnnotation()

                if let outline = hole?.greenOutline, outline.count > 2 {
                    MapPolygon(coordinates: outline.map(\.cl))
                        .foregroundStyle(.green.opacity(0.25))
                        .stroke(.white.opacity(0.8), lineWidth: 1)
                }

                if let t = hole?.tee {
                    Annotation("", coordinate: t.cl) {
                        Image(systemName: "figure.golf")
                            .font(.caption)
                            .padding(5)
                            .background(Circle().fill(.white))
                            .foregroundStyle(.black)
                    }
                }

                if let a = aim {
                    Annotation("", coordinate: a.cl) {
                        Image(systemName: "flag.fill").font(.title3).foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
                }

                // Tracked shots
                ForEach(Array(shotPoints.enumerated()), id: \.offset) { item in
                    Annotation("", coordinate: item.element.cl) {
                        Text("\(item.offset + 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(.black)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(.yellow))
                    }
                }
                if shotPoints.count > 1 {
                    MapPolyline(coordinates: shotPoints.map(\.cl))
                        .stroke(.yellow, lineWidth: 2)
                }
                ForEach(Array(zip(shotPoints, shotPoints.dropFirst()).enumerated()), id: \.offset) { item in
                    Annotation("", coordinate: mid(item.element.0, item.element.1).cl) {
                        Text("\(Geo.yards(item.element.0, item.element.1))y")
                            .font(.caption2.bold())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(.yellow))
                            .foregroundStyle(.black)
                    }
                }

                // Aim line: origin -> target -> green
                if let o = origin, let a = aim {
                    if let t = target {
                        MapPolyline(coordinates: [o.cl, t.cl, a.cl]).stroke(.white, lineWidth: 2)
                        Annotation("", coordinate: t.cl) {
                            ZStack {
                                Circle().stroke(.white, lineWidth: 2).frame(width: 56, height: 56)
                                Circle().fill(.white).frame(width: 7, height: 7)
                            }
                        }
                        Annotation("", coordinate: mid(o, t).cl) {
                            DistanceBubble(yards: Geo.yards(o, t)).offset(x: -64)
                        }
                        Annotation("", coordinate: mid(t, a).cl) {
                            DistanceBubble(yards: Geo.yards(t, a)).offset(x: -64)
                        }
                    } else {
                        MapPolyline(coordinates: [o.cl, a.cl]).stroke(.white, lineWidth: 2)
                        Annotation("", coordinate: mid(o, a).cl) {
                            DistanceBubble(yards: Geo.yards(o, a)).offset(x: -64)
                        }
                    }
                }
            }
            .mapStyle(.imagery(elevation: .flat))
            .mapControls { MapCompass() }
            .onTapGesture { point in
                if let c = proxy.convert(point, from: .local) {
                    onTap(Coord(c))
                }
            }
        }
        .onAppear { frame() }
        .onChange(of: hole) { _, _ in frame() }
        .onChange(of: zoomGreen) { _, _ in frame() }
    }

    /// Tee at the bottom, green at the top (or zoomed on the green).
    private func frame() {
        guard let h = hole, let t = h.tee, let c = h.center else {
            position = .userLocation(fallback: .automatic)
            return
        }
        let heading = Geo.bearing(t, c)
        if zoomGreen {
            position = .camera(MapCamera(centerCoordinate: c.cl, distance: 160, heading: heading, pitch: 0))
        } else {
            // Shift the centre slightly toward the tee so the header doesn't cover the green.
            let length = Geo.meters(t, c)
            let centre = Geo.offset(t, bearingDeg: heading, meters: length * 0.55)
            position = .camera(MapCamera(centerCoordinate: centre.cl, distance: max(380, length * 2.9), heading: heading, pitch: 0))
        }
    }
}

struct DistanceBubble: View {
    let yards: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("\(yards)").font(.system(size: 22, weight: .bold, design: .rounded))
            Text("y").font(.caption.bold())
        }
        .foregroundStyle(.white)
        .frame(width: 70, height: 70)
        .background(Circle().fill(Color.black.opacity(0.78)))
    }
}

// MARK: - Score entry

struct ScoreEntryView: View {
    @EnvironmentObject var store: AppStore
    let holeNo: Int
    var onDone: (_ goNext: Bool) -> Void

    private var round: Round? { store.activeRound }
    private var hole: HoleScore? { round?.holes.first { $0.number == holeNo } }
    private var par: Int { round?.parOf(holeNo) ?? 4 }

    var body: some View {
        NavigationStack {
            Form {
                Section("Score") {
                    ScoreGrid(par: par, selected: hole?.score) { v in
                        store.editHole(holeNo) { $0.score = v }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                Section("Putts") {
                    Picker("Putts", selection: binding(\.puttCount)) {
                        Text("–").tag(Int?.none)
                        ForEach(0...5, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                    }
                    .pickerStyle(.segmented)
                }
                if par >= 4 {
                    Section("Fairway") {
                        Picker("Fairway", selection: binding(\.fairway)) {
                            Text("–").tag(Fairway?.none)
                            ForEach(Fairway.allCases) { Text($0.label).tag(Fairway?.some($0)) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                Section {
                    Picker("Green in regulation", selection: binding(\.girOverride)) {
                        Text("Auto").tag(Bool?.none)
                        Text("Yes").tag(Bool?.some(true))
                        Text("No").tag(Bool?.some(false))
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Green in regulation")
                } footer: {
                    Text("Auto works it out from your score and putts.")
                }
                Section("Short game & penalties") {
                    Stepper("Chip shots: \(hole?.chips ?? 0)", value: countBinding(\.chips), in: 0...9)
                    Stepper("Greenside sand shots: \(hole?.sand ?? 0)", value: countBinding(\.sand), in: 0...9)
                    Stepper("Penalties: \(hole?.penalties ?? 0)", value: countBinding(\.penalties), in: 0...9)
                }
            }
            .navigationTitle("Hole \(holeNo) · Par \(par)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { onDone(false) } }
                ToolbarItem(placement: .confirmationAction) { Button("Next Hole") { onDone(true) }.bold() }
            }
        }
    }

    private func binding<T>(_ kp: WritableKeyPath<HoleScore, T>) -> Binding<T> {
        Binding(
            get: { hole.map { $0[keyPath: kp] } ?? HoleScore(number: holeNo)[keyPath: kp] },
            set: { v in store.editHole(holeNo) { $0[keyPath: kp] = v } }
        )
    }

    private func countBinding(_ kp: WritableKeyPath<HoleScore, Int?>) -> Binding<Int> {
        Binding(
            get: { hole?[keyPath: kp] ?? 0 },
            set: { v in store.editHole(holeNo) { $0[keyPath: kp] = v } }
        )
    }
}

/// 1–10 grid like the Watch: circles under par, "Par" label, squares over par.
struct ScoreGrid: View {
    let par: Int
    let selected: Int?
    var onPick: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(1...10, id: \.self) { n in
                Button {
                    onPick(n)
                } label: {
                    ScoreSymbol(value: n, par: par, size: 22)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selected == n ? Color.blue : Color(.secondarySystemFill))
                        )
                        .foregroundStyle(selected == n ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ScoreSymbol: View {
    let value: Int
    let par: Int
    let size: CGFloat

    var body: some View {
        let diff = value - par
        ZStack {
            if diff <= -1 {
                Circle().stroke(lineWidth: 1.5).frame(width: size * 1.7, height: size * 1.7)
            }
            if diff <= -2 {
                Circle().stroke(lineWidth: 1.5).frame(width: size * 2.1, height: size * 2.1)
            }
            if diff >= 1 {
                Rectangle().stroke(lineWidth: 1.5).frame(width: size * 1.6, height: size * 1.6)
            }
            if diff >= 2 {
                Rectangle().stroke(lineWidth: 1.5).frame(width: size * 2.0, height: size * 2.0)
            }
            VStack(spacing: 0) {
                Text("\(value)").font(.system(size: size, weight: .bold, design: .rounded))
                if diff == 0 { Text("Par").font(.system(size: size * 0.5, weight: .semibold)) }
            }
        }
    }
}

// MARK: - Scorecard

struct ScorecardList: View {
    let round: Round
    var courseHandicap: Int? = nil

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Hole").frame(width: 36, alignment: .leading)
                    Text("Par").frame(width: 30)
                    Text("HCP").frame(width: 34)
                    Text("Score").frame(width: 44)
                    Text("Putts").frame(width: 38)
                    Text("FW").frame(width: 38)
                    Text("GIR").frame(width: 30)
                }
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                ForEach(round.holes) { h in
                    let par = round.parOf(h.number)
                    HStack {
                        Text("\(h.number)").frame(width: 36, alignment: .leading)
                        Text("\(par)").frame(width: 30)
                        Text(round.handicapOf(h.number).map { "\($0)" } ?? "–").font(.caption).frame(width: 34)
                        Group {
                            if let s = h.score {
                                ScoreSymbol(value: s, par: par, size: 13)
                            } else {
                                Text("–").foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 44)
                        Text(h.puttCount.map { "\($0)" } ?? "–").frame(width: 38)
                        Text(par >= 4 ? (h.fairway?.label ?? "–") : "").font(.caption).frame(width: 38)
                        Image(systemName: round.isGIR(h) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(round.isGIR(h) ? Color.green : Color.secondary)
                            .frame(width: 30)
                    }
                }
            }
            Section {
                LabeledContent("Gross", value: "\(round.strokes) (\(toParText(round.toPar)))")
                if let n = round.net(courseHandicap: courseHandicap) {
                    LabeledContent("Net", value: "\(n)")
                }
                LabeledContent("Putts", value: "\(round.putts)")
                LabeledContent("Tees", value: "\(round.teeName) · \(String(format: "%.1f", round.rating))/\(round.slope)")
            }
        }
    }
}
