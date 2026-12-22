import SwiftUI

/// Timer tab: the saved routines and recent sessions.
struct TimerView: View {
    @StateObject private var store = TimerStore()
    @StateObject private var engine = TimerEngine()
    @Environment(\.scenePhase) private var scenePhase
    @State private var running: Routine?
    @State private var editing: Routine?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Timer").font(.title2.weight(.bold)).foregroundStyle(Theme.ink)
                            Text("A ringside bell on every split").font(.subheadline).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button {
                            editing = Routine(name: "New timer", work: 30, rest: 15, rounds: 10)
                        } label: {
                            CircleIcon(symbol: "plus")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("New routine")
                    }
                    .padding(.top, 4)

                    SectionTitle("Routines")
                    if store.routines.isEmpty {
                        Card {
                            Text("No routines yet").font(.headline)
                            Text("Tap + to build one.").font(.subheadline).foregroundStyle(Theme.muted)
                        }
                    }
                    ForEach(store.routines) { routine in
                        Card { row(routine) }
                    }

                    if !store.sessions.isEmpty {
                        SectionTitle("Recent")
                        Card {
                            VStack(spacing: 0) {
                                ForEach(Array(store.sessions.prefix(5).enumerated()), id: \.element.id) { i, session in
                                    if i > 0 { Divider().overlay(Theme.line) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(session.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                            Text(session.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                                .font(.caption).foregroundStyle(Theme.muted)
                                        }
                                        Spacer()
                                        Text("\(session.rounds) \(session.rounds == 1 ? "round" : "rounds") · \(Fmt.clock(session.seconds))")
                                            .font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(Theme.muted)
                                    }
                                    .padding(.vertical, 10)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .top) { StatusBarStrip() }
        }
        .fullScreenCover(item: $running) { _ in TimerRunView(engine: engine) }
        .sheet(item: $editing) { routine in
            RoutineEditor(routine: routine, isNew: !store.contains(routine), engine: engine,
                          onSave: { store.upsert($0) }, onDelete: { store.delete($0) })
        }
        .onAppear { engine.onSession = { store.log($0) } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { engine.resync() }
        }
    }

    private func row(_ routine: Routine) -> some View {
        HStack(spacing: 12) {
            Button {
                engine.load(routine)
                running = routine
            } label: {
                HStack(spacing: 12) {
                    IconTile(symbol: routine.rest > 0 ? "flame.fill" : "timer")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(routine.name).font(.headline).foregroundStyle(Theme.ink)
                        Text(routine.summary).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(Fmt.clock(routine.total))
                        .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("routine-\(routine.name)")

            Button { editing = routine } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 36, height: 36)
                    .background(Theme.bg, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(routine.name)")
        }
    }
}

/// Full-screen clock. The colour follows the split: blue for work, green for rest, orange to get ready.
struct TimerRunView: View {
    @ObservedObject var engine: TimerEngine
    @Environment(\.dismiss) private var dismiss
    @State private var locked = false

    private var colors: [Color] {
        if engine.status == .finished {
            return [Color(red: 0.05, green: 0.25, blue: 0.62), Color(red: 0.10, green: 0.35, blue: 0.78)]
        }
        switch engine.phase.kind {
        case .work: return [Theme.accent, Color(red: 0.30, green: 0.62, blue: 1.0)]
        case .rest: return [Color(red: 0.10, green: 0.62, blue: 0.41), Color(red: 0.20, green: 0.76, blue: 0.54)]
        case .prepare: return [Color(red: 0.93, green: 0.49, blue: 0.10), Color(red: 0.99, green: 0.66, blue: 0.27)]
        }
    }

    private static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private var heading: String {
        engine.status == .finished ? "Done" : engine.phase.title
    }

    private var detail: String {
        if engine.status == .finished { return "\(engine.routine.rounds) rounds complete" }
        if engine.phase.kind == .prepare { return "Two bells start round 1" }
        return "Round \(engine.phase.round) of \(engine.routine.rounds)"
    }

    private var upNext: String {
        if engine.status == .finished { return " " }
        guard let next = engine.nextPhase else { return "Last split" }
        return "Next: \(next.title) \(Fmt.clock(next.seconds))"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    engine.close()
                    dismiss()
                } label: { glyph("xmark") }
                    .accessibilityLabel("Close timer")
                Spacer()
                Text(engine.routine.name.uppercased()).font(.headline.weight(.bold))
                Spacer()
                glyph("xmark").hidden()
            }
            .disabled(locked)

            Spacer(minLength: 12)

            Text(Self.clock(engine.status == .finished ? 0 : Int(engine.phaseRemaining.rounded(.up))))
                .font(.system(size: 132, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .accessibilityIdentifier("timerClock")

            ProgressView(value: min(max(1 - engine.phaseRemaining / Double(max(engine.phase.seconds, 1)), 0), 1))
                .tint(.white)
                .background(Color.white.opacity(0.25), in: Capsule())
                .padding(.top, 4)

            HStack {
                Button { engine.skip(-1) } label: { glyph("chevron.left") }
                    .accessibilityLabel("Previous split")
                Spacer()
                VStack(spacing: 2) {
                    Text(heading).font(.system(size: 34, weight: .heavy, design: .rounded))
                    Text(detail).font(.subheadline.weight(.medium)).opacity(0.9)
                }
                Spacer()
                Button { engine.skip(1) } label: { glyph("chevron.right") }
                    .accessibilityLabel("Next split")
            }
            .disabled(locked)
            .padding(.top, 22)

            HStack(alignment: .top) {
                total(Self.clock(Int(engine.elapsed)), "Elapsed", .leading)
                Spacer()
                total(Self.clock(Int((engine.total - engine.elapsed).rounded(.up))), "Remaining", .trailing)
            }
            .padding(.top, 26)

            Spacer(minLength: 12)

            Text(upNext).font(.footnote.weight(.semibold)).opacity(0.9)

            HStack {
                Button { locked.toggle() } label: { ring(locked ? "lock.fill" : "lock.open") }
                    .accessibilityLabel(locked ? "Unlock controls" : "Lock controls")
                Spacer()
                Button { engine.toggle() } label: {
                    Text(mainLabel)
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .foregroundStyle(colors[0])
                        .frame(width: 170, height: 170)
                        .background(Color.white, in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 10).padding(-12))
                }
                .disabled(locked)
                .accessibilityLabel(engine.status == .running ? "Pause timer" : "Start timer")
                Spacer()
                Button { engine.reset() } label: { ring("arrow.counterclockwise") }
                    .disabled(locked)
                    .accessibilityLabel("Reset timer")
            }
            .padding(.vertical, 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.white)
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .animation(.easeInOut(duration: 0.25), value: engine.phaseIndex)
        .animation(.easeInOut(duration: 0.25), value: engine.status)
        .statusBarHidden()
        .interactiveDismissDisabled()
    }

    private var mainLabel: String {
        switch engine.status {
        case .idle: return "START"
        case .running: return "PAUSE"
        case .paused: return "RESUME"
        case .finished: return "AGAIN"
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .bold))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func ring(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .semibold))
            .frame(width: 54, height: 54)
            .background(Color.white.opacity(0.18), in: Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 1.5))
    }

