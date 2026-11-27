import Foundation
import AVFoundation
import Combine

enum FocusSoundscapeMode: String, CaseIterable, Identifiable {
    case off = "Off"
    case brown = "Brown"
    case rain = "Rain"
    case pink = "Pink"

    var id: String { rawValue }

    var shortLabel: String { rawValue }

    var helpText: String {
        switch self {
        case .off: return "Turn off focus soundscape"
        case .brown: return "Deep brown noise (warm low-frequency masking)"
        case .rain: return "Soft procedural rain patter"
        case .pink: return "Balanced pink noise (-3 dB/octave)"
        }
    }
}

/// Real-time procedural DSP ambient sound generator using AVAudioEngine + AVAudioSourceNode.
/// Uses zero disk assets and zero network access.
final class FocusSoundscapeManager: ObservableObject {
    @Published private(set) var mode: FocusSoundscapeMode = .off
    @Published private(set) var isPlaying: Bool = false

    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?

    // Thread-safe atomic-style state read by the audio render callback
    private let stateLock = NSLock()
    private var activeModeCode: Int = 0 // 0 = off, 1 = brown, 2 = rain, 3 = pink
    private var targetGain: Float = 0.0
    private var currentGain: Float = 0.0

    // DSP filter state for stereo channels
    private var brownStateL: Float = 0.0
    private var brownStateR: Float = 0.0
    private var brownLPFL: Float = 0.0
    private var brownLPFR: Float = 0.0

    private var pinkB0L: Float = 0, pinkB1L: Float = 0, pinkB2L: Float = 0
    private var pinkB3L: Float = 0, pinkB4L: Float = 0, pinkB5L: Float = 0, pinkB6L: Float = 0
    private var pinkB0R: Float = 0, pinkB1R: Float = 0, pinkB2R: Float = 0
    private var pinkB3R: Float = 0, pinkB4R: Float = 0, pinkB5R: Float = 0, pinkB6R: Float = 0

    private var rainDropEnvL: Float = 0.0
    private var rainDropEnvR: Float = 0.0
    private var rainLPFL: Float = 0.0
    private var rainLPFR: Float = 0.0
    private var prngState: UInt64 = 0x853C49E6748FEA9B

    /// Fast xorshift64* PRNG returning uniform Float in [-1, 1] with zero locks or allocations on the audio thread.
    @inline(__always)
    private func nextWhiteSample() -> Float {
        var x = prngState
        x ^= x >> 12
        x ^= x << 25
        x ^= x >> 27
        prngState = x
        let mult = x &* 0x2545F4914F6CDD1D
        let normalized = Float(UInt32(truncatingIfNeeded: mult >> 32)) / Float(UInt32.max)
        return normalized * 2.0 - 1.0
    }

    func select(_ newMode: FocusSoundscapeMode) {
        if mode == newMode && newMode != .off {
            // Clicking the active soundscape toggles it off
            setMode(.off, shouldPlay: false)
        } else {
            setMode(newMode, shouldPlay: newMode != .off)
        }
    }

    func syncWithTimer(running: Bool, isBreak: Bool) {
        guard mode != .off else { return }
        if running && !isBreak {
            setMode(mode, shouldPlay: true)
        } else {
            setMode(mode, shouldPlay: false)
        }
    }

    func stop() {
        setMode(.off, shouldPlay: false)
    }

