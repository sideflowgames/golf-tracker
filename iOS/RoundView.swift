import SwiftUI
import MapKit

enum MapMode {
    case normal, setTee, setGreen
}

struct RoundView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var loc: LocationService
    let roundID: UUID

    @State private var target: Coord?
    @State private var mapMode: MapMode = .normal
    @State private var showCard = false
    @State private var confirmFinish = false
    @State private var confirmDiscard = false

    private var round: Round? { store.rounds.first { $0.id == roundID } }
    private var course: Course? { round.flatMap { store.course($0.courseID) } }
    private var holeNo: Int { round?.currentHole ?? 1 }
    private var holeInfo: HoleInfo? { course?.holes.first { $0.number == holeNo } }
    private var score: HoleScore? { round?.holes.first { $0.number == holeNo } }
    private var par: Int { round?.parOf(holeNo) ?? 4 }
    private var holeCount: Int { round?.holes.count ?? 18 }

    private var holeYards: Int? {
        guard let r = round, let tee = course?.tees.first(where: { $0.name == r.teeName }),
              holeNo - 1 < tee.yards.count else { return nil }
        return tee.yards[holeNo - 1]
    }

    private func yards(to c: Coord?) -> Int? {
        guard let c, let me = loc.coord else { return nil }
        return Geo.yards(me, c)
    }

    private var aimPoint: Coord? { target ?? holeInfo?.center }
    private var recommended: ClubDistance? {
        guard let y = yards(to: aimPoint) else { return nil }
        return recommendClub(for: y, clubs: store.clubDistances)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                HoleMapView(hole: holeInfo, shots: score?.shots ?? [], target: target, onTap: handleTap)
                infoCard.padding(8)
            }
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle(round?.courseName ?? "Round")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { mapMode = .setTee } label: { Label("Map this hole (tap tee, then green)", systemImage: "mappin.and.ellipse") }
                        Button { showCard = true } label: { Label("Scorecard", systemImage: "list.number") }
                        Button { confirmFinish = true } label: { Label("Finish round", systemImage: "flag.checkered") }
                        Button(role: .destructive) { confirmDiscard = true } label: { Label("Discard round", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showCard) {
                if let r = round {
                    NavigationStack {
                        ScorecardList(round: r)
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
        }
        .onChange(of: holeNo) { _, _ in
            target = nil
            mapMode = .normal
        }
        .onChange(of: loc.location) { _, _ in autoAdvance() }
        .onAppear {
            if holeInfo?.isMapped == false { mapMode = .setTee }
        }
    }

    // MARK: Info card

    private var infoCard: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Hole \(holeNo)").font(.headline)
                Text("Par \(par)")
                if let y = holeYards { Text("\(y) yds").foregroundStyle(.secondary) }
                Spacer()
                Text(toParText(round?.toPar ?? 0)).font(.headline).foregroundStyle(.green)
            }

            switch mapMode {
            case .setTee:
                banner("Tap the TEE for hole \(holeNo)")
            case .setGreen:
                banner("Now tap the CENTER of the green")
            case .normal:
                if let h = holeInfo, h.center != nil {
                    HStack(spacing: 0) {
                        distanceBlock("Front", yards(to: h.front), big: false)
                        distanceBlock("Center", yards(to: h.center), big: true)
                        distanceBlock("Back", yards(to: h.back), big: false)
                    }
                    if let t = target {
                        Text("To target \(yards(to: t).map { "\($0)" } ?? "–") · target to green \(h.center.map { Geo.yards(t, $0) } ?? 0) yds")
                            .font(.caption)
                    }
                    if let rec = recommended {
                        Text("Club: \(rec.name) (\(rec.yards) yds)").font(.subheadline.bold()).foregroundStyle(.yellow)
                    }
                } else {
                    Button("This hole isn't mapped yet. Map it now") { mapMode = .setTee }
                        .font(.subheadline)
                }
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func banner(_ text: String) -> some View {
        HStack {
            Image(systemName: "hand.tap.fill")
            Text(text).bold()
            Spacer()
            Button("Cancel") { mapMode = .normal }.font(.caption)
        }
        .foregroundStyle(.orange)
    }

    private func distanceBlock(_ label: String, _ y: Int?, big: Bool) -> some View {
        VStack(spacing: 0) {
            Text(y.map { "\($0)" } ?? "–")
                .font(.system(size: big ? 40 : 22, weight: .bold, design: .rounded))
                .foregroundStyle(big ? Color.green : Color.primary)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Controls

    private var clubNames: [String] { store.bag.filter { $0.inBag && !$0.isPutter }.map(\.name) }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Strokes \(score?.strokes ?? 0)").bold()
                Text("Putts \(score?.putts ?? 0)").foregroundStyle(.secondary)
                Spacer()
                if par >= 4 {
                    Menu {
                        ForEach(Fairway.allCases) { f in
                            Button(f.label) { store.setFairway(f) }
                        }
                        Button("Clear") { store.setFairway(nil) }
                    } label: {
                        Label("Fairway: \(score?.fairway?.label ?? "–")", systemImage: "arrow.up.forward")
                            .font(.subheadline)
                    }
                }
            }

            HStack(spacing: 8) {
                Menu {
                    ForEach(clubNames, id: \.self) { n in
                        Button(n) { store.addShot(.full, club: n, at: loc.coord) }
                    }
                } label: {
                    VStack(spacing: 0) {
                        Text("Shot").bold()
                        Text(recommended?.name ?? "hold to pick club").font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                } primaryAction: {
                    store.addShot(.full, club: recommended?.name, at: loc.coord)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Button {
                    store.addShot(.putt, club: "Putter", at: loc.coord)
                } label: {
                    Text("Putt").bold().frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)

                Button {
                    store.addShot(.penalty, club: nil, at: nil)
                } label: {
                    Image(systemName: "exclamationmark.triangle").frame(minWidth: 36, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(.orange)

                Button {
                    store.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward").frame(minWidth: 36, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }

            HStack {
                Button {
                    store.setHole(holeNo - 1)
                } label: {
                    Label("Hole \(holeNo - 1)", systemImage: "chevron.left")
                }
                .disabled(holeNo <= 1)
                Spacer()
                Text("Total \(round?.strokes ?? 0)").font(.subheadline)
                Spacer()
                if holeNo < holeCount {
                    Button {
                        store.setHole(holeNo + 1)
                    } label: {
                        Label("Hole \(holeNo + 1)", systemImage: "chevron.right").labelStyle(TrailingIconLabelStyle())
                    }
                } else {
                    Button("Finish") { confirmFinish = true }.bold()
                }
            }
        }
        .padding(12)
        .background(.bar)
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
        case .normal:
            if let t = target, Geo.meters(t, c) < 15 {
                target = nil
            } else {
                target = c
            }
        }
    }

    /// Moves to the next hole once this one is holed out and you are standing near the next tee.
    private func autoAdvance() {
        guard let me = loc.coord, let s = score, s.putts > 0, holeNo < holeCount,
              let nextTee = course?.holes.first(where: { $0.number == holeNo + 1 })?.tee,
              Geo.meters(me, nextTee) < 35 else { return }
        store.setHole(holeNo + 1)
    }
}

struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

// MARK: - Map

struct HoleMapView: View {
    let hole: HoleInfo?
    let shots: [Shot]
    let target: Coord?
    var onTap: (Coord) -> Void

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    private var shotPoints: [Coord] { shots.compactMap { $0.kind == .penalty ? nil : $0.location } }

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                UserAnnotation()

                if let t = hole?.tee {
                    Annotation("Tee", coordinate: t.cl) {
                        Circle().fill(.white).frame(width: 12, height: 12)
                            .overlay(Circle().stroke(.black, lineWidth: 1))
                    }
                }
                if let f = hole?.front {
                    Annotation("", coordinate: f.cl) {
                        Circle().fill(.yellow).frame(width: 7, height: 7)
                    }
                }
                if let b = hole?.back {
                    Annotation("", coordinate: b.cl) {
                        Circle().fill(.yellow).frame(width: 7, height: 7)
                    }
                }
                if let c = hole?.center {
                    Annotation("Green", coordinate: c.cl) {
                        Image(systemName: "flag.fill").font(.title3).foregroundStyle(.red)
                    }
                }

                ForEach(Array(shotPoints.enumerated()), id: \.offset) { item in
                    Annotation("", coordinate: item.element.cl) {
                        Text("\(item.offset + 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(.black)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(.white))
                    }
                }
                if shotPoints.count > 1 {
                    MapPolyline(coordinates: shotPoints.map(\.cl))
                        .stroke(.white.opacity(0.8), lineWidth: 2)
                }

                if let t = target {
                    Annotation("", coordinate: t.cl) {
                        Image(systemName: "scope").font(.title2).foregroundStyle(.yellow)
                    }
                    if let c = hole?.center {
                        MapPolyline(coordinates: [t.cl, c.cl])
                            .stroke(.yellow, lineWidth: 2)
                    }
                }
            }
            .mapStyle(.hybrid(elevation: .flat))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .onTapGesture { point in
                if let c = proxy.convert(point, from: .local) {
                    onTap(Coord(c))
                }
            }
        }
        .onAppear { frameHole() }
        .onChange(of: hole) { _, _ in frameHole() }
    }

    /// Points the map down the hole: tee at the bottom, green at the top.
    private func frameHole() {
        guard let h = hole, let t = h.tee, let c = h.center else {
            position = .userLocation(fallback: .automatic)
            return
        }
        let mid = Coord(lat: (t.lat + c.lat) / 2, lon: (t.lon + c.lon) / 2)
        let length = Geo.meters(t, c)
        position = .camera(MapCamera(centerCoordinate: mid.cl, distance: max(350, length * 2.6), heading: Geo.bearing(t, c), pitch: 0))
    }
}

// MARK: - Scorecard

struct ScorecardList: View {
    let round: Round

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Hole").frame(width: 40, alignment: .leading)
                    Text("Par").frame(width: 34)
                    Text("Score").frame(width: 44)
                    Text("Putts").frame(width: 40)
                    Text("FW").frame(width: 44)
                    Text("GIR").frame(width: 34)
                }
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                ForEach(round.holes) { h in
                    let par = round.parOf(h.number)
                    HStack {
                        Text("\(h.number)").frame(width: 40, alignment: .leading)
                        Text("\(par)").frame(width: 34)
                        Text(h.strokes > 0 ? "\(h.strokes)" : "–")
                            .bold()
                            .foregroundStyle(h.strokes == 0 ? Color.secondary : (h.strokes < par ? Color.red : (h.strokes == par ? Color.primary : Color.blue)))
                            .frame(width: 44)
                        Text(h.strokes > 0 ? "\(h.putts)" : "–").frame(width: 40)
                        Text(par >= 4 ? (h.fairway?.label ?? "–") : "").font(.caption).frame(width: 44)
                        Image(systemName: round.isGIR(h) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(round.isGIR(h) ? Color.green : Color.secondary)
                            .frame(width: 34)
                    }
                }
            }
            Section {
                LabeledContent("Total", value: "\(round.strokes) (\(toParText(round.toPar)))")
                LabeledContent("Putts", value: "\(round.putts)")
                LabeledContent("Tees", value: "\(round.teeName) · \(String(format: "%.1f", round.rating))/\(round.slope)")
            }
        }
    }
}
