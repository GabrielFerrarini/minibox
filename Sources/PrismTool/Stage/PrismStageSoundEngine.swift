import AVFoundation
import Foundation

// MARK: - Effects

/// The Spatial Stage's procedural sound palette — synthesized in memory, zero asset files.
public enum PrismStageSoundEffect: String, CaseIterable, Sendable {
    case stageOpen
    case modeSwitch
    case cardSelect
    case assistantReady
    case stageClose

    public var duration: Double {
        switch self {
        case .stageOpen: return 0.28
        case .modeSwitch: return 0.11
        case .cardSelect: return 0.04
        case .assistantReady: return 0.18
        case .stageClose: return 0.14
        }
    }

    public var gain: Float {
        switch self {
        case .stageOpen: return 0.16
        case .modeSwitch: return 0.14
        case .cardSelect: return 0.12
        case .assistantReady: return 0.14
        case .stageClose: return 0.12
        }
    }
}

// MARK: - Pure Synthesizer (deterministic, unit-testable)

public struct PrismStageRenderedSound: Equatable, Sendable {
    public let left: [Float]
    public let right: [Float]
    public let sampleRate: Double

    public var frameCount: Int { left.count }

    public var peak: Float {
        var p: Float = 0
        for s in left { p = max(p, abs(s)) }
        for s in right { p = max(p, abs(s)) }
        return p
    }
}

public enum PrismStageSoundSynth {
    public static let defaultSampleRate: Double = 44_100

    public static func render(_ effect: PrismStageSoundEffect, sampleRate: Double = defaultSampleRate) -> PrismStageRenderedSound {
        let frames = max(1, Int((effect.duration * sampleRate).rounded()))
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        let sr = sampleRate

        switch effect {
        case .stageOpen:
            // Warm crystalline harmonic chord: root + fifth + octave + faint shimmer, arpeggiated by 12ms
            // with exponential bell envelopes and a gentle stereo spread.
            let voices: [(freq: Double, amp: Double, onset: Double, pan: Double, tau: Double)] = [
                (523.25, 1.00, 0.000, 0.0, 0.110),
                (783.99, 0.62, 0.012, -0.32, 0.095),
                (1046.50, 0.46, 0.024, 0.32, 0.085),
                (1567.98, 0.14, 0.030, 0.0, 0.060)
            ]
            for voice in voices {
                addBell(into: &left, &right, sampleRate: sr, frequency: voice.freq, amplitude: voice.amp, onset: voice.onset, pan: voice.pan, tau: voice.tau, attack: 0.006, harmonic: 0.12)
            }

        case .modeSwitch:
            // Airy glass/wood snap-whoosh: low-passed noise swept across the stereo field + a wooden "tok".
            var rng = DeterministicNoise(seed: 0x5EED_0002)
            var lowpass: Double = 0
            for i in 0..<frames {
                let t = Double(i) / sr
                let progress = t / effect.duration
                let window = pow(sin(Double.pi * min(1, progress / 0.85)), 2)
                let cutoff = 900 + 3800 * progress
                let alpha = 1 - exp(-2 * Double.pi * cutoff / sr)
                lowpass += alpha * (rng.next() - lowpass)
                let whoosh = lowpass * window * 0.55
                let pan = -0.7 + 1.4 * progress
                left[i] += Float(whoosh * (1 - pan) * 0.5)
                right[i] += Float(whoosh * (1 + pan) * 0.5)
            }
            addBell(into: &left, &right, sampleRate: sr, frequency: 1250, amplitude: 0.85, onset: 0.062, pan: 0.18, tau: 0.012, attack: 0.0008, harmonic: 0.35, glide: -0.18)
            addBell(into: &left, &right, sampleRate: sr, frequency: 2890, amplitude: 0.25, onset: 0.062, pan: 0.18, tau: 0.006, attack: 0.0005, harmonic: 0)

        case .cardSelect:
            // Crisp micro-tick.
            addBell(into: &left, &right, sampleRate: sr, frequency: 2400, amplitude: 1.0, onset: 0.0, pan: 0, tau: 0.0045, attack: 0.0005, harmonic: 0.3)
            addBell(into: &left, &right, sampleRate: sr, frequency: 5200, amplitude: 0.25, onset: 0.0, pan: 0, tau: 0.002, attack: 0.0003, harmonic: 0)

        case .assistantReady:
            // Gentle two-note ascending chime (E5 → B5).
            addBell(into: &left, &right, sampleRate: sr, frequency: 659.25, amplitude: 0.9, onset: 0.0, pan: -0.15, tau: 0.065, attack: 0.004, harmonic: 0.25)
            addBell(into: &left, &right, sampleRate: sr, frequency: 987.77, amplitude: 1.0, onset: 0.07, pan: 0.15, tau: 0.060, attack: 0.004, harmonic: 0.22)

        case .stageClose:
            // Soft descending airy exhale: decorrelated band of noise sweeping down + a falling sine glide.
            var rngL = DeterministicNoise(seed: 0x5EED_0005)
            var rngR = DeterministicNoise(seed: 0x5EED_0006)
            var lpL: Double = 0
            var lpR: Double = 0
            var phase: Double = 0
            for i in 0..<frames {
                let t = Double(i) / sr
                let progress = t / effect.duration
                let envelope = min(1, t / 0.010) * exp(-progress * 2.6)
                let cutoff = 3500 - 2900 * progress
                let alpha = 1 - exp(-2 * Double.pi * cutoff / sr)
                lpL += alpha * (rngL.next() - lpL)
                lpR += alpha * (rngR.next() - lpR)
                let freq = 880 * pow(0.5, progress)
                phase += 2 * Double.pi * freq / sr
                let tone = sin(phase) * 0.35
                left[i] += Float((lpL * 0.6 + tone) * envelope)
                right[i] += Float((lpR * 0.6 + tone) * envelope)
            }
        }

        applyEdgeFades(&left, &right, sampleRate: sr, fadeIn: 0.0015, fadeOut: 0.012)
        normalize(&left, &right, to: effect.gain)
        return PrismStageRenderedSound(left: left, right: right, sampleRate: sr)
    }

