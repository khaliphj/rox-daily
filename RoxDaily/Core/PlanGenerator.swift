import Foundation

/// A logged "easy" or "hard" rating that nudges one lift's working max from the following week.
struct Tweak: Equatable {
    let day: String
    let lift: Lift
    let pct: Double
}

/// Builds the whole plan from a profile. Deterministic: the same profile and ratings
/// always yield the same plan, so only completion logs need to be stored.
enum PlanGenerator {

    enum Slot { case lowerA, lowerB, upper, upperA, upperB, fullA, fullB, full, quality, easy, long }

    /// Monday-first weekly layout. Every layout keeps heavy legs at least two days before
    /// the long run and never puts the hard run on the day after squats or deadlifts.
    static func template(days: Int, bias: Bias) -> [Slot?] {
        switch (min(max(days, 3), 6), bias) {
        case (3, .endurance): return [.full, nil, .quality, nil, nil, .long, nil]
        case (3, _): return [.fullA, nil, .fullB, nil, nil, .long, nil]
        case (4, .strength): return [.lowerA, .upper, nil, .lowerB, nil, .long, nil]
        case (4, .endurance): return [.quality, .full, nil, .easy, nil, .long, nil]
        case (4, _): return [.quality, .fullA, nil, .fullB, nil, .long, nil]
        case (5, .strength): return [.lowerA, .upperA, nil, .lowerB, .upperB, .long, nil]
        case (5, .endurance): return [.quality, .fullA, .easy, .fullB, nil, .long, nil]
        case (5, _): return [.lowerA, .upper, .quality, .lowerB, nil, .long, nil]
        case (_, .strength): return [.lowerA, .upperA, .quality, .lowerB, .upperB, .long, nil]
        case (_, .endurance): return [.quality, .fullA, .easy, .fullB, .easy, .long, nil]
        default: return [.lowerA, .upper, .quality, .lowerB, .easy, .long, nil]
        }
    }

    /// Phases counted back from a race.
    static func phases(totalWeeks n: Int) -> [Phase] {
        guard n > 1 else { return [.raceWeek] }
        guard n > 3 else { return Array(repeating: Phase.specific, count: n - 1) + [.raceWeek] }
        let r = n - 2
        let specific = min(6, max(1, Int((Double(r) * 0.35).rounded())))
        let build = min(6, max(1, Int((Double(r) * 0.35).rounded())))
        let base = max(0, r - specific - build)
        return Array(repeating: .base, count: base)
            + Array(repeating: .build, count: build)
            + Array(repeating: .specific, count: r - base - build)
            + [.taper, .raceWeek]
    }

    /// Main-lift sets, reps and share of max for a week.
    static func scheme(weekInBlock: Int, phase: Phase, deload: Bool, level: Level) -> LiftScheme {
        if phase == .taper || phase == .raceWeek { return LiftScheme(sets: 2, reps: 3, pct: 0.8) }
        if deload { return LiftScheme(sets: 3, reps: 3, pct: 0.75) }
        // Before a race the sets come down and the load stays.
        let trim = phase == .specific || level == .beginner ? 1 : 0
        switch weekInBlock {
        case 0: return LiftScheme(sets: 4 - trim, reps: 6, pct: 0.725)
        case 1: return LiftScheme(sets: 4 - trim, reps: 5, pct: 0.775)
        default: return LiftScheme(sets: 5 - trim - (phase == .specific ? 1 : 0), reps: 3, pct: 0.825)
        }
    }

