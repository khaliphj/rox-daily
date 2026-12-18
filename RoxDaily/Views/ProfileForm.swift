import SwiftUI

/// Shared editor used by onboarding and settings.
struct ProfileForm: View {
    @Binding var profile: Profile

    private var minutes: Binding<Int> {
        Binding(get: { profile.fiveKSeconds / 60 }, set: { profile.fiveKSeconds = $0 * 60 + profile.fiveKSeconds % 60 })
    }
    private var seconds: Binding<Int> {
        Binding(get: { profile.fiveKSeconds % 60 }, set: { profile.fiveKSeconds = (profile.fiveKSeconds / 60) * 60 + $0 })
    }

    /// One-rep max for a lift, edited in the athlete's own units.
    private func max(_ lift: Lift) -> Binding<Double> {
        let k = profile.imperial ? Fmt.lbPerKg : 1
        return Binding(get: { profile.max(lift) * k }, set: { profile.maxes[lift.rawValue] = $0 / k })
    }

    var body: some View {
        Section {
            Picker("Goal", selection: $profile.goal) {
                ForEach(Goal.allCases) { Text($0.title).tag($0) }
            }
            if profile.goal != .open {
                DatePicker("Race day", selection: $profile.raceDate, in: Cal.day(Date())...Cal.add(730, to: Date()), displayedComponents: .date)
            }
        } header: {
            Text("Your goal")
        } footer: {
            Text(profile.goal == .open
                 ? "Open-ended training in four-week blocks. Each block ends with a 5K time trial or a lift check."
                 : "The plan counts back from race day and keeps you lifting all the way in.")
        }

        Section {
            Picker("Level", selection: $profile.level) {
                ForEach(Level.allCases) { Text($0.title).tag($0) }
            }
            Stepper("Training days per week: \(profile.daysPerWeek)", value: $profile.daysPerWeek, in: 3...6)
            Picker("Focus", selection: $profile.bias) {
                ForEach(Bias.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Training")
        } footer: {
            Text(profile.level.blurb + ". This week shape: " + mix + ".")
        }

        Section {
            HStack {
                Text("Current 5K time")
                Spacer()
                Picker("Minutes", selection: minutes) {
                    ForEach(14..<60, id: \.self) { Text("\($0) min").tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                Picker("Seconds", selection: seconds) {
                    ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text(String(format: "%02d s", $0)).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        } header: {
            Text("Running")
        } footer: {
            Text("Every pace in the plan comes from this. A recent race or a hard solo effort is best; a rough guess is fine and you can update it any time.")
        }

        Section {
            Picker("Units", selection: $profile.imperial) {
                Text("lb and miles").tag(true)
                Text("kg and km").tag(false)
            }
            ForEach(Lift.allCases) { lift in
                Stepper(value: max(lift), in: (profile.imperial ? 45 : 20)...(profile.imperial ? 900 : 400), step: profile.imperial ? 5 : 2.5) {
                    HStack {
                        Text(lift.title)
                        Spacer()
                        Text(Fmt.load(profile.max(lift), imperial: profile.imperial)).foregroundStyle(Theme.accent).fontWeight(.semibold)
                    }
                }
                .accessibilityLabel(lift.title)
            }
        } header: {
            Text("Lifting: your best single rep")
        } footer: {
            Text("An honest estimate of the most you could lift once. Not sure? Take a weight you can lift five times and add about 15%. Every bar weight in the plan comes from these.")
        }

        Section {
            TextField("Home city", text: $profile.city)
        } header: {
            Text("News")
        } footer: {
            Text("Used to find races, gyms and running news near you.")
        }
    }

    /// Lifts and runs in the chosen week layout, e.g. "3 lifts and 2 runs".
    private var mix: String {
        let slots = PlanGenerator.template(days: profile.daysPerWeek, bias: profile.bias).compactMap { $0 }
        let runs = slots.filter { $0 == .quality || $0 == .easy || $0 == .long }.count
        let lifts = slots.count - runs
        return "\(lifts) lift\(lifts == 1 ? "" : "s") and \(runs) run\(runs == 1 ? "" : "s")"
    }
}

struct OnboardingView: View {
    @EnvironmentObject var store: Store
    @State private var draft = Store.defaultProfile()
    @State private var started = false

    var body: some View {
        if started {
            NavigationStack {
                Form {
                    ProfileForm(profile: $draft)
                    Section {
                        Button("Build my plan") {
                            var p = draft
                            p.planStart = Cal.day(Date())
                            store.setProfile(p)
                        }
                        .buttonStyle(PillButtonStyle())
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Theme.bg)
                .navigationTitle("Set up your plan")
            }
        } else {
            splash
        }
    }

    private var splash: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "bolt.fill")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 88, height: 88)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            Text("Rox Daily").font(.system(size: 40, weight: .bold)).padding(.top, 8)
            Text("One session a day.\nRun far, lift heavy.")
                .font(.body).multilineTextAlignment(.center).opacity(0.9)
            Spacer()
            Button("Get started") { withAnimation { started = true } }
                .buttonStyle(PillButtonStyle(fill: .white, text: Theme.accent))
        }
        .foregroundStyle(Color.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [Theme.accent, Color(red: 0.30, green: 0.62, blue: 1.0)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Store.defaultProfile()

    var body: some View {
        NavigationStack {
            Form {
                ProfileForm(profile: $draft)
                Section {
                    Toggle("Daily reminder", isOn: $store.reminderOn)
                    if store.reminderOn {
                        Picker("Time", selection: $store.reminderHour) {
                            ForEach(4..<23, id: \.self) { Text(String(format: "%d:00", $0)).tag($0) }
                        }
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text(store.reminderStatus)
                }
                Section {
                    Button("Restart plan from today", role: .destructive) {
                        draft.planStart = Cal.day(Date())
                        store.setProfile(draft)
                        dismiss()
                    }
                } footer: {
                    Text("Starts the blocks again from today. Your completed sessions are kept.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.setProfile(draft); dismiss() }
                }
            }
            .onAppear { if let p = store.profile { draft = p } }
            .task { await store.refreshReminderStatus() }
        }
    }
}
