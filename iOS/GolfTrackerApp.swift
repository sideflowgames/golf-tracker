import SwiftUI

@main
struct GolfTrackerApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var loc = LocationService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(loc)
                .onAppear { loc.start() }
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            PlayTab()
                .tabItem { Label("Play", systemImage: "figure.golf") }
            CoursesView()
                .tabItem { Label("Courses", systemImage: "map") }
            BagView()
                .tabItem { Label("Bag", systemImage: "bag") }
            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar") }
        }
        .tint(.green)
    }
}

struct PlayTab: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        if let r = store.activeRound {
            RoundView(roundID: r.id)
        } else {
            NavigationStack { StartRoundView() }
        }
    }
}

struct StartRoundView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var loc: LocationService
    @State private var courseID: UUID?
    @State private var teeID: UUID?

    private var sortedCourses: [Course] {
        guard let me = loc.coord else { return store.courses }
        func d(_ c: Course) -> Double { c.location.map { Geo.meters($0, me) } ?? .greatestFiniteMagnitude }
        return store.courses.sorted { d($0) < d($1) }
    }

    private var selectedCourse: Course? { courseID.flatMap { store.course($0) } }
    private var selectedTee: TeeSet? { selectedCourse?.tees.first { $0.id == teeID } }

    var body: some View {
        Form {
            Section("Course") {
                Picker("Course", selection: $courseID) {
                    Text("Choose…").tag(UUID?.none)
                    ForEach(sortedCourses) { c in
                        Text(c.name).tag(UUID?.some(c.id))
                    }
                }
                if let c = selectedCourse {
                    Text("\(c.holes.count) holes · par \(c.par) · \(c.mappedCount) of \(c.holes.count) holes mapped")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let c = selectedCourse, !c.tees.isEmpty {
                Section("Tees") {
                    Picker("Tees", selection: $teeID) {
                        ForEach(c.tees) { t in
                            Text("\(t.name) · \(String(format: "%.1f", t.rating)) / \(t.slope)").tag(UUID?.some(t.id))
                        }
                    }
                }
            }
            Section {
                Button {
                    if let c = selectedCourse { store.startRound(course: c, tee: selectedTee) }
                } label: {
                    Label("Start Round", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .disabled(selectedCourse == nil)
            } footer: {
                Text("Starting a round opens Golf Tracker on your Apple Watch. Tap Track Shot where your ball is before each shot. The app measures each shot's distance and learns your real club yardages.")
            }
        }
        .navigationTitle("New Round")
        .onAppear {
            if courseID == nil { courseID = sortedCourses.first?.id }
            if teeID == nil { teeID = selectedCourse?.tees.first?.id }
        }
        .onChange(of: courseID) { _, _ in
            teeID = selectedCourse?.tees.first?.id
        }
    }
}