    static func weeks(for p: Profile, tweaks: [Tweak] = [], now: Date = Date()) -> [PlanWeek] {
        let start = Cal.monday(p.planStart)
        let open = p.goal == .open
        let raceDay = Cal.day(p.raceDate)
        let n: Int
        let phaseList: [Phase]
        if open {
            // Rolling four-week blocks: always at least twelve weeks ahead of today.
            let elapsed = max(0, Cal.days(from: start, to: now) / 7)
            n = max(16, ((elapsed + 12) / 4 + 1) * 4)
            phaseList = Array(repeating: Phase.base, count: 4) + Array(repeating: Phase.build, count: n - 4)
        } else {
            n = max(1, Cal.days(from: start, to: Cal.monday(raceDay)) / 7 + 1)
            phaseList = phases(totalWeeks: n)
        }
        let slots = template(days: p.daysPerWeek, bias: p.bias)
        // Loads stop climbing once the race-specific weeks begin.
        let lastClimb = open ? n : (phaseList.firstIndex { $0 == .specific || $0 == .taper || $0 == .raceWeek } ?? n)
        var result: [PlanWeek] = []
        var phaseCounter: [Phase: Int] = [:]
        var loadWeeks = 0

        for i in 0..<n {
            let phase = phaseList[i]
            let inPhase = phaseCounter[phase, default: 0]
            phaseCounter[phase] = inPhase + 1
            let weeksToRace = open ? 99 : n - 1 - i
            let loading = phase == .base || phase == .build || phase == .specific
            let deload = loading && i % 4 == 3 && weeksToRace > 2
            let weekStart = Cal.add(i * 7, to: start)
            let weekKey = Cal.key(weekStart)

            var maxes: [Lift: Double] = [:]
            for lift in Lift.allCases {
                let since = p.maxDates[lift.rawValue] ?? ""
                let baseWeek = since.isEmpty ? 0 : max(0, Cal.days(from: start, to: Cal.date(since) ?? start) / 7)
                let blocks = max(0, min(i, lastClimb) / 4 - min(baseWeek, lastClimb) / 4)
                var factor = 1.0
                for t in tweaks where t.lift == lift && t.day < weekKey && t.day > since { factor *= 1 + t.pct }
                maxes[lift] = (p.max(lift) + Double(blocks) * lift.blockStep) * min(1.3, max(0.75, factor))
            }
            let scheme = scheme(weekInBlock: i % 4, phase: phase, deload: deload, level: p.level)
            let test: Builder.Test? = open && deload ? ((i / 4) % 2 == 0 ? .run : .lift) : nil
            let b = Builder(p: p, phase: phase, week: i, inPhase: inPhase, weeksToRace: weeksToRace, deload: deload,
                            loadWeeks: loadWeeks, maxes: maxes, scheme: scheme, test: test)
            if loading && !deload { loadWeeks += 1 }

            var days: [Workout] = []
            for d in 0..<7 {
                let date = Cal.add(d, to: weekStart)
                let toRace = open ? 99 : Cal.days(from: date, to: raceDay)
                let draft: Draft
                if toRace < 0 {
                    draft = toRace == -1 ? b.postRace() : b.rest("Recover. Easy walking and good food. Set your next goal in Settings when you are ready.")
                } else if toRace <= 6 && phase == .raceWeek {
                    draft = b.raceWeekDay(toRace)
                } else if let slot = slots[d] {
                    switch slot {
                    case .lowerA: draft = b.lower(.squat)
                    case .lowerB: draft = b.lower(.deadlift)
                    case .upper: draft = b.upper(i % 2 == 0 ? .bench : .press)
                    case .upperA: draft = b.upper(.bench)
                    case .upperB: draft = b.upper(.press)
                    case .fullA: draft = b.full(.squat, .bench)
                    case .fullB: draft = b.full(.deadlift, .press)
                    case .full: draft = i % 2 == 0 ? b.full(.squat, .bench) : b.full(.deadlift, .press)
                    case .quality: draft = b.quality()
                    case .easy: draft = b.easyRun()
                    case .long: draft = b.long()
                    }
                } else {
                    draft = b.rest(nil)
                }
                days.append(Workout(
                    id: Cal.key(date), date: date, weekNumber: i + 1, phase: phase, isDeload: deload,
                    kind: draft.kind, title: draft.title, summary: draft.summary, minutes: draft.minutes,
                    rpe: draft.rpe, blocks: draft.blocks, coachNote: draft.note, lifts: draft.lifts, km: draft.km
                ))
            }
            result.append(PlanWeek(number: i + 1, phase: phase, isDeload: deload, start: weekStart, days: days, maxes: maxes, scheme: scheme))
        }
        return result
    }
}

struct Draft {
    let kind: SessionKind
    let title: String
    let summary: String
    let minutes: Int
    let rpe: Int
    let blocks: [WorkoutBlock]
    let note: String?
    var lifts: [Lift] = []
    var km: Double = 0
}

// MARK: - Session builder

