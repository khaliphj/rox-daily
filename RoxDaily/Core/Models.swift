import Foundation

// MARK: - Athlete profile

enum Level: String, Codable, CaseIterable, Identifiable {
    case beginner, intermediate, advanced
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var blurb: String {
        switch self {
        case .beginner: return "New to lifting or running, or training under 4 hours a week"
        case .intermediate: return "Consistent training in both, chasing better numbers"
        case .advanced: return "Experienced in both, high volume, competitive goals"
        }
    }
    /// Multiplier applied to run volume (reps, minutes).
    var volume: Double {
        switch self {
        case .beginner: return 0.75
        case .intermediate: return 1.0
        case .advanced: return 1.2
        }
    }
}

/// What the plan builds toward. A race is optional.
enum Goal: String, Codable, CaseIterable, Identifiable {
    case open, tenK, half, marathon
    var id: String { rawValue }

    var title: String {
        switch self {
        case .open: return "No race, just train"
        case .tenK: return "10K"
        case .half: return "Half marathon"
        case .marathon: return "Marathon"
        }
    }
    /// Lower-case name for use inside a sentence.
    var name: String {
        switch self {
        case .open: return "training"
        case .tenK: return "10K"
        case .half: return "half marathon"
        case .marathon: return "marathon"
        }
    }
    var km: Double {
        switch self {
        case .open: return 5
        case .tenK: return 10
        case .half: return 21.0975
        case .marathon: return 42.195
        }
    }
}

/// Which side of the week gets the extra session.
enum Bias: String, Codable, CaseIterable, Identifiable {
    case balanced, strength, endurance
    var id: String { rawValue }
    var title: String {
        switch self {
        case .balanced: return "Balanced"
        case .strength: return "Lift more"
        case .endurance: return "Run more"
        }
    }
}

enum Lift: String, Codable, CaseIterable, Identifiable {
    case squat, bench, deadlift, press
    var id: String { rawValue }
    var title: String {
        switch self {
        case .squat: return "Back squat"
        case .bench: return "Bench press"
        case .deadlift: return "Deadlift"
        case .press: return "Overhead press"
        }
    }
    var short: String {
        switch self {
        case .squat: return "squat"
        case .bench: return "bench"
        case .deadlift: return "deadlift"
        case .press: return "press"
        }
    }
    var isLower: Bool { self == .squat || self == .deadlift }
    /// Added to the working max after each finished four-week block, in kg.
    var blockStep: Double { isLower ? 5 : 2.5 }
}

struct Profile: Codable, Equatable {
    var goal: Goal = .open
    /// Only used when the goal is a race.
    var raceDate: Date
    var planStart: Date
    var level: Level = .intermediate
    var daysPerWeek: Int = 5
    var bias: Bias = .balanced
    /// Current 5 km time in seconds. Drives every pace target.
    var fiveKSeconds: Int = 27 * 60
    /// Pounds and miles when true, kilograms and kilometres when false.
    var imperial = true
    /// Estimated one-rep maxes in kg, keyed by lift.
    var maxes: [String: Double] = [
        Lift.squat.rawValue: 185 / Fmt.lbPerKg, Lift.bench.rawValue: 135 / Fmt.lbPerKg,
        Lift.deadlift.rawValue: 225 / Fmt.lbPerKg, Lift.press.rawValue: 95 / Fmt.lbPerKg
    ]
    /// Day (yyyy-MM-dd) each max was last entered. Progression counts from here.
    var maxDates: [String: String] = [:]
    /// Home city, used to localise the news feeds.
    var city = "Atlanta"

    func max(_ lift: Lift) -> Double { maxes[lift.rawValue] ?? 60 }
}

// MARK: - Plan

enum Phase: String, Codable, CaseIterable {
    case base, build, specific, taper, raceWeek

    var title: String {
        switch self {
        case .base: return "Base"
        case .build: return "Build"
        case .specific: return "Peak"
        case .taper: return "Taper"
        case .raceWeek: return "Race Week"
        }
    }

    var focus: String {
        switch self {
        case .base:
            return "Build the aerobic base and groove the lifts. Most running is easy, and the bar gets a little heavier each week."
        case .build:
            return "One hard run a week, heavier sets on the bar, and a long run that keeps growing. Heavy legs stay clear of hard runs."
        case .specific:
            return "Running takes priority: goal-pace work and your longest runs. Lifting stays heavy but brief so strength holds."
        case .taper:
            return "Cut volume, keep some intensity. You are absorbing the work, not adding fitness."
        case .raceWeek:
            return "Stay loose, stay sharp, sleep. Nothing this week makes you fitter, it only makes you fresher."
        }
    }
}

