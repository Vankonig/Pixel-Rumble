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
    var farmTheme = false   // compatibilidad 0.2
    var theme = 0           // 0 Ceiba, 1 Farm, 2 Mina, 3 Cocina, 4 menú, 5 selección
    private var menuMusic = false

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

    // MARK: - SFX 0.3: combos, pasos, saltos, menús, personajes
    func swing(kind: FighterKind, combo: Int) {
        let base: Double = kind == .monty || kind == .quebrantador ? 160
            : kind == .kaito ? 900 : 520
        tone(freqStart: base + Double(min(combo, 6)) * 60,
             freqEnd: base * 0.45, duration: 0.09, volume: 0.22, square: true)
        if kind == .sazon { panHit() }
        if kind == .pepita { tone(freqStart: 1400, freqEnd: 700, duration: 0.07, volume: 0.18) }
    }
    func comboHit(count: Int, strong: Bool) {
        // Tono que sube con cada hit del combo.
        let step = Double(min(count, 10))
        tone(freqStart: 440 + step * 70, freqEnd: 660 + step * 80,
             duration: strong ? 0.20 : 0.11, volume: strong ? 0.55 : 0.38, square: true)
        if count >= 3 && count % 3 == 0 {
            tone(freqStart: 1175, freqEnd: 1568, duration: 0.16, volume: 0.35, square: true)
        }
    }
    func footstep(arena: ArenaKind, kind: FighterKind, speed: CGFloat) {
        let chicken = kind == .pollo || kind == .pepita || kind == .sazon
        if chicken {
            tone(freqStart: 1250, freqEnd: 900, duration: 0.045, volume: 0.16)
            return
        }
        switch arena {
        case .ceiba:   // piedra
            tone(freqStart: 210, freqEnd: 120, duration: 0.06, volume: 0.20, square: true)
        case .farm:    // tierra/heno
            noise(duration: 0.07, volume: 0.16)
        case .mina:    // roca con eco
            tone(freqStart: 320, freqEnd: 180, duration: 0.09, volume: 0.20, square: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
                self?.tone(freqStart: 240, freqEnd: 150, duration: 0.07, volume: 0.08, square: true)
            }
        case .cocina:  // mesa de madera
            tone(freqStart: 260, freqEnd: 160, duration: 0.055, volume: 0.22, square: true)
        }
    }
    func jump(double: Bool) {
        tone(freqStart: double ? 520 : 300, freqEnd: double ? 1040 : 720,
             duration: 0.16, volume: 0.35, square: true)
        if double { noise(duration: 0.08, volume: 0.14) }
    }
    func land(arena: ArenaKind, kind: FighterKind) {
        tone(freqStart: 170, freqEnd: 80, duration: 0.10, volume: 0.30, square: true)
        if arena == .farm { noise(duration: 0.09, volume: 0.18) }
    }
    func confirm() {
        tone(freqStart: 784, freqEnd: 784, duration: 0.09, volume: 0.4, square: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            self?.tone(freqStart: 1175, freqEnd: 1175, duration: 0.16, volume: 0.4, square: true)
        }
    }
    func cancel() { tone(freqStart: 520, freqEnd: 300, duration: 0.14, volume: 0.35, square: true) }
    func cursor() { tone(freqStart: 990, freqEnd: 990, duration: 0.05, volume: 0.28, square: true) }
    func skinChange() {
        tone(freqStart: 659, freqEnd: 988, duration: 0.12, volume: 0.35, square: true)
    }
    func arenaSelect() {
        tone(freqStart: 523, freqEnd: 784, duration: 0.14, volume: 0.38, square: true)
    }
    func vsSting() {
        tone(freqStart: 196, freqEnd: 196, duration: 0.22, volume: 0.5, square: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            self?.tone(freqStart: 392, freqEnd: 784, duration: 0.30, volume: 0.5, square: true)
            self?.noise(duration: 0.25, volume: 0.22)
        }
    }
    func pauseSound() { tone(freqStart: 660, freqEnd: 440, duration: 0.14, volume: 0.35, square: true) }
    func hazard() {
        tone(freqStart: 300, freqEnd: 900, duration: 0.18, volume: 0.4, square: true)
        noise(duration: 0.16, volume: 0.25)
    }
    func explosion() {
        noise(duration: 0.42, volume: 0.75)
        tone(freqStart: 180, freqEnd: 45, duration: 0.42, volume: 0.6, square: true)
    }
    func panHit() {
        tone(freqStart: 1568, freqEnd: 1180, duration: 0.14, volume: 0.32)
        noise(duration: 0.06, volume: 0.18)
    }
    func steam() { noise(duration: 0.35, volume: 0.30) }
    func smoke() { noise(duration: 0.22, volume: 0.24) }
    func dig() {
        noise(duration: 0.18, volume: 0.30)
        tone(freqStart: 240, freqEnd: 130, duration: 0.16, volume: 0.3, square: true)
    }
    func laser() { tone(freqStart: 1800, freqEnd: 500, duration: 0.20, volume: 0.35, square: true) }
    func thruster() {
        noise(duration: 0.30, volume: 0.32)
        tone(freqStart: 140, freqEnd: 320, duration: 0.28, volume: 0.3, square: true)
    }
    func heal() {
        tone(freqStart: 659, freqEnd: 988, duration: 0.25, volume: 0.35)
    }

    // MARK: - Soundtrack: una canción por arena + menú + selección

    func startMusic() {
        start()
        menuMusic = false
        if musicOn { musicStep = 0; return }
        guard started else { return }
        musicOn = true
        musicStep = 0
        musicTimer?.invalidate()
        musicTimer = Timer.scheduledTimer(withTimeInterval: 0.165, repeats: true) { [weak self] _ in
            self?.playMusicStep()
        }
    }

    func startMenuMusic() {
        start()
        theme = 4
        menuMusic = true
        if musicOn { return }
        guard started else { return }
        musicOn = true
        musicStep = 0
        musicTimer?.invalidate()
        musicTimer = Timer.scheduledTimer(withTimeInterval: 0.165, repeats: true) { [weak self] _ in
            self?.playMusicStep()
        }
    }

    func startSelectMusic() {
        start()
        theme = 5
        menuMusic = true
        if musicOn { return }
        guard started else { return }
        musicOn = true
        musicStep = 0
        musicTimer?.invalidate()
        musicTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.playMusicStep()
        }
    }

    func stopMusic() {
        musicOn = false
        musicTimer?.invalidate()
        musicTimer = nil
    }

    private func playMusicStep() {
        // Soundtrack chiptune, loop de 4 compases por tema:
        // 0 Ceiba caribeña (tambor + flauta), 1 Farm country nocturno
        // (banjo suave + grillos), 2 Mina misteriosa (eco/piedra),
        // 3 Cocina jazz alegre (ollas), 4 menú intro, 5 selección MvC.
        let roots: [Double]
        let arp: [[Double]]
        switch theme {
        case 1:
            roots = [98.0, 130.81, 146.83, 98.0]
            arp = [[392.0, 493.88, 587.33, 783.99],
                   [523.25, 659.25, 783.99, 1046.5],
                   [587.33, 739.99, 880.0, 1174.7],
                   [392.0, 493.88, 587.33, 783.99]]
        case 2:
            roots = [82.41, 77.78, 87.31, 73.42]
            arp = [[329.63, 392.0, 311.13, 246.94],
                   [311.13, 370.0, 293.66, 233.08],
                   [349.23, 415.30, 329.63, 261.63],
                   [293.66, 349.23, 277.18, 220.0]]
        case 3:
            roots = [130.81, 174.61, 196.0, 164.81]
            arp = [[523.25, 659.25, 783.99, 659.25],
                   [698.46, 880.0, 1046.5, 880.0],
                   [783.99, 987.77, 1174.7, 987.77],
                   [659.25, 783.99, 1046.5, 783.99]]
        case 4:
            roots = [110.0, 130.81, 98.0, 146.83]
            arp = [[440.0, 523.25, 659.25, 880.0],
                   [523.25, 659.25, 783.99, 1046.5],
                   [392.0, 493.88, 587.33, 783.99],
                   [587.33, 739.99, 880.0, 1174.7]]
        case 5:
            roots = [110.0, 110.0, 130.81, 146.83]
            arp = [[440.0, 440.0, 523.25, 659.25],
                   [440.0, 440.0, 659.25, 880.0],
                   [523.25, 523.25, 659.25, 783.99],
                   [587.33, 587.33, 739.99, 880.0]]
        default:
            roots = [110.0, 87.31, 130.81, 98.0]
            arp = [[440.0, 523.25, 659.25, 880.0],
                   [349.23, 440.0, 523.25, 698.46],
                   [523.25, 659.25, 783.99, 1046.5],
                   [392.0, 493.88, 587.33, 783.99]]
        }
        let bar = (musicStep / 8) % 4
        let beat = musicStep % 8
        // Bajo + percusión temática en los tiempos.
        // Bajo rock continuo en cada tiempo (energia Jump).
        musicTone(freq: roots[bar] * (beat % 4 == 2 ? 1.5 : 1.0),
                  duration: 0.15, volume: beat % 2 == 0 ? 0.30 : 0.20, square: true)
        if beat % 2 == 1 {
            // Lead octava arriba en contratiempo, chiptune DS.
            musicTone(freq: arp[bar][beat % 4] * 2, duration: 0.09,
                      volume: 0.07, square: true)
        }
        if theme == 0 && (beat == 3 || beat == 6) {
            // Tambor caribeño.
            musicTone(freq: 180, duration: 0.09, volume: 0.34, square: true)
        }
        if theme == 1 && beat == 7 {
            // Grillos de la noche en la granja.
            musicTone(freq: 4200, duration: 0.06, volume: 0.05, square: false)
        }
        if theme == 2 && beat == 4 {
            // Golpe de pico/piedra con eco.
            musicTone(freq: 1250, duration: 0.08, volume: 0.16, square: false)
        }
        if theme == 3 && beat % 2 == 1 {
            // Ollas y sartenes como percusión.
            musicTone(freq: beat == 1 ? 1568 : 1319, duration: 0.07, volume: 0.14, square: false)
        }
        if theme == 5 && beat % 2 == 1 {
            musicTone(freq: roots[bar] * 2, duration: 0.1, volume: 0.20, square: true)
        }
        // Melodía/arpegio (flauta suave en Ceiba, banjo en Farm).
        let soft = theme == 0 || theme == 1 || theme == 2
        musicTone(freq: arp[bar][beat % 4], duration: 0.18,
                  volume: soft ? 0.13 : 0.16, square: !soft)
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
