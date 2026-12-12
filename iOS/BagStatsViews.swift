import SwiftUI

struct BagView: View {
    @EnvironmentObject var store: AppStore
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($store.bag) { $club in
                        ClubRow(club: $club)
                    }
                    .onDelete { store.bag.remove(atOffsets: $0) }
                    .onMove { store.bag.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Your typed distance is used until a club has 3 tracked shots. After that, your real average takes over. A shot is measured from where you tapped Track Shot to where you tracked your next shot.")
                }
                Section("Add a club") {
                    HStack {
                        TextField("Club name", text: $newName)
                        Button("Add") {
                            store.bag.append(Club(name: newName.trimmingCharacters(in: .whitespaces)))
                            newName = ""
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle("My Bag")
            .toolbar { EditButton() }
        }
    }
}

struct ClubRow: View {
    @EnvironmentObject var store: AppStore
    @Binding var club: Club

    private var manual: Binding<Int> {
        Binding(
            get: { club.manualYards ?? 0 },
            set: { club.manualYards = $0 > 0 ? $0 : nil }
        )
    }

    var body: some View {
        HStack {
            Toggle("In bag", isOn: $club.inBag).labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(club.name).bold().foregroundStyle(club.inBag ? Color.primary : Color.secondary)
                    if let b = club.brand { Text(b).font(.caption).foregroundStyle(.secondary) }
                }
                if !club.isPutter {
                    if let l = store.learnedYards(club.name) {
                        Text("Tracked avg \(l.yards) yds · \(l.count) shots").font(.caption).foregroundStyle(.green)
                    } else {
                        Text("\(store.samples(for: club.name).count) of 3 shots tracked").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if !club.isPutter {
                TextField("yds", value: manual, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 56)
                Text("yds").foregroundStyle(.secondary)
            }
        }
    }
}

struct StatsView: View {
    @EnvironmentObject var store: AppStore

    private var finished: [Round] { store.rounds.filter(\.finished).sorted { $0.date > $1.date } }

    var body: some View {
        let hc = Handicap.compute(store.rounds)
        let stats = RoundStats(rounds: finished)
        NavigationStack {
            List {
                Section("Handicap Index") {
                    if let i = hc.index {
                        Text(String(format: "%.1f", i))
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .foregroundStyle(.green)
                        Text("From the best \(hc.used.count) of your last \(min(20, hc.countedRounds)) complete 18-hole rounds, using the World Handicap System math. Unofficial: not a GHIN index.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Play \(max(0, 3 - hc.countedRounds)) more complete 18-hole rounds to get a handicap.")
                        Text("Each round needs a score on every hole, and you need to tap Finish at the end.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Averages") {
                    LabeledContent("Score (18 holes)", value: stats.avgScore.map { String(format: "%.1f", $0) } ?? "–")
                    LabeledContent("Putts per round", value: stats.puttsPerRound.map { String(format: "%.1f", $0) } ?? "–")
                    LabeledContent("Fairways hit", value: stats.fairwayPct.map { String(format: "%.0f%%", $0) } ?? "–")
                    LabeledContent("Greens in regulation", value: stats.girPct.map { String(format: "%.0f%%", $0) } ?? "–")
                    LabeledContent("Chip shots per round", value: stats.chipsPerRound.map { String(format: "%.1f", $0) } ?? "–")
                    LabeledContent("Sand shots per round", value: stats.sandPerRound.map { String(format: "%.1f", $0) } ?? "–")
                    LabeledContent("Penalties per round", value: stats.penaltiesPerRound.map { String(format: "%.1f", $0) } ?? "–")
                    ForEach([3, 4, 5], id: \.self) { p in
                        LabeledContent("Par \(p) average", value: stats.parAverages[p].map { String(format: "%.2f", $0) } ?? "–")
                    }
                }

                Section("Rounds") {
                    if finished.isEmpty {
                        Text("No finished rounds yet.").foregroundStyle(.secondary)
                    }
                    ForEach(finished) { r in
                        NavigationLink {
                            ScorecardList(round: r)
                                .navigationTitle(r.courseName)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(r.courseName)
                                    Text(r.date, style: .date).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing) {
                                    Text("\(r.strokes) (\(toParText(r.toPar)))").bold()
                                    if let d = hc.diffs[r.id] {
                                        Text("Diff \(String(format: "%.1f", d))\(hc.used.contains(r.id) ? " ✓" : "")")
                                            .font(.caption)
                                            .foregroundStyle(hc.used.contains(r.id) ? Color.green : Color.secondary)
                                    } else if !r.isComplete18 {
                                        Text("\(r.holesPlayed) holes").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { finished[$0].id }
                        store.rounds.removeAll { ids.contains($0.id) }
                    }
                }
            }
            .navigationTitle("Stats")
        }
    }
}
