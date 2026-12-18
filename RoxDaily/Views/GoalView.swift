import SwiftUI

/// The numbers the plan runs on: goal, run paces, race predictions and bar weights.
struct GoalView: View {
    @EnvironmentObject var store: Store

    private var profile: Profile { store.profile ?? Store.defaultProfile() }
    private var pace: Paces { Paces(fiveKSeconds: profile.fiveKSeconds) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if profile.goal == .open {
                        row("Goal", "Run far, lift heavy", "target")
                        if let test = nextTest {
                            row("Next test", test.title + " · " + test.date.formatted(.dateTime.month(.abbreviated).day()), "stopwatch")
                        }
                    } else {
                        row("Goal", profile.goal.title, "flag.checkered")
                        row("Race day", profile.raceDate.formatted(date: .abbreviated, time: .omitted) + " · \(max(store.daysToRace, 0)) days", "calendar")
                        row("Predicted finish", Fmt.clock(pace.predict(km: profile.goal.km)), "timer")
                        row("Goal pace", pace.goalText(profile.goal), "speedometer")
                    }
                } header: {
                    Text("Your goal")
                } footer: {
                    Text(profile.goal == .open
                         ? "No race needed. Training runs in four-week blocks and each one ends with a test. Add a race any time in Settings."
                         : "The plan counts back from race day. The prediction comes from your 5K time and assumes you complete the long runs.")
                }

                Section {
row("Easy", range(profile.imperial ? Fmt.mile : 1) + (profile.imperial ? " /mi" : " /km"), "figure.walk",
                        detail: range(profile.imperial ? 1 : Fmt.mile) + (profile.imperial ? " /km" : " /mi"))
                    paceRow("Threshold", pace.threshold, "speedometer")
                    paceRow("Intervals", pace.interval, "bolt.fill")
                    paceRow("Speed", pace.speed, "hare.fill")
                } header: {
                    Text("Run paces")
                } footer: {
                    Text("From your 5K of \(Fmt.clock(profile.fiveKSeconds)). Log a new 5K in Progress and these update.")
                }

                Section {
                    row("10K", Fmt.clock(pace.predict(km: 10)), "figure.run")
                    row("Half marathon", Fmt.clock(pace.predict(km: 21.0975)), "figure.run")
                    row("Marathon", Fmt.clock(pace.predict(km: 42.195)), "figure.run")
                } header: {
                    Text("What your 5K predicts")
                } footer: {
                    Text("Riegel's formula. It assumes you have trained for the distance, so the marathon figure is optimistic until your long runs are long.")
                }

                Section {
                    ForEach(Lift.allCases) { lift in
                        let max = store.currentMax(lift)
                        HStack {
                            Image(systemName: "dumbbell.fill").frame(width: 26).foregroundStyle(Theme.muted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lift.title)
                                Text("Working max " + Fmt.load(max, imperial: profile.imperial)).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if let s = store.currentWeek?.scheme {
                                Text("\(s.sets) x \(s.reps) @ \(Fmt.load(max * s.pct, imperial: profile.imperial))")
                                    .font(.body.monospacedDigit().weight(.semibold))
                            }
                        }
                    }
                } header: {
                    Text("Lifts this week")
                } footer: {
                    Text("Loads are a share of your estimated one-rep max. They rise a little after each four-week block and move with the Easy, Right or Hard rating you give after a lift session.")
                }

                Section("How the plan is built") {
                    ForEach(PlanRule.all) { rule in
                        DisclosureGroup(rule.title) {
                            Text(rule.body).font(.subheadline).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Goal")
        }
    }

    /// The next benchmark session on or after today.
    private var nextTest: Workout? {
        let today = Cal.key(Date())
        return store.weeks.flatMap { $0.days }.first {
            $0.id >= today && ($0.kind == .test || $0.title.hasSuffix("Check"))
        }
    }

    private func range(_ k: Double) -> String { "\(Fmt.pace(pace.easyFast * k))-\(Fmt.pace(pace.easySlow * k))" }

    private func paceRow(_ name: String, _ secPerKm: Double, _ icon: String) -> some View {
let km = Fmt.pace(secPerKm) + " /km", mi = Fmt.pace(secPerKm * Fmt.mile) + " /mi"
        return row(name, profile.imperial ? mi : km, icon, detail: profile.imperial ? km : mi)
    }

    private func row(_ name: String, _ value: String, _ icon: String, detail: String? = nil) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 26).foregroundStyle(Theme.muted)
            Text(name)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.body.monospacedDigit().weight(.semibold)).multilineTextAlignment(.trailing)
                if let detail { Text(detail).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted) }
            }
        }
    }
}
