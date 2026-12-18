import SwiftUI

struct StatsView: View {
    @EnvironmentObject var store: Store
    @State private var showAdd = false

    static let tests = Benchmark.runs + Lift.allCases.map { $0.title }

    private var imperial: Bool { store.profile?.imperial ?? true }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        stat("\(store.completedCount)/\(store.dueCount)", "Sessions")
                        stat("\(store.streak)", "Streak")
                        stat(String(format: "%.1f h", Double(store.totalMinutes) / 60), "Trained")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if let week = store.currentWeek {
                    Section("This week") {
                        line("Running planned", "about " + Fmt.dist(week.km, imperial: imperial))
                        if let long = week.longestRun { line("Longest run", "\(long.minutes) min") }
                        line("Lift sessions", "\(week.liftCount)")
                    }
                }

                Section {
                    ForEach(Lift.allCases) { lift in
                        line(lift.title, Fmt.load(store.currentMax(lift), imperial: imperial))
                    }
                    line("5K", Fmt.clock(store.profile?.fiveKSeconds ?? 0))
                } header: {
                    Text("Where you are")
                } footer: {
                    Text("Working maxes and the 5K time the plan is using right now.")
                }

                Section {
                    if store.benchmarks.isEmpty {
                        Text("Log a 5K or a heavy set with the plus button. Results can update your paces and loads, and the plan asks for a test at the end of every block.")
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    ForEach(store.benchmarks) { b in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(b.test).font(.subheadline.weight(.semibold))
                                Text(b.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if let w = b.weight {
                                VStack(alignment: .trailing) {
                                    Text("\(Fmt.load(w, imperial: imperial)) x \(b.reps ?? 1)").font(.body.monospacedDigit().weight(.semibold))
                                    if let m = b.estimatedMax, (b.reps ?? 1) > 1 {
                                        Text("est. max " + Fmt.load(m, imperial: imperial)).font(.caption).foregroundStyle(Theme.muted)
                                    }
                                }
                            } else {
                                Text(Fmt.clock(b.seconds)).font(.body.monospacedDigit().weight(.semibold))
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { store.deleteBenchmark(b) }
                        }
                    }
                } header: {
                    Text("Benchmarks")
                }

                Section("Weeks") {
                    ForEach(store.weeks) { week in
                        HStack {
                            Text("W\(week.number)").font(.caption.monospacedDigit()).frame(width: 34, alignment: .leading)
                            ProgressView(value: Double(store.done(in: week)), total: Double(max(week.sessions, 1)))
                                .tint(store.done(in: week) >= week.sessions ? Color.green : Theme.accent)
                            Text("\(store.done(in: week))/\(week.sessions)").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Progress")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showAdd) { AddBenchmark().presentationDetents([.medium, .large]) }
        }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).font(.body.monospacedDigit().weight(.semibold))
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.bold)).foregroundStyle(Theme.accent)
            Text(label).font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

struct AddBenchmark: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var test = StatsView.tests[0]
    @State private var date = Date()
    @State private var minutes = 25
    @State private var seconds = 0
    @State private var weight = 135.0
    @State private var reps = 3
    @State private var apply = true

    private var imperial: Bool { store.profile?.imperial ?? true }
    private var lift: Lift? { Lift.allCases.first { $0.title == test } }
    private var kg: Double { imperial ? weight / Fmt.lbPerKg : weight }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Test", selection: $test) {
                    ForEach(StatsView.tests, id: \.self) { Text($0).tag($0) }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
                if lift != nil {
                    Stepper("Weight: \(Fmt.load(kg, imperial: imperial))", value: $weight, in: 10...1000, step: imperial ? 5 : 2.5)
                    Stepper("Reps: \(reps)", value: $reps, in: 1...10)
                    Toggle("Use for my loads", isOn: $apply)
                } else {
                    Stepper("Minutes: \(minutes)", value: $minutes, in: 0...400)
                    Stepper("Seconds: \(seconds)", value: $seconds, in: 0...59)
                    if test == Benchmark.fiveK { Toggle("Use for my paces", isOn: $apply) }
                }
            }
            .onChange(of: test) { _, _ in
                if let lift, let p = store.profile {
                    let k = imperial ? Fmt.lbPerKg : 1
                    let step = imperial ? 5.0 : 2.5
                    weight = (p.max(lift) * 0.85 * k / step).rounded() * step
                }
            }
            .navigationTitle("Add result")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if lift != nil {
                            store.addBenchmark(Benchmark(test: test, date: date, seconds: 0, weight: kg, reps: reps), apply: apply)
                        } else {
                            store.addBenchmark(Benchmark(test: test, date: date, seconds: minutes * 60 + seconds), apply: apply)
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}
