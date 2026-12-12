import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject var m: WatchModel
    @State private var page = 1

    var body: some View {
        if m.state.active {
            NavigationStack {
                TabView(selection: $page) {
                    WindPage().tag(0)
                    DistancePage().tag(1)
                    GreenPage().tag(2)
                    ShotsPage().tag(3)
                    HoleStatsPage().tag(4)
                    ScorecardPage().tag(5)
                }
                .tabViewStyle(.verticalPage)
            }
            .onChange(of: m.state.hole) { _, _ in page = 1 }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "figure.golf").font(.largeTitle).foregroundStyle(.green)
                Text("Start a round on your iPhone").multilineTextAlignment(.center)
            }
        }
    }
}

// MARK: - Page 1: wind and "plays like"

struct WindPage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        VStack(spacing: 6) {
            Text("Plays Like").font(.headline)
            if let w = m.state.wind {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.cyan)
                    .rotationEffect(.degrees(windArrowRotation(w, shotBearing: m.shotBearing)))
                Text("\(Int(w.mph.rounded())) mph").font(.system(size: 22, weight: .bold, design: .rounded))
                if let g = w.gustMph, g > w.mph + 2 {
                    Text("Gusts \(Int(g.rounded()))").font(.caption2).foregroundStyle(.secondary)
                }
                if let actual = m.yards(to: m.aim), let pl = m.playsLikeYards {
                    HStack {
                        VStack { Text("\(actual)").bold(); Text("Actual").font(.caption2).foregroundStyle(.secondary) }
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        VStack { Text("\(pl)").bold().foregroundStyle(.orange); Text("Plays like").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
                Text("Arrow shows the wind relative to your shot (up = toward the pin). Slope is not included.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("No wind data yet. Keep Golf Tracker open on your iPhone.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Page 2: front / center / back

struct DistancePage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    NavigationLink {
                        HolePicker()
                    } label: {
                        HStack(spacing: 2) {
                            Text("\(m.state.hole)").font(.system(size: 18, weight: .bold))
                            Image(systemName: "flag.fill").font(.system(size: 11))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.gray.opacity(0.4)))
                    }
                    .buttonStyle(.plain)

                    Text("Par \(m.state.par)").font(.system(size: 15, weight: .semibold))
                    Text("HCP \(m.state.hcp.map { "\($0)" } ?? "–")").font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 2)
                    Text("Plays Like").font(.system(size: 13, weight: .semibold))
                    Text(m.playsLikeYards.map { "\($0)" } ?? "–")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.orange)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    distanceRow(m.yards(to: m.state.back), symbol: "arrowtriangle.up.fill", size: 26)
                    distanceRow(m.yards(to: m.aim), symbol: m.state.pin != nil ? "flag.fill" : "chevron.right", size: 50)
                    distanceRow(m.yards(to: m.state.front), symbol: "arrowtriangle.down.fill", size: 26)
                    if let rec = m.recommended {
                        Text(m.pickedClub ?? rec.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.yellow)
                    }
                }
            }

            if let last = m.lastShotLive {
                Text("Last shot \(last)y").font(.system(size: 12)).foregroundStyle(.green)
            }

            HStack(spacing: 6) {
                Button {
                    m.send(.trackShot)
                } label: {
                    Image(systemName: "mappin.and.ellipse").font(.title3).frame(maxWidth: .infinity)
                }
                .tint(.gray)

                NavigationLink {
                    NumberGridView(title: "Enter Score", range: 1...12, par: m.state.par, selected: m.state.score) { v in
                        m.send(.setScore, value: v)
                    }
                } label: {
                    Image(systemName: "pencil").font(.title3).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
        }
        .padding(.horizontal, 4)
    }

    private func distanceRow(_ y: Int?, symbol: String, size: CGFloat) -> some View {
        HStack(spacing: 2) {
            Text(y.map { "\($0)" } ?? "–")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Page 3: green layout with pin

struct GreenPage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        GeometryReader { geo in
            let proj = GreenProjection(state: m.state, bearing: m.holeBearing, size: geo.size)
            ZStack {
                if let proj {
                    Canvas { ctx, _ in
                        let pts = proj.outline.map { proj.point(for: $0) }
                        if pts.count > 2 {
                            var path = Path()
                            path.addLines(pts)
                            path.closeSubpath()
                            ctx.fill(path, with: .color(.green.opacity(0.75)))
                            ctx.stroke(path, with: .color(.white.opacity(0.8)), lineWidth: 1)
                        } else {
                            let r = proj.radiusPoints
                            let c = proj.point(for: proj.center)
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 1.2, width: r * 2, height: r * 2.4)),
                                     with: .color(.green.opacity(0.6)))
                        }
                        let p = proj.point(for: m.aim ?? proj.center)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(.white))
                        var pole = Path()
                        pole.move(to: p)
                        pole.addLine(to: CGPoint(x: p.x, y: p.y - 16))
                        ctx.stroke(pole, with: .color(.white), lineWidth: 1.5)
                        var flag = Path()
                        flag.move(to: CGPoint(x: p.x, y: p.y - 16))
                        flag.addLine(to: CGPoint(x: p.x + 9, y: p.y - 12))
                        flag.addLine(to: CGPoint(x: p.x, y: p.y - 8))
                        ctx.fill(flag, with: .color(.red))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        m.send(.setPin, location: proj.coord(at: location))
                    }

                    VStack {
                        HStack {
                            Text("B \(m.yards(to: m.state.back).map { "\($0)" } ?? "–")").font(.caption2)
                            Spacer()
                            Text("\(m.yards(to: m.aim).map { "\($0)" } ?? "–")")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                        }
                        Spacer()
                        HStack {
                            Text("F \(m.yards(to: m.state.front).map { "\($0)" } ?? "–")").font(.caption2)
                            Spacer()
                            Text("Tap to move pin").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    Text("Green not mapped for this hole").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Maps the green onto the screen with the approach coming from the bottom.
struct GreenProjection {
    let center: Coord
    let outline: [Coord]
    let size: CGSize
    private let forward: (Double, Double)
    private let right: (Double, Double)
    private let metersPerPoint: Double
    let radiusPoints: Double

    init?(state: WatchState, bearing: Double, size: CGSize) {
        guard let c = state.center, size.width > 0 else { return nil }
        center = c
        outline = state.greenOutline ?? []
        self.size = size
        let b = bearing * .pi / 180
        forward = (sin(b), cos(b))
        right = (cos(b), -sin(b))
        var extent = 15.0
        if let f = state.front, let bk = state.back { extent = max(extent, Geo.meters(f, bk) / 2 + 4) }
        let k = cos(c.lat * .pi / 180)
        for p in outline {
            let x = (p.lon - c.lon) * k * 111_320
            let y = (p.lat - c.lat) * 110_540
            extent = max(extent, (x * x + y * y).squareRoot() + 3)
        }
        metersPerPoint = extent * 2.3 / Double(min(size.width, size.height))
        radiusPoints = 15 / metersPerPoint
    }

    func point(for p: Coord) -> CGPoint {
        let k = cos(center.lat * .pi / 180)
        let x = (p.lon - center.lon) * k * 111_320
        let y = (p.lat - center.lat) * 110_540
        let sx = x * right.0 + y * right.1
        let sf = x * forward.0 + y * forward.1
        return CGPoint(x: size.width / 2 + sx / metersPerPoint, y: size.height / 2 - sf / metersPerPoint)
    }

    func coord(at pt: CGPoint) -> Coord {
        let sx = (pt.x - size.width / 2) * metersPerPoint
        let sf = -(pt.y - size.height / 2) * metersPerPoint
        let x = sx * right.0 + sf * forward.0
        let y = sx * right.1 + sf * forward.1
        let k = cos(center.lat * .pi / 180)
        return Coord(lat: center.lat + y / 110_540, lon: center.lon + x / (k * 111_320))
    }
}

// MARK: - Page 4: shots tracked

struct ShotsPage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        VStack(spacing: 4) {
            Text("Shots Tracked").font(.headline)
            if m.state.shots.isEmpty {
                Spacer()
                Text("No shots yet").font(.footnote).bold()
                Text("Tap Track Shot where your ball is, before you hit.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            } else {
                List {
                    ForEach(Array(m.state.shots.enumerated()), id: \.element.id) { item in
                        HStack {
                            Text("\(item.offset + 1). \(item.element.club ?? "Shot")")
                            Spacer()
                            if let y = item.element.yards {
                                Text("\(y)y").bold()
                            } else if item.offset == m.state.shots.count - 1, let live = m.lastShotLive {
                                Text("\(live)y").bold().foregroundStyle(.green)
                            } else {
                                Text("–").foregroundStyle(.secondary)
                            }
                        }
                        .font(.system(size: 14))
                    }
                }
            }
            HStack(spacing: 6) {
                NavigationLink {
                    ClubPicker()
                } label: {
                    Text(m.activeClub ?? "Club").font(.system(size: 12)).lineLimit(1)
                }
                Button {
                    m.send(.trackShot)
                } label: {
                    Text("Track Shot").bold()
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
        }
    }
}

// MARK: - Page 5: hole stats

struct HoleStatsPage: View {
    @EnvironmentObject var m: WatchModel

    private var girText: String {
        if let g = m.state.gir { return g ? "Yes" : "No" }
        return "Auto"
    }

    var body: some View {
        List {
            VStack(alignment: .leading) {
                Text("Hole \(m.state.hole)").font(.title3.bold())
                Text("Par \(m.state.par)    HCP \(m.state.hcp.map { "\($0)" } ?? "–")").font(.caption)
            }
            .listRowBackground(Color.clear)

            statLink("Score", m.state.score.map { "\($0)" }) {
                NumberGridView(title: "Score", range: 1...12, par: m.state.par, selected: m.state.score) { m.send(.setScore, value: $0) }
            }
            statLink("Putts", m.state.putts.map { "\($0)" }) {
                NumberGridView(title: "Putts", range: 0...6, par: nil, selected: m.state.putts) { m.send(.setPutts, value: $0) }
            }
            if m.state.par >= 4 {
                statLink("Fairway Hit", m.state.fairway?.capitalized) {
                    OptionList(title: "Fairway", options: [("Hit", "hit"), ("Left", "left"), ("Right", "right"), ("Short", "short"), ("Clear", "")]) { v in
                        m.send(.setFairway, text: v.isEmpty ? nil : v)
                    }
                }
            }
            statLink("Green In Regulation", girText) {
                OptionList(title: "GIR", options: [("Auto", "-1"), ("Yes", "1"), ("No", "0")]) { v in
                    m.send(.setGIR, value: Int(v))
                }
            }
            statLink("Chip Shots", "\(m.state.chips)") {
                NumberGridView(title: "Chip Shots", range: 0...6, par: nil, selected: m.state.chips) { m.send(.setChips, value: $0) }
            }
            statLink("Greenside Sand Shots", "\(m.state.sand)") {
                NumberGridView(title: "Sand Shots", range: 0...6, par: nil, selected: m.state.sand) { m.send(.setSand, value: $0) }
            }
            statLink("Penalties", "\(m.state.penalties)") {
                NumberGridView(title: "Penalties", range: 0...6, par: nil, selected: m.state.penalties) { m.send(.setPenalties, value: $0) }
            }
        }
    }

    private func statLink<D: View>(_ title: String, _ value: String?, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(value ?? "–").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Page 6: scorecard

struct ScorecardPage: View {
    @EnvironmentObject var m: WatchModel

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 2) {
                Text("To Par \(toParText(m.state.toPar))").font(.title3.bold())
                Text("Gross/Net \(m.state.gross)/\(m.state.net.map { "\($0)" } ?? "–")").font(.caption)
            }
            .listRowBackground(Color.clear)

            ForEach(m.state.holes) { h in
                NavigationLink {
                    NumberGridView(title: "Hole \(h.number) Score", range: 1...12, par: h.par, selected: h.score) { v in
                        m.send(.setScore, value: v, hole: h.number)
                    }
                } label: {
                    HStack {
                        Text("\(h.number)").font(.title3.bold()).frame(width: 30)
                        VStack(alignment: .leading) {
                            Text("Par \(h.par)").font(.system(size: 14))
                            Text("HCP \(h.hcp.map { "\($0)" } ?? "–")").font(.system(size: 12))
                        }
                        Spacer()
                        if let s = h.score {
                            ScoreSymbolW(value: s, par: h.par)
                        } else {
                            Image(systemName: "pencil")
                        }
                    }
                }
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 10).fill(h.number == m.state.hole ? Color.white.opacity(0.85) : Color.gray.opacity(0.3))
                )
                .foregroundStyle(h.number == m.state.hole ? Color.blue : Color.white)
            }
        }
    }
}

// MARK: - Shared pickers

struct NumberGridView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let range: ClosedRange<Int>
    let par: Int?
    let selected: Int?
    var onPick: (Int) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Array(range), id: \.self) { n in
                    Button {
                        onPick(n)
                        dismiss()
                    } label: {
                        Group {
                            if let par {
                                ScoreSymbolW(value: n, par: par)
                            } else {
                                Text("\(n)").font(.system(size: 20, weight: .bold, design: .rounded))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selected == n ? Color.blue : Color.blue.opacity(0.35))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(title)
    }
}

struct ScoreSymbolW: View {
    let value: Int
    let par: Int

    var body: some View {
        let diff = value - par
        ZStack {
            if diff <= -1 { Circle().stroke(lineWidth: 1.5).frame(width: 30, height: 30) }
            if diff <= -2 { Circle().stroke(lineWidth: 1.5).frame(width: 36, height: 36) }
            if diff >= 1 { Rectangle().stroke(lineWidth: 1.5).frame(width: 28, height: 28) }
            if diff >= 2 { Rectangle().stroke(lineWidth: 1.5).frame(width: 34, height: 34) }
            VStack(spacing: 0) {
                Text("\(value)").font(.system(size: 18, weight: .bold, design: .rounded))
                if diff == 0 { Text("Par").font(.system(size: 9, weight: .semibold)) }
            }
        }
    }
}

struct OptionList: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let options: [(String, String)]
    var onPick: (String) -> Void

    var body: some View {
        List {
            ForEach(options, id: \.1) { opt in
                Button(opt.0) {
                    onPick(opt.1)
                    dismiss()
                }
            }
        }
        .navigationTitle(title)
    }
}

struct HolePicker: View {
    @EnvironmentObject var m: WatchModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(m.state.holes) { h in
                Button {
                    m.send(.setHole, hole: h.number)
                    dismiss()
                } label: {
                    HStack {
                        Text("Hole \(h.number)")
                        Spacer()
                        Text(h.score.map { "\($0)" } ?? "Par \(h.par)").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Holes")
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
        .navigationTitle("Club")
    }
}
