import SpriteKit
import UIKit
import Foundation

// Marcadores del smoke test de CI. Se escriben a un archivo en Documents
// (pixel-smoke.log) ademas de stdout: en el run #3 (2026-12-16) la consola
// de simctl salio vacia y ningun marcador llego, aunque la app seguia viva.
// El archivo en el contenedor es la via robusta; el script lo lee directo.
enum SmokeLog {
    static var enabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--pixel-smoke")
    }
    static var fileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("pixel-smoke.log")
    }
    static func reset() {
        guard enabled, let url = fileURL else { return }
        try? "".write(to: url, atomically: true, encoding: .utf8)
    }
    static func log(_ line: String) {
        guard enabled else { return }
        print(line)
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
        guard let url = fileURL else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data((line + "\n").utf8))
            try? handle.close()
        } else {
            try? (line + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

// Pixel Rumble — Alpha 0.1
// Pelea en plataformas estilo Smash Bros.: porcentaje, empuje que crece
// con el %, ring-out por los 4 lados, doble salto, escudo, esquiva,
// agarre, especiales direccionales y ultimate. Arena La Ceiba, Caona y
// Kukú contra El Quebrantador, ultra pixelado, landscape, touch.

enum Lang { case es, en }
enum FighterKind { case caona, quebrantador }
enum GameMode { case cpu, twoPlayers }
enum ScreenState { case title, selectP1, selectP2, versus, countdown, fight, paused, ended }
enum MatchRule { case stocks, time }

struct AttackDef {
    var damage: CGFloat
    var baseKB: CGFloat
    var kbScale: CGFloat
    var angle: CGFloat          // grados, 0 = hacia el frente, 90 = arriba
    var duration: TimeInterval
    var activeStart: TimeInterval
    var activeEnd: TimeInterval
    var offsetX: CGFloat        // relativo al centro, se multiplica por facing
    var offsetY: CGFloat
    var width: CGFloat
    var height: CGFloat
    var unblockable: Bool = false
    var meteor: Bool = false
}

final class InputState {
    var moveX: CGFloat = 0
    var moveY: CGFloat = 0
    var held: Set<String> = []
    var pressed: [String] = []
    func press(_ name: String) {
        if !held.contains(name) { pressed.append(name) }
        held.insert(name)
    }
    func release(_ name: String) { held.remove(name) }
    func consumePressed() -> [String] {
        let p = pressed
        pressed.removeAll()
        return p
    }
}

final class Fighter {
    let kind: FighterKind
    let player: Int
    let node = SKNode()
    let sprite: SKSpriteNode
    var kukuNode: SKSpriteNode?
    var shadowNode: SKSpriteNode?
    var shieldNode: SKShapeNode?
    var facing: CGFloat = 1
    var vel = CGVector(dx: 0, dy: 0)
    var percent: CGFloat = 0
    var stocks: Int = 3
    var kos: Int = 0
    var falls: Int = 0
    var jumpsLeft: Int = 2
    var onGround = false
    var hitstun: TimeInterval = 0
    var attackTimer: TimeInterval = 0
    var attackDef: AttackDef?
    var attackName: String = ""
    var attackID: Int = 0
    var attackHasHit = false
    var comboStage: Int = 0
    var cooldowns: [String: TimeInterval] = [:]
    var shieldHP: CGFloat = 100
    var shielding = false
    var dodgeTimer: TimeInterval = 0
    var invuln: TimeInterval = 0
    var grabHoldTimer: TimeInterval = 0
    var heldBy: Fighter?
    var rootHoldTimer: TimeInterval = 0
    var charging: TimeInterval = 0
    var reflectTimer: TimeInterval = 0
    var ultCharge: CGFloat = 0
    var respawnTimer: TimeInterval = 0
    var eliminated = false
    var walkCycle: TimeInterval = 0
    var aiTimer: TimeInterval = 0
    var aiMoveX: CGFloat = 0

    var isCaona: Bool { kind == .caona }
    var height: CGFloat { isCaona ? 92 : 138 }
    var width: CGFloat { isCaona ? 62 : 96 }
    var weight: CGFloat { isCaona ? 0.82 : 1.35 }
    var runSpeed: CGFloat { isCaona ? 330 : 215 }
    var airSpeed: CGFloat { isCaona ? 280 : 190 }
    var jumpVel: CGFloat { isCaona ? 760 : 680 }
    var pos: CGPoint {
        get { node.position }
        set { node.position = newValue }
    }
    var feetY: CGFloat { node.position.y - height / 2 }
    var bodyRect: CGRect {
        CGRect(x: node.position.x - width / 2, y: node.position.y - height / 2,
               width: width, height: height)
    }

    init(kind: FighterKind, player: Int) {
        self.kind = kind
        self.player = player
        let tex = kind == .caona ? PixelSprites.caona : PixelSprites.quebrantador
        sprite = SKSpriteNode(texture: tex)
        sprite.texture?.filteringMode = .nearest
        let h: CGFloat = kind == .caona ? 92 : 138
        let aspect = tex.size().width / max(tex.size().height, 1)
        sprite.size = CGSize(width: h * aspect, height: h)
        node.addChild(sprite)
        if kind == .caona {
            let kuku = SKSpriteNode(texture: PixelSprites.kuku)
            kuku.texture?.filteringMode = .nearest
            kuku.size = CGSize(width: 34, height: 29)
            kuku.position = CGPoint(x: -24, y: 30)
            kuku.zPosition = 2
            node.addChild(kuku)
            kukuNode = kuku
        }
    }

    func cooldown(_ name: String) -> TimeInterval { cooldowns[name] ?? 0 }
}

struct Projectile {
    var node: SKSpriteNode
    var vel: CGVector
    var owner: Fighter
    var damage: CGFloat
    var kb: CGFloat
    var kind: String        // "kuku", "cristal"
    var timer: TimeInterval
    var returning: Bool = false
    var stuck: Bool = false
    var hasHit: Bool = false
}

struct Trap {
    var node: SKNode
    var owner: Fighter
    var timer: TimeInterval
    var kind: String        // "raices"
}

final class GameScene: SKScene {

    // Estado general
    var lang: Lang = .es
    var mode: GameMode = .cpu
    var screen: ScreenState = .title
    var rule: MatchRule = .stocks
    var difficulty: Int = 1          // 0 fácil, 1 normal, 2 difícil
    var p1Kind: FighterKind = .caona
    var p2Kind: FighterKind = .quebrantador
    var safeInsets = UIEdgeInsets.zero
    var smokeMode = false
    var smokeTimer: TimeInterval = 0
    var smokeStep = 0

    // Mundo
    let worldNode = SKNode()
    let hudNode = SKNode()
    let controlsNode = SKNode()
    let overlayNode = SKNode()
    var platforms: [CGRect] = []
    var mainPlatform = CGRect.zero
    var fighters: [Fighter] = []
    var projectiles: [Projectile] = []
    var traps: [Trap] = []
    var inputs: [InputState] = [InputState(), InputState()]
    var matchTimer: TimeInterval = 120
    var countdownTimer: TimeInterval = 0
    var countdownShown: Int = 99
    var winnerText: String = ""
    var lastTime: TimeInterval = 0
    var attackCounter: Int = 0
    var ultSequence: (fighter: Fighter, timer: TimeInterval, hitsDone: Int)?

    // UI
    var menuButtons: [(rect: CGRect, action: String)] = []
    var hudLabels: [SKLabelNode] = []
    var hudStockLabels: [SKLabelNode] = []
    var hudUltBars: [SKShapeNode] = []
    var timerLabel: SKLabelNode?
    var announceLabel: SKLabelNode?
    var touchRoles: [ObjectIdentifier: String] = [:]
    var joystickBase: [CGPoint] = [.zero, .zero]
    var joystickKnobs: [SKShapeNode?] = [nil, nil]
    var ultButtons: [SKShapeNode?] = [nil, nil]

    var W: CGFloat { size.width }
    var H: CGFloat { size.height }
    let gravity: CGFloat = -1900

    func t(_ es: String, _ en: String) -> String { lang == .es ? es : en }

    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.16, green: 0.08, blue: 0.28, alpha: 1)
        addChild(worldNode)
        hudNode.zPosition = 500
        addChild(hudNode)
        controlsNode.zPosition = 600
        addChild(controlsNode)
        overlayNode.zPosition = 1000
        addChild(overlayNode)
        smokeMode = SmokeLog.enabled
        SoundEngine.shared.start()
        buildArena()
        showTitle()
        if smokeMode {
            SmokeLog.log(screen == .title ? "PIXEL_SMOKE menu ok" : "PIXEL_SMOKE FALLO menu")
            // Entra directo a una pelea contra CPU para el smoke test.
            mode = .cpu
            p1Kind = .caona
            p2Kind = .quebrantador
            startMatch()
            SmokeLog.log(fighters.count == 2 && (screen == .countdown || screen == .fight) ? "PIXEL_SMOKE pelea ok" : "PIXEL_SMOKE FALLO pelea")
        }
    }

    func applySafeAreaInsets(_ insets: UIEdgeInsets) {
        if insets == safeInsets { return }
        safeInsets = insets
        if screen == .title { showTitle() }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        if W < 300 || H < 150 { return }
        buildArena()
        switch screen {
        case .title: showTitle()
        case .selectP1: showSelect(player: 0)
        case .selectP2: showSelect(player: 1)
        case .versus: showVersus()
        case .paused: showPause()
        case .ended: showEnd()
        case .countdown, .fight:
            layoutControls()
            layoutHUD()
        }
    }

    // MARK: - Arena La Ceiba (fondo dibujado en código, sin personajes)

    func buildArena() {
        worldNode.removeAllChildren()
        // Bandas de atardecer ultra pixeladas.
        let bands: [(CGFloat, SKColor)] = [
            (1.00, SKColor(red: 0.23, green: 0.10, blue: 0.45, alpha: 1)),
            (0.86, SKColor(red: 0.45, green: 0.14, blue: 0.55, alpha: 1)),
            (0.74, SKColor(red: 0.72, green: 0.22, blue: 0.52, alpha: 1)),
            (0.63, SKColor(red: 0.92, green: 0.35, blue: 0.38, alpha: 1)),
            (0.53, SKColor(red: 0.98, green: 0.55, blue: 0.24, alpha: 1)),
            (0.44, SKColor(red: 1.00, green: 0.72, blue: 0.28, alpha: 1)),
            (0.36, SKColor(red: 0.55, green: 0.30, blue: 0.55, alpha: 1)),
            (0.28, SKColor(red: 0.25, green: 0.22, blue: 0.55, alpha: 1)),
            (0.00, SKColor(red: 0.13, green: 0.16, blue: 0.42, alpha: 1)),
        ]
        for i in 0..<bands.count {
            let top = bands[i].0 * H
            let bottom = i + 1 < bands.count ? bands[i + 1].0 * H : 0
            let rect = SKSpriteNode(color: bands[i].1,
                                    size: CGSize(width: W + 4, height: top - bottom + 2))
            rect.position = CGPoint(x: W / 2, y: (top + bottom) / 2)
            rect.zPosition = -100
            worldNode.addChild(rect)
        }
        // Sol pixelado.
        let sun = SKSpriteNode(color: SKColor(red: 1, green: 0.85, blue: 0.35, alpha: 1),
                               size: CGSize(width: H * 0.20, height: H * 0.20))
        sun.position = CGPoint(x: W * 0.50, y: H * 0.47)
        sun.zPosition = -95
        worldNode.addChild(sun)
        // Mar con brillos.
        for i in 0..<26 {
            let w = CGFloat(18 + (i * 37) % 46)
            let glint = SKSpriteNode(color: SKColor(red: 1, green: 0.62, blue: 0.30, alpha: 0.75),
                                     size: CGSize(width: w, height: 4))
            glint.position = CGPoint(x: W * 0.30 + CGFloat((i * 53) % Int(max(W * 0.4, 60))),
                                     y: H * 0.20 + CGFloat((i * 29) % Int(max(H * 0.16, 20))))
            glint.zPosition = -94
            worldNode.addChild(glint)
        }
        // Silueta de la Ceiba a la izquierda: tronco, raíces y copa.
        let trunkColor = SKColor(red: 0.20, green: 0.11, blue: 0.07, alpha: 1)
        let leafColor = SKColor(red: 0.08, green: 0.22, blue: 0.12, alpha: 1)
        let trunk = SKSpriteNode(color: trunkColor, size: CGSize(width: W * 0.075, height: H * 0.78))
        trunk.position = CGPoint(x: W * 0.085, y: H * 0.55)
        trunk.zPosition = -90
        worldNode.addChild(trunk)
        for i in 0..<5 {
            let root = SKSpriteNode(color: trunkColor,
                                    size: CGSize(width: W * 0.035, height: H * 0.30))
            root.position = CGPoint(x: W * (0.045 + CGFloat(i) * 0.022), y: H * 0.30)
            root.zRotation = CGFloat(i - 2) * 0.22
            root.zPosition = -90
            worldNode.addChild(root)
        }
        for i in 0..<9 {
            let leaf = SKSpriteNode(color: leafColor,
                                    size: CGSize(width: W * 0.11, height: H * 0.13))
            leaf.position = CGPoint(x: W * (0.02 + CGFloat(i % 3) * 0.075),
                                    y: H * (0.86 + CGFloat(i / 3) * 0.07))
            leaf.zPosition = -89
            worldNode.addChild(leaf)
        }
        // Plataformas: principal piedra/oro, 2 laterales, 1 alta central.
        let mainW = min(W * 0.74, 820)
        let mainTop = H * 0.30
        mainPlatform = CGRect(x: (W - mainW) / 2, y: mainTop - 26, width: mainW, height: 26)
        let sideW = mainW * 0.24
        let left = CGRect(x: W / 2 - mainW * 0.42, y: H * 0.56, width: sideW, height: 16)
        let right = CGRect(x: W / 2 + mainW * 0.42 - sideW, y: H * 0.56, width: sideW, height: 16)
        let top = CGRect(x: W / 2 - sideW / 2, y: H * 0.78, width: sideW, height: 16)
        platforms = [mainPlatform, left, right, top]
        drawPlatform(mainPlatform, main: true)
        drawPlatform(left, main: false)
        drawPlatform(right, main: false)
        drawPlatform(top, main: false)
        // Reponer luchadores si ya existían (cambio de tamaño).
        for f in fighters { worldNode.addChild(f.node) }
        for p in projectiles { worldNode.addChild(p.node) }
        for tr in traps { worldNode.addChild(tr.node) }
    }

    func drawPlatform(_ rect: CGRect, main: Bool) {
        let stone = SKColor(red: 0.36, green: 0.30, blue: 0.34, alpha: 1)
        let stoneDark = SKColor(red: 0.24, green: 0.20, blue: 0.24, alpha: 1)
        let gold = SKColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 1)
        let moss = SKColor(red: 0.22, green: 0.48, blue: 0.22, alpha: 1)
        let body = SKSpriteNode(color: stone, size: rect.size)
        body.position = CGPoint(x: rect.midX, y: rect.midY)
        body.zPosition = -50
        worldNode.addChild(body)
        let trim = SKSpriteNode(color: gold, size: CGSize(width: rect.width, height: 5))
        trim.position = CGPoint(x: rect.midX, y: rect.maxY - 2)
        trim.zPosition = -49
        worldNode.addChild(trim)
        let mossTop = SKSpriteNode(color: moss, size: CGSize(width: rect.width, height: 4))
        mossTop.position = CGPoint(x: rect.midX, y: rect.maxY + 1)
        mossTop.zPosition = -49
        worldNode.addChild(mossTop)
        if main {
            // Bloques de piedra y glifos dorados en el frente.
            let blocks = max(Int(rect.width / 64), 4)
            for i in 0..<blocks {
                let x = rect.minX + rect.width * (CGFloat(i) + 0.5) / CGFloat(blocks)
                let glyph = SKSpriteNode(color: i % 2 == 0 ? gold : stoneDark,
                                         size: CGSize(width: 18, height: 12))
                glyph.position = CGPoint(x: x, y: rect.midY - 2)
                glyph.zPosition = -48
                worldNode.addChild(glyph)
            }
            // Piedra que cuelga bajo la plataforma principal.
            let under = SKSpriteNode(color: stoneDark,
                                     size: CGSize(width: rect.width * 0.55, height: H * 0.10))
            under.position = CGPoint(x: rect.midX, y: rect.minY - H * 0.05)
            under.zPosition = -51
            worldNode.addChild(under)
        }
    }

    // MARK: - Helpers de UI

    func label(_ text: String, size: CGFloat, color: SKColor = .white) -> SKLabelNode {
        let l = SKLabelNode(fontNamed: "PressStart2P-Regular")
        l.text = text
        l.fontSize = size
        l.fontColor = color
        l.horizontalAlignmentMode = .center
        l.verticalAlignmentMode = .center
        return l
    }

    func panel(width: CGFloat, height: CGFloat, at center: CGPoint) -> SKShapeNode {
        let p = SKShapeNode(rectOf: CGSize(width: width, height: height), cornerRadius: 14)
        p.fillColor = SKColor(red: 0.10, green: 0.07, blue: 0.20, alpha: 0.92)
        p.strokeColor = SKColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 1)
        p.lineWidth = 3
        p.position = center
        return p
    }

    @discardableResult
    func menuButton(_ text: String, at center: CGPoint, width: CGFloat, height: CGFloat,
                    action: String, fontSize: CGFloat = 17,
                    fill: SKColor = SKColor(red: 0.28, green: 0.16, blue: 0.48, alpha: 0.95)) -> SKShapeNode {
        let b = SKShapeNode(rectOf: CGSize(width: width, height: height), cornerRadius: 10)
        b.fillColor = fill
        b.strokeColor = SKColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 1)
        b.lineWidth = 2.5
        b.position = center
        let l = label(text, size: fontSize)
        b.addChild(l)
        overlayNode.addChild(b)
        menuButtons.append((CGRect(x: center.x - width / 2, y: center.y - height / 2,
                                   width: width, height: height), action))
        return b
    }

    func clearOverlay() {
        overlayNode.removeAllChildren()
        menuButtons.removeAll()
    }

    // MARK: - Pantallas

    func showTitle() {
        screen = .title
        clearOverlay()
        controlsNode.removeAllChildren()
        hudNode.removeAllChildren()
        hudLabels = []; hudStockLabels = []; hudUltBars = []; timerLabel = nil
        for f in fighters { f.node.removeFromParent() }
        fighters = []
        for p in projectiles { p.node.removeFromParent() }
        projectiles = []
        for tr in traps { tr.node.removeFromParent() }
        traps = []
        SoundEngine.shared.stopMusic()

        let title = label("PIXEL RUMBLE", size: min(W * 0.052, 46),
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.84)
        overlayNode.addChild(title)
        let sub = label(t("ALPHA 0.1 · LA CEIBA", "ALPHA 0.1 · THE CEIBA"), size: 13,
                        color: SKColor(red: 0.95, green: 0.85, blue: 1, alpha: 1))
        sub.position = CGPoint(x: W / 2, y: H * 0.84 - 38)
        overlayNode.addChild(sub)

        // Los dos luchadores flanqueando el menú.
        let caona = SKSpriteNode(texture: PixelSprites.caona)
        caona.texture?.filteringMode = .nearest
        caona.size = CGSize(width: 92 * 30.0 / 38.0, height: 92)
        caona.position = CGPoint(x: W * 0.16, y: mainPlatform.maxY + 46)
        overlayNode.addChild(caona)
        let kuku = SKSpriteNode(texture: PixelSprites.kuku)
        kuku.texture?.filteringMode = .nearest
        kuku.size = CGSize(width: 34, height: 29)
        kuku.position = CGPoint(x: W * 0.16 - 24, y: mainPlatform.maxY + 76)
        overlayNode.addChild(kuku)
        let queb = SKSpriteNode(texture: PixelSprites.quebrantador)
        queb.texture?.filteringMode = .nearest
        queb.size = CGSize(width: 138 * 30.0 / 35.0, height: 138)
        queb.position = CGPoint(x: W * 0.84, y: mainPlatform.maxY + 69)
        queb.xScale = -1
        overlayNode.addChild(queb)

        let bw = min(W * 0.36, 340)
        menuButton(t("VS CPU", "VS CPU"), at: CGPoint(x: W / 2, y: H * 0.58),
                   width: bw, height: 54, action: "mode_cpu")
        menuButton(t("VS 2 JUGADORES", "VS 2 PLAYERS"), at: CGPoint(x: W / 2, y: H * 0.58 - 68),
                   width: bw, height: 54, action: "mode_2p")
        menuButton(lang == .es ? "IDIOMA: ESPAÑOL" : "LANGUAGE: ENGLISH",
                   at: CGPoint(x: W / 2, y: H * 0.58 - 136),
                   width: bw, height: 46, action: "lang", fontSize: 13)
    }

    func showSelect(player: Int) {
        screen = player == 0 ? .selectP1 : .selectP2
        clearOverlay()
        let who = mode == .cpu && player == 1
            ? t("ELIGE AL RIVAL (CPU)", "CHOOSE THE RIVAL (CPU)")
            : t("JUGADOR \(player + 1): ELIGE", "PLAYER \(player + 1): CHOOSE")
        let title = label(who, size: 22, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.88)
        overlayNode.addChild(title)

        // Tarjetas de los 2 jugables + siluetas "?" de futuros desbloqueables.
        let cardW = min(W * 0.20, 190)
        let cardH = H * 0.52
        let totalW = cardW * 6 + 14 * 5
        var x = W / 2 - totalW / 2 + cardW / 2
        let y = H * 0.52
        let kinds: [(FighterKind?, String)] = [
            (.caona, "CAONA Y KUKÚ"),
            (.quebrantador, "EL QUEBRANTADOR"),
            (nil, "?"), (nil, "?"), (nil, "?"), (nil, "?"),
        ]
        for (kind, name) in kinds {
            let card = panel(width: cardW, height: cardH, at: CGPoint(x: x, y: y))
            if kind == nil {
                card.fillColor = SKColor(red: 0.06, green: 0.05, blue: 0.12, alpha: 0.95)
            }
            overlayNode.addChild(card)
            if let kind = kind {
                let tex = kind == .caona ? PixelSprites.caona : PixelSprites.quebrantador
                let sprite = SKSpriteNode(texture: tex)
                sprite.texture?.filteringMode = .nearest
                let sh = cardH * 0.62
                sprite.size = CGSize(width: sh * tex.size().width / max(tex.size().height, 1), height: sh)
                sprite.position = CGPoint(x: x, y: y + cardH * 0.10)
                overlayNode.addChild(sprite)
                if kind == .caona {
                    let kuku = SKSpriteNode(texture: PixelSprites.kuku)
                    kuku.texture?.filteringMode = .nearest
                    kuku.size = CGSize(width: 30, height: 26)
                    kuku.position = CGPoint(x: x - cardW * 0.22, y: y + cardH * 0.28)
                    overlayNode.addChild(kuku)
                }
                let nameLabel = label(name, size: name.count > 12 ? 10 : 12)
                nameLabel.position = CGPoint(x: x, y: y - cardH / 2 + 24)
                overlayNode.addChild(nameLabel)
                menuButtons.append((CGRect(x: x - cardW / 2, y: y - cardH / 2,
                                           width: cardW, height: cardH),
                                    kind == .caona ? "pick_caona" : "pick_queb"))
            } else {
                let q = label("?", size: 44, color: SKColor(red: 0.45, green: 0.40, blue: 0.60, alpha: 1))
                q.position = CGPoint(x: x, y: y + 8)
                overlayNode.addChild(q)
                let soon = label(t("PRONTO", "SOON"), size: 10,
                                 color: SKColor(red: 0.55, green: 0.50, blue: 0.70, alpha: 1))
                soon.position = CGPoint(x: x, y: y - cardH / 2 + 24)
                overlayNode.addChild(soon)
            }
            x += cardW + 14
        }
        menuButton(t("ATRÁS", "BACK"), at: CGPoint(x: W / 2, y: H * 0.13),
                   width: 180, height: 46, action: "back_title", fontSize: 14)
    }

    func fighterName(_ kind: FighterKind) -> String {
        kind == .caona ? "CAONA Y KUKÚ" : "EL QUEBRANTADOR"
    }

    func showVersus() {
        screen = .versus
        clearOverlay()
        let title = label(t("CONFIGURA LA PELEA", "MATCH SETUP"), size: 22,
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.88)
        overlayNode.addChild(title)
        let vs = label("\(fighterName(p1Kind))  VS  \(fighterName(p2Kind))", size: 15)
        vs.position = CGPoint(x: W / 2, y: H * 0.76)
        overlayNode.addChild(vs)

        let bw = min(W * 0.42, 400)
        let ruleText = rule == .stocks
            ? t("REGLA: 3 VIDAS", "RULE: 3 STOCKS")
            : t("REGLA: 2 MINUTOS", "RULE: 2 MINUTES")
        menuButton(ruleText, at: CGPoint(x: W / 2, y: H * 0.60),
                   width: bw, height: 50, action: "rule", fontSize: 15)
        if mode == .cpu {
            let diffNames = [t("FÁCIL", "EASY"), t("NORMAL", "NORMAL"), t("DIFÍCIL", "HARD")]
            menuButton(t("CPU: ", "CPU: ") + diffNames[difficulty],
                       at: CGPoint(x: W / 2, y: H * 0.60 - 64),
                       width: bw, height: 50, action: "difficulty", fontSize: 15)
        }
        menuButton(t("¡A PELEAR!", "FIGHT!"), at: CGPoint(x: W / 2, y: H * 0.30),
                   width: bw, height: 60, action: "start", fontSize: 20,
                   fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
        menuButton(t("ATRÁS", "BACK"), at: CGPoint(x: W / 2, y: H * 0.30 - 72),
                   width: 180, height: 44, action: "back_select", fontSize: 13)
    }

    func showPause() {
        screen = .paused
        clearOverlay()
        let dim = SKSpriteNode(color: SKColor.black.withAlphaComponent(0.55),
                               size: CGSize(width: W, height: H))
        dim.position = CGPoint(x: W / 2, y: H / 2)
        overlayNode.addChild(dim)
        let pw = min(W * 0.44, 420)
        let ph = min(H * 0.78, 330)
        overlayNode.addChild(panel(width: pw, height: ph, at: CGPoint(x: W / 2, y: H / 2)))
        let title = label(t("PAUSA", "PAUSED"), size: 24,
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H / 2 + ph / 2 - 44)
        overlayNode.addChild(title)
        let bw = pw * 0.78
        menuButton(t("SEGUIR", "RESUME"), at: CGPoint(x: W / 2, y: H / 2 + 52),
                   width: bw, height: 52, action: "resume", fontSize: 16)
        menuButton(t("REINICIAR", "RESTART"), at: CGPoint(x: W / 2, y: H / 2 - 14),
                   width: bw, height: 52, action: "restart", fontSize: 16)
        menuButton(t("SALIR", "QUIT"), at: CGPoint(x: W / 2, y: H / 2 - 80),
                   width: bw, height: 52, action: "quit", fontSize: 16)
    }

    func showEnd() {
        screen = .ended
        clearOverlay()
        controlsNode.removeAllChildren()
        SoundEngine.shared.stopMusic()
        let dim = SKSpriteNode(color: SKColor.black.withAlphaComponent(0.45),
                               size: CGSize(width: W, height: H))
        dim.position = CGPoint(x: W / 2, y: H / 2)
        overlayNode.addChild(dim)
        let pw = min(W * 0.56, 560)
        let ph = min(H * 0.80, 340)
        overlayNode.addChild(panel(width: pw, height: ph, at: CGPoint(x: W / 2, y: H / 2)))
        let title = label(winnerText, size: 21,
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H / 2 + ph / 2 - 48)
        overlayNode.addChild(title)
        if fighters.count == 2 {
            let stats = label("P1  KO \(fighters[0].kos) · \(t("CAÍDAS", "FALLS")) \(fighters[0].falls)      P2  KO \(fighters[1].kos) · \(t("CAÍDAS", "FALLS")) \(fighters[1].falls)",
                              size: 12)
            stats.position = CGPoint(x: W / 2, y: H / 2 + 40)
            overlayNode.addChild(stats)
        }
        let bw = pw * 0.72
        menuButton(t("REVANCHA", "REMATCH"), at: CGPoint(x: W / 2, y: H / 2 - 24),
                   width: bw, height: 54, action: "rematch", fontSize: 17,
                   fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
        menuButton(t("MENÚ", "MENU"), at: CGPoint(x: W / 2, y: H / 2 - 94),
                   width: bw, height: 50, action: "quit", fontSize: 15)
    }

    func handleMenuAction(_ action: String) {
        SoundEngine.shared.start()
        SoundEngine.shared.select()
        switch action {
        case "mode_cpu":
            mode = .cpu
            showSelect(player: 0)
        case "mode_2p":
            mode = .twoPlayers
            showSelect(player: 0)
        case "lang":
            lang = lang == .es ? .en : .es
            showTitle()
        case "pick_caona", "pick_queb":
            let kind: FighterKind = action == "pick_caona" ? .caona : .quebrantador
            if screen == .selectP1 {
                p1Kind = kind
                showSelect(player: 1)
            } else {
                p2Kind = kind
                showVersus()
            }
        case "back_title":
            showTitle()
        case "back_select":
            showSelect(player: 1)
        case "rule":
            rule = rule == .stocks ? .time : .stocks
            showVersus()
        case "difficulty":
            difficulty = (difficulty + 1) % 3
            showVersus()
        case "start", "rematch", "restart":
            startMatch()
        case "resume":
            clearOverlay()
            screen = .fight
        case "quit":
            showTitle()
        default:
            break
        }
    }

    // MARK: - Pelea: arranque, HUD y controles

    func startMatch() {
        clearOverlay()
        for f in fighters { f.node.removeFromParent() }
        for p in projectiles { p.node.removeFromParent() }
        for tr in traps { tr.node.removeFromParent() }
        projectiles = []
        traps = []
        inputs = [InputState(), InputState()]
        ultSequence = nil
        matchTimer = 120

        let f1 = Fighter(kind: p1Kind, player: 0)
        let f2 = Fighter(kind: p2Kind, player: 1)
        f1.pos = CGPoint(x: W / 2 - mainPlatform.width * 0.28,
                         y: mainPlatform.maxY + f1.height / 2)
        f2.pos = CGPoint(x: W / 2 + mainPlatform.width * 0.28,
                         y: mainPlatform.maxY + f2.height / 2)
        f1.facing = 1
        f2.facing = -1
        if rule == .stocks {
            f1.stocks = 3
            f2.stocks = 3
        }
        fighters = [f1, f2]
        for f in fighters {
            f.node.zPosition = 10
            worldNode.addChild(f.node)
            updateFighterVisual(f, dt: 0)
        }
        layoutHUD()
        layoutControls()
        screen = .countdown
        countdownTimer = 3.6
        countdownShown = 99
        SoundEngine.shared.start()
        SoundEngine.shared.startMusic()
    }

    func layoutHUD() {
        hudNode.removeAllChildren()
        hudLabels = []
        hudStockLabels = []
        hudUltBars = []
        let names = [fighterName(p1Kind), fighterName(p2Kind)]
        let colors = [SKColor(red: 1, green: 0.55, blue: 0.35, alpha: 1),
                      SKColor(red: 0.72, green: 0.55, blue: 1, alpha: 1)]
        for i in 0..<2 {
            let x = i == 0 ? W * 0.24 : W * 0.76
            let name = label("P\(i + 1) \(names[i])", size: 11, color: colors[i])
            name.position = CGPoint(x: x, y: H - 26)
            hudNode.addChild(name)
            let pct = label("0%", size: 30, color: .white)
            pct.position = CGPoint(x: x, y: H - 58)
            hudNode.addChild(pct)
            hudLabels.append(pct)
            let stocks = label("", size: 13, color: colors[i])
            stocks.position = CGPoint(x: x, y: H - 88)
            hudNode.addChild(stocks)
            hudStockLabels.append(stocks)
            // Barra de ultimate.
            let barBg = SKShapeNode(rectOf: CGSize(width: 150, height: 12), cornerRadius: 5)
            barBg.fillColor = SKColor.black.withAlphaComponent(0.55)
            barBg.strokeColor = SKColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 1)
            barBg.lineWidth = 1.5
            barBg.position = CGPoint(x: x, y: H - 108)
            hudNode.addChild(barBg)
            let bar = SKShapeNode(rectOf: CGSize(width: 146, height: 8), cornerRadius: 4)
            bar.fillColor = SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1)
            bar.strokeColor = .clear
            bar.position = CGPoint(x: x, y: H - 108)
            bar.xScale = 0.001
            hudNode.addChild(bar)
            hudUltBars.append(bar)
        }
        if rule == .time {
            let tl = label("2:00", size: 20, color: .white)
            tl.position = CGPoint(x: W / 2, y: H - 34)
            hudNode.addChild(tl)
            timerLabel = tl
        } else {
            timerLabel = nil
        }
        let ann = label("", size: 44, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        ann.position = CGPoint(x: W / 2, y: H * 0.62)
        ann.zPosition = 50
        hudNode.addChild(ann)
        announceLabel = ann
        updateHUD()
    }

    func updateHUD() {
        guard fighters.count == 2, hudLabels.count == 2 else { return }
        for i in 0..<2 {
            let f = fighters[i]
            hudLabels[i].text = "\(Int(f.percent))%"
            let heat = min(f.percent / 150, 1)
            hudLabels[i].fontColor = SKColor(red: 1, green: 1 - heat * 0.75,
                                             blue: 1 - heat * 0.85, alpha: 1)
            if rule == .stocks {
                hudStockLabels[i].text = String(repeating: "● ", count: max(f.stocks, 0))
            } else {
                hudStockLabels[i].text = "KO \(f.kos)"
            }
            if i < hudUltBars.count {
                hudUltBars[i].xScale = max(min(f.ultCharge / 100, 1), 0.001)
            }
            if let ult = ultButtons[i] {
                ult.isHidden = f.ultCharge < 100
            }
        }
        if let tl = timerLabel {
            let total = max(Int(matchTimer), 0)
            tl.text = String(format: "%d:%02d", total / 60, total % 60)
        }
    }

    func layoutControls() {
        controlsNode.removeAllChildren()
        joystickKnobs = [nil, nil]
        ultButtons = [nil, nil]
        // Botón de pausa arriba al centro, siempre accesible en pelea.
        let pause = SKShapeNode(rectOf: CGSize(width: 52, height: 40), cornerRadius: 9)
        pause.fillColor = SKColor.black.withAlphaComponent(0.45)
        pause.strokeColor = SKColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 0.9)
        pause.lineWidth = 2
        pause.position = CGPoint(x: W / 2, y: H - 34)
        pause.name = "pause_button"
        let pl = label("❚❚", size: 15)
        pause.addChild(pl)
        controlsNode.addChild(pause)

        if mode == .cpu {
            layoutPlayerControls(player: 0, joystickCenter: CGPoint(x: 96 + safeInsets.left, y: 92),
                                 buttonsCenter: CGPoint(x: W - 118 - safeInsets.right, y: 96),
                                 scale: 1.0)
        } else {
            // 2P mismo equipo: P1 mitad izquierda, P2 mitad derecha.
            layoutPlayerControls(player: 0, joystickCenter: CGPoint(x: 74 + safeInsets.left, y: 80),
                                 buttonsCenter: CGPoint(x: W * 0.36, y: 84), scale: 0.82)
            layoutPlayerControls(player: 1, joystickCenter: CGPoint(x: W - 74 - safeInsets.right, y: 80),
                                 buttonsCenter: CGPoint(x: W * 0.64, y: 84), scale: 0.82)
        }
    }

    func layoutPlayerControls(player: Int, joystickCenter: CGPoint,
                              buttonsCenter: CGPoint, scale: CGFloat) {
        joystickBase[player] = joystickCenter
        let base = SKShapeNode(circleOfRadius: 52 * scale)
        base.fillColor = SKColor.black.withAlphaComponent(0.30)
        base.strokeColor = SKColor.white.withAlphaComponent(0.55)
        base.lineWidth = 2
        base.position = joystickCenter
        base.name = "joy_\(player)"
        controlsNode.addChild(base)
        let knob = SKShapeNode(circleOfRadius: 24 * scale)
        knob.fillColor = SKColor.white.withAlphaComponent(0.45)
        knob.strokeColor = SKColor.white.withAlphaComponent(0.8)
        knob.lineWidth = 2
        knob.position = joystickCenter
        knob.name = "joyknob_\(player)"
        controlsNode.addChild(knob)
        joystickKnobs[player] = knob

        let defs: [(String, String, CGFloat, CGFloat, CGFloat, SKColor)] = [
            // nombre, texto, dx, dy, radio, color
            ("a", "A", 52, -6, 34, SKColor(red: 0.85, green: 0.25, blue: 0.25, alpha: 0.55)),
            ("b", "B", -34, 34, 30, SKColor(red: 0.25, green: 0.45, blue: 0.95, alpha: 0.55)),
            ("jump", "↑", 30, 58, 28, SKColor(red: 0.25, green: 0.80, blue: 0.40, alpha: 0.55)),
            ("shield", t("ESC", "SHD"), -52, -38, 27, SKColor(red: 0.95, green: 0.80, blue: 0.25, alpha: 0.55)),
            ("grab", t("AGR", "GRB"), 44, -58, 24, SKColor(red: 0.70, green: 0.40, blue: 0.95, alpha: 0.55)),
        ]
        for (name, text, dx, dy, radius, color) in defs {
            let btn = SKShapeNode(circleOfRadius: radius * scale)
            btn.fillColor = color
            btn.strokeColor = SKColor.white.withAlphaComponent(0.75)
            btn.lineWidth = 2
            btn.position = CGPoint(x: buttonsCenter.x + dx * scale,
                                   y: buttonsCenter.y + dy * scale)
            btn.name = "btn_\(player)_\(name)"
            let l = label(text, size: text.count > 1 ? 11 : 20)
            btn.addChild(l)
            controlsNode.addChild(btn)
        }
        // Ultimate: aparece solo con la barra llena.
        let ult = SKShapeNode(circleOfRadius: 30 * scale)
        ult.fillColor = SKColor(red: 1, green: 0.72, blue: 0.10, alpha: 0.85)
        ult.strokeColor = .white
        ult.lineWidth = 3
        ult.position = CGPoint(x: buttonsCenter.x - 6 * scale,
                               y: buttonsCenter.y + 104 * scale)
        ult.name = "btn_\(player)_ult"
        let ul = label("ULT", size: 12, color: SKColor(red: 0.25, green: 0.10, blue: 0, alpha: 1))
        ult.addChild(ul)
        ult.isHidden = true
        controlsNode.addChild(ult)
        ultButtons[player] = ult
    }

    // MARK: - Táctil

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        SoundEngine.shared.start()
        for touch in touches {
            let loc = touch.location(in: self)
            let id = ObjectIdentifier(touch)
            if screen == .fight || screen == .countdown {
                if abs(loc.x - W / 2) < 34 && loc.y > H - 62 {
                    if screen == .fight { showPause() }
                    touchRoles[id] = "pause"
                    continue
                }
                // ¿Botón de control?
                var handled = false
                for node in controlsNode.children {
                    guard let name = node.name, name.hasPrefix("btn_") else { continue }
                    if node.isHidden { continue }
                    let r: CGFloat = 46
                    if hypot(loc.x - node.position.x, loc.y - node.position.y) < r {
                        let parts = name.split(separator: "_")
                        if parts.count == 3, let player = Int(parts[1]) {
                            inputs[player].press(String(parts[2]))
                            touchRoles[id] = name
                            handled = true
                        }
                        break
                    }
                }
                if handled { continue }
                // ¿Joystick? Zona amplia alrededor de la base de cada jugador.
                let players = mode == .cpu ? [0] : [0, 1]
                for player in players {
                    let base = joystickBase[player]
                    if hypot(loc.x - base.x, loc.y - base.y) < 110 {
                        touchRoles[id] = "joy_\(player)"
                        updateJoystick(player: player, at: loc)
                        handled = true
                        break
                    }
                }
                if handled { continue }
            } else {
                for button in menuButtons where button.rect.contains(loc) {
                    touchRoles[id] = "menu"
                    handleMenuAction(button.action)
                    break
                }
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let role = touchRoles[id], role.hasPrefix("joy_") else { continue }
            if let player = Int(role.dropFirst(4)) {
                updateJoystick(player: player, at: touch.location(in: self))
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouches(touches)
    }

    func endTouches(_ touches: Set<UITouch>) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let role = touchRoles[id] else { continue }
            touchRoles.removeValue(forKey: id)
            if role.hasPrefix("btn_") {
                let parts = role.split(separator: "_")
                if parts.count == 3, let player = Int(parts[1]) {
                    inputs[player].release(String(parts[2]))
                }
            } else if role.hasPrefix("joy_"), let player = Int(role.dropFirst(4)) {
                inputs[player].moveX = 0
                inputs[player].moveY = 0
                joystickKnobs[player]?.position = joystickBase[player]
            }
        }
    }

    func updateJoystick(player: Int, at loc: CGPoint) {
        let base = joystickBase[player]
        var dx = loc.x - base.x
        var dy = loc.y - base.y
        let dist = hypot(dx, dy)
        let maxDist: CGFloat = 46
        if dist > maxDist {
            dx = dx / dist * maxDist
            dy = dy / dist * maxDist
        }
        joystickKnobs[player]?.position = CGPoint(x: base.x + dx, y: base.y + dy)
        inputs[player].moveX = dx / maxDist
        inputs[player].moveY = dy / maxDist
        if abs(inputs[player].moveX) < 0.18 { inputs[player].moveX = 0 }
        if abs(inputs[player].moveY) < 0.18 { inputs[player].moveY = 0 }
    }

    // MARK: - Ataques (movesets de la especificación)

    func attackDef(for f: Fighter, name: String) -> AttackDef? {
        let caona = f.isCaona
        switch name {
        case "neutralA":
            if caona {
                let stage = f.comboStage
                return AttackDef(damage: stage == 2 ? 6 : 4, baseKB: stage == 2 ? 260 : 120,
                                 kbScale: 2.2, angle: 25, duration: 0.28,
                                 activeStart: 0.05, activeEnd: 0.18,
                                 offsetX: 52, offsetY: 8, width: 56, height: 60)
            }
            return AttackDef(damage: 11, baseKB: 300, kbScale: 3.0, angle: 30,
                             duration: 0.48, activeStart: 0.14, activeEnd: 0.30,
                             offsetX: 72, offsetY: 14, width: 76, height: 84)
        case "sideA":
            if caona {
                return AttackDef(damage: 8, baseKB: 330, kbScale: 3.4, angle: 32,
                                 duration: 0.42, activeStart: 0.10, activeEnd: 0.26,
                                 offsetX: 62, offsetY: 6, width: 72, height: 66)
            }
            return AttackDef(damage: 16, baseKB: 430, kbScale: 4.4, angle: 28,
                             duration: 0.62, activeStart: 0.20, activeEnd: 0.38,
                             offsetX: 80, offsetY: 10, width: 82, height: 92)
        case "upA":
            if caona {
                return AttackDef(damage: 7, baseKB: 340, kbScale: 3.2, angle: 85,
                                 duration: 0.40, activeStart: 0.08, activeEnd: 0.24,
                                 offsetX: 10, offsetY: 66, width: 84, height: 56)
            }
            return AttackDef(damage: 13, baseKB: 400, kbScale: 3.8, angle: 88,
                             duration: 0.55, activeStart: 0.16, activeEnd: 0.34,
                             offsetX: 8, offsetY: 92, width: 96, height: 66)
        case "downA":
            if caona {
                return AttackDef(damage: 6, baseKB: 240, kbScale: 2.4, angle: 18,
                                 duration: 0.40, activeStart: 0.10, activeEnd: 0.26,
                                 offsetX: 54, offsetY: -34, width: 70, height: 36)
            }
            return AttackDef(damage: 12, baseKB: 360, kbScale: 3.6, angle: 40,
                             duration: 0.58, activeStart: 0.18, activeEnd: 0.36,
                             offsetX: 0, offsetY: -56, width: 190, height: 52)
        case "airA":
            if caona {
                return AttackDef(damage: 7, baseKB: 320, kbScale: 3.2, angle: 35,
                                 duration: 0.36, activeStart: 0.06, activeEnd: 0.22,
                                 offsetX: 52, offsetY: 0, width: 64, height: 64)
            }
            return AttackDef(damage: 12, baseKB: 380, kbScale: 3.8, angle: -18,
                             duration: 0.50, activeStart: 0.12, activeEnd: 0.30,
                             offsetX: 74, offsetY: -6, width: 80, height: 88)
        case "airDown":
            if caona {
                return AttackDef(damage: 8, baseKB: 300, kbScale: 3.0, angle: -80,
                                 duration: 0.42, activeStart: 0.08, activeEnd: 0.28,
                                 offsetX: 16, offsetY: -62, width: 56, height: 56, meteor: true)
            }
            return AttackDef(damage: 15, baseKB: 420, kbScale: 4.2, angle: -82,
                             duration: 0.55, activeStart: 0.10, activeEnd: 0.40,
                             offsetX: 0, offsetY: -84, width: 80, height: 70, meteor: true)
        case "upB":
            if caona {
                return AttackDef(damage: 5, baseKB: 260, kbScale: 2.4, angle: 80,
                                 duration: 0.55, activeStart: 0.05, activeEnd: 0.45,
                                 offsetX: 0, offsetY: 30, width: 76, height: 110)
            }
            return AttackDef(damage: 10, baseKB: 340, kbScale: 3.2, angle: 75,
                             duration: 0.55, activeStart: 0.05, activeEnd: 0.45,
                             offsetX: 0, offsetY: 40, width: 100, height: 140)
        case "sideBdash":
            return AttackDef(damage: 13, baseKB: 400, kbScale: 4.0, angle: 24,
                             duration: 0.55, activeStart: 0.05, activeEnd: 0.38,
                             offsetX: 40, offsetY: 0, width: 110, height: 110,
                             unblockable: true)
        case "grab":
            return AttackDef(damage: 0, baseKB: 0, kbScale: 0, angle: 90,
                             duration: 0.45, activeStart: 0.08, activeEnd: 0.24,
                             offsetX: caona ? 52 : 72, offsetY: 0,
                             width: 56, height: 80, unblockable: true)
        default:
            return nil
        }
    }

    func beginAttack(_ f: Fighter, name: String, def: AttackDef) {
        f.attackName = name
        f.attackDef = def
        f.attackTimer = def.duration
        f.attackHasHit = false
        attackCounter += 1
        f.attackID = attackCounter
        // Animación simple por transformación: inclinación y estirón.
        let tilt: CGFloat = name == "upA" || name == "upB" ? -0.18 : 0.22
        f.sprite.removeAction(forKey: "attackAnim")
        let seq = SKAction.sequence([
            SKAction.group([
                SKAction.rotate(toAngle: tilt * f.facing, duration: 0.08),
                SKAction.scaleX(to: 1.12, y: 0.94, duration: 0.08),
            ]),
            SKAction.wait(forDuration: max(def.duration - 0.20, 0.05)),
            SKAction.group([
                SKAction.rotate(toAngle: 0, duration: 0.10),
                SKAction.scaleX(to: 1.0, y: 1.0, duration: 0.10),
            ]),
        ])
        f.sprite.run(seq, withKey: "attackAnim")
        spawnAttackEffect(f, name: name, def: def)
    }

    func spawnAttackEffect(_ f: Fighter, name: String, def: AttackDef) {
        let color: SKColor = f.isCaona
            ? SKColor(red: 1, green: 0.80, blue: 0.25, alpha: 0.85)
            : SKColor(red: 0.66, green: 0.30, blue: 1, alpha: 0.85)
        let effect = SKShapeNode(rectOf: CGSize(width: def.width * 0.9, height: def.height * 0.9),
                                 cornerRadius: 10)
        effect.fillColor = color.withAlphaComponent(0.28)
        effect.strokeColor = color
        effect.lineWidth = 3
        effect.position = CGPoint(x: f.pos.x + def.offsetX * f.facing,
                                  y: f.pos.y + def.offsetY)
        effect.zPosition = 20
        effect.zRotation = f.facing * 0.35
        worldNode.addChild(effect)
        effect.run(SKAction.sequence([
            SKAction.group([
                SKAction.fadeOut(withDuration: 0.22),
                SKAction.scale(to: 1.25, duration: 0.22),
            ]),
            SKAction.removeFromParent(),
        ]))
        if name == "downA" && !f.isCaona {
            // Cristales que brotan a ambos lados.
            for side in [-1.0, 1.0] {
                spawnCrystal(at: CGPoint(x: f.pos.x + CGFloat(side) * 74,
                                         y: f.feetY + 22), scale: 1.1)
            }
        }
        if name == "upA" && !f.isCaona {
            spawnCrystal(at: CGPoint(x: f.pos.x, y: f.pos.y + f.height / 2 + 26), scale: 1.2)
        }
        if name == "downA" && f.isCaona {
            spawnRoots(at: CGPoint(x: f.pos.x + 58 * f.facing, y: f.feetY + 10))
        }
    }

    func spawnCrystal(at point: CGPoint, scale: CGFloat) {
        let crystal = SKShapeNode()
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 30))
        path.addLine(to: CGPoint(x: 13, y: -16))
        path.addLine(to: CGPoint(x: -13, y: -16))
        path.closeSubpath()
        crystal.path = path
        crystal.fillColor = SKColor(red: 0.45, green: 0.18, blue: 0.85, alpha: 0.95)
        crystal.strokeColor = SKColor(red: 0.85, green: 0.65, blue: 1, alpha: 1)
        crystal.lineWidth = 2
        crystal.position = point
        crystal.setScale(scale)
        crystal.zPosition = 18
        worldNode.addChild(crystal)
        crystal.run(SKAction.sequence([
            SKAction.wait(forDuration: 0.28),
            SKAction.fadeOut(withDuration: 0.18),
            SKAction.removeFromParent(),
        ]))
    }

    func spawnRoots(at point: CGPoint) {
        for i in 0..<4 {
            let root = SKSpriteNode(color: SKColor(red: 0.30, green: 0.42, blue: 0.18, alpha: 1),
                                    size: CGSize(width: 8, height: 38))
            root.position = CGPoint(x: point.x + CGFloat(i - 2) * 13, y: point.y + 14)
            root.zRotation = CGFloat(i - 2) * 0.28
            root.zPosition = 18
            worldNode.addChild(root)
            root.run(SKAction.sequence([
                SKAction.wait(forDuration: 0.35),
                SKAction.fadeOut(withDuration: 0.2),
                SKAction.removeFromParent(),
            ]))
        }
    }

    func opponent(of f: Fighter) -> Fighter? {
        fighters.first(where: { $0 !== f })
    }

    func applyHit(attacker: Fighter, defender: Fighter, damage: CGFloat,
                  baseKB: CGFloat, kbScale: CGFloat, angle: CGFloat,
                  unblockable: Bool = false, meteor: Bool = false) {
        if defender.invuln > 0 || defender.dodgeTimer > 0 || defender.eliminated
            || defender.respawnTimer > 0 { return }
        if defender.shielding && !unblockable {
            defender.shieldHP -= damage * 2.2
            defender.vel.dx += attacker.facing * 140
            SoundEngine.shared.shieldHit()
            spawnSpark(at: defender.pos, color: .cyan)
            if defender.shieldHP <= 0 {
                defender.shielding = false
                defender.shieldHP = 45
                defender.hitstun = 1.6
                announce(t("¡ESCUDO ROTO!", "SHIELD BREAK!"))
            }
            return
        }
        defender.percent += damage
        attacker.ultCharge = min(attacker.ultCharge + damage * 1.15, 100)
        defender.ultCharge = min(defender.ultCharge + damage * 0.55, 100)
        let kb = (baseKB + defender.percent * kbScale) / defender.weight
        let rad = angle * CGFloat.pi / 180
        let dirX = cos(rad) * attacker.facing
        let dirY = sin(rad)
        defender.vel = CGVector(dx: dirX * kb, dy: max(dirY * kb, meteor ? -kb : 120))
        if meteor && defender.onGround {
            defender.vel.dy = kb * 0.55
        }
        defender.hitstun = min(0.22 + kb / 2600, 0.85)
        defender.onGround = false
        defender.charging = 0
        SoundEngine.shared.hit(strong: damage >= 11)
        spawnSpark(at: defender.pos,
                   color: attacker.isCaona ? .yellow : SKColor(red: 0.75, green: 0.45, blue: 1, alpha: 1))
        updateHUD()
    }

    func spawnSpark(at point: CGPoint, color: SKColor) {
        for i in 0..<8 {
            let spark = SKSpriteNode(color: color, size: CGSize(width: 7, height: 7))
            spark.position = point
            spark.zPosition = 30
            worldNode.addChild(spark)
            let angle = CGFloat(i) * CGFloat.pi / 4
            let dest = CGPoint(x: point.x + cos(angle) * 52, y: point.y + sin(angle) * 52)
            spark.run(SKAction.sequence([
                SKAction.group([
                    SKAction.move(to: dest, duration: 0.22),
                    SKAction.fadeOut(withDuration: 0.22),
                ]),
                SKAction.removeFromParent(),
            ]))
        }
    }

    func announce(_ text: String) {
        announceLabel?.text = text
        announceLabel?.alpha = 1
        announceLabel?.removeAllActions()
        announceLabel?.run(SKAction.sequence([
            SKAction.wait(forDuration: 1.1),
            SKAction.fadeOut(withDuration: 0.4),
        ]))
    }

    // MARK: - Especiales

    func performSpecial(_ f: Fighter, input: InputState) {
        let dirY = input.moveY
        let dirX = input.moveX
        if dirY > 0.45 {
            // Arriba B: recuperación.
            guard f.cooldown("upB") <= 0 else { return }
            f.cooldowns["upB"] = 0.9
            if let def = attackDef(for: f, name: "upB") {
                beginAttack(f, name: "upB", def: def)
            }
            f.vel.dy = f.isCaona ? 820 : 700
            f.vel.dx = f.facing * (f.isCaona ? 190 : 120)
            f.jumpsLeft = 0
            SoundEngine.shared.jump()
            if f.isCaona {
                SoundEngine.shared.kuku()
                spawnSpark(at: f.pos, color: .yellow)
            } else {
                spawnCrystal(at: CGPoint(x: f.pos.x, y: f.feetY), scale: 1.3)
            }
            return
        }
        if dirY < -0.45 {
            // Abajo B.
            if f.isCaona {
                // Piedra del Sol: carga mientras se mantiene B.
                if f.cooldown("downB") <= 0 && f.charging == 0 {
                    f.charging = 0.001
                }
            } else {
                // Corazón roto: refleja proyectiles y empuja.
                guard f.cooldown("downB") <= 0 else { return }
                f.cooldowns["downB"] = 4.5
                f.reflectTimer = 1.0
                f.attackTimer = max(f.attackTimer, 0.55)
                f.attackName = "downB"
                for i in 0..<6 {
                    let angle = CGFloat(i) * CGFloat.pi / 3
                    spawnCrystal(at: CGPoint(x: f.pos.x + cos(angle) * 74,
                                             y: f.pos.y + sin(angle) * 74), scale: 0.9)
                }
                if let opp = opponent(of: f),
                   hypot(opp.pos.x - f.pos.x, opp.pos.y - f.pos.y) < 130 {
                    applyHit(attacker: f, defender: opp, damage: 8, baseKB: 380,
                             kbScale: 3.6, angle: 35)
                }
            }
            return
        }
        if abs(dirX) > 0.45 {
            // Lado B.
            f.facing = dirX > 0 ? 1 : -1
            if f.isCaona {
                // Raíces de la Ceiba: trampa que agarra 1 s.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 2.6
                f.attackTimer = max(f.attackTimer, 0.45)
                f.attackName = "sideB"
                let trapNode = SKNode()
                trapNode.position = CGPoint(x: f.pos.x + f.facing * 118, y: f.feetY)
                worldNode.addChild(trapNode)
                spawnRoots(at: trapNode.position)
                traps.append(Trap(node: trapNode, owner: f, timer: 1.6, kind: "raices"))
                SoundEngine.shared.grab()
            } else {
                // Embestida de sombra: atraviesa escudos.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 2.8
                if let def = attackDef(for: f, name: "sideBdash") {
                    beginAttack(f, name: "sideBdash", def: def)
                }
                f.vel.dx = f.facing * 640
                if !f.onGround { f.vel.dy = max(f.vel.dy, 60) }
                SoundEngine.shared.hit(strong: false)
            }
            return
        }
        // Neutral B.
        if f.isCaona {
            // Kukú, ¡ve!: proyectil que regresa.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 1.4
            f.attackTimer = max(f.attackTimer, 0.35)
            f.attackName = "neutralB"
            let node = SKSpriteNode(texture: PixelSprites.kuku)
            node.texture?.filteringMode = .nearest
            node.size = CGSize(width: 38, height: 33)
            node.position = CGPoint(x: f.pos.x + f.facing * 44, y: f.pos.y + 26)
            node.xScale = f.facing
            node.zPosition = 22
            worldNode.addChild(node)
            f.kukuNode?.isHidden = true
            projectiles.append(Projectile(node: node,
                                          vel: CGVector(dx: f.facing * 560, dy: 0),
                                          owner: f, damage: 6, kb: 280,
                                          kind: "kuku", timer: 0.85))
            SoundEngine.shared.kuku()
        } else {
            // Fragmento oscuro: cristal que se clava y explota a los 2 s.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 3.2
            f.attackTimer = max(f.attackTimer, 0.5)
            f.attackName = "neutralB"
            let node = SKSpriteNode(color: SKColor(red: 0.45, green: 0.18, blue: 0.85, alpha: 1),
                                    size: CGSize(width: 20, height: 34))
            node.position = CGPoint(x: f.pos.x + f.facing * 60, y: f.pos.y + 30)
            node.zRotation = f.facing * 0.7
            node.zPosition = 22
            worldNode.addChild(node)
            projectiles.append(Projectile(node: node,
                                          vel: CGVector(dx: f.facing * 430, dy: 260),
                                          owner: f, damage: 11, kb: 420,
                                          kind: "cristal", timer: 2.0))
        }
    }

    func releaseSunCharge(_ f: Fighter) {
        let charge = min(f.charging, 1.4)
        f.charging = 0
        f.cooldowns["downB"] = 2.2
        let power = 0.55 + charge / 1.4 * 0.9
        spawnSpark(at: f.pos, color: SKColor(red: 1, green: 0.75, blue: 0.2, alpha: 1))
        let ring = SKShapeNode(circleOfRadius: 40 + 70 * power)
        ring.fillColor = SKColor(red: 1, green: 0.80, blue: 0.25, alpha: 0.30)
        ring.strokeColor = SKColor(red: 1, green: 0.85, blue: 0.35, alpha: 0.95)
        ring.lineWidth = 4
        ring.position = f.pos
        ring.zPosition = 21
        worldNode.addChild(ring)
        ring.run(SKAction.sequence([
            SKAction.group([SKAction.scale(to: 1.5, duration: 0.3),
                            SKAction.fadeOut(withDuration: 0.3)]),
            SKAction.removeFromParent(),
        ]))
        if let opp = opponent(of: f),
           hypot(opp.pos.x - f.pos.x, opp.pos.y - f.pos.y) < 90 + 80 * power {
            let facingSave = f.facing
            f.facing = opp.pos.x >= f.pos.x ? 1 : -1
            applyHit(attacker: f, defender: opp, damage: 6 + 7 * power,
                     baseKB: 340 + 320 * power, kbScale: 3.6, angle: 42)
            f.facing = facingSave
        }
        SoundEngine.shared.hit(strong: true)
    }

    func performUltimate(_ f: Fighter) {
        guard f.ultCharge >= 100, ultSequence == nil else { return }
        f.ultCharge = 0
        updateHUD()
        SoundEngine.shared.ultimate()
        if f.isCaona {
            announce(t("¡CUATRO CIELOS!", "FOUR SKIES!"))
            SoundEngine.shared.kuku()
        } else {
            announce(t("¡LA NOCHE QUEBRADA!", "THE BROKEN NIGHT!"))
            let dark = SKSpriteNode(color: SKColor.black.withAlphaComponent(0.55),
                                    size: CGSize(width: W, height: H))
            dark.position = CGPoint(x: W / 2, y: H / 2)
            dark.zPosition = 40
            worldNode.addChild(dark)
            dark.run(SKAction.sequence([
                SKAction.wait(forDuration: 1.4),
                SKAction.fadeOut(withDuration: 0.5),
                SKAction.removeFromParent(),
            ]))
            for i in 0..<7 {
                let x = mainPlatform.minX + mainPlatform.width * CGFloat(i) / 6
                spawnCrystal(at: CGPoint(x: x, y: mainPlatform.maxY + 30), scale: 1.8)
            }
        }
        ultSequence = (f, 0, 0)
    }

    func updateUltimate(dt: TimeInterval) {
        guard var seq = ultSequence else { return }
        seq.timer += dt
        let f = seq.fighter
        guard let opp = opponent(of: f) else { ultSequence = nil; return }
        if f.isCaona {
            // Cuatro golpes desde los 4 lados, luego explosión dorada.
            let hitTimes: [TimeInterval] = [0.25, 0.55, 0.85, 1.15]
            if seq.hitsDone < hitTimes.count && seq.timer >= hitTimes[seq.hitsDone] {
                let offsets = [CGPoint(x: -90, y: 0), CGPoint(x: 90, y: 0),
                               CGPoint(x: 0, y: 100), CGPoint(x: 0, y: -70)]
                let off = offsets[seq.hitsDone]
                f.pos = CGPoint(x: opp.pos.x + off.x, y: max(opp.pos.y + off.y, mainPlatform.maxY + 50))
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                f.vel = .zero
                spawnSpark(at: opp.pos, color: .yellow)
                applyHit(attacker: f, defender: opp, damage: 6, baseKB: 150,
                         kbScale: 1.2, angle: 45)
                seq.hitsDone += 1
            } else if seq.hitsDone == hitTimes.count && seq.timer >= 1.5 {
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                applyHit(attacker: f, defender: opp, damage: 10, baseKB: 560,
                         kbScale: 4.6, angle: 40)
                spawnSpark(at: opp.pos, color: SKColor(red: 1, green: 0.75, blue: 0.2, alpha: 1))
                seq.hitsDone += 1
            }
            if seq.timer > 1.7 { ultSequence = nil } else { ultSequence = seq }
        } else {
            if seq.hitsDone == 0 && seq.timer >= 0.7 {
                if opp.onGround || opp.pos.y < mainPlatform.maxY + 130 {
                    f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                    applyHit(attacker: f, defender: opp, damage: 35, baseKB: 620,
                             kbScale: 4.8, angle: 55)
                } else {
                    announce(t("¡ESQUIVADO!", "DODGED!"))
                }
                seq.hitsDone = 1
            }
            if seq.timer > 1.6 { ultSequence = nil } else { ultSequence = seq }
        }
    }

    // MARK: - Bucle principal

    override func update(_ currentTime: TimeInterval) {
        let dt: TimeInterval
        if lastTime == 0 { dt = 1.0 / 60.0 } else { dt = min(currentTime - lastTime, 1.0 / 30.0) }
        lastTime = currentTime

        if smokeMode { updateSmoke(dt: dt) }

        switch screen {
        case .countdown:
            countdownTimer -= dt
            let shown = Int(ceil(countdownTimer - 0.6))
            if shown != countdownShown && shown >= 0 {
                countdownShown = shown
                if shown > 0 {
                    announce("\(shown)")
                    SoundEngine.shared.countBeep(final: false)
                }
            }
            if countdownTimer <= 0.6 && screen == .countdown {
                screen = .fight
                announce(t("¡A PELEAR!", "FIGHT!"))
                SoundEngine.shared.countBeep(final: true)
            }
            for f in fighters { updateFighterVisual(f, dt: dt) }
        case .fight:
            if rule == .time {
                matchTimer -= dt
                if matchTimer <= 0 {
                    matchTimer = 0
                    endByTime()
                }
            }
            if mode == .cpu && fighters.count == 2 {
                updateAI(dt: dt)
            }
            for (i, f) in fighters.enumerated() {
                handleInput(f, input: inputs[i], dt: dt)
            }
            updateUltimate(dt: dt)
            for f in fighters { stepFighter(f, dt: dt) }
            resolveAttackHits()
            updateProjectiles(dt: dt)
            updateTraps(dt: dt)
            for f in fighters { updateFighterVisual(f, dt: dt) }
            updateHUD()
        default:
            break
        }
    }

    func handleInput(_ f: Fighter, input: InputState, dt: TimeInterval) {
        let pressed = input.consumePressed()
        if f.eliminated || f.respawnTimer > 0 { return }
        if f.heldBy != nil || f.rootHoldTimer > 0 { return }

        // Carga de Piedra del Sol: soltar B dispara.
        if f.charging > 0 {
            f.charging += dt
            if !input.held.contains("b") {
                releaseSunCharge(f)
            }
        }

        if f.hitstun > 0 { return }

        // Escudo / esquiva.
        let wantShield = input.held.contains("shield")
        if wantShield && f.onGround && f.attackTimer <= 0 {
            if abs(input.moveX) > 0.55 && f.dodgeTimer <= 0 {
                f.dodgeTimer = 0.38
                f.vel.dx = (input.moveX > 0 ? 1 : -1) * (f.isCaona ? 520 : 400)
                f.shielding = false
                SoundEngine.shared.jump()
            } else {
                f.shielding = true
            }
        } else {
            f.shielding = false
        }
        if f.shielding { return }

        for button in pressed {
            switch button {
            case "jump":
                if f.jumpsLeft > 0 && f.attackTimer <= 0.1 {
                    f.vel.dy = f.jumpVel * (f.jumpsLeft == 2 ? 1.0 : 0.88)
                    f.jumpsLeft -= 1
                    f.onGround = false
                    SoundEngine.shared.jump()
                    spawnSpark(at: CGPoint(x: f.pos.x, y: f.feetY),
                               color: SKColor.white.withAlphaComponent(0.7))
                }
            case "a":
                if f.attackTimer > 0.08 { break }
                let name: String
                if !f.onGround {
                    name = input.moveY < -0.45 ? "airDown" : "airA"
                    if name == "airDown" && !f.isCaona {
                        f.vel.dy = -780   // picada del Quebrantador
                    }
                } else if input.moveY > 0.45 {
                    name = "upA"
                } else if input.moveY < -0.45 {
                    name = "downA"
                } else if abs(input.moveX) > 0.45 {
                    name = "sideA"
                    f.facing = input.moveX > 0 ? 1 : -1
                } else {
                    name = "neutralA"
                }
                if name == "neutralA" && f.isCaona {
                    // Combo de 3: avanza si se presiona seguido.
                    if f.cooldown("comboWindow") <= 0 { f.comboStage = 0 }
                    f.cooldowns["comboWindow"] = 0.55
                }
                if let def = attackDef(for: f, name: name) {
                    beginAttack(f, name: name, def: def)
                    if name == "neutralA" && f.isCaona {
                        f.comboStage = (f.comboStage + 1) % 3
                    }
                }
            case "b":
                if f.attackTimer <= 0.08 {
                    performSpecial(f, input: input)
                }
            case "grab":
                if f.attackTimer <= 0.08, let def = attackDef(for: f, name: "grab") {
                    beginAttack(f, name: "grab", def: def)
                    SoundEngine.shared.grab()
                }
            case "ult":
                performUltimate(f)
            default:
                break
            }
        }
    }

    func stepFighter(_ f: Fighter, dt: TimeInterval) {
        // Temporizadores.
        f.hitstun = max(f.hitstun - dt, 0)
        f.attackTimer = max(f.attackTimer - dt, 0)
        f.dodgeTimer = max(f.dodgeTimer - dt, 0)
        f.invuln = max(f.invuln - dt, 0)
        f.reflectTimer = max(f.reflectTimer - dt, 0)
        f.rootHoldTimer = max(f.rootHoldTimer - dt, 0)
        for key in Array(f.cooldowns.keys) {
            f.cooldowns[key] = max((f.cooldowns[key] ?? 0) - dt, 0)
        }
        if !f.shielding {
            f.shieldHP = min(f.shieldHP + CGFloat(dt) * 14, 100)
        }

        if f.respawnTimer > 0 {
            f.respawnTimer -= dt
            if f.respawnTimer <= 0 && !f.eliminated {
                respawn(f)
            }
            return
        }
        if f.eliminated { return }

        if let holder = f.heldBy {
            f.pos = CGPoint(x: holder.pos.x + holder.facing * (holder.width / 2 + f.width / 2 - 6),
                            y: holder.pos.y)
            f.vel = .zero
            return
        }
        if f.grabHoldTimer > 0 {
            f.grabHoldTimer -= dt
            if f.grabHoldTimer <= 0, let opp = opponent(of: f), opp.heldBy === f {
                throwOpponent(f, opp)
            }
        }

        let input = inputs[f.player]
        let canMove = f.hitstun <= 0 && f.rootHoldTimer <= 0
        if canMove && !f.shielding {
            let speed = f.onGround ? f.runSpeed : f.airSpeed
            if abs(input.moveX) > 0.12 {
                let target = input.moveX * speed
                let accel: CGFloat = f.onGround ? 14 : 6
                f.vel.dx += (target - f.vel.dx) * min(accel * CGFloat(dt), 1)
                if f.attackTimer <= 0 {
                    f.facing = input.moveX > 0 ? 1 : -1
                }
                f.walkCycle += dt * (f.onGround ? 10 : 4)
            } else if f.onGround && f.attackTimer <= 0 {
                f.vel.dx *= max(1 - 12 * CGFloat(dt), 0)
            }
            // Caída rápida.
            if !f.onGround && input.moveY < -0.65 && f.vel.dy < 60 {
                f.vel.dy = max(f.vel.dy - 2600 * CGFloat(dt), -980)
            }
        }

        // Gravedad y movimiento.
        if !f.onGround || f.vel.dy > 0 {
            f.vel.dy += gravity * CGFloat(dt)
            f.vel.dy = max(f.vel.dy, -1050)
        }
        let prevFeet = f.feetY
        f.pos = CGPoint(x: f.pos.x + f.vel.dx * CGFloat(dt),
                        y: f.pos.y + f.vel.dy * CGFloat(dt))

        // Colisión con plataformas (solo por arriba).
        var grounded = false
        if f.vel.dy <= 0 {
            for platform in platforms {
                let feet = f.feetY
                if f.pos.x > platform.minX - f.width * 0.32
                    && f.pos.x < platform.maxX + f.width * 0.32
                    && prevFeet >= platform.maxY - 6
                    && feet <= platform.maxY + 2 {
                    f.pos.y = platform.maxY + f.height / 2
                    f.vel.dy = 0
                    grounded = true
                    break
                }
            }
        }
        if grounded && !f.onGround {
            f.jumpsLeft = 2
        }
        f.onGround = grounded
        if grounded {
            f.jumpsLeft = 2
            if f.attackName == "airDown" && !f.isCaona {
                f.attackTimer = max(f.attackTimer, 0.35)   // aterrizaje pesado
            }
        }

        // Ring-out por los 4 lados.
        let marginX: CGFloat = 150
        if f.pos.x < -marginX || f.pos.x > W + marginX
            || f.pos.y < -120 || f.pos.y > H + 190 {
            ringOut(f)
        }
    }

    func resolveAttackHits() {
        for f in fighters {
            guard let def = f.attackDef, f.attackTimer > 0, !f.attackHasHit else { continue }
            let elapsed = def.duration - f.attackTimer
            guard elapsed >= def.activeStart && elapsed <= def.activeEnd else { continue }
            guard let opp = opponent(of: f), !opp.eliminated, opp.respawnTimer <= 0 else { continue }
            let hitRect = CGRect(x: f.pos.x + def.offsetX * f.facing - def.width / 2,
                                 y: f.pos.y + def.offsetY - def.height / 2,
                                 width: def.width, height: def.height)
            guard hitRect.intersects(opp.bodyRect) else { continue }
            f.attackHasHit = true
            if f.attackName == "grab" {
                if opp.invuln <= 0 && opp.dodgeTimer <= 0 {
                    opp.heldBy = f
                    opp.hitstun = 0
                    f.grabHoldTimer = 0.85
                    if !f.isCaona {
                        // Garra de sombra: absorbe % y se cura.
                        f.percent = max(f.percent - 6, 0)
                        opp.percent += 6
                        spawnSpark(at: opp.pos, color: SKColor(red: 0.75, green: 0.45, blue: 1, alpha: 1))
                    }
                    SoundEngine.shared.grab()
                    updateHUD()
                }
            } else {
                applyHit(attacker: f, defender: opp, damage: def.damage,
                         baseKB: def.baseKB, kbScale: def.kbScale, angle: def.angle,
                         unblockable: def.unblockable, meteor: def.meteor)
            }
        }
    }

    func throwOpponent(_ f: Fighter, _ opp: Fighter) {
        opp.heldBy = nil
        f.grabHoldTimer = 0
        if f.isCaona {
            // Lanzamiento hacia arriba con ayuda de Kukú.
            SoundEngine.shared.kuku()
            applyHit(attacker: f, defender: opp, damage: 7, baseKB: 430,
                     kbScale: 3.8, angle: 82)
        } else {
            applyHit(attacker: f, defender: opp, damage: 9, baseKB: 460,
                     kbScale: 4.0, angle: 45)
        }
    }

    func updateProjectiles(dt: TimeInterval) {
        var remaining: [Projectile] = []
        for var p in projectiles {
            p.timer -= dt
            let opp = opponent(of: p.owner)
            if p.kind == "kuku" {
                if !p.returning && p.timer <= 0 {
                    p.returning = true
                }
                if p.returning {
                    let target = CGPoint(x: p.owner.pos.x - p.owner.facing * 24,
                                         y: p.owner.pos.y + 30)
                    let dx = target.x - p.node.position.x
                    let dy = target.y - p.node.position.y
                    let dist = max(hypot(dx, dy), 1)
                    p.vel = CGVector(dx: dx / dist * 720, dy: dy / dist * 720)
                    if dist < 34 {
                        p.owner.kukuNode?.isHidden = false
                        p.node.removeFromParent()
                        continue
                    }
                } else if let opp = opp, !p.hasHit,
                          p.node.frame.intersects(opp.bodyRect) {
                    if opp.reflectTimer > 0 {
                        p.owner = opp
                        p.vel.dx = -p.vel.dx
                        p.hasHit = false
                        announce(t("¡REFLEJADO!", "REFLECTED!"))
                    } else {
                        p.hasHit = true
                        let facingSave = p.owner.facing
                        p.owner.facing = p.vel.dx >= 0 ? 1 : -1
                        applyHit(attacker: p.owner, defender: opp, damage: p.damage,
                                 baseKB: p.kb, kbScale: 2.8, angle: 30)
                        p.owner.facing = facingSave
                        p.returning = true
                    }
                }
                p.node.position.x += p.vel.dx * CGFloat(dt)
                p.node.position.y += p.vel.dy * CGFloat(dt)
                remaining.append(p)
            } else if p.kind == "cristal" {
                if !p.stuck {
                    p.vel.dy += gravity * 0.7 * CGFloat(dt)
                    p.node.position.x += p.vel.dx * CGFloat(dt)
                    p.node.position.y += p.vel.dy * CGFloat(dt)
                    for platform in platforms {
                        if p.node.position.x > platform.minX
                            && p.node.position.x < platform.maxX
                            && abs(p.node.position.y - platform.maxY) < 22
                            && p.vel.dy < 0 {
                            p.stuck = true
                            p.node.position.y = platform.maxY + 16
                            p.node.zRotation = 0
                            break
                        }
                    }
                    if p.node.position.y < -60 {
                        p.node.removeFromParent()
                        continue
                    }
                }
                if p.timer <= 0 {
                    // Explosión del fragmento.
                    spawnCrystal(at: p.node.position, scale: 1.7)
                    spawnSpark(at: p.node.position,
                               color: SKColor(red: 0.75, green: 0.45, blue: 1, alpha: 1))
                    SoundEngine.shared.hit(strong: true)
                    if let opp = opp,
                       hypot(opp.pos.x - p.node.position.x,
                             opp.pos.y - p.node.position.y) < 118 {
                        let facingSave = p.owner.facing
                        p.owner.facing = opp.pos.x >= p.node.position.x ? 1 : -1
                        applyHit(attacker: p.owner, defender: opp, damage: p.damage,
                                 baseKB: p.kb, kbScale: 3.9, angle: 48)
                        p.owner.facing = facingSave
                    }
                    p.node.removeFromParent()
                    continue
                }
                remaining.append(p)
            }
        }
        projectiles = remaining
    }

    func updateTraps(dt: TimeInterval) {
        var remaining: [Trap] = []
        for var trap in traps {
            trap.timer -= dt
            if trap.timer <= 0 {
                trap.node.removeFromParent()
                continue
            }
            if let opp = opponent(of: trap.owner), opp.onGround,
               abs(opp.pos.x - trap.node.position.x) < 46,
               abs(opp.feetY - trap.node.position.y) < 30,
               opp.rootHoldTimer <= 0, opp.invuln <= 0 {
                opp.rootHoldTimer = 1.0
                opp.vel.dx = 0
                spawnRoots(at: CGPoint(x: opp.pos.x, y: opp.feetY + 8))
                announce(t("¡ATRAPADO!", "CAUGHT!"))
                trap.node.removeFromParent()
                continue
            }
            remaining.append(trap)
        }
        traps = remaining
    }

    func ringOut(_ f: Fighter) {
        SoundEngine.shared.ringOut()
        spawnSpark(at: CGPoint(x: min(max(f.pos.x, 30), W - 30),
                               y: min(max(f.pos.y, 60), H - 60)),
                   color: SKColor(red: 1, green: 0.85, blue: 0.4, alpha: 1))
        f.falls += 1
        if let opp = opponent(of: f) { opp.kos += 1 }
        if let holder = f.heldBy { holder.grabHoldTimer = 0 }
        f.heldBy = nil
        f.charging = 0
        f.kukuNode?.isHidden = false
        if rule == .stocks {
            f.stocks -= 1
            updateHUD()
            if f.stocks <= 0 {
                f.eliminated = true
                f.node.isHidden = true
                if let opp = opponent(of: f) {
                    endMatch(winner: opp)
                }
                return
            }
        }
        f.percent = 0
        f.vel = .zero
        f.hitstun = 0
        f.attackTimer = 0
        f.respawnTimer = 1.1
        f.node.isHidden = true
        announce(t("¡FUERA!", "KO!"))
        updateHUD()
    }

    func respawn(_ f: Fighter) {
        f.pos = CGPoint(x: W / 2, y: H * 0.86)
        f.vel = .zero
        f.percent = 0
        f.jumpsLeft = 2
        f.invuln = 2.0
        f.node.isHidden = false
        spawnSpark(at: f.pos, color: .white)
        updateHUD()
    }

    func endByTime() {
        guard fighters.count == 2 else { return }
        let a = fighters[0]
        let b = fighters[1]
        if a.kos != b.kos {
            endMatch(winner: a.kos > b.kos ? a : b)
        } else if a.percent != b.percent {
            endMatch(winner: a.percent < b.percent ? a : b)
        } else {
            winnerText = t("¡EMPATE!", "DRAW!")
            showEnd()
        }
    }

    func endMatch(winner: Fighter) {
        if screen == .ended { return }
        let who = mode == .cpu && winner.player == 1
            ? t("GANA LA CPU", "CPU WINS")
            : t("¡GANA EL JUGADOR \(winner.player + 1)!", "PLAYER \(winner.player + 1) WINS!")
        winnerText = "\(who)  \(fighterName(winner.kind))"
        SoundEngine.shared.ultimate()
        showEnd()
    }

    func updateFighterVisual(_ f: Fighter, dt: TimeInterval) {
        f.sprite.xScale = f.facing * abs(f.sprite.xScale == 0 ? 1 : f.sprite.xScale)
        if f.sprite.xScale == 0 { f.sprite.xScale = f.facing }
        // Respiración / caminata: rebote simple.
        let bounce = f.onGround && abs(f.vel.dx) > 30
            ? abs(sin(f.walkCycle)) * 5
            : sin(f.walkCycle * 0.4) * 2
        f.sprite.position.y = bounce
        if let kuku = f.kukuNode, !kuku.isHidden {
            kuku.position = CGPoint(x: -24 * f.facing, y: 30 + sin(f.walkCycle * 0.8) * 3)
            kuku.xScale = f.facing
        }
        // Parpadeo de invencibilidad.
        if f.invuln > 0 || f.dodgeTimer > 0 {
            f.node.alpha = (Int(f.invuln * 14 + f.dodgeTimer * 14) % 2 == 0) ? 0.45 : 1
        } else {
            f.node.alpha = 1
        }
        // Escudo.
        if f.shielding {
            if f.shieldNode == nil {
                let bubble = SKShapeNode(circleOfRadius: f.height * 0.62)
                bubble.fillColor = SKColor.cyan.withAlphaComponent(0.22)
                bubble.strokeColor = SKColor.cyan.withAlphaComponent(0.85)
                bubble.lineWidth = 3
                bubble.zPosition = 5
                f.node.addChild(bubble)
                f.shieldNode = bubble
            }
            let scale = 0.55 + f.shieldHP / 100 * 0.45
            f.shieldNode?.setScale(scale)
            f.shieldNode?.isHidden = false
        } else {
            f.shieldNode?.isHidden = true
        }
        // Carga de la Piedra del Sol: brillo creciente.
        if f.charging > 0 {
            f.sprite.color = SKColor(red: 1, green: 0.8, blue: 0.3, alpha: 1)
            f.sprite.colorBlendFactor = min(0.25 + f.charging * 0.4, 0.75)
        } else if f.reflectTimer > 0 {
            f.sprite.color = SKColor(red: 0.7, green: 0.4, blue: 1, alpha: 1)
            f.sprite.colorBlendFactor = 0.45
        } else {
            f.sprite.colorBlendFactor = 0
        }
    }

    // MARK: - IA de la CPU

    func updateAI(dt: TimeInterval) {
        guard fighters.count == 2 else { return }
        let cpu = fighters[1]
        let human = fighters[0]
        let input = inputs[1]
        if cpu.eliminated || cpu.respawnTimer > 0 || cpu.heldBy != nil {
            input.moveX = 0
            input.moveY = 0
            return
        }
        let reaction: TimeInterval = difficulty == 0 ? 0.42 : (difficulty == 1 ? 0.26 : 0.15)
        let aggression: Double = difficulty == 0 ? 0.35 : (difficulty == 1 ? 0.6 : 0.85)
        cpu.aiTimer -= dt

        let dx = human.pos.x - cpu.pos.x
        let dy = human.pos.y - cpu.pos.y
        let offStage = cpu.pos.x < mainPlatform.minX - 10
            || cpu.pos.x > mainPlatform.maxX + 10
            || cpu.pos.y < mainPlatform.maxY - 30

        if offStage {
            // Recuperación: hacia el centro y arriba B si hace falta.
            input.moveX = cpu.pos.x < W / 2 ? 0.9 : -0.9
            input.moveY = 0
            if cpu.vel.dy < -120 && cpu.pos.y < mainPlatform.maxY + 60 {
                if cpu.jumpsLeft > 0 {
                    input.press("jump")
                } else {
                    input.moveY = 0.9
                    input.press("b")
                }
            }
            return
        }

        input.moveX = abs(dx) > 56 ? (dx > 0 ? 0.92 : -0.92) : 0
        input.moveY = 0

        if cpu.aiTimer > 0 { return }
        cpu.aiTimer = reaction

        let roll = Double.random(in: 0...1)
        if cpu.ultCharge >= 100 && abs(dx) < 420 {
            input.press("ult")
            return
        }
        if abs(dx) < 118 && abs(dy) < 96 {
            if roll < aggression {
                if dy > 70 {
                    input.moveY = 0.9
                    input.press("a")
                } else if roll < 0.14 {
                    input.press("grab")
                } else if abs(dx) > 78 {
                    input.moveX = dx > 0 ? 0.9 : -0.9
                    input.press("a")
                } else {
                    input.moveX = 0
                    input.press("a")
                }
            } else if roll > 0.9 {
                input.press("shield")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak input] in
                    input?.release("shield")
                }
            }
        } else if abs(dx) >= 118 && abs(dx) < 460 && abs(dy) < 130 {
            if roll < aggression * 0.55 {
                if roll < 0.2 {
                    input.moveX = dx > 0 ? 0.9 : -0.9
                    input.press("b")          // lado B
                } else {
                    input.moveX = 0
                    input.press("b")          // neutral B
                }
            }
        }
        if dy > 110 && abs(dx) < 220 && roll < 0.75 {
            input.press("jump")
        }
        if !cpu.onGround && dy < -40 && abs(dx) < 90 && roll < aggression {
            input.moveY = -0.9
            input.press("a")                  // aéreo abajo
        }
    }

    // MARK: - Smoke test (CI)

    func updateSmoke(dt: TimeInterval) {
        smokeTimer += dt
        // Ejercita controles, ataques, especiales, pausa y reanudar.
        if smokeStep == 0 && smokeTimer > 4.2 {
            smokeStep = 1
            inputs[0].moveX = 0.9
            inputs[0].press("a")
            SmokeLog.log(screen == .fight ? "PIXEL_SMOKE controles ok" : "PIXEL_SMOKE FALLO controles")
        } else if smokeStep == 1 && smokeTimer > 5.2 {
            smokeStep = 2
            inputs[0].moveX = 0
            inputs[0].press("jump")
            inputs[0].press("b")
            SmokeLog.log(screen == .fight ? "PIXEL_SMOKE especiales ok" : "PIXEL_SMOKE FALLO especiales")
        } else if smokeStep == 2 && smokeTimer > 6.2 {
            smokeStep = 3
            if screen == .fight {
                showPause()
                SmokeLog.log(screen == .paused ? "PIXEL_SMOKE pausa ok" : "PIXEL_SMOKE FALLO pausa")
            }
        } else if smokeStep == 3 && smokeTimer > 7.2 {
            smokeStep = 4
            handleMenuAction("resume")
            if screen == .fight {
                SmokeLog.log("PIXEL_SMOKE reanudar ok")
            } else {
                SmokeLog.log("PIXEL_SMOKE FALLO reanudar")
            }
            inputs[0].moveX = -0.9
        } else if smokeStep == 4 && smokeTimer > 9.0 {
            smokeStep = 5
            inputs[0].moveX = 0
            if fighters.count == 2 {
                SmokeLog.log("PIXEL_SMOKE estado p1=\(Int(fighters[0].percent)) p2=\(Int(fighters[1].percent)) ok")
            }
        }
    }
}