struct Builder {
    enum Test { case run, lift }

    let p: Profile
    let phase: Phase
    let week: Int
    let inPhase: Int
    let weeksToRace: Int
    let deload: Bool
    /// Full training weeks completed before this one; drives the long-run build.
    let loadWeeks: Int
    let maxes: [Lift: Double]
    let scheme: LiftScheme
    /// Open-ended plans end each block with a 5K time trial or a lift check.
    let test: Test?

    var pace: Paces { Paces(fiveKSeconds: p.fiveKSeconds) }
    private var scale: Double { p.level.volume * (deload ? 0.7 : 1) }
    /// 0 at the start of the plan, 1 after about three months.
    private var ramp: Double { min(1, Double(loadWeeks) / 12) }

    /// Scaled count (reps, rounds).
    func n(_ x: Double) -> Int { max(1, Int((x * scale).rounded())) }
    /// Scaled value rounded to a step (metres, minutes).
    func q(_ x: Double, _ step: Double = 5) -> Int { max(Int(step), Int((x * scale / step).rounded() * step)) }
    private func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * ramp }

    /// Bar weight for a share of a lift's working max.
    func w(_ lift: Lift, _ pct: Double) -> String { Fmt.load((maxes[lift] ?? p.max(lift)) * pct, imperial: p.imperial) }
    /// Kilometres covered in a number of minutes of mostly easy running.
    private func km(_ minutes: Int) -> Double { Double(minutes) * 60 / ((pace.easyFast + pace.easySlow) / 2) }

    // MARK: Shared blocks

    var runWarmup: WorkoutBlock {
        WorkoutBlock("Warm-up", format: "10-12 minutes, nothing hard", [
            "8 min easy jog at \(pace.easyText)",
            "Leg swings, walking lunges, ankle hops: 2 min",
            "4 x 20 s strides, walk back between"
        ])
    }
    private func gymWarmup(_ first: Lift) -> WorkoutBlock {
        WorkoutBlock("Warm-up", format: "10 minutes, build gradually", [
            "5 min easy on a bike, rower or a light jog",
            "World's greatest stretch x 5 per side, 10 air squats, 10 band pull-aparts",
            "Build-up sets of \(first.short): empty bar x 8, \(w(first, scheme.pct * 0.5)) x 5, \(w(first, scheme.pct * 0.75)) x 3"
        ])
    }
    var coolDown: WorkoutBlock {
        WorkoutBlock("Cool-down", format: "5-10 minutes", [
            "5 min easy walk or jog until breathing is normal",
            "Stretch calves, hip flexors, quads and lats, 45 s each"
        ])
    }
    private var core: WorkoutBlock {
        WorkoutBlock("Core", format: "\(deload ? 2 : 3) rounds, minimal rest", [
            "45 s front plank", "30 s side plank per side", "10 dead bugs per side"
        ])
    }
    private var deloadTag: String { deload ? " (deload)" : "" }
    private func note(_ s: String) -> String {
        deload ? s + " Deload week: same shape, about a third less work. Finish feeling you could do more." : s
    }

    // MARK: Rest

    func rest(_ note: String?) -> Draft {
        Draft(kind: .rest, title: "Rest Day", summary: "No training. Walk, eat well, sleep.", minutes: 0, rpe: 0,
              blocks: [WorkoutBlock("Optional", format: "Only if you feel like moving", [
                "20-30 min easy walk",
                "10 min mobility: hips, ankles, thoracic spine"
              ])],
              note: note ?? "Running and lifting in one week is a lot of total work. The rest days are where both of them turn into fitness, so keep them empty.")
    }

    // MARK: Lifting

    /// The main-lift line plus how to perform it.
    private func main(_ lift: Lift) -> [String] {
        if test == .lift {
            return [
                "1 x 3 \(lift.title.lowercased()) @ about \(w(lift, 0.875)), built up to over 4-5 sets",
                "This is a check, not a max: stop at a triple that moves well, and stop early if the bar slows",
                "Log the set in Progress and your loads update from it"
            ]
        }
        return [
            "\(scheme.sets) x \(scheme.reps) \(lift.title.lowercased()) @ \(w(lift, scheme.pct))",
            "Rest 2-3 min between sets. Every rep should move well, with about two left in the tank."
        ]
    }

    private var acc: Int { deload || phase == .taper ? 2 : 3 }

    private func lift(_ title: String, _ mainLifts: [Lift], _ items: [String], _ accessories: [String], minutes: Int, _ why: String) -> Draft {
        let first = mainLifts[0]
        let light = deload || phase == .taper
        let summary = test == .lift
            ? "Build to a strong set of 3 on " + mainLifts.map { $0.short }.joined(separator: " and ")
            : mainLifts.map { "\(scheme.sets) x \(scheme.reps) \($0.short) @ \(w($0, scheme.pct))" }.joined(separator: ", ")
        var blocks = [gymWarmup(first), WorkoutBlock(mainLifts.count > 1 ? "Main lifts" : "Main lift",
                                                     format: light ? "Fewer sets this week, the bar stays honest" : "Same weight for every set",
                                                     items)]
        blocks.append(WorkoutBlock("Accessories", format: "60-90 s rest. Leave two reps in reserve on everything.", accessories))
        if !light { blocks.append(core) }
        return Draft(kind: .strength, title: "Lift: " + title + (test == .lift ? " Check" : deloadTag), summary: summary,
                     minutes: light ? minutes - 15 : minutes, rpe: light ? 5 : 7, blocks: blocks,
                     note: note(why), lifts: mainLifts)
    }

    func lower(_ focus: Lift) -> Draft {
        if focus == .squat {
            return lift("Squat Day", [.squat], main(.squat), [
                "\(acc) x 8 Romanian deadlift @ \(w(.deadlift, 0.5))",
                "\(acc) x 8 rear-foot-elevated split squat per side, dumbbells",
                "\(acc) x 12 standing calf raise"
            ], minutes: 60, "Heavy sets of three to six with reps in reserve build strength without the soreness that wrecks the next run. Leg work is deliberately lower than a lifting-only plan because your running already loads your legs.")
        }
        return lift("Deadlift Day", [.deadlift], main(.deadlift), [
            "\(acc) x 6 front squat @ \(w(.squat, 0.55))",
            "\(acc) x 10 walking lunges per side, dumbbells",
            "\(acc) x 10 hamstring curl or back extension"
        ], minutes: 60, "The week's second heavy leg day sits at least two days before the long run, so you start that run on recovered legs. Reset every rep from the floor, no bouncing.")
    }

    func upper(_ focus: Lift) -> Draft {
        if focus == .bench {
            return lift("Bench + Press", [.bench], main(.bench), [
                "\(acc) x 8 overhead press @ \(w(.press, 0.65))",
                "\(acc + 1) x \(n(6)) pull-ups or lat pull-downs",
                "\(acc) x 10 single-arm dumbbell row per side",
                "\(acc) x 12 face pulls or band pull-aparts"
            ], minutes: 55, "Running costs your upper body nothing, so this is where you can push. Upper days also make good neighbours for hard runs and long runs.")
        }
        return lift("Press + Bench", [.press], main(.press), [
            "\(acc) x 8 bench press @ \(w(.bench, 0.65))",
            "\(acc + 1) x \(n(6)) chin-ups or lat pull-downs",
            "\(acc) x 8 barbell row @ \(w(.bench, 0.6))",
            "\(acc) x 12 dumbbell curl, then triceps push-down"
        ], minutes: 55, "Overhead strength with the bench as back-up work. Running does not interfere with upper-body gains, so add weight here whenever the sets feel easy.")
    }

    func full(_ a: Lift, _ b: Lift) -> Draft {
        let squatDay = a == .squat
        return lift(squatDay ? "Full Body A" : "Full Body B", [a, b], main(a) + ["\(scheme.sets) x \(scheme.reps) \(b.title.lowercased()) @ \(w(b, scheme.pct))"],
                    squatDay ? [
                        "\(acc) x 8 barbell row @ \(w(.bench, 0.6))",
                        "\(acc) x 8 Romanian deadlift @ \(w(.deadlift, 0.5))"
                    ] : [
                        "\(acc + 1) x \(n(6)) pull-ups or lat pull-downs",
                        "\(acc) x 10 walking lunges per side, dumbbells"
                    ],
                    minutes: 65,
                    "Two heavy lifts and two accessories: on this many days a week, each lift session has to cover the whole body. One hard session per lift a week is enough to keep getting stronger while you run.")
    }

    // MARK: Easy and long runs

    func easyRun() -> Draft {
        let mins = phase == .taper ? 30 : q(lerp(30, 42), 5)
        let strides = week % 2 == 1
        var main = ["\(mins) min continuous at \(pace.easyText)", "Effort check: you can speak in full sentences the whole way"]
        if strides { main.append("Finish with 6 x 20 s relaxed strides, full walk-back recovery") }
        return Draft(kind: .easyRun, title: "Easy Zone 2 Run" + deloadTag,
                     summary: "\(mins) min conversational" + (strides ? " + strides" : ""),
                     minutes: mins + 10, rpe: 3,
                     blocks: [
                        WorkoutBlock("Main set", format: "Zone 2, about 60-70% of max heart rate", main),
                        WorkoutBlock("Cool-down", format: "5 minutes", ["Walk 3 min", "Calf and hip flexor stretch, 45 s each side"])
                     ],
                     note: note("Most of your running should feel this easy. It builds the aerobic base without stealing recovery from the bar, and it is the session people most often run too fast."),
                     km: km(mins))
    }

    /// Long-run minutes: grows about 8% per full training week from a level-based start to a goal-based cap.
    private var longMinutes: Int {
        let start: Double = p.level == .beginner ? 40 : (p.level == .intermediate ? 50 : 60)
        let caps: [Double]
        switch p.goal {
        case .open: caps = [75, 90, 100]
        case .tenK: caps = [70, 80, 90]
        case .half: caps = [100, 115, 130]
        case .marathon: caps = [150, 170, 180]
        }
        let cap = caps[p.level == .beginner ? 0 : (p.level == .intermediate ? 1 : 2)]
        let built = min(cap, start * pow(1.08, Double(loadWeeks)))
        let cut = deload ? 0.7 : (phase == .taper ? 0.6 : 1)
        return Int((built * cut / 5).rounded() * 5)
    }

    func long() -> Draft {
        if test == .run { return timeTrial() }
        let mins = longMinutes
        var main = ["\(mins) min at \(pace.easyText)"]
        var title = "Long Easy Run"
        var summary = "\(mins) min zone 2"
        if !deload && phase == .build && inPhase % 2 == 1 {
            main = ["\(mins - 15) min at \(pace.easyText)", "15 min steady to finish, building toward \(pace.thresholdText)"]
            title = "Long Run, Fast Finish"; summary = "\(mins) min, last 15 steady"
        } else if !deload && phase == .specific && inPhase % 2 == 0 {
            let fast = p.goal == .tenK ? 15 : (p.goal == .half ? 20 : 30)
            main = ["\(mins - fast) min at \(pace.easyText)", "\(fast) min to finish at \(p.goal.name) pace, \(pace.goalText(p.goal))"]
            title = "Long Run + Goal Pace"; summary = "\(mins) min, last \(fast) at \(p.goal.name) pace"
        } else if phase == .taper {
            main.append("4 x 20 s strides to finish")
            title = "Taper Long Run"; summary = "\(mins) min easy with strides"
        }
        if mins >= 70 { main.append("Carry water, and take carbs every 30-40 min past the first hour") }
        if loadWeeks == 0 { main.append("First week: if this is more than about 10% longer than your longest run of the last month, shorten it to that") }
        return Draft(kind: .longRun, title: title + deloadTag, summary: summary, minutes: mins + 10, rpe: 4,
                     blocks: [
                        WorkoutBlock("Main set", format: "Start slower than you think. Flat or rolling route.", main),
                        coolDown
                     ],
                     note: note("This is the \"run far\" half of the week. It grows by no more than about a tenth at a time, because a single run much longer than anything in the last month is what gets runners hurt. Your last heavy leg day was at least two days ago on purpose."),
                     km: km(mins))
    }

    private func timeTrial() -> Draft {
        Draft(kind: .test, title: "5K Time Trial", summary: "5 km as fast as you can pace it", minutes: 50, rpe: 9,
              blocks: [
                runWarmup,
                WorkoutBlock("Time trial", format: "Track, treadmill or a flat measured route", [
                    "5 km best effort. Start at \(pace.intervalText), your current 5K pace",
                    "Hold that to 3 km, then speed up only if you can",
                    "Log the time in Progress and every pace in the plan updates"
                ]),
                coolDown
              ],
              note: "Each block ends with a test so the plan keeps up with you: a 5K one block, the lifts the next. The lighter week before it means you arrive fresh.",
              km: 8)
    }

    // MARK: Quality running

    func quality() -> Draft {
        let v = deload ? 0 : inPhase
        switch phase {
        case .base:
            switch v % 4 {
            case 0:
                let reps = n(8)
                return run("400 m Repeats", "\(reps) x 400 m fast, 90 s jog", 8, [
                    "\(reps) x 400 m at \(pace.speedText), about \(pace.rep(400, at: pace.speed)) per rep",
                    "90 s easy jog or walk between reps",
                    "Run them evenly: the last rep should match the first"
                ], "Short, fast repeats build leg speed and running economy while the overall load is still low.")
            case 1:
                let reps = n(3)
                return run("Cruise Intervals", "\(reps) x 8 min at threshold", 7, [
                    "\(reps) x 8 min at \(pace.thresholdText)", "2 min easy jog between",
                    "Comfortably hard: you could say a short sentence, not hold a conversation"
                ], "Threshold pace is the fastest you can run while still clearing the fatigue you produce. Raising it lifts every distance from 5K to the marathon.", kind: .tempo)
            case 2:
                let reps = n(5)
                return run("800 m Repeats", "\(reps) x 800 m at 5K pace", 8, [
                    "\(reps) x 800 m at \(pace.intervalText), about \(pace.rep(800, at: pace.interval)) per rep",
                    "2 min easy jog between"
                ], "Longer repeats at 5K pace raise your aerobic ceiling and set up the 1 km work in the next block.")
            default:
                let mins = q(20, 5)
                return run("Steady Tempo", "\(mins) min continuous threshold", 7, [
                    "\(mins) min continuous at \(pace.thresholdText)",
                    "Lock into rhythm. If you are fading in the last 5 minutes you started too fast."
                ], "Continuous tempo teaches you to hold a hard, even effort without the mental break of a rest interval.", kind: .tempo)
            }
        case .build:
            switch v % 4 {
            case 0:
                let reps = n(5 + Double(min(inPhase / 4, 2)))
                return run("1 km Repeats", "\(reps) x 1 km at 5K pace, 90 s rest", 8, [
                    "\(reps) x 1 km at \(pace.intervalText)", "90 s walk or jog between",
                    "Every rep within 5 s of each other"
                ], "The classic 5K session. It is the week's one hard run, placed so that it never follows a heavy leg day.")
            case 1:
                let reps = n(3)
                return run("2 km Threshold Reps", "\(reps) x 2 km at threshold", 7, [
                    "\(reps) x 2 km at \(pace.thresholdText), about \(pace.rep(2000, at: pace.threshold)) per rep",
                    "2 min easy jog between"
                ], "Longer threshold reps extend how long you can sit just under the red line.", kind: .tempo)
            case 2:
                return run("Pyramid", "400-800-1000-800-400 m", 8, [
                    "Pyramid of 400 m, 800 m, 1000 m, 800 m, 400 m at \(pace.intervalText)",
                    "90 s easy jog after each",
                    p.level == .advanced ? "Advanced: repeat the 1000 m and 800 m once more" : "Keep every rep at the same pace"
                ], "Changing distance keeps you honest about pace control, the skill that makes race pace feel automatic.")
            default:
                let reps = n(8)
                return run("Hill Repeats", "\(reps) x 60 s uphill, jog down", 8, [
                    "\(reps) x 60 s hard up a steady hill, about 5K effort",
                    "Jog or walk back down as the recovery",
                    "No hill: treadmill at 5-6% and \(pace.thresholdText)"
                ], "Hills are strength work for runners: high force, low impact, and they carry over to the squat and deadlift patterns you are already training.")
            }
        case .specific:
            switch (p.goal, v % 3) {
            case (_, 1):
                let reps = n(3)
                return run("2 km Threshold Reps", "\(reps) x 2 km at threshold", 7, [
                    "\(reps) x 2 km at \(pace.thresholdText)", "90 s easy jog between"
                ], "Keeps your threshold topped up while the rest of the week turns race specific.", kind: .tempo)
            case (.marathon, 0):
                let reps = n(3)
                return run("Marathon-Pace Blocks", "\(reps) x 15 min at marathon pace", 6, [
                    "\(reps) x 15 min at \(pace.goalText(.marathon))", "3 min easy jog between",
                    "Practise taking a gel and a drink at this pace"
                ], "Marathon pace should feel almost too easy today. The goal is to memorise it, and to rehearse fuelling while you run it.", kind: .tempo, minutes: 70)
            case (.marathon, _):
                let mins = q(40, 5)
                return run("Marathon-Pace Steady", "\(mins) min continuous at marathon pace", 6, [
                    "\(mins) min continuous at \(pace.goalText(.marathon))", "Even effort, relaxed shoulders, quick feet"
                ], "A long unbroken stretch at goal pace, the closest rehearsal to race day that still leaves you fresh for the weekend.", kind: .tempo, minutes: 65)
            case (.half, 0):
                let reps = n(3)
                return run("Half-Marathon Reps", "\(reps) x 3 km at half-marathon pace", 7, [
                    "\(reps) x 3 km at \(pace.goalText(.half))", "2 min easy jog between"
                ], "Goal pace in chunks long enough to settle into. Finish knowing you could have done one more.", kind: .tempo, minutes: 65)
            case (.half, _):
                let mins = q(30, 5)
                return run("Half-Marathon Tempo", "\(mins) min continuous at half-marathon pace", 7, [
                    "\(mins) min continuous at \(pace.goalText(.half))", "The first 10 minutes should feel easy; hold back"
                ], "Race pace without a break. This is the session that tells you whether the goal is right.", kind: .tempo, minutes: 60)
            case (_, 0):
                let reps = n(6)
                return run("10K-Pace Kilometres", "\(reps) x 1 km at 10K pace, 60 s jog", 7, [
                    "\(reps) x 1 km at \(pace.goalText(.tenK))", "60 s easy jog between",
                    "Every rep within 3 s of each other"
                ], "Short recoveries at goal pace teach your body the rhythm of the race.")
            default:
                let reps = n(3)
                return run("10K-Pace 2 km Reps", "\(reps) x 2 km at 10K pace", 8, [
                    "\(reps) x 2 km at \(pace.goalText(.tenK))", "2 min easy jog between"
                ], "Longer reps at goal pace. If the last one is on target, so is the race.")
            }
        default:
            return run("Goal-Pace Sharpener", "4 x 1 km at \(p.goal.name) pace", 6, [
                "4 x 1 km at \(pace.goalText(p.goal))", "90 s walk between", "Stop there even if you feel great"
            ], "Enough to keep the pace familiar. Fitness is already banked; this week you are just keeping the engine warm.")
        }
    }

    private func run(_ title: String, _ summary: String, _ rpe: Int, _ main: [String], _ why: String,
                     kind: SessionKind = .intervals, minutes: Int = 50) -> Draft {
        let mins = deload ? minutes - 10 : minutes
        return Draft(kind: kind, title: title + deloadTag, summary: summary, minutes: mins, rpe: deload ? rpe - 1 : rpe,
                     blocks: [runWarmup, WorkoutBlock("Main set", format: "Track, treadmill or a flat measured loop", main), coolDown],
                     note: note(why), km: km(mins - 5) * 1.1)
    }

    // MARK: Race week

    func raceWeekDay(_ toRace: Int) -> Draft {
        switch toRace {
        case 0: return raceDay()
        case 1:
            return Draft(kind: .rest, title: "Day Before: Rest + Prep", summary: "No training. Pack, eat, sleep.", minutes: 0, rpe: 0,
                         blocks: [
                            WorkoutBlock("Checklist", format: nil, [
                                "Pack: race shoes you have trained in, kit, bib, gels, water",
                                "Check your start time and travel plan; arrive about an hour early",
                                "Carb-focused meals today, familiar food only, low fibre in the evening",
                                "Read your pace plan in the Goal tab once more",
                                "Optional: 15 min walk and 5 min light mobility"
                            ])
                         ],
                         note: "Nothing you do today adds fitness. Feet up, lights out early.")
        case 2:
            return Draft(kind: .recovery, title: "Shakeout", summary: "20 min easy with a few goal-pace pickups", minutes: 25, rpe: 3,
                         blocks: [WorkoutBlock("Main set", format: "Short and snappy", [
                            "15 min easy jog at \(pace.easyText)",
                            "3 x 60 s at \(p.goal.name) pace, \(pace.goalText(p.goal)), 90 s walk between",
                            "5 min mobility"
                         ])],
                         note: "A short shakeout keeps your legs feeling springy. Finish wanting more.", km: 3.5)
        case 4:
            return Draft(kind: .intervals, title: "Last Sharpener", summary: "3 x 1 km at \(p.goal.name) pace", minutes: 40, rpe: 6,
                         blocks: [
                            runWarmup,
                            WorkoutBlock("Main set", format: "Controlled, not hard", [
                                "3 x 1 km at \(pace.goalText(p.goal))", "2 min walk between"
                            ]),
                            coolDown
                         ],
                         note: "The last session with any bite, four days out so it is fully absorbed by the start line.", km: 6)
        case 5:
            return Draft(kind: .strength, title: "Lift: Last Touch", summary: "2 x 3 squat and bench, light and fast", minutes: 30, rpe: 4,
                         blocks: [
                            gymWarmup(.squat),
                            WorkoutBlock("Main lifts", format: "Fast, crisp reps. Nothing should feel heavy.", [
                                "2 x 3 back squat @ \(w(.squat, 0.7))",
                                "2 x 3 bench press @ \(w(.bench, 0.7))",
                                "2 x 5 pull-ups or lat pull-downs"
                            ])
                         ],
                         note: "A few fast reps keep strength switched on through race week without leaving anything in your legs.")
        case 6:
            return Draft(kind: .easyRun, title: "Easy Run + Strides", summary: "30 min easy, 4 strides", minutes: 35, rpe: 3,
                         blocks: [WorkoutBlock("Main set", format: "Zone 2", ["30 min at \(pace.easyText)", "4 x 20 s strides, full recovery"])],
                         note: "Keep the routine, drop the load. Sleep is this week's most important session.", km: km(30))
        default:
            return rest("Race week. Rest days are part of the plan: stay off your feet, hydrate and keep meals regular.")
        }
    }

    func raceDay() -> Draft {
        let goal = p.goal
        let target = Fmt.clock(pace.predict(km: goal.km))
        var runPlan = [
            "Target pace: \(pace.goalText(goal))",
            "First 2 km: 5-10 s per km slower than target. Everyone else will sprint. Let them go.",
            "Middle: settle on target pace and stay relaxed",
            "Final quarter: this is where even pacing passes people. Speed up only if you can hold it to the line."
        ]
        if goal != .tenK { runPlan.append("Fuel: carbs every 30-40 min from the first half hour, and drink at every aid station") }
        return Draft(kind: .race, title: "RACE DAY", summary: "\(goal.title), target about \(target)", minutes: pace.predict(km: goal.km) / 60 + 30, rpe: 10,
                     blocks: [
                        WorkoutBlock("Before", format: "Arrive about an hour before the start", [
                            "Full familiar meal 2-3 h before the start; banana or gel about 30 min out",
                            "Warm-up, starting 25 min out: 8 min easy jog, leg swings, 4 strides",
                            "Keep the gap between warm-up and start short"
                        ]),
                        WorkoutBlock("Pace plan", format: "Target finish about \(target)", runPlan),
                        WorkoutBlock("After", format: nil, ["Keep walking for 10 min", "Carbs and protein within the hour", "Log your time in Progress"])
                     ],
                     note: "You have done the work, in the gym and on the road. Start slower than feels right and race the second half.",
                     km: goal.km)
    }

    func postRace() -> Draft {
        Draft(kind: .recovery, title: "Recovery Day", summary: "Easy walk and mobility", minutes: 30, rpe: 1,
              blocks: [WorkoutBlock("Optional", format: nil, ["20-30 min easy walk", "10 min gentle mobility", "Write down what went well and what you would change"])],
              note: "Well raced. Take an easy week, then pick your next goal in Settings.")
    }
}