    private func setMode(_ newMode: FocusSoundscapeMode, shouldPlay: Bool) {
        mode = newMode
        let code: Int
        switch newMode {
        case .off: code = 0
        case .brown: code = 1
        case .rain: code = 2
        case .pink: code = 3
        }
        stateLock.lock()
        activeModeCode = code
        targetGain = (shouldPlay && code != 0) ? 0.16 : 0.0
        stateLock.unlock()

        if shouldPlay && code != 0 {
            ensureEngineRunning()
            isPlaying = true
        } else {
            isPlaying = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self, !self.isPlaying else { return }
                self.engine?.pause()
            }
        }
    }

    private func ensureEngineRunning() {
        if let engine, engine.isRunning { return }
        if engine == nil {
            setupEngine()
        }
        do {
            try engine?.start()
        } catch {
            isPlaying = false
        }
    }

    private func setupEngine() {
        let eng = AVAudioEngine()
        let mainMixer = eng.mainMixerNode
        let outputFormat = mainMixer.outputFormat(forBus: 0)
        let sampleRate = max(22_050, Float(outputFormat.sampleRate))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 2) else { return }

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            self.stateLock.lock()
            let modeCode = self.activeModeCode
            let target = self.targetGain
            self.stateLock.unlock()

            let rampStep: Float = 1.0 / (sampleRate * 0.08) // 80ms click-free fade

            for frame in 0..<Int(frameCount) {
                if self.currentGain < target {
                    self.currentGain = min(target, self.currentGain + rampStep)
                } else if self.currentGain > target {
                    self.currentGain = max(target, self.currentGain - rampStep)
                }

                let gain = self.currentGain
                if gain <= 0.0001 || modeCode == 0 {
                    for buf in abl {
                        let ptr = buf.mData?.assumingMemoryBound(to: Float.self)
                        ptr?[frame] = 0.0
                    }
                    continue
                }

                let wL = self.nextWhiteSample()
                let wR = self.nextWhiteSample()
                var outL: Float = 0.0
                var outR: Float = 0.0

                if modeCode == 1 {
                    // Warm Brown Noise: leaky integration + gentle low-pass smoothing
                    self.brownStateL = (self.brownStateL + 0.022 * wL) / 1.022
                    self.brownStateR = (self.brownStateR + 0.022 * wR) / 1.022
                    self.brownLPFL += 0.08 * (self.brownStateL - self.brownLPFL)
                    self.brownLPFR += 0.08 * (self.brownStateR - self.brownLPFR)
                    outL = self.brownLPFL * 3.2
                    outR = self.brownLPFR * 3.2
                } else if modeCode == 2 {
                    // Soft Rain: pink bed + stochastic micro-droplet patter
                    self.pinkB0L = 0.99886 * self.pinkB0L + wL * 0.0555179
                    self.pinkB1L = 0.99332 * self.pinkB1L + wL * 0.0750759
                    self.pinkB2L = 0.96900 * self.pinkB2L + wL * 0.1538520
                    let baseL = (self.pinkB0L + self.pinkB1L + self.pinkB2L + wL * 0.18) * 0.14

                    self.pinkB0R = 0.99886 * self.pinkB0R + wR * 0.0555179
                    self.pinkB1R = 0.99332 * self.pinkB1R + wR * 0.0750759
                    self.pinkB2R = 0.96900 * self.pinkB2R + wR * 0.1538520
                    let baseR = (self.pinkB0R + self.pinkB1R + self.pinkB2R + wR * 0.18) * 0.14

                    // Occasional soft droplet impulses
                    if abs(wL) > 0.9985 { self.rainDropEnvL = 0.35 }
                    if abs(wR) > 0.9985 { self.rainDropEnvR = 0.35 }
                    self.rainDropEnvL *= 0.994
                    self.rainDropEnvR *= 0.994

                    let rawRainL = baseL + wL * self.rainDropEnvL * 0.22
                    let rawRainR = baseR + wR * self.rainDropEnvR * 0.22
                    self.rainLPFL += 0.18 * (rawRainL - self.rainLPFL)
                    self.rainLPFR += 0.18 * (rawRainR - self.rainLPFR)
                    outL = self.rainLPFL * 1.4
                    outR = self.rainLPFR * 1.4
                } else {
                    // Paul Kellet Pink Noise (-3 dB/octave)
                    self.pinkB0L = 0.99886 * self.pinkB0L + wL * 0.0555179
                    self.pinkB1L = 0.99332 * self.pinkB1L + wL * 0.0750759
                    self.pinkB2L = 0.96900 * self.pinkB2L + wL * 0.1538520
                    self.pinkB3L = 0.86650 * self.pinkB3L + wL * 0.3104856
                    self.pinkB4L = 0.55000 * self.pinkB4L + wL * 0.5329522
                    self.pinkB5L = -0.7616 * self.pinkB5L - wL * 0.0168980
                    let pinkL = self.pinkB0L + self.pinkB1L + self.pinkB2L + self.pinkB3L + self.pinkB4L + self.pinkB5L + self.pinkB6L + wL * 0.5362
                    self.pinkB6L = wL * 0.115926

                    self.pinkB0R = 0.99886 * self.pinkB0R + wR * 0.0555179
                    self.pinkB1R = 0.99332 * self.pinkB1R + wR * 0.0750759
                    self.pinkB2R = 0.96900 * self.pinkB2R + wR * 0.1538520
                    self.pinkB3R = 0.86650 * self.pinkB3R + wR * 0.3104856
                    self.pinkB4R = 0.55000 * self.pinkB4R + wR * 0.5329522
                    self.pinkB5R = -0.7616 * self.pinkB5R - wR * 0.0168980
                    let pinkR = self.pinkB0R + self.pinkB1R + self.pinkB2R + self.pinkB3R + self.pinkB4R + self.pinkB5R + self.pinkB6R + wR * 0.5362
                    self.pinkB6R = wR * 0.115926

                    outL = pinkL * 0.11
                    outR = pinkR * 0.11
                }

                let clampedL = max(-0.95, min(0.95, outL * gain))
                let clampedR = max(-0.95, min(0.95, outR * gain))
                if abl.count >= 2 {
                    abl[0].mData?.assumingMemoryBound(to: Float.self)[frame] = clampedL
                    abl[1].mData?.assumingMemoryBound(to: Float.self)[frame] = clampedR
                } else if abl.count == 1 {
                    abl[0].mData?.assumingMemoryBound(to: Float.self)[frame] = (clampedL + clampedR) * 0.5
                }
            }
            return noErr
        }

        eng.attach(node)
        if #available(macOS 27.0, *) {
            try? eng.connectNode(node, to: mainMixer, format: format)
        } else {
            eng.connect(node, to: mainMixer, format: format)
        }
        self.sourceNode = node
        self.engine = eng
    }
}
