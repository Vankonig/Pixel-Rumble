import AVFoundation
import Foundation

// Sonidos sintetizados sin assets externos: golpes, saltos, ring-out,
// conteo, el "co-quí" de Kukú (dos notas, nunca un croar) y un loop de
// música de arena simple (bajo + arpegio chiptune).
final class SoundEngine {
    static let shared = SoundEngine()

    private let engine = AVAudioEngine()
    private let sfxPlayer = AVAudioPlayerNode()
    private let musicPlayer = AVAudioPlayerNode()
    private var started = false
    private let sampleRate: Double = 44100
    private var musicTimer: Timer?
    private var musicStep = 0
    private(set) var musicOn = false
    var farmTheme = false   // The Farm House: chiptune country

    private init() {
        engine.attach(sfxPlayer)
        engine.attach(musicPlayer)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        engine.connect(sfxPlayer, to: engine.mainMixerNode, format: format)
        engine.connect(musicPlayer, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.9
    }

    func start() {
        guard !started else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            try engine.start()
            sfxPlayer.play()
            musicPlayer.play()
            started = true
        } catch {
            // Sin audio el juego sigue; nunca tumbar la pelea por sonido.
        }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { return nil }
        buf.frameLength = AVAudioFrameCount(samples.count)
        if let channel = buf.floatChannelData?[0] {
            for i in 0..<samples.count { channel[i] = samples[i] }
        }
        return buf
    }

    /// Tono con barrido de frecuencia y envolvente simple.
    private func tone(freqStart: Double, freqEnd: Double, duration: Double,
                      volume: Float = 0.5, square: Bool = false) {
        guard started else { return }
        let count = Int(sampleRate * duration)
        var samples = [Float](repeating: 0, count: count)
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / Double(count)
            let freq = freqStart + (freqEnd - freqStart) * t
            phase += 2.0 * Double.pi * freq / sampleRate
            var value = sin(phase)
            if square { value = value >= 0 ? 0.7 : -0.7 }
            let envelope = Float(1.0 - t) * volume
            samples[i] = Float(value) * envelope
        }
        if let buf = buffer(samples) {
            sfxPlayer.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        }
    }

    private func noise(duration: Double, volume: Float = 0.5) {
        guard started else { return }
        let count = Int(sampleRate * duration)
        var samples = [Float](repeating: 0, count: count)
        var last: Float = 0
        for i in 0..<count {
            let t = Double(i) / Double(count)
            let white = Float.random(in: -1...1)
            last = last * 0.55 + white * 0.45
            samples[i] = last * Float(1.0 - t) * volume
        }
        if let buf = buffer(samples) {
            sfxPlayer.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        }
    }

    func hit(strong: Bool) {
        noise(duration: strong ? 0.22 : 0.12, volume: strong ? 0.8 : 0.5)
        tone(freqStart: strong ? 220 : 320, freqEnd: 70, duration: strong ? 0.22 : 0.13,
             volume: 0.55, square: true)
    }

    func jump() { tone(freqStart: 300, freqEnd: 720, duration: 0.16, volume: 0.35, square: true) }
    func shieldHit() { tone(freqStart: 900, freqEnd: 620, duration: 0.12, volume: 0.4, square: true) }
    func grab() { tone(freqStart: 180, freqEnd: 120, duration: 0.15, volume: 0.5, square: true) }
    func ringOut() {
        tone(freqStart: 1400, freqEnd: 180, duration: 0.7, volume: 0.55, square: true)
        noise(duration: 0.5, volume: 0.35)
    }
    func countBeep(final: Bool) {
        tone(freqStart: final ? 1046 : 659, freqEnd: final ? 1046 : 659,
             duration: final ? 0.45 : 0.18, volume: 0.5, square: true)
    }
    func kuku() {
        // "co-quí": dos notas cortas ascendentes. Kukú nunca croa.
        tone(freqStart: 1568, freqEnd: 1568, duration: 0.09, volume: 0.45)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { [weak self] in
            self?.tone(freqStart: 2093, freqEnd: 2093, duration: 0.16, volume: 0.45)
        }
    }
    func ultimate() {
        tone(freqStart: 196, freqEnd: 1568, duration: 0.6, volume: 0.55, square: true)
        noise(duration: 0.6, volume: 0.3)
    }
    func select() { tone(freqStart: 784, freqEnd: 1175, duration: 0.12, volume: 0.4, square: true) }

    // MARK: - Música de arena (loop chiptune simple)

    func startMusic() {
        start()
        guard started, !musicOn else { return }
        musicOn = true
        musicStep = 0
        musicTimer?.invalidate()
        musicTimer = Timer.scheduledTimer(withTimeInterval: 0.21, repeats: true) { [weak self] _ in
            self?.playMusicStep()
        }
    }

    func stopMusic() {
        musicOn = false
        musicTimer?.invalidate()
        musicTimer = nil
    }

    private func playMusicStep() {
        // Progresión Am - F - C - G, bajo en corcheas y arpegio encima.
        // Ceiba: Am-F-C-G. Farm House: G-C-D-G country con banjo cuadrado.
        let roots: [Double] = farmTheme ? [98.0, 130.81, 146.83, 98.0]
                                        : [110.0, 87.31, 130.81, 98.0]
        let arpNotes: [[Double]] = farmTheme ? [
            [392.0, 493.88, 587.33, 783.99],
            [523.25, 659.25, 783.99, 1046.5],
            [587.33, 739.99, 880.0, 1174.7],
            [392.0, 587.33, 783.99, 987.77],
        ] : [
            [440.0, 523.25, 659.25, 880.0],
            [349.23, 440.0, 523.25, 698.46],
            [523.25, 659.25, 783.99, 1046.5],
            [392.0, 493.88, 587.33, 783.99],
        ]
        let bar = (musicStep / 8) % 4
        let beat = musicStep % 8
        if beat % 2 == 0 {
            musicTone(freq: roots[bar], duration: 0.2, volume: 0.32, square: true)
        }
        musicTone(freq: arpNotes[bar][beat % 4], duration: 0.18, volume: 0.16, square: true)
        musicStep += 1
    }

    private func musicTone(freq: Double, duration: Double, volume: Float, square: Bool) {
        let count = Int(sampleRate * duration)
        var samples = [Float](repeating: 0, count: count)
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / Double(count)
            phase += 2.0 * Double.pi * freq / sampleRate
            var value = sin(phase)
            if square { value = value >= 0 ? 0.65 : -0.65 }
            samples[i] = Float(value) * Float(1.0 - t * 0.7) * volume
        }
        if let buf = buffer(samples) {
            musicPlayer.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        }
    }
}