    // MARK: Building blocks

    private static func addBell(
        into left: inout [Float],
        _ right: inout [Float],
        sampleRate sr: Double,
        frequency: Double,
        amplitude: Double,
        onset: Double,
        pan: Double,
        tau: Double,
        attack: Double,
        harmonic: Double,
        glide: Double = 0
    ) {
        let start = Int(onset * sr)
        guard start < left.count else { return }
        let gainL = sqrt((1 - pan) / 2)
        let gainR = sqrt((1 + pan) / 2)
        var phase: Double = 0
        var phase2: Double = 0
        for i in start..<left.count {
            let t = Double(i - start) / sr
            let env = min(1, t / max(attack, 1e-5)) * exp(-t / tau)
            if env < 1e-5 && t > attack { break }
            let f = frequency * (1 + glide * min(1, t / max(tau * 3, 1e-4)))
            phase += 2 * Double.pi * f / sr
            phase2 += 2 * Double.pi * f * 2 / sr
            let sample = (sin(phase) + harmonic * sin(phase2)) * amplitude * env
            left[i] += Float(sample * gainL)
            right[i] += Float(sample * gainR)
        }
    }

    private static func applyEdgeFades(_ left: inout [Float], _ right: inout [Float], sampleRate sr: Double, fadeIn: Double, fadeOut: Double) {
        let n = left.count
        let inFrames = max(1, min(n, Int(fadeIn * sr)))
        let outFrames = max(1, min(n, Int(fadeOut * sr)))
        for i in 0..<inFrames {
            let g = Float(0.5 - 0.5 * cos(Double.pi * Double(i) / Double(inFrames)))
            left[i] *= g
            right[i] *= g
        }
        for k in 0..<outFrames {
            let i = n - 1 - k
            guard i >= 0 else { break }
            let g = Float(0.5 - 0.5 * cos(Double.pi * Double(k) / Double(outFrames)))
            left[i] *= g
            right[i] *= g
        }
    }

    private static func normalize(_ left: inout [Float], _ right: inout [Float], to gain: Float) {
        var peak: Float = 0
        for s in left { peak = max(peak, abs(s)) }
        for s in right { peak = max(peak, abs(s)) }
        guard peak > 1e-6, peak.isFinite else { return }
        let scale = gain / peak
        for i in left.indices {
            left[i] *= scale
            right[i] *= scale
        }
    }
}

/// Tiny deterministic LCG white-noise source in `[-1, 1]` (reproducible renders for tests).
struct DeterministicNoise {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let upper = Double(state >> 11) / Double(1 << 53)
        return upper * 2 - 1
    }
}

// MARK: - Real-Time Engine

/// Zero-dependency procedural audio player: `AVAudioEngine` + a small pool of `AVAudioPlayerNode`s
/// playing pre-rendered in-memory float32 stereo buffers (instant, no disk I/O).
///
/// Safety: never starts under unit tests, never throws, bails cleanly when no output device exists,
/// and only runs while the Stage is on screen (`prewarm()` → `shutdown()`).
@MainActor
public final class PrismStageSoundEngine {
    public var isEnabled: Bool {
        didSet {
            if !isEnabled { stopEngine() }
        }
    }

    public private(set) var lastPlayedEffect: PrismStageSoundEffect?

    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayerIndex = 0
    private var buffers: [PrismStageSoundEffect: AVAudioPCMBuffer] = [:]
    private let format: AVAudioFormat?
    private let allowsPlayback: Bool
    private var configChangeObserver: NSObjectProtocol?
    private var needsGraphRebuild = false
    private var lastCardSelectAt: ContinuousClock.Instant?

    public static let poolSize = 4

    public nonisolated static var isRunningUnderTests: Bool {
        let env = ProcessInfo.processInfo.environment
        let procName = ProcessInfo.processInfo.processName.lowercased()
        return env["XCTestConfigurationFilePath"] != nil
            || env["XCTestBundlePath"] != nil
            || procName.contains("xctest")
            || procName.contains("testing-helper")
            || procName.hasSuffix("packagetests")
    }

