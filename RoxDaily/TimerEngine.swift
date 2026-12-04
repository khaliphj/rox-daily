import AVFoundation
import SwiftUI
import UIKit

/// Plays the bells. Every remaining sound is queued on the audio clock up front, so the
/// bells stay on time and keep ringing with the phone locked or the app in the background.
final class BellPlayer {
    private let engine = AVAudioEngine()
    private let bells = AVAudioPlayerNode()
    private let ticks = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Bell.sampleRate, channels: 1)!
    private var buffers: [Cue.Sound: AVAudioPCMBuffer] = [:]
    private var release: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []

    /// Called when iOS has torn the audio down (a call ended, headphones changed) and the queue must be rebuilt.
    var onNeedsResync: (() -> Void)?

    init() {
        for node in [bells, ticks] {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.ended.rawValue { self?.onNeedsResync?() }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.onNeedsResync?()
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onNeedsResync?()
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func buffer(_ sound: Cue.Sound) -> AVAudioPCMBuffer? {
        if let ready = buffers[sound] { return ready }
        let samples: [Float]
        switch sound {
        case .one: samples = Bell.strikes(1)
        case .two: samples = Bell.strikes(2)
        case .three: samples = Bell.strikes(3)
        case .tick: samples = Bell.tick()
        }
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buf.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buf.frameLength = AVAudioFrameCount(samples.count)
        buffers[sound] = buf
        return buf
    }

    /// Builds the bell sounds ahead of the first start so it is instant.
    func warmUp() {
        for sound in [Cue.Sound.one, .two, .three, .tick] { _ = buffer(sound) }
    }

    /// Replaces everything queued with `cues`, timed from now.
    func schedule(_ cues: [Cue]) {
        release?.cancel()
        let session = AVAudioSession.sharedInstance()
        // Playback ignores the silent switch; mixing leaves the user's music running.
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        bells.stop()
        ticks.stop()
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return }
        }
        for cue in cues {
            guard let buf = buffer(cue.sound) else { continue }
            let when = AVAudioTime(sampleTime: AVAudioFramePosition(cue.time * Bell.sampleRate), atRate: Bell.sampleRate)
            (cue.sound == .tick ? ticks : bells).scheduleBuffer(buf, at: when, options: [], completionHandler: nil)
        }
        bells.play()
        ticks.play()
    }

    /// Stops all sound, after `delay` seconds so a last bell can ring out.
    func silence(after delay: Double = 0) {
        release?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.bells.stop()
            self.ticks.stop()
            self.engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
        release = work
        if delay <= 0 { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
    }

    func preview(_ sound: Cue.Sound) {
        schedule([Cue(time: 0, sound: sound)])
        silence(after: 4)
    }
}

/// Runs one routine. The position is derived from wall-clock dates, so it stays right across backgrounding.
@MainActor
final class TimerEngine: ObservableObject {
    enum Status { case idle, running, paused, finished }

    @Published private(set) var routine = Routine.emom
    @Published private(set) var phases: [Split] = Routine.emom.phases
    @Published private(set) var status = Status.idle
    @Published private(set) var elapsed: Double = 0

    /// Receives the session when a run ends with at least one round done.
    var onSession: ((TimerSession) -> Void)?

    private let bell = BellPlayer()
    private var startedAt: Date?
    private var banked: Double = 0
    private var timer: Timer?
    private var lastPhase = -1
    private var logged = false

    init() {
        bell.onNeedsResync = { [weak self] in
            Task { @MainActor in self?.resync() }
        }
    }

    private var position: Double { banked + (startedAt.map { Date().timeIntervalSince($0) } ?? 0) }
    var total: Double { Double(routine.total) }

    var phaseIndex: Int {
        let i = phases.lastIndex { Double($0.start) <= elapsed } ?? 0
        return min(i, phases.count - 1)
    }
    var phase: Split { phases[phaseIndex] }
    var nextPhase: Split? { phaseIndex + 1 < phases.count ? phases[phaseIndex + 1] : nil }
    /// Seconds left in the current split.
    var phaseRemaining: Double { max(0, Double(phase.start + phase.seconds) - elapsed) }
    var completedRounds: Int {
        phases.filter { $0.kind == .work && Double($0.start + $0.seconds) <= elapsed + 0.01 }.count
    }