enum SessionKind: String, Codable {
    case easyRun, longRun, intervals, tempo, strength, test, recovery, rest, race

    var title: String {
        switch self {
        case .easyRun: return "Easy Run"
        case .longRun: return "Long Run"
        case .intervals: return "Run Intervals"
        case .tempo: return "Threshold"
        case .strength: return "Lift"
        case .test: return "Benchmark"
        case .recovery: return "Recovery"
        case .rest: return "Rest Day"
        case .race: return "Race Day"
        }
    }

    /// SF Symbol name.
    var symbol: String {
        switch self {
        case .easyRun, .longRun: return "figure.run"
        case .intervals: return "bolt.fill"
        case .tempo: return "speedometer"
        case .strength: return "dumbbell.fill"
        case .test: return "stopwatch.fill"
        case .recovery: return "figure.cooldown"
        case .rest: return "bed.double.fill"
        case .race: return "trophy.fill"
        }
    }

    var isTraining: Bool { self != .rest }
    var isRun: Bool { [.easyRun, .longRun, .intervals, .tempo, .test, .race].contains(self) }
}

struct WorkoutBlock: Identifiable, Equatable {
    var id: String { title }
    let title: String
    /// One line explaining how to run the block (format, rest, effort).
    let format: String?
    let items: [String]

    init(_ title: String, format: String? = nil, _ items: [String]) {
        self.title = title
        self.format = format
        self.items = items
    }
}

struct Workout: Identifiable, Equatable {
    /// yyyy-MM-dd, also the persistence key for completion.
    let id: String
    let date: Date
    let weekNumber: Int
    let phase: Phase
    let isDeload: Bool
    let kind: SessionKind
    let title: String
    let summary: String
    let minutes: Int
    /// Rate of perceived exertion, 1-10. Zero for rest.
    let rpe: Int
    let blocks: [WorkoutBlock]
    let coachNote: String?
    /// Main barbell lifts in the session; the Easy / Right / Hard rating moves these.
    let lifts: [Lift]
    /// Rough running distance, for weekly totals.
    let km: Double
}

/// Sets, reps and share of the working max for the week's main lifts.
struct LiftScheme: Equatable {
    let sets: Int
    let reps: Int
    let pct: Double
}

struct PlanWeek: Identifiable, Equatable {
    var id: Int { number }
    let number: Int
    let phase: Phase
    let isDeload: Bool
    let start: Date
    let days: [Workout]
    /// Working max per lift this week, in kg.
    let maxes: [Lift: Double]
    let scheme: LiftScheme

    var sessions: Int { days.filter { $0.kind.isTraining }.count }
    var minutes: Int { days.reduce(0) { $0 + $1.minutes } }
    var liftCount: Int { days.filter { $0.kind == .strength }.count }
    var runCount: Int { days.filter { $0.kind.isRun }.count }
    var km: Double { days.reduce(0) { $0 + $1.km } }
    var longestRun: Workout? { days.filter { $0.kind.isRun }.max { $0.km < $1.km } }
}

// MARK: - Logging

struct LogEntry: Codable, Equatable {
    var completedAt: Date
    var feltRPE: Int?
    var notes: String = ""
    var checked: [String] = []
    var done: Bool = false
    /// How the main lifts felt: -1 hard, 0 right, 1 easy.
    var feel: Int?
    /// Raw values of the lifts the rating applies to.
    var lifts: [String]?
}

struct Benchmark: Codable, Identifiable, Equatable {
    var id = UUID()
    var test: String
    var date: Date
    var seconds: Int
    /// For lift results: bar weight in kg and reps completed.
    var weight: Double?
    var reps: Int?

    static let fiveK = "5K run"
    static let runs = [fiveK, "1 mile run", "10K run", "Half marathon", "Marathon"]

    /// Epley estimate of a one-rep max from a set.
    var estimatedMax: Double? {
        guard let w = weight else { return nil }
        let r = Swift.max(1, reps ?? 1)
        return r == 1 ? w : w * (1 + Double(r) / 30)
    }
}

// MARK: - Calendar helpers

enum Cal {
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }()

    static func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// Parses a yyyy-MM-dd key back into a date.
    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Monday on or before the date.
    static func monday(_ date: Date) -> Date {
        let d = day(date)
        let weekday = calendar.component(.weekday, from: d) // 1 = Sunday
        let back = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -back, to: d) ?? d
    }

    static func add(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func days(from: Date, to: Date) -> Int {
        calendar.dateComponents([.day], from: day(from), to: day(to)).day ?? 0
    }
}