    public init(isEnabled: Bool, allowsPlayback: Bool = !PrismStageSoundEngine.isRunningUnderTests) {
        self.isEnabled = isEnabled
        self.allowsPlayback = allowsPlayback
        self.format = AVAudioFormat(standardFormatWithSampleRate: PrismStageSoundSynth.defaultSampleRate, channels: 2)
    }

    /// Renders every buffer and (when enabled) starts the engine so the first sound plays in <5ms.
    public func prewarm() {
        for effect in PrismStageSoundEffect.allCases where buffers[effect] == nil {
            buffers[effect] = makeBuffer(for: effect)
        }
        if isEnabled {
            _ = ensureEngineRunning()
        }
    }

    /// Plays an effect panned in the stereo field (`-1` left … `1` right). Returns `true` if audio was scheduled.
    @discardableResult
    public func play(_ effect: PrismStageSoundEffect, pan: Float = 0) -> Bool {
        guard isEnabled, allowsPlayback else { return false }

        // Coalesce rapid micro-ticks so fast hovers/clicks don't spam or cut longer harmonic cues.
        if effect == .cardSelect {
            let now = ContinuousClock.now
            if let last = lastCardSelectAt, last.duration(to: now) < .milliseconds(35) {
                return false
            }
            lastCardSelectAt = now
        }

        if needsGraphRebuild {
            teardownGraph()
            needsGraphRebuild = false
        }

        guard ensureEngineRunning(), !players.isEmpty else { return false }
        if buffers[effect] == nil {
            buffers[effect] = makeBuffer(for: effect)
        }
        guard let buffer = buffers[effect] else { return false }

        // Prefer an idle player node so micro-ticks don't cut off a longer chime.
        let player: AVAudioPlayerNode
        if let idle = players.first(where: { !$0.isPlaying }) {
            player = idle
        } else {
            player = players[nextPlayerIndex % players.count]
            nextPlayerIndex = (nextPlayerIndex + 1) % players.count
            player.stop()
        }
        player.pan = max(-1, min(1, pan))
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
        lastPlayedEffect = effect
        return true
    }

    /// Stops and releases the audio engine (called when the Stage closes).
    public func shutdown() {
        teardownGraph()
        needsGraphRebuild = false
    }

    public var bufferedEffectCount: Int { buffers.count }

    // MARK: Internals

    private func teardownGraph() {
        if let observer = configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            configChangeObserver = nil
        }
        stopEngine()
        if let engine {
            for player in players {
                engine.detach(player)
            }
        }
        players.removeAll()
        engine = nil
    }

    private func ensureEngineRunning() -> Bool {
        guard allowsPlayback, let format else { return false }
        if let engine, engine.isRunning, !needsGraphRebuild { return true }

        if needsGraphRebuild {
            teardownGraph()
            needsGraphRebuild = false
        }

        let activeEngine: AVAudioEngine
        if let existing = engine {
            let output = existing.outputNode.outputFormat(forBus: 0)
            if output.channelCount == 0 || output.sampleRate <= 0 {
                teardownGraph()
                return ensureEngineRunning()
            }
            activeEngine = existing
        } else {
            let fresh = AVAudioEngine()
            let output = fresh.outputNode.outputFormat(forBus: 0)
            guard output.channelCount > 0, output.sampleRate > 0 else { return false }
            var pool: [AVAudioPlayerNode] = []
            for _ in 0..<Self.poolSize {
                let node = AVAudioPlayerNode()
                fresh.attach(node)
                fresh.connect(node, to: fresh.mainMixerNode, format: format)
                pool.append(node)
            }
            fresh.prepare()
            engine = fresh
            players = pool
            activeEngine = fresh

            // Invalidate the graph whenever macOS audio routes change (e.g. AirPods connect/disconnect).
            configChangeObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: fresh,
                queue: nil
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.needsGraphRebuild = true
                }
            }
        }

        do {
            try activeEngine.start()
            return true
        } catch {
            // Never retain a broken graph after a failed start.
            teardownGraph()
            return false
        }
    }

    private func stopEngine() {
        for player in players { player.stop() }
        if let engine, engine.isRunning {
            engine.stop()
        }
    }

    private func makeBuffer(for effect: PrismStageSoundEffect) -> AVAudioPCMBuffer? {
        guard let format else { return nil }
        let rendered = PrismStageSoundSynth.render(effect, sampleRate: format.sampleRate)
        let frames = AVAudioFrameCount(rendered.frameCount)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = frames
        rendered.left.withUnsafeBufferPointer { src in
            if let base = src.baseAddress {
                channels[0].update(from: base, count: rendered.frameCount)
            }
        }
        if format.channelCount > 1 {
            rendered.right.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    channels[1].update(from: base, count: rendered.frameCount)
                }
            }
        }
        return buffer
    }
}
