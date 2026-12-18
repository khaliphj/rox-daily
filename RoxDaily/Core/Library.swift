import Foundation

/// Stand-alone "for time" sessions for days away from the plan, shown as run / movement pairs.
struct BonusWorkout: Identifiable {
    struct Row: Identifiable {
        let id: Int
        let run: String
        let amount: String
        let move: String
    }

    let id: String
    let name: String
    let tagline: String
    let capMinutes: Int
    let kit: String
    let rows: [Row]

    private static func make(_ name: String, _ tagline: String, cap: Int, kit: String, run: String, _ pairs: [(String, String)]) -> BonusWorkout {
        BonusWorkout(id: name, name: name, tagline: tagline, capMinutes: cap, kit: kit,
                     rows: pairs.enumerated().map { Row(id: $0.offset, run: run, amount: $0.element.0, move: $0.element.1) })
    }

    static let all: [BonusWorkout] = [
        make("Barbell Mile", "Four laps, four lifts, half your max on the bar", cap: 25, kit: "Barbell", run: "400 m", [
            ("10", "Back squats"), ("10", "Bench presses"), ("10", "Deadlifts"), ("10", "Overhead presses")
        ]),
        make("No Kit Thirty", "Hotel, park or living room", cap: 35, kit: "Bodyweight", run: "400 m", [
            ("30", "Air squats"), ("30", "Push-ups"), ("30", "Alternating lunges"), ("30", "Sit-ups"),
            ("30", "Burpees"), ("30", "Mountain climbers")
        ]),
        make("Dumbbell Hotel", "One pair of dumbbells and a treadmill", cap: 40, kit: "Dumbbells", run: "800 m", [
            ("20", "Goblet squats"), ("15", "Dumbbell push presses"), ("20", "Dumbbell Romanian deadlifts"), ("15", "Dumbbell rows per side")
        ]),
        make("Hill Sandwich", "Short hills with strength in between", cap: 30, kit: "A hill", run: "60 s uphill", [
            ("15", "Push-ups"), ("20", "Walking lunges"), ("15", "Push-ups"), ("20", "Walking lunges"), ("15", "Push-ups"), ("20", "Air squats")
        ]),
        make("Grip Tax", "Hands and forearms under fatigue", cap: 35, kit: "Kettlebells", run: "300 m", [
            ("100 m", "Farmers carry"), ("25", "Kettlebell swings"), ("40 s", "Dead hang"),
            ("100 m", "Farmers carry"), ("25", "Kettlebell swings"), ("40 s", "Dead hang")
        ])
    ]
}

/// The rules the plan generator follows, in plain words.
struct PlanRule: Identifiable {
    var id: String { title }
    let title: String
    let body: String

    static let all: [PlanRule] = [
        PlanRule(title: "Lift and run on separate days", body: "Each day is either a lift or a run. Running costs recreational lifters little or no strength as long as the two are kept apart, and nothing at all in the upper body."),
        PlanRule(title: "Heavy legs stay clear of hard runs", body: "Squat and deadlift days sit at least two days before the long run, and the week's hard run never falls on the day after them."),
        PlanRule(title: "One hard run, the rest easy", body: "One interval or threshold session a week. Every other run is conversational, so the bar and the hard run both get your best effort."),
        PlanRule(title: "Long runs grow slowly", body: "The long run rises by about a tenth at most. A single run much longer than anything in the past month is the jump most linked to injury."),
        PlanRule(title: "Heavy, brief lifting", body: "Main lifts are sets of three to six with about two reps left in the tank, never to failure. Heavy sets also make you a more economical runner."),
        PlanRule(title: "Every fourth week is lighter", body: "Running volume and lifting sets drop together by about a third, with the bar still reasonably heavy, so the previous three weeks can sink in."),
        PlanRule(title: "Loads follow you", body: "Working weights come from your estimated maxes. They rise a little after each four-week block, and your Easy, Right or Hard rating after a lift session moves the next week up or down."),
        PlanRule(title: "With a race, running takes over late", body: "In the final weeks before a race the lifting sets come down but the weight stays, which is enough to hold strength while your running peaks."),
        PlanRule(title: "Without a race, test every block", body: "Open-ended training ends each four-week block with a 5K time trial or a lift check, in turn, so paces and loads stay current.")
    ]
}