    private func total(_ value: String, _ label: String, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(value).font(.system(size: 30, weight: .heavy, design: .rounded).monospacedDigit())
            Text(label).font(.subheadline).opacity(0.9)
        }
    }
}

struct RoutineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var routine: Routine
    let isNew: Bool
    let engine: TimerEngine
    let onSave: (Routine) -> Void
    let onDelete: (Routine) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $routine.name)
                }
                Section {
                    Stepper("Work: \(Fmt.clock(routine.work))", value: $routine.work, in: 5...3600, step: 5)
                    Stepper("Rest: \(routine.rest == 0 ? "none" : Fmt.clock(routine.rest))", value: $routine.rest, in: 0...1800, step: 5)
                    Stepper("Rounds: \(routine.rounds)", value: $routine.rounds, in: 1...200)
                    Stepper("Get ready: \(routine.prepare == 0 ? "none" : Fmt.clock(routine.prepare))", value: $routine.prepare, in: 0...60, step: 5)
                } header: {
                    Text("Splits")
                } footer: {
                    Text("Total \(Fmt.clock(routine.total)). For an EMOM set work to 1:00 and rest to none.")
                }
                Section {
                    Toggle("3-2-1 countdown ticks", isOn: $routine.ticks)
                    Button { engine.ringPreview() } label: { Label("Ring the bell", systemImage: "bell.fill") }
                } header: {
                    Text("Bell")
                } footer: {
                    Text("Two loud bells mean go. One loud bell means stop: the start of a rest, or the end of the session. The bell rings with the silent switch on and with the phone locked.")
                }
                if !isNew {
                    Section {
                        Button("Delete routine", role: .destructive) { onDelete(routine); dismiss() }
                    }
                }
            }
            .navigationTitle(isNew ? "New routine" : "Edit routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if routine.name.trimmingCharacters(in: .whitespaces).isEmpty { routine.name = "Timer" }
                        onSave(routine)
                        dismiss()
                    }
                }
            }
        }
    }
}
