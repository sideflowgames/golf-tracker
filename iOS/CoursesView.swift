import SwiftUI

struct CoursesView: View {
    @EnvironmentObject var store: AppStore
    @State private var showFind = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.courses) { c in
                    NavigationLink(value: c.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name)
                            Text("\(c.holes.count) holes · par \(c.par) · \(c.mappedCount)/\(c.holes.count) mapped")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { store.courses.remove(atOffsets: $0) }
            }
            .navigationTitle("Courses")
            .navigationDestination(for: UUID.self) { id in CourseDetailView(courseID: id) }
            .toolbar {
                Menu {
                    Button { showFind = true } label: { Label("Find courses near me", systemImage: "location") }
                    Button { store.addBlankCourse() } label: { Label("New blank course", systemImage: "plus") }
                } label: {
                    Image(systemName: "plus")
                }
            }
            .sheet(isPresented: $showFind) {
                OSMPickerView(title: "Courses Near You") { o in
                    await store.importCourse(o)
                }
            }
        }
    }
}

struct CourseDetailView: View {
    @EnvironmentObject var store: AppStore
    let courseID: UUID
    @State private var showOSM = false

    var body: some View {
        if let idx = store.courses.firstIndex(where: { $0.id == courseID }) {
            Form {
                Section("Name") {
                    TextField("Course name", text: $store.courses[idx].name)
                }
                Section {
                    Button {
                        showOSM = true
                    } label: {
                        Label("Load hole map from OpenStreetMap", systemImage: "map")
                    }
                } footer: {
                    Text("\(store.courses[idx].mappedCount) of \(store.courses[idx].holes.count) holes mapped. Any hole that's still missing can be mapped during a round: tap the tee, then the green.")
                }
                Section {
                    ForEach($store.courses[idx].tees) { $t in
                        TeeRow(tee: $t)
                    }
                    .onDelete { store.courses[idx].tees.remove(atOffsets: $0) }
                    Button("Add tee") {
                        store.courses[idx].tees.append(TeeSet(name: "New tee", rating: 72.0, slope: 113))
                    }
                } header: {
                    Text("Tees (rating / slope)")
                } footer: {
                    Text("Your handicap needs the course rating and slope. Both are printed on the scorecard.")
                }
                Section {
                    ForEach($store.courses[idx].holes) { $h in
                        HoleRow(hole: $h)
                    }
                } header: {
                    Text("Holes: par and stroke index (SI)")
                }
            }
            .navigationTitle(store.courses[idx].name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showOSM) {
                OSMPickerView(title: "Pick This Course") { o in
                    await store.mergeOSM(courseID: courseID, o)
                }
            }
        } else {
            Text("Course not found")
        }
    }
}

struct TeeRow: View {
    @Binding var tee: TeeSet

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Tee name", text: $tee.name).font(.headline)
            HStack {
                Text("Rating").foregroundStyle(.secondary)
                TextField("72.0", value: $tee.rating, format: .number.precision(.fractionLength(1)))
                    .keyboardType(.decimalPad)
                    .frame(width: 60)
                Text("Slope").foregroundStyle(.secondary)
                TextField("113", value: $tee.slope, format: .number)
                    .keyboardType(.numberPad)
                    .frame(width: 50)
                Spacer()
                if tee.yards.count >= 18 {
                    Text("\(tee.yards.reduce(0, +)) yds").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct HoleRow: View {
    @Binding var hole: HoleInfo

    private var siText: Binding<String> {
        Binding(
            get: { hole.handicap.map { String($0) } ?? "" },
            set: { hole.handicap = Int($0.filter(\.isNumber)) }
        )
    }

    var body: some View {
        HStack {
            Image(systemName: hole.isMapped ? "mappin.circle.fill" : "mappin.slash")
                .foregroundStyle(hole.isMapped ? Color.green : Color.secondary)
            Text("Hole \(hole.number)").frame(width: 70, alignment: .leading)
            Stepper("Par \(hole.par)", value: $hole.par, in: 3...6)
            TextField("SI", text: siText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 36)
        }
    }
}

/// Searches OpenStreetMap for golf courses near you.
struct OSMPickerView: View {
    @EnvironmentObject var loc: LocationService
    @Environment(\.dismiss) private var dismiss

    let title: String
    /// Returns an error message, or nil when done.
    let onPick: (OSMCourse) async -> String?

    @State private var results: [OSMCourse] = []
    @State private var loading = false
    @State private var error: String?
    @State private var filter = ""

    private var filtered: [OSMCourse] {
        filter.isEmpty ? results : results.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack { ProgressView(); Text("Talking to OpenStreetMap…").foregroundStyle(.secondary) }
                }
                if let error {
                    Text(error).foregroundStyle(.red)
                    Button("Try again") { Task { await search() } }
                }
                ForEach(filtered) { c in
                    Button {
                        Task {
                            loading = true
                            error = nil
                            if let e = await onPick(c) {
                                error = e
                                loading = false
                            } else {
                                dismiss()
                            }
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(c.name).foregroundStyle(.primary)
                            if let me = loc.coord {
                                Text(String(format: "%.1f miles away", Geo.meters(me, c.center) / 1609.34))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(loading)
                }
            }
            .searchable(text: $filter, prompt: "Filter by name")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task { await search() }
        }
    }

    private func search() async {
        error = nil
        var me = loc.coord
        var waited = 0
        while me == nil && waited < 10 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            waited += 1
            me = loc.coord
        }
        guard let me else {
            error = "No GPS fix yet. Make sure Location is allowed for Golf Tracker in Settings."
            return
        }
        loading = true
        do {
            results = try await OSM.nearbyCourses(me)
            if results.isEmpty { error = "No golf courses found within 30 km on OpenStreetMap." }
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
