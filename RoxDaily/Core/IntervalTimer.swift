import Foundation

/// An interval routine: an optional get-ready countdown, then `rounds` splits of work and rest.
struct Routine: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var prepare = 10
    var work: Int
    var rest: Int
    var rounds: Int
    /// Short ticks over the last three seconds of every split.
    var ticks = true

    static let tabata = Routine(name: "Tabata", work: 20, rest: 10, rounds: 8)
    static let emom = Routine(name: "EMOM", work: 60, rest: 0, rounds: 45)

    var phases: [Split] {
        var out: [Split] = []
        var at = 0
        func add(_ kind: Split.Kind, _ seconds: Int, _ round: Int) {
            guard seconds > 0 else { return }
            out.append(Split(kind: kind, seconds: seconds, round: round, start: at))
            at += seconds
        }
        add(.prepare, prepare, 0)
        for round in 1...max(rounds, 1) {
            add(.work, work, round)
            add(.rest, rest, round)
        }
        return out
    }

    var total: Int { prepare + max(rounds, 1) * (work + rest) }

    var summary: String {
        let split = "\(rounds) × \(Fmt.clock(work))"
        return rest > 0 ? "\(split) work · \(Fmt.clock(rest)) rest" : "\(split) · bell every \(Fmt.clock(work))"
    }

    /// Every sound still to come, timed in seconds from `position`.
    /// Two bells mean go (a work split starts); one bell means stop (a rest starts, or the session ends).
    func cues(from position: Double) -> [Cue] {
        var out: [Cue] = []
        for phase in phases {
            let start = Double(phase.start)
            if phase.kind != .prepare, start >= position - 0.05 {
                out.append(Cue(time: max(0, start - position), sound: phase.kind == .work ? .two : .one))
            }
            if ticks, phase.seconds > 3 {
                let end = Double(phase.start + phase.seconds)
                for back in [3.0, 2.0, 1.0] where end - back > position + 0.05 {
                    out.append(Cue(time: end - back - position, sound: .tick))
                }
            }
        }
        if Double(total) > position {
            out.append(Cue(time: Double(total) - position, sound: .one))
        }
        return out
    }
}

struct Split: Hashable {
    enum Kind { case prepare, work, rest }
    let kind: Kind
    let seconds: Int
    /// 1-based round; 0 for the get-ready countdown.
    let round: Int
    /// Seconds from the start of the routine.
    let start: Int

    var title: String {
        switch kind {
        case .prepare: return "Get ready"
        case .work: return "Work"
        case .rest: return "Rest"
        }
    }
}

struct Cue {
    enum Sound: Hashable { case one, two, tick }
    let time: Double
    let sound: Sound
}

/// A finished (or partly finished) run of a routine, kept for the weekly summary.
struct TimerSession: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let name: String
    let seconds: Int
    let rounds: Int
}

/// Synthesised ringside bell: a hammer strike on bright, inharmonic metal partials.
enum Bell {
    static let sampleRate = 44_100.0

    /// ratio to the base pitch, detune in Hz, level, and ring time as a share of the full strike.
    private static let partials: [(Double, Double, Double, Double)] = [
        (0.56, 0, 1.00, 1.00), (0.56, 1.0, 0.67, 0.90), (0.92, 0, 1.00, 0.65), (0.92, 1.7, 1.80, 0.55),
        (1.19, 0, 2.67, 0.325), (1.70, 0, 1.67, 0.35), (2.00, 0, 1.46, 0.25), (2.74, 0, 1.33, 0.20),
        (3.00, 0, 1.33, 0.15), (3.76, 0, 1.00, 0.10), (4.07, 0, 1.33, 0.075),
    ]

    static func strike(seconds: Double = 2.0, base: Double = 1050) -> [Float] {
        let n = Int(sampleRate * seconds)
        var out = [Double](repeating: 0, count: n)
        for (ratio, detune, level, ring) in partials {
            let w = 2 * Double.pi * (base * ratio + detune) / sampleRate
            let decay = 6.91 / (ring * seconds * sampleRate)
            for i in 0..<n { out[i] += level * exp(-decay * Double(i)) * sin(w * Double(i)) }
        }
        // The hammer: a few milliseconds of noise at the front.
        var seed: UInt32 = 12345
        let hit = Int(sampleRate * 0.008)
        for i in 0..<hit {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Double(seed >> 8) / Double(1 << 23) - 1
            out[i] += 4 * noise * (1 - Double(i) / Double(hit))
        }
        let fade = Int(sampleRate * 0.03)
        for i in 0..<fade { out[n - 1 - i] *= Double(i) / Double(fade) }
        return out.map { Float($0) }
    }

    /// `count` strikes in quick succession, mixed, then pushed hard into a soft limiter so the
    /// bell is as loud as the phone can play it.
    static func strikes(_ count: Int, gap: Double = 0.36) -> [Float] {
        let one = strike()
        let step = Int(sampleRate * gap)
        var out = [Float](repeating: 0, count: one.count + step * (count - 1))
        for k in 0..<count {
            for i in 0..<one.count { out[k * step + i] += one[i] }
        }
        let peak = out.map { abs($0) }.max() ?? 1
        let drive: Float = 2.5
        return out.map { tanh($0 / peak * drive) / tanh(drive) * 0.98 }
    }

    static func tick() -> [Float] {
        let n = Int(sampleRate * 0.09)
        let w = 2 * Double.pi * 1400 / sampleRate
        return (0..<n).map { i in Float(0.45 * exp(-Double(i) / (sampleRate * 0.018)) * sin(w * Double(i))) }
    }
}