    func load(_ routine: Routine) {
        stopClock()
        bell.silence()
        self.routine = routine
        phases = routine.phases
        banked = 0
        elapsed = 0
        lastPhase = -1
        logged = false
        status = .idle
        bell.warmUp()
    }

    func toggle() {
        switch status {
        case .idle, .paused: start()
        case .running: pause()
        case .finished: reset(); start()
        }
    }

    private func start() {
        startedAt = Date()
        status = .running
        lastPhase = phaseIndex
        bell.schedule(routine.cues(from: banked))
        UIApplication.shared.isIdleTimerDisabled = true
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func pause() {
        banked = position
        elapsed = banked
        stopClock()
        bell.silence()
        status = .paused
    }

    func reset() {
        logSession()
        stopClock()
        bell.silence()
        banked = 0
        elapsed = 0
        lastPhase = -1
        logged = false
        status = .idle
    }

    /// Ends the run when the screen is closed.
    func close() {
        logSession()
        stopClock()
        bell.silence()
        status = .idle
    }

    /// Jumps to the next (+1) or previous (-1) split. Going back first restarts the current split.
    func skip(_ direction: Int) {
        guard status != .finished else { return }
        var target = phaseIndex + direction
        if direction < 0, elapsed - Double(phase.start) > 2 { target = phaseIndex }
        guard target >= 0 else { return }
        if target >= phases.count { finish(ring: true); return }
        banked = Double(phases[target].start)
        elapsed = banked
        lastPhase = target
        if status == .running {
            startedAt = Date()
            bell.schedule(routine.cues(from: banked))
        }
    }

    /// Rebuilds the bell queue from the current position, after iOS interrupts audio or the app returns.
    func resync() {
        guard status == .running else { return }
        tick()
        if status == .running { bell.schedule(routine.cues(from: position)) }
    }

    private func tick() {
        guard status == .running else { return }
        let now = position
        if now >= total { finish(ring: false); return }
        elapsed = now
        if phaseIndex != lastPhase {
            lastPhase = phaseIndex
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }

    /// `ring` is false when the clock ran out, because the closing bells were queued in advance.
    private func finish(ring: Bool) {
        banked = total
        elapsed = total
        stopClock()
        status = .finished
        if ring { bell.preview(.three) } else { bell.silence(after: 5) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        logSession()
    }

    private func stopClock() {
        timer?.invalidate()
        timer = nil
        startedAt = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func logSession() {
        guard !logged, completedRounds >= 1 else { return }
        logged = true
        let worked = max(0, Int(elapsed.rounded()) - routine.prepare)
        onSession?(TimerSession(date: Date(), name: routine.name, seconds: worked, rounds: completedRounds))
    }

    func ringPreview() { bell.preview(.one) }
}

/// Saved routines and the log of timer sessions.
@MainActor
final class TimerStore: ObservableObject {
    @Published private(set) var routines: [Routine] = []
    @Published private(set) var sessions: [TimerSession] = []

    private let defaults = UserDefaults.standard

    init() {
        if ProcessInfo.processInfo.arguments.contains("-uitest-reset") {
            for key in ["timerRoutines", "timerSessions"] { defaults.removeObject(forKey: key) }
        }
        routines = load("timerRoutines") ?? [.tabata, .emom]
        sessions = load("timerSessions") ?? []
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    func contains(_ routine: Routine) -> Bool { routines.contains { $0.id == routine.id } }

    func upsert(_ routine: Routine) {
        if let i = routines.firstIndex(where: { $0.id == routine.id }) { routines[i] = routine } else { routines.append(routine) }
        save(routines, "timerRoutines")
    }

    func delete(_ routine: Routine) {
        routines.removeAll { $0.id == routine.id }
        save(routines, "timerRoutines")
    }

    func log(_ session: TimerSession) {
        sessions.insert(session, at: 0)
        sessions = Array(sessions.prefix(500))
        save(sessions, "timerSessions")
    }
}
