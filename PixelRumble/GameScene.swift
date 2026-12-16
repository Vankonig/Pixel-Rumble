import SpriteKit
import UIKit
import GameController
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

// Pixel Rumble — Alpha 0.2
// Pelea en plataformas estilo Smash Bros.: porcentaje, empuje que crece
// con el %, ring-out por los 4 lados, doble salto, escudo, esquiva,
// agarre, especiales direccionales y ultimate. 4 luchadores animados con
// hojas de sprites de 9 frames (idle, correr x2, salto, caída, aterrizaje,
// anticipación, golpe, daño) en pixel art detallado estilo arreglo A:
// Caona y Kukú, El Quebrantador, Pollo y Segis. Arenas La Ceiba y
// The Farm House. Landscape, touch.

enum Lang { case es, en }
enum FighterKind { case caona, quebrantador, pollo, segis, kaito, sazon, pepita, monty }
let allFighterKinds: [FighterKind] = [.caona, .quebrantador, .pollo, .segis, .kaito, .sazon, .pepita, .monty]
enum ArenaKind { case ceiba, farm, mina, cocina }
let allArenaKinds: [ArenaKind] = [.ceiba, .farm, .mina, .cocina]
enum GameMode { case cpu, twoPlayers, arcade }
enum ScreenState { case title, selectP1, selectP2, arenaSelect, versus, countdown, fight, paused, ended }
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
    var animTime: TimeInterval = 0
    var landTimer: TimeInterval = 0
    var silenceTimer: TimeInterval = 0
    var currentFrame: String = ""
    var aiTimer: TimeInterval = 0
    var aiMoveX: CGFloat = 0
    var skin: Int = 0
    var spritePrev: SKSpriteNode?
    var comboCount: Int = 0
    var comboDamage: CGFloat = 0
    var comboTimer: TimeInterval = 0
    var bufferedButton: String = ""
    var lastTapDir: CGFloat = 0
    var lastTapTime: TimeInterval = -9
    var moveWasNeutral = true
    var dashTimer: TimeInterval = 0
    var airDashUsed = false
    var bufferedTimer: TimeInterval = 0
    var frameBlend: CGFloat = 1

    var isCaona: Bool { kind == .caona }
    var artName: String {
        switch kind {
        case .caona: return "caona"
        case .quebrantador: return "quebrantador"
        case .pollo: return "pollo"
        case .segis: return "segis"
        case .kaito: return "kaito"
        case .sazon: return "sazon"
        case .pepita: return "pepita"
        case .monty: return "monty"
        }
    }
    // El Quebrantador mira a la izquierda en su hoja; los demás a la derecha.
    var baseFacing: CGFloat { kind == .quebrantador ? -1 : 1 }
    var height: CGFloat {
        switch kind {
        case .caona: return 104
        case .quebrantador: return 146
        case .pollo: return 92
        case .segis: return 108
        case .kaito: return 106
        case .sazon: return 96
        case .pepita: return 94
        case .monty: return 112
        }
    }
    var width: CGFloat {
        switch kind {
        case .caona: return 62
        case .quebrantador: return 92
        case .pollo: return 66
        case .segis: return 64
        case .kaito: return 60
        case .sazon: return 68
        case .pepita: return 66
        case .monty: return 84
        }
    }
    var weight: CGFloat {
        switch kind {
        case .caona: return 0.82
        case .quebrantador: return 1.35
        case .pollo: return 0.78
        case .segis: return 0.95
        case .kaito: return 0.80
        case .sazon: return 0.92
        case .pepita: return 0.88
        case .monty: return 1.28
        }
    }
    var runSpeed: CGFloat {
        switch kind {
        case .caona: return 335
        case .quebrantador: return 218
        case .pollo: return 322
        case .segis: return 298
        case .kaito: return 360
        case .sazon: return 292
        case .pepita: return 308
        case .monty: return 238
        }
    }
    var airSpeed: CGFloat {
        switch kind {
        case .caona: return 285
        case .quebrantador: return 192
        case .pollo: return 262
        case .segis: return 268
        case .kaito: return 315
        case .sazon: return 258
        case .pepita: return 272
        case .monty: return 215
        }
    }
    var jumpVel: CGFloat {
        switch kind {
        case .caona: return 765
        case .quebrantador: return 685
        case .pollo: return 735
        case .segis: return 745
        case .kaito: return 790
        case .sazon: return 725
        case .pepita: return 750
        case .monty: return 700
        }
    }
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
        let art: String
        switch kind {
        case .caona: art = "caona"
        case .quebrantador: art = "quebrantador"
        case .pollo: art = "pollo"
        case .segis: art = "segis"
        case .kaito: art = "kaito"
        case .sazon: art = "sazon"
        case .pepita: art = "pepita"
        case .monty: art = "monty"
        }
        let tex = Art02.texture("\(art)-idle")
        sprite = SKSpriteNode(texture: tex)
        sprite.texture?.filteringMode = .nearest
        // Canvas de frame 420x380 con el personaje apoyado abajo.
        let baseH: CGFloat = kind == .caona ? 104 : kind == .quebrantador ? 146 : kind == .pollo ? 92 : kind == .segis ? 108 : kind == .kaito ? 106 : kind == .sazon ? 96 : kind == .pepita ? 94 : 112
        let h = baseH * 0.98
        sprite.size = CGSize(width: h * 420 / 380, height: h)
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        let prev = SKSpriteNode(texture: tex)
        prev.texture?.filteringMode = .nearest
        prev.size = sprite.size
        prev.alpha = 0
        prev.zPosition = -0.5
        node.addChild(prev)
        spritePrev = prev
        node.addChild(sprite)
        let tag = SKLabelNode(fontNamed: "PressStart2P-Regular")
        tag.text = player == 0 ? "1P" : "2P"
        tag.fontSize = 13
        tag.fontColor = player == 0
            ? SKColor(red: 1, green: 0.35, blue: 0.3, alpha: 1)
            : SKColor(red: 0.4, green: 0.65, blue: 1, alpha: 1)
        tag.position = CGPoint(x: 0, y: h / 2 + 16)
        tag.zPosition = 5
        node.addChild(tag)
        if kind == .caona {
            let kuku = SKSpriteNode(texture: Art02.texture("kuku"))
            kuku.texture?.filteringMode = .nearest
            kuku.size = CGSize(width: 26, height: 22)
            kuku.position = CGPoint(x: -26, y: 34)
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
    var difficulty: Int = 5          // 1 muy fácil ... 9 casi perfecto
    var p1Kind: FighterKind = .caona
    var p2Kind: FighterKind = .quebrantador
    var arena: ArenaKind = .ceiba
    var arenaBasic = false
    var p1Skin = 0
    var p2Skin = 0
    var arcadeQueue: [FighterKind] = []
    var arcadeRound = 0
    var hazardTimer: TimeInterval = 6
    var hazardNode: SKNode?
    var hazardKind = ""
    var hazardHitDone = false
    var hitstopTimer: TimeInterval = 0
    var comboLabels: [SKLabelNode?] = [nil, nil]
    var farmChickens: [SKSpriteNode] = []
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
    var itemNode: SKSpriteNode?
    var itemKind = ""
    var itemTimer: TimeInterval = 14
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
    // Controles fisicos (Xbox, PlayStation, Switch Pro, Backbone, MFi)
    var pads: [GCController?] = [nil, nil]
    var padPrev: [[String: Bool]] = [[:], [:]]
    var menuCursor = 0
    var menuPrev: [String: Bool] = [:]
    var padLabel: SKLabelNode?
    var menuHighlight: SKShapeNode?

    var W: CGFloat { size.width }
    var H: CGFloat { size.height }
    let gravity: CGFloat = -1900

    func t(_ es: String, _ en: String) -> String { lang == .es ? es : en }
    // En Arcade la dificultad sube desde la base escogida en seleccion.
    var effectiveDifficulty: Int {
        mode == .arcade ? min(9, difficulty + arcadeRound / 2) : difficulty
    }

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
        setupControllers()
        let pl = label("", size: 10, color: SKColor(red: 0.55, green: 1, blue: 0.65, alpha: 1))
        pl.zPosition = 2000
        pl.horizontalAlignmentMode = .left
        addChild(pl)
        padLabel = pl
        updatePadLabel()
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
        case .arenaSelect: showArenaSelect()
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
        worldNode.position = .zero
        worldNode.setScale(1.0)
        farmChickens = []
        // Fondo detallado estilo arreglo A (sin personajes).
        let bg = SKSpriteNode(texture: Art02.texture(arenaBGName(arena)))
        bg.texture?.filteringMode = .nearest
        bg.size = CGSize(width: W + 4, height: H + 4)
        bg.position = CGPoint(x: W / 2, y: H / 2)
        bg.zPosition = -100
        worldNode.addChild(bg)
        if arena == .farm {
            // Gallinas de fondo junto a la cerca; se espantan con ultimates.
            for i in 0..<3 {
                let hen = SKSpriteNode(texture: Art02.texture("pollo-idle"))
                hen.texture?.filteringMode = .nearest
                hen.size = CGSize(width: 44, height: 40)
                hen.position = CGPoint(x: W * (0.68 + CGFloat(i) * 0.07), y: H * 0.335)
                hen.zPosition = -80
                worldNode.addChild(hen)
                farmChickens.append(hen)
            }
        }
        // Plataformas alineadas con la física: principal + 2 laterales + 1 alta.
        let mainW = min(W * 0.74, 820)
        let mainTop = H * 0.30
        mainPlatform = CGRect(x: (W - mainW) / 2, y: mainTop - 26, width: mainW, height: 26)
        let sideW = mainW * 0.24
        let left = CGRect(x: W / 2 - mainW * 0.42, y: H * 0.56, width: sideW, height: 16)
        let right = CGRect(x: W / 2 + mainW * 0.42 - sideW, y: H * 0.56, width: sideW, height: 16)
        let top = CGRect(x: W / 2 - sideW / 2, y: H * 0.78, width: sideW, height: 16)
        if arenaBasic {
            // Modo Básica: solo plataforma plana, barrancos a ambos lados.
            platforms = [mainPlatform]
            drawPlatform(mainPlatform, main: true)
        } else {
            platforms = [mainPlatform, left, right, top]
            drawPlatform(mainPlatform, main: true)
            drawPlatform(left, main: false)
            drawPlatform(right, main: false)
            drawPlatform(top, main: false)
        }
        // Reponer luchadores si ya existían (cambio de tamaño).
        for f in fighters { worldNode.addChild(f.node) }
        for p in projectiles { worldNode.addChild(p.node) }
        for tr in traps { worldNode.addChild(tr.node) }
    }

    func drawPlatform(_ rect: CGRect, main: Bool) {
        if arena == .mina {
            let wood = SKColor(red: 0.45, green: 0.30, blue: 0.16, alpha: 1)
            let woodDark = SKColor(red: 0.30, green: 0.19, blue: 0.10, alpha: 1)
            let crystal = SKColor(red: 0.65, green: 0.40, blue: 1, alpha: 1)
            let body = SKSpriteNode(color: main ? woodDark : wood, size: rect.size)
            body.position = CGPoint(x: rect.midX, y: rect.midY)
            body.zPosition = -50
            worldNode.addChild(body)
            let trim = SKSpriteNode(color: crystal, size: CGSize(width: rect.width, height: 5))
            trim.position = CGPoint(x: rect.midX, y: rect.maxY - 2)
            trim.zPosition = -49
            worldNode.addChild(trim)
            let planks = max(Int(rect.width / 46), 3)
            for i in 0..<planks {
                let x = rect.minX + rect.width * (CGFloat(i) + 0.5) / CGFloat(planks)
                let line = SKSpriteNode(color: woodDark, size: CGSize(width: 4, height: rect.height))
                line.position = CGPoint(x: x, y: rect.midY)
                line.zPosition = -49
                worldNode.addChild(line)
            }
            return
        }
        if arena == .cocina {
            if !main {
                // Sartén gigante como plataforma flotante.
                let pan = SKShapeNode(ellipseOf: CGSize(width: rect.width, height: rect.height + 22))
                pan.fillColor = SKColor(red: 0.16, green: 0.16, blue: 0.20, alpha: 1)
                pan.strokeColor = SKColor(red: 0.55, green: 0.55, blue: 0.62, alpha: 1)
                pan.lineWidth = 3
                pan.position = CGPoint(x: rect.midX, y: rect.midY - 4)
                pan.zPosition = -50
                worldNode.addChild(pan)
                let handle = SKSpriteNode(color: SKColor(red: 0.25, green: 0.16, blue: 0.10, alpha: 1),
                                          size: CGSize(width: 44, height: 9))
                handle.position = CGPoint(x: rect.maxX + 18, y: rect.midY - 4)
                handle.zPosition = -51
                worldNode.addChild(handle)
                return
            }
            let wood = SKColor(red: 0.62, green: 0.42, blue: 0.22, alpha: 1)
            let woodLight = SKColor(red: 0.80, green: 0.58, blue: 0.32, alpha: 1)
            let body = SKSpriteNode(color: wood, size: rect.size)
            body.position = CGPoint(x: rect.midX, y: rect.midY)
            body.zPosition = -50
            worldNode.addChild(body)
            let trim = SKSpriteNode(color: woodLight, size: CGSize(width: rect.width, height: 6))
            trim.position = CGPoint(x: rect.midX, y: rect.maxY - 2)
            trim.zPosition = -49
            worldNode.addChild(trim)
            return
        }
        if arena == .farm && !main {
            // Pacas de heno como plataformas flotantes.
            let hay = SKColor(red: 0.92, green: 0.72, blue: 0.28, alpha: 1)
            let hayDark = SKColor(red: 0.72, green: 0.52, blue: 0.16, alpha: 1)
            let body = SKSpriteNode(color: hay, size: CGSize(width: rect.width, height: rect.height + 14))
            body.position = CGPoint(x: rect.midX, y: rect.midY - 4)
            body.zPosition = -50
            worldNode.addChild(body)
            for i in 0..<4 {
                let band = SKSpriteNode(color: hayDark, size: CGSize(width: 7, height: rect.height + 14))
                band.position = CGPoint(x: rect.minX + rect.width * (CGFloat(i) + 0.5) / 4, y: rect.midY - 4)
                band.zPosition = -49
                worldNode.addChild(band)
            }
            return
        }
        if arena == .farm && main {
            let dirt = SKColor(red: 0.48, green: 0.33, blue: 0.18, alpha: 1)
            let straw = SKColor(red: 0.95, green: 0.78, blue: 0.32, alpha: 1)
            let body = SKSpriteNode(color: dirt, size: rect.size)
            body.position = CGPoint(x: rect.midX, y: rect.midY)
            body.zPosition = -50
            worldNode.addChild(body)
            let topBand = SKSpriteNode(color: straw, size: CGSize(width: rect.width, height: 7))
            topBand.position = CGPoint(x: rect.midX, y: rect.maxY - 2)
            topBand.zPosition = -49
            worldNode.addChild(topBand)
            return
        }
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

    func skinName(_ kind: FighterKind, _ skin: Int) -> String {
        if skin == 0 { return t("NORMAL", "NORMAL") }
        switch (kind, skin) {
        case (.caona, 1): return t("GALA DORADA", "GOLD GALA")
        case (.caona, _): return t("GUERRERA NOCHE", "NIGHT WARRIOR")
        case (.quebrantador, 1): return t("RAÍCES OTOÑO", "AUTUMN ROOTS")
        case (.quebrantador, _): return t("CRISTAL VIOLETA", "VIOLET CRYSTAL")
        case (.pollo, 1): return t("DORADO", "GOLDEN")
        case (.pollo, _): return t("SHERIFF", "SHERIFF")
        case (.segis, 1): return "SANTA"
        case (.segis, _): return "GUAYABERA"
        case (.kaito, 1): return t("SOMBRA BLANCA", "WHITE SHADOW")
        case (.kaito, _): return t("LLAMA ROJA", "RED FLAME")
        case (.sazon, 1): return t("CHEF DORADA", "GOLD CHEF")
        case (.sazon, _): return t("NOCHE DE GALA", "GALA NIGHT")
        case (.pepita, 1): return t("PEPITA DE ORO", "GOLD NUGGET")
        case (.pepita, _): return t("CRISTAL MINA", "MINE CRYSTAL")
        case (.monty, 1): return t("CAMUFLAJE", "CAMO")
        case (.monty, _): return t("NEÓN", "NEON")
        }
    }

    func arenaName(_ kind: ArenaKind) -> String {
        switch kind {
        case .ceiba: return t("LA CEIBA", "THE CEIBA")
        case .farm: return "THE FARM HOUSE"
        case .mina: return t("LA MINA PROFUNDA", "THE DEEP MINE")
        case .cocina: return t("LA COCINA GIGANTE", "THE GIANT KITCHEN")
        }
    }

    func arenaBGName(_ kind: ArenaKind) -> String {
        switch kind {
        case .ceiba: return Art02.exists("arena-ceiba04") ? "arena-ceiba04" : "arena-ceiba03"
        case .farm: return Art02.exists("arena-farm04") ? "arena-farm04" : "arena-farm03"
        case .mina: return Art02.exists("arena-mina04") ? "arena-mina04" : "arena-mina03"
        case .cocina: return Art02.exists("arena-cocina04") ? "arena-cocina04" : "arena-cocina03"
        }
    }

    func showTitle() {
        screen = .title
        clearOverlay()
        controlsNode.removeAllChildren()
        hudNode.removeAllChildren()
        hudLabels = []; hudStockLabels = []; hudUltBars = []; timerLabel = nil
        comboLabels = [nil, nil]
        for f in fighters { f.node.removeFromParent() }
        fighters = []
        for p in projectiles { p.node.removeFromParent() }
        projectiles = []
        for tr in traps { tr.node.removeFromParent() }
        traps = []
        SoundEngine.shared.stopMusic()
        SoundEngine.shared.startMenuMusic()

        // Intro nueva: bandas de atardecer + logo grande con sombra.
        for i in 0..<7 {
            let colors: [SKColor] = [
                SKColor(red: 0.24, green: 0.10, blue: 0.45, alpha: 0.55),
                SKColor(red: 0.55, green: 0.16, blue: 0.55, alpha: 0.45),
                SKColor(red: 0.85, green: 0.25, blue: 0.45, alpha: 0.40),
                SKColor(red: 0.98, green: 0.45, blue: 0.25, alpha: 0.38),
                SKColor(red: 1.0, green: 0.65, blue: 0.25, alpha: 0.35),
                SKColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 0.32),
                SKColor(red: 0.35, green: 0.16, blue: 0.40, alpha: 0.45),
            ]
            let band = SKSpriteNode(color: colors[i],
                                    size: CGSize(width: W, height: H / 7 + 2))
            band.position = CGPoint(x: W / 2, y: H - H / 14 - CGFloat(i) * H / 7)
            band.zPosition = -10
            overlayNode.addChild(band)
        }
        let shadow = label("PIXEL RUMBLE", size: min(W * 0.058, 52),
                           color: SKColor(red: 0.30, green: 0.08, blue: 0.35, alpha: 1))
        shadow.position = CGPoint(x: W / 2 + 4, y: H * 0.86 - 4)
        overlayNode.addChild(shadow)
        let title = label("PIXEL RUMBLE", size: min(W * 0.058, 52),
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.86)
        overlayNode.addChild(title)
        let sub = label(t("ALPHA 0.4 · 8 LUCHADORES · 4 ARENAS · COMBOS",
                          "ALPHA 0.4 · 8 FIGHTERS · 4 ARENAS · COMBOS"), size: 12,
                        color: .white)
        sub.position = CGPoint(x: W / 2, y: H * 0.86 - 40)
        overlayNode.addChild(sub)

        // Los 8 luchadores en fila sobre la plataforma, idle animado.
        for (i, kind) in allFighterKinds.enumerated() {
            let art = Fighter(kind: kind, player: 0).artName
            let node = SKSpriteNode(texture: Art02.texture("\(art)-idle"))
            node.texture?.filteringMode = .nearest
            let hh: CGFloat = kind == .quebrantador ? 128 : 96
            node.size = CGSize(width: hh * 420 / 380, height: hh)
            let fx = 0.07 + CGFloat(i) * 0.123
            node.position = CGPoint(x: W * fx, y: mainPlatform.maxY + hh / 2 - 4)
            if fx > 0.5 && kind != .quebrantador { node.xScale = -1 }
            overlayNode.addChild(node)
            let bob = SKAction.sequence([
                SKAction.moveBy(x: 0, y: 5, duration: 0.5 + Double(i % 3) * 0.08),
                SKAction.moveBy(x: 0, y: -5, duration: 0.5 + Double(i % 3) * 0.08),
            ])
            bob.timingMode = .easeInEaseOut
            node.run(SKAction.repeatForever(bob))
        }

        let bw = min(W * 0.34, 330)
        menuButton(t("ARCADE", "ARCADE"), at: CGPoint(x: W / 2, y: H * 0.62),
                   width: bw, height: 52, action: "mode_arcade", fontSize: 18,
                   fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
        menuButton("VS CPU", at: CGPoint(x: W / 2, y: H * 0.62 - 62),
                   width: bw, height: 50, action: "mode_cpu", fontSize: 16)
        menuButton(t("VS 2 JUGADORES", "VS 2 PLAYERS"), at: CGPoint(x: W / 2, y: H * 0.62 - 122),
                   width: bw, height: 50, action: "mode_2p", fontSize: 15)
        menuButton(t("SKINS", "SKINS"), at: CGPoint(x: W / 2 - bw / 4 - 4, y: H * 0.62 - 178),
                   width: bw / 2 - 6, height: 42, action: "skins", fontSize: 12)
        menuButton(lang == .es ? "ESPAÑOL" : "ENGLISH",
                   at: CGPoint(x: W / 2 + bw / 4 + 4, y: H * 0.62 - 178),
                   width: bw / 2 - 6, height: 42, action: "lang", fontSize: 12)
        let version = label("ALPHA 0.4", size: 10,
                            color: SKColor.white.withAlphaComponent(0.75))
        version.position = CGPoint(x: W - 58, y: 20)
        overlayNode.addChild(version)
        let padHelp = label(t("CONTROLES: XBOX · PLAYSTATION · SWITCH PRO · BACKBONE",
                              "CONTROLLERS: XBOX · PLAYSTATION · SWITCH PRO · BACKBONE"),
                            size: 9, color: SKColor.white.withAlphaComponent(0.8))
        padHelp.position = CGPoint(x: W / 2, y: 20)
        overlayNode.addChild(padHelp)
        // Hojas/partículas flotando sobre el atardecer.
        for i in 0..<22 {
            let leaf = SKSpriteNode(color: SKColor(red: 1, green: 0.75, blue: 0.35, alpha: 0.8),
                                    size: CGSize(width: 6, height: 4))
            leaf.position = CGPoint(x: CGFloat.random(in: 0...W),
                                    y: CGFloat.random(in: H * 0.35...H * 0.95))
            leaf.zRotation = CGFloat.random(in: 0...3)
            overlayNode.addChild(leaf)
            let drift = SKAction.sequence([
                SKAction.group([
                    SKAction.moveBy(x: -46 - CGFloat(i % 5) * 9, y: -26, duration: 3.2),
                    SKAction.rotate(byAngle: 2.4, duration: 3.2),
                ]),
                SKAction.moveBy(x: 46 + CGFloat(i % 5) * 9, y: 26, duration: 0),
            ])
            leaf.run(SKAction.repeatForever(drift))
        }
    }

    // Selección estilo Marvel vs Capcom: parrilla central de retratos,
    // arte grande a cada lado con nombre y skin.
    func showSelect(player: Int) {
        screen = player == 0 ? .selectP1 : .selectP2
        clearOverlay()
        SoundEngine.shared.startSelectMusic()
        let who = mode == .arcade
            ? t("ARCADE: ELIGE TU LUCHADOR", "ARCADE: CHOOSE YOUR FIGHTER")
            : mode == .cpu && player == 1
            ? t("ELIGE AL RIVAL (CPU)", "CHOOSE THE RIVAL (CPU)")
            : t("JUGADOR \(player + 1): ELIGE", "PLAYER \(player + 1): CHOOSE")
        let title = label(who, size: 20, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.93)
        overlayNode.addChild(title)

        // Arte grande: izquierda P1, derecha P2/CPU (o el que se está eligiendo).
        func bigArt(kind: FighterKind, skin: Int, side: Int, active: Bool) {
            let art = Fighter(kind: kind, player: 0).artName
            let texName = skin > 0 && Art02.exists("\(art)s\(skin)-idle")
                ? "\(art)s\(skin)-idle" : "\(art)-idle"
            let node = SKSpriteNode(texture: Art02.texture(texName))
            node.texture?.filteringMode = .nearest
            let hh = H * (kind == .quebrantador ? 0.62 : 0.52)
            node.size = CGSize(width: hh * 420 / 380, height: hh)
            node.position = CGPoint(x: side == 0 ? W * 0.16 : W * 0.84, y: H * 0.48)
            if side == 1 && kind != .quebrantador { node.xScale = -1 }
            node.alpha = active ? 1 : 0.75
            overlayNode.addChild(node)
            let bob = SKAction.sequence([
                SKAction.moveBy(x: 0, y: 6, duration: 0.55),
                SKAction.moveBy(x: 0, y: -6, duration: 0.55),
            ])
            bob.timingMode = .easeInEaseOut
            node.run(SKAction.repeatForever(bob))
            let plate = panel(width: W * 0.26, height: 64,
                              at: CGPoint(x: side == 0 ? W * 0.16 : W * 0.84, y: H * 0.145))
            plate.fillColor = side == 0
                ? SKColor(red: 0.55, green: 0.14, blue: 0.14, alpha: 0.95)
                : SKColor(red: 0.16, green: 0.20, blue: 0.55, alpha: 0.95)
            overlayNode.addChild(plate)
            let name = label(fighterName(kind), size: fighterName(kind).count > 13 ? 11 : 14)
            name.position = CGPoint(x: side == 0 ? W * 0.16 : W * 0.84, y: H * 0.145 + 14)
            overlayNode.addChild(name)
            let skinLabel = label(t("SKIN: ", "SKIN: ") + skinName(kind, skin), size: 10,
                                  color: SKColor(red: 1, green: 0.85, blue: 0.45, alpha: 1))
            skinLabel.position = CGPoint(x: side == 0 ? W * 0.16 : W * 0.84, y: H * 0.145 - 16)
            overlayNode.addChild(skinLabel)
            menuButtons.append((CGRect(x: (side == 0 ? W * 0.16 : W * 0.84) - W * 0.13,
                                       y: H * 0.145 - 32, width: W * 0.26, height: 64),
                                side == 0 ? "skin_p1" : "skin_p2"))
        }
        bigArt(kind: p1Kind, skin: p1Skin, side: 0, active: player == 0)
        bigArt(kind: p2Kind, skin: p2Skin, side: 1, active: player == 1)
        let vs = label("VS", size: 30, color: SKColor(red: 1, green: 0.35, blue: 0.25, alpha: 1))
        vs.position = CGPoint(x: W / 2, y: H * 0.80)
        overlayNode.addChild(vs)

        // Parrilla 4x2 de retratos en el centro.
        let cell = min(W * 0.085, H * 0.20)
        let gridW = cell * 4 + 10 * 3
        for (i, kind) in allFighterKinds.enumerated() {
            let col = i % 4, row = i / 4
            let x = W / 2 - gridW / 2 + cell / 2 + CGFloat(col) * (cell + 10)
            let y = H * 0.60 - CGFloat(row) * (cell + 12)
            let art = Fighter(kind: kind, player: 0).artName
            let isPicked = (player == 0 && kind == p1Kind) || (player == 1 && kind == p2Kind)
            let card = panel(width: cell, height: cell, at: CGPoint(x: x, y: y))
            card.fillColor = isPicked
                ? SKColor(red: 0.62, green: 0.35, blue: 0.10, alpha: 0.97)
                : SKColor(red: 0.10, green: 0.07, blue: 0.20, alpha: 0.92)
            card.strokeColor = isPicked ? .white
                : SKColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 1)
            card.lineWidth = isPicked ? 4 : 2.5
            overlayNode.addChild(card)
            let sprite = SKSpriteNode(texture: Art02.texture("\(art)-idle"))
            sprite.texture?.filteringMode = .nearest
            sprite.size = CGSize(width: cell * 1.05, height: cell * 0.95)
            sprite.position = CGPoint(x: x, y: y)
            overlayNode.addChild(sprite)
            menuButtons.append((CGRect(x: x - cell / 2, y: y - cell / 2,
                                       width: cell, height: cell), "pick_\(art)"))
        }
        if mode != .twoPlayers {
            // Selector de dificultad CPU 1-9 junto al lado del rival.
            let dl = label(t("CPU NIVEL \(difficulty)/9", "CPU LEVEL \(difficulty)/9"),
                           size: 12, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
            dl.position = CGPoint(x: W * 0.84, y: H * 0.145 - 52)
            overlayNode.addChild(dl)
            menuButton("-", at: CGPoint(x: W * 0.84 - 74, y: H * 0.145 - 52),
                       width: 40, height: 36, action: "diff_down", fontSize: 16)
            menuButton("+", at: CGPoint(x: W * 0.84 + 74, y: H * 0.145 - 52),
                       width: 40, height: 36, action: "diff_up", fontSize: 16)
            // Barra de nivel 1-9.
            for n in 1...9 {
                let seg = SKSpriteNode(color: n <= difficulty
                    ? SKColor(red: 1, green: 0.55, blue: 0.2, alpha: 1)
                    : SKColor.white.withAlphaComponent(0.25),
                    size: CGSize(width: 13, height: 8))
                seg.position = CGPoint(x: W * 0.84 - 64 + CGFloat(n - 1) * 16,
                                       y: H * 0.145 - 82)
                overlayNode.addChild(seg)
            }
        }
        let hint = label(t("TOCA UN RETRATO · TOCA LA PLACA PARA CAMBIAR SKIN",
                           "TAP A PORTRAIT · TAP THE PLATE TO CHANGE SKIN"), size: 10,
                         color: SKColor(red: 0.9, green: 0.85, blue: 1, alpha: 1))
        hint.position = CGPoint(x: W / 2, y: H * 0.60 - 2 * (cell + 12) - 8)
        overlayNode.addChild(hint)
        menuButton(t("ATRÁS", "BACK"), at: CGPoint(x: W / 2, y: H * 0.07),
                   width: 170, height: 42, action: "back_title", fontSize: 13)
    }

    func showArenaSelect() {
        screen = .arenaSelect
        clearOverlay()
        let title = label(t("ELIGE LA ARENA", "CHOOSE THE ARENA"), size: 22,
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.92)
        overlayNode.addChild(title)
        let cardW = min(W * 0.215, 260)
        let cardH = H * 0.52
        let totalW = cardW * 4 + 14 * 3
        var x = W / 2 - totalW / 2 + cardW / 2
        let y = H * 0.56
        for kind in allArenaKinds {
            let card = panel(width: cardW, height: cardH, at: CGPoint(x: x, y: y))
            if kind == arena {
                card.strokeColor = .white
                card.lineWidth = 4
            }
            overlayNode.addChild(card)
            let img = SKSpriteNode(texture: Art02.texture(arenaBGName(kind)))
            img.texture?.filteringMode = .nearest
            img.size = CGSize(width: cardW - 10, height: cardH * 0.68)
            img.position = CGPoint(x: x, y: y + cardH * 0.12)
            overlayNode.addChild(img)
            let name = label(arenaName(kind), size: arenaName(kind).count > 16 ? 9 : 11)
            name.position = CGPoint(x: x, y: y - cardH / 2 + 52)
            overlayNode.addChild(name)
            let modeLabel = label(kind == arena && arenaBasic
                                  ? t("MODO: BÁSICA", "MODE: BASIC")
                                  : t("MODO: REGULAR", "MODE: REGULAR"), size: 10,
                                  color: SKColor(red: 1, green: 0.85, blue: 0.45, alpha: 1))
            modeLabel.position = CGPoint(x: x, y: y - cardH / 2 + 26)
            overlayNode.addChild(modeLabel)
            menuButtons.append((CGRect(x: x - cardW / 2, y: y - cardH / 2,
                                       width: cardW, height: cardH),
                                "arena_\(kind)"))
            x += cardW + 14
        }
        let hint = label(t("TOCA LA ARENA · TOCA DE NUEVO PARA REGULAR/BÁSICA",
                           "TAP AN ARENA · TAP AGAIN FOR REGULAR/BASIC"), size: 10,
                         color: SKColor(red: 0.9, green: 0.85, blue: 1, alpha: 1))
        hint.position = CGPoint(x: W / 2, y: H * 0.56 - cardH / 2 - 26)
        overlayNode.addChild(hint)
        let bw = min(W * 0.36, 350)
        menuButton(t("¡A PELEAR!", "FIGHT!"), at: CGPoint(x: W / 2, y: H * 0.13),
                   width: bw, height: 56, action: "arena_done", fontSize: 18,
                   fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
        menuButton(t("ATRÁS", "BACK"), at: CGPoint(x: W * 0.10, y: H * 0.13),
                   width: 150, height: 44, action: "back_select", fontSize: 13)
    }

    func fighterName(_ kind: FighterKind) -> String {
        switch kind {
        case .caona: return "CAONA Y KUKÚ"
        case .quebrantador: return "EL QUEBRANTADOR"
        case .pollo: return "POLLO"
        case .segis: return "SEGIS"
        case .kaito: return "KAITO"
        case .sazon: return "DOÑA SAZÓN"
        case .pepita: return "PEPITA"
        case .monty: return "MONTY"
        }
    }

    func showVersus() {
        screen = .versus
        clearOverlay()
        buildArena()
        // Pantalla VS dramática: arte grande, VS central, datos abajo.
        let title = label(mode == .arcade
                          ? t("ARCADE · PELEA \(arcadeRound + 1)", "ARCADE · FIGHT \(arcadeRound + 1)")
                          : t("CONFIGURA LA PELEA", "MATCH SETUP"), size: 20,
                          color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
        title.position = CGPoint(x: W / 2, y: H * 0.93)
        overlayNode.addChild(title)
        for side in 0...1 {
            let kind = side == 0 ? p1Kind : p2Kind
            let skin = side == 0 ? p1Skin : p2Skin
            let art = Fighter(kind: kind, player: 0).artName
            let texName = skin > 0 && Art02.exists("\(art)s\(skin)-strike")
                ? "\(art)s\(skin)-strike" : "\(art)-strike"
            let node = SKSpriteNode(texture: Art02.texture(texName))
            node.texture?.filteringMode = .nearest
            let hh = H * (kind == .quebrantador ? 0.58 : 0.48)
            node.size = CGSize(width: hh * 420 / 380, height: hh)
            node.position = CGPoint(x: side == 0 ? W * 0.24 : W * 0.76, y: H * 0.56)
            if side == 1 && kind != .quebrantador { node.xScale = -1 }
            overlayNode.addChild(node)
            let name = label(fighterName(kind), size: 16,
                             color: side == 0 ? SKColor(red: 1, green: 0.6, blue: 0.4, alpha: 1)
                                              : SKColor(red: 0.65, green: 0.75, blue: 1, alpha: 1))
            name.position = CGPoint(x: side == 0 ? W * 0.24 : W * 0.76, y: H * 0.56 - hh / 2 - 24)
            overlayNode.addChild(name)
        }
        let vs = label("VS", size: 44, color: SKColor(red: 1, green: 0.35, blue: 0.25, alpha: 1))
        vs.position = CGPoint(x: W / 2, y: H * 0.58)
        overlayNode.addChild(vs)
        let pulse = SKAction.sequence([
            SKAction.scale(to: 1.18, duration: 0.35),
            SKAction.scale(to: 1.0, duration: 0.35),
        ])
        pulse.timingMode = .easeInEaseOut
        vs.run(SKAction.repeatForever(pulse))
        SoundEngine.shared.vsSting()

        let bw = min(W * 0.30, 300)
        menuButton(arenaName(arena) + (arenaBasic ? t(" · BÁSICA", " · BASIC") : t(" · REGULAR", " · REGULAR")),
                   at: CGPoint(x: W * 0.24, y: H * 0.16),
                   width: bw, height: 46, action: "arena_menu", fontSize: 12)
        let ruleText = rule == .stocks
            ? t("REGLA: 3 VIDAS", "RULE: 3 STOCKS")
            : t("REGLA: 2 MINUTOS", "RULE: 2 MINUTES")
        menuButton(ruleText, at: CGPoint(x: W * 0.76, y: H * 0.16),
                   width: bw, height: 46, action: "rule", fontSize: 13)
        if mode != .twoPlayers {
            menuButton(t("CPU NIVEL \(difficulty)/9", "CPU LEVEL \(difficulty)/9"),
                       at: CGPoint(x: W / 2, y: H * 0.16),
                       width: bw * 0.8, height: 46, action: "difficulty", fontSize: 13)
        }
        menuButton(t("¡A PELEAR!", "FIGHT!"), at: CGPoint(x: W / 2, y: H * 0.30),
                   width: bw, height: 58, action: "start", fontSize: 19,
                   fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
        menuButton(t("ATRÁS", "BACK"), at: CGPoint(x: W * 0.08, y: H * 0.07),
                   width: 140, height: 40, action: "back_select", fontSize: 12)
    }


    func showPause() {
        screen = .paused
        clearOverlay()
        SoundEngine.shared.pauseSound()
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
        if mode != .twoPlayers {
            let dl = label(t("CPU NIVEL \(effectiveDifficulty)/9",
                             "CPU LEVEL \(effectiveDifficulty)/9"),
                           size: 11, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
            dl.position = CGPoint(x: W / 2, y: H / 2 + ph / 2 - 72)
            overlayNode.addChild(dl)
        }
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
        if mode == .arcade {
            let won = fighters.count == 2 && fighters[0].stocks > 0
                && (fighters[1].eliminated || fighters[0].kos > fighters[1].kos)
            let lastFight = arcadeRound >= arcadeQueue.count - 1
            if won && !lastFight {
                menuButton(t("SIGUIENTE PELEA", "NEXT FIGHT"), at: CGPoint(x: W / 2, y: H / 2 - 24),
                           width: bw, height: 54, action: "arcade_next", fontSize: 16,
                           fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
            } else {
                menuButton(won ? t("OTRA VEZ", "PLAY AGAIN") : t("REINTENTAR", "RETRY"),
                           at: CGPoint(x: W / 2, y: H / 2 - 24),
                           width: bw, height: 54, action: "rematch", fontSize: 16,
                           fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
            }
            menuButton(t("MENÚ", "MENU"), at: CGPoint(x: W / 2, y: H / 2 - 94),
                       width: bw, height: 50, action: "quit", fontSize: 15)
            return
        }
        menuButton(t("REVANCHA", "REMATCH"), at: CGPoint(x: W / 2, y: H / 2 - 24),
                   width: bw, height: 54, action: "rematch", fontSize: 17,
                   fill: SKColor(red: 0.62, green: 0.16, blue: 0.16, alpha: 0.97))
        menuButton(t("MENÚ", "MENU"), at: CGPoint(x: W / 2, y: H / 2 - 94),
                   width: bw, height: 50, action: "quit", fontSize: 15)
    }

    func handleMenuAction(_ action: String) {
        SoundEngine.shared.start()
        if action.hasPrefix("pick_") {
            SoundEngine.shared.confirm()
        } else if action.hasPrefix("back") || action == "quit" {
            SoundEngine.shared.cancel()
        } else {
            SoundEngine.shared.select()
        }
        switch action {
        case "mode_cpu":
            mode = .cpu
            showSelect(player: 0)
        case "mode_2p":
            mode = .twoPlayers
            showSelect(player: 0)
        case "mode_arcade":
            mode = .arcade
            arcadeRound = 0
            showSelect(player: 0)
        case "lang":
            lang = lang == .es ? .en : .es
            showTitle()
        case "skins":
            // Skins: entra a selección; toca la placa para cambiar skin.
            mode = .cpu
            showSelect(player: 0)
        case "skin_p1":
            p1Skin = (p1Skin + 1) % 3
            SoundEngine.shared.skinChange()
            showSelect(player: screen == .selectP2 ? 1 : 0)
        case "skin_p2":
            p2Skin = (p2Skin + 1) % 3
            SoundEngine.shared.skinChange()
            showSelect(player: screen == .selectP2 ? 1 : 0)
        case "back_title":
            showTitle()
        case "back_select":
            showSelect(player: mode == .arcade ? 0 : 1)
        case "arena_menu":
            showArenaSelect()
        case "arena_done":
            if mode == .arcade && arcadeQueue.isEmpty {
                // Escalera random sin jefe final: todos son luchadores.
                arcadeQueue = allFighterKinds.filter { $0 != p1Kind }.shuffled()
                arcadeRound = 0
                p2Kind = arcadeQueue[0]
                p2Skin = Int.random(in: 0...2)
            }
            showVersus()
        case "rule":
            rule = rule == .stocks ? .time : .stocks
            showVersus()
        case "difficulty":
            difficulty = difficulty % 9 + 1
            showVersus()
        case "diff_down":
            difficulty = max(1, difficulty - 1)
            SoundEngine.shared.select()
            showSelect(player: screen == .selectP2 ? 1 : 0)
        case "diff_up":
            difficulty = min(9, difficulty + 1)
            SoundEngine.shared.select()
            showSelect(player: screen == .selectP2 ? 1 : 0)
        case "start", "rematch", "restart":
            startMatch()
        case "arcade_next":
            arcadeRound += 1
            if arcadeRound < arcadeQueue.count {
                p2Kind = arcadeQueue[arcadeRound]
                p2Skin = Int.random(in: 0...2)
                /* Arcade: sube desde la base escogida (ver effectiveDifficulty) */
                arena = allArenaKinds.randomElement() ?? .ceiba
                showVersus()
            } else {
                winnerText = t("¡CAMPEÓN DEL ARCADE!", "ARCADE CHAMPION!")
                showEnd()
            }
        case "resume":
            clearOverlay()
            screen = .fight
        case "quit":
            arcadeQueue = []
            arcadeRound = 0
            showTitle()
        default:
            if action.hasPrefix("pick_") {
                let art = String(action.dropFirst(5))
                let kind = allFighterKinds.first {
                    Fighter(kind: $0, player: 0).artName == art
                } ?? .caona
                if screen == .selectP1 {
                    p1Kind = kind
                    if mode == .arcade {
                        showArenaSelect()
                    } else {
                        showSelect(player: 1)
                    }
                } else {
                    p2Kind = kind
                    showArenaSelect()
                }
            } else if action.hasPrefix("arena_") {
                let name = String(action.dropFirst(6))
                let kind: ArenaKind = name == "farm" ? .farm
                    : name == "mina" ? .mina
                    : name == "cocina" ? .cocina : .ceiba
                if kind == arena {
                    arenaBasic.toggle()
                } else {
                    arena = kind
                    arenaBasic = false
                }
                SoundEngine.shared.arenaSelect()
                buildArena()
                showArenaSelect()
            }
        }
    }

    // MARK: - Pelea: arranque, HUD y controles

    func startMatch() {
        buildArena()
        clearOverlay()
        for f in fighters { f.node.removeFromParent() }
        for p in projectiles { p.node.removeFromParent() }
        for tr in traps { tr.node.removeFromParent() }
        projectiles = []
        traps = []
        inputs = [InputState(), InputState()]
        ultSequence = nil
        matchTimer = 120

        hazardTimer = 6
        hazardNode?.removeFromParent()
        hazardNode = nil
        hazardKind = ""
        hitstopTimer = 0
        let f1 = Fighter(kind: p1Kind, player: 0)
        let f2 = Fighter(kind: p2Kind, player: 1)
        f1.skin = p1Skin
        f2.skin = p2Skin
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
        menuHighlight?.isHidden = true
        layoutHUD()
        layoutControls()
        screen = .countdown
        countdownTimer = 3.6
        countdownShown = 99
        SoundEngine.shared.start()
        SoundEngine.shared.farmTheme = arena == .farm
        SoundEngine.shared.theme = arena == .farm ? 1 : arena == .mina ? 2 : arena == .cocina ? 3 : 0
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
            // Panel manga con retrato del luchador.
            let panel = SKShapeNode(rectOf: CGSize(width: 208, height: 118), cornerRadius: 10)
            panel.fillColor = SKColor.black.withAlphaComponent(0.45)
            panel.strokeColor = colors[i]; panel.lineWidth = 2.5
            panel.position = CGPoint(x: x, y: H - 66)
            hudNode.addChild(panel)
            let kinds = [p1Kind, p2Kind]
            let art = Fighter(kind: kinds[i], player: i).artName
            let portrait = SKSpriteNode(texture: Art02.texture("\(art)-idle"))
            portrait.texture?.filteringMode = .nearest
            portrait.size = CGSize(width: 76, height: 69)
            portrait.position = CGPoint(x: x + (i == 0 ? -62 : 62), y: H - 66)
            if i == 1 { portrait.xScale = -1 }
            hudNode.addChild(portrait)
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
        let ann = label("", size: 58, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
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

        if mode != .twoPlayers {
            if pads[0] == nil {
            layoutPlayerControls(player: 0, joystickCenter: CGPoint(x: 96 + safeInsets.left, y: 92),
                                 buttonsCenter: CGPoint(x: W - 118 - safeInsets.right, y: 96),
                                 scale: 1.0)
            }
        } else {
            // 2P mismo equipo: P1 mitad izquierda, P2 mitad derecha.
            if pads[0] == nil {
                layoutPlayerControls(player: 0, joystickCenter: CGPoint(x: 74 + safeInsets.left, y: 80),
                                     buttonsCenter: CGPoint(x: W * 0.36, y: 84), scale: 0.82)
            }
            if pads[1] == nil {
                layoutPlayerControls(player: 1, joystickCenter: CGPoint(x: W - 74 - safeInsets.right, y: 80),
                                     buttonsCenter: CGPoint(x: W * 0.64, y: 84), scale: 0.82)
            }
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


    // MARK: - Controles fisicos (GameController)
    // Xbox, PlayStation DualSense/DualShock, Switch Pro, Backbone One y
    // MFi entran como extendedGamepad. Deteccion automatica en caliente:
    // al conectar se ocultan los botones digitales de ese jugador; al
    // desconectar vuelven sin interrumpir la pelea.
    func setupControllers() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.refreshPads()
        }
        nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.refreshPads()
        }
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        refreshPads()
    }

    func refreshPads() {
        let found = GCController.controllers().filter { $0.extendedGamepad != nil }
        let before = pads.compactMap { $0 }.count
        pads = [found.first, found.count > 1 ? found[1] : nil]
        padPrev = [[:], [:]]
        if pads.compactMap({ $0 }).count != before {
            if screen == .fight || screen == .countdown { layoutControls() }
            updatePadLabel()
        }
    }

    func padName(_ c: GCController) -> String {
        let v = (c.vendorName ?? "") + " " + c.productCategory
        if v.lowercased().contains("backbone") { return "Backbone" }
        if v.lowercased().contains("xbox") { return "Xbox" }
        if v.lowercased().contains("dualsense") || v.lowercased().contains("dualshock")
            || v.lowercased().contains("playstation") { return "PlayStation" }
        if v.lowercased().contains("switch") || v.lowercased().contains("nintendo") {
            return "Switch Pro"
        }
        return c.vendorName ?? t("Control", "Controller")
    }

    func updatePadLabel() {
        let names = pads.enumerated().compactMap { i, c in
            c.map { "P\(i + 1) \(padName($0))" }
        }
        padLabel?.text = names.isEmpty ? "" : "🎮 " + names.joined(separator: "  ")
        padLabel?.position = CGPoint(x: 12 + safeInsets.left, y: H - 18)
    }

    func pollControllers() {
        updatePadLabel()
        for player in 0..<2 {
            guard let pad = pads[player]?.extendedGamepad else { continue }
            let input = inputs[player]
            // Movimiento: stick izquierdo o d-pad.
            var mx = CGFloat(pad.leftThumbstick.xAxis.value)
            var my = CGFloat(pad.leftThumbstick.yAxis.value)
            if pad.dpad.left.isPressed { mx = -1 }
            if pad.dpad.right.isPressed { mx = 1 }
            if pad.dpad.up.isPressed { my = 1 }
            if pad.dpad.down.isPressed { my = -1 }
            if abs(mx) < 0.18 { mx = 0 }
            if abs(my) < 0.18 { my = 0 }
            if screen == .fight || screen == .countdown {
                input.moveX = mx
                input.moveY = my
            }
            // Mapeo: X ataque/combo, B especial direccional, A salto,
            // Y agarre, RB/RT escudo, LB esquiva (escudo+direccion),
            // LT ultimate, Menu pausa.
            let map: [(String, Bool)] = [
                ("a", pad.buttonX.isPressed),
                ("b", pad.buttonB.isPressed),
                ("jump", pad.buttonA.isPressed),
                ("grab", pad.buttonY.isPressed),
                ("shield", pad.rightShoulder.isPressed || pad.rightTrigger.isPressed
                    || pad.leftShoulder.isPressed),
                ("ult", pad.leftTrigger.isPressed),
            ]
            for (name, down) in map {
                let was = padPrev[player][name] ?? false
                if down && !was { input.press(name) }
                if !down && was { input.release(name) }
                padPrev[player][name] = down
            }
            // Pausa con Menu/Start.
            let menuDown = pad.buttonMenu.isPressed
            if menuDown && !(padPrev[player]["menu"] ?? false) {
                if screen == .fight { showPause() }
                else if screen == .paused { handleMenuAction("resume") }
            }
            padPrev[player]["menu"] = menuDown
            // Navegacion de menus solo con el control de P1 (o el de P2
            // en su pantalla de seleccion).
            let navPlayer = screen == .selectP2 ? 1 : 0
            if player == navPlayer && screen != .fight && screen != .countdown {
                pollMenuNav(pad: pad, mx: mx, my: my)
            }
        }
    }

    func pollMenuNav(pad: GCExtendedGamepad, mx: CGFloat, my: CGFloat) {
        guard !menuButtons.isEmpty else { return }
        menuCursor = max(0, min(menuCursor, menuButtons.count - 1))
        func edge(_ key: String, _ down: Bool) -> Bool {
            let was = menuPrev[key] ?? false
            menuPrev[key] = down
            return down && !was
        }
        var moved = false
        if edge("right", mx > 0.6) { menuCursor = min(menuCursor + 1, menuButtons.count - 1); moved = true }
        if edge("left", mx < -0.6) { menuCursor = max(menuCursor - 1, 0); moved = true }
        if edge("down", my < -0.6) { menuCursor = min(menuCursor + 4, menuButtons.count - 1); moved = true }
        if edge("up", my > 0.6) { menuCursor = max(menuCursor - 4, 0); moved = true }
        if moved { SoundEngine.shared.select() }
        // Marco de cursor manga sobre el boton actual.
        if menuHighlight == nil {
            let hl = SKShapeNode(rectOf: CGSize(width: 10, height: 10), cornerRadius: 8)
            hl.fillColor = .clear
            hl.strokeColor = SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1)
            hl.lineWidth = 3
            hl.zPosition = 1500
            addChild(hl)
            menuHighlight = hl
        }
        let rect = menuButtons[menuCursor].rect
        menuHighlight?.isHidden = false
        menuHighlight?.path = CGPath(roundedRect: CGRect(x: -rect.width / 2 - 4,
                                                         y: -rect.height / 2 - 4,
                                                         width: rect.width + 8,
                                                         height: rect.height + 8),
                                     cornerWidth: 10, cornerHeight: 10, transform: nil)
        menuHighlight?.position = CGPoint(x: rect.midX, y: rect.midY)
        if edge("confirm", pad.buttonA.isPressed) {
            handleMenuAction(menuButtons[menuCursor].action)
            menuCursor = 0
        }
        if edge("cancel", pad.buttonB.isPressed) {
            switch screen {
            case .selectP1, .arenaSelect, .versus: handleMenuAction("back_title")
            case .selectP2: handleMenuAction("back_select")
            case .paused: handleMenuAction("resume")
            case .ended: handleMenuAction("quit")
            default: break
            }
            menuCursor = 0
        }
        if edge("skin", pad.buttonY.isPressed) {
            if screen == .selectP1 { handleMenuAction("skin_p1") }
            if screen == .selectP2 { handleMenuAction("skin_p2") }
        }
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
                let players = (mode != .twoPlayers ? [0] : [0, 1]).filter { pads[$0] == nil }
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
        if f.kind == .pollo || f.kind == .segis {
            return attackDefNew(f, name: name)
        }
        if f.kind == .kaito || f.kind == .sazon || f.kind == .pepita || f.kind == .monty {
            return attackDef03(f, name: name)
        }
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
                             offsetX: f.kind == .quebrantador ? 72 : 54, offsetY: 0,
                             width: 56, height: 80, unblockable: true)
        default:
            return nil
        }
    }

    // Movesets de Pollo (zoner armado) y Segis (truco/soporte).
    func attackDefNew(_ f: Fighter, name: String) -> AttackDef? {
        let pollo = f.kind == .pollo
        switch name {
        case "neutralA":   // Pollo: picotazos en combo. Segis: burbujas moradas.
            let stage = f.comboStage
            return AttackDef(damage: pollo ? (stage == 2 ? 5 : 3) : (stage == 2 ? 6 : 4),
                             baseKB: stage == 2 ? 240 : 110, kbScale: 2.1, angle: 28,
                             duration: 0.27, activeStart: 0.05, activeEnd: 0.17,
                             offsetX: 52, offsetY: 10, width: 56, height: 58)
        case "sideA":      // Pollo: patada con espolón. Segis: empujón notificación.
            return AttackDef(damage: pollo ? 9 : 7, baseKB: pollo ? 360 : 320,
                             kbScale: 3.5, angle: 30, duration: 0.42,
                             activeStart: 0.10, activeEnd: 0.26,
                             offsetX: 60, offsetY: 2, width: 70, height: 62)
        case "upA":        // Pollo: aletazo. Segis: signo de exclamación.
            return AttackDef(damage: pollo ? 7 : 8, baseKB: 350, kbScale: 3.3,
                             angle: 86, duration: 0.40, activeStart: 0.08, activeEnd: 0.24,
                             offsetX: 8, offsetY: 62, width: 82, height: 56)
        case "downA":      // Pollo: picotazo bajo. Segis: barrida con calendario.
            return AttackDef(damage: pollo ? 6 : 7, baseKB: 250, kbScale: 2.5,
                             angle: 16, duration: 0.40, activeStart: 0.10, activeEnd: 0.26,
                             offsetX: 54, offsetY: -32, width: 70, height: 36)
        case "airA":
            return AttackDef(damage: pollo ? 7 : 6, baseKB: 320, kbScale: 3.2,
                             angle: 34, duration: 0.36, activeStart: 0.06, activeEnd: 0.22,
                             offsetX: 52, offsetY: 0, width: 64, height: 62)
        case "airDown":    // Pollo: patas meteor suave. Segis: caída ¡Ding!
            return AttackDef(damage: pollo ? 7 : 9, baseKB: 300, kbScale: 3.0,
                             angle: -80, duration: 0.42, activeStart: 0.08, activeEnd: 0.28,
                             offsetX: 10, offsetY: -58, width: 58, height: 56, meteor: true)
        case "upB":        // Pollo: aleteo desesperado. Segis: subir el volumen.
            return AttackDef(damage: pollo ? 4 : 6, baseKB: 260, kbScale: 2.4,
                             angle: 80, duration: 0.55, activeStart: 0.05, activeEnd: 0.45,
                             offsetX: 0, offsetY: 28, width: 78, height: 108)
        case "grab":
            return AttackDef(damage: 0, baseKB: 0, kbScale: 0, angle: 90,
                             duration: 0.45, activeStart: 0.08, activeEnd: 0.24,
                             offsetX: 54, offsetY: 0, width: 56, height: 80,
                             unblockable: true)
        default:
            return nil
        }
    }

    // Movesets 0.3: Kaito rápido, Doña Sazón sartén, Pepita pico, Monty pesado.
    func attackDef03(_ f: Fighter, name: String) -> AttackDef? {
        let stage = f.comboStage
        let heavy = f.kind == .monty
        let fast = f.kind == .kaito
        switch name {
        case "neutralA":
            return AttackDef(damage: heavy ? 8 : stage == 2 ? 6 : 4,
                             baseKB: stage == 2 ? 280 : 120, kbScale: 2.2, angle: 28,
                             duration: fast ? 0.24 : heavy ? 0.38 : 0.28,
                             activeStart: 0.05, activeEnd: 0.18,
                             offsetX: heavy ? 66 : 54, offsetY: 8,
                             width: heavy ? 72 : 58, height: 62)
        case "sideA":
            return AttackDef(damage: heavy ? 13 : 8, baseKB: heavy ? 400 : 335,
                             kbScale: 3.5, angle: 30, duration: heavy ? 0.52 : 0.40,
                             activeStart: 0.10, activeEnd: 0.27,
                             offsetX: heavy ? 74 : 62, offsetY: 4,
                             width: heavy ? 80 : 70, height: 66)
        case "upA":
            return AttackDef(damage: heavy ? 11 : 7, baseKB: 360, kbScale: 3.4,
                             angle: 86, duration: 0.40, activeStart: 0.08, activeEnd: 0.25,
                             offsetX: 8, offsetY: 66, width: 86, height: 58)
        case "downA":
            return AttackDef(damage: heavy ? 10 : 6, baseKB: 270, kbScale: 2.7,
                             angle: 18, duration: 0.42, activeStart: 0.10, activeEnd: 0.27,
                             offsetX: 56, offsetY: -34, width: 74, height: 38)
        case "airA":
            return AttackDef(damage: heavy ? 10 : 7, baseKB: 330, kbScale: 3.3,
                             angle: 34, duration: 0.36, activeStart: 0.06, activeEnd: 0.23,
                             offsetX: 56, offsetY: 0, width: 66, height: 64)
        case "airDown":
            return AttackDef(damage: heavy ? 13 : 8, baseKB: 330, kbScale: 3.3,
                             angle: -80, duration: 0.44, activeStart: 0.08, activeEnd: 0.30,
                             offsetX: 12, offsetY: -62, width: 60, height: 58, meteor: true)
        case "upB":
            return AttackDef(damage: f.kind == .pepita ? 9 : 6, baseKB: 300,
                             kbScale: 2.8, angle: 78, duration: 0.55,
                             activeStart: 0.05, activeEnd: 0.45,
                             offsetX: 0, offsetY: 32, width: 84, height: 118)
        case "grab":
            return AttackDef(damage: 0, baseKB: 0, kbScale: 0, angle: 90,
                             duration: 0.45, activeStart: 0.08, activeEnd: 0.25,
                             offsetX: heavy ? 70 : 54, offsetY: 0,
                             width: 58, height: 82, unblockable: true)
        default:
            return nil
        }
    }

    func beginAttack(_ f: Fighter, name: String, def: AttackDef) {
        var def = def
        // Combo: cada golpe encadenado pega un poco más y suena más alto.
        if name.hasSuffix("A") && f.comboCount > 0 {
            def.damage *= 1 + min(CGFloat(f.comboCount), 6) * 0.06
        }
        f.attackName = name
        f.attackDef = def
        SoundEngine.shared.swing(kind: f.kind, combo: f.comboCount)
        f.attackTimer = def.duration
        f.attackHasHit = false
        attackCounter += 1
        f.attackID = attackCounter
        // La pose sale de la hoja de sprites (windup -> strike) en
        // updateFighterVisual, con easing de inclinación/estirón encima.
        spawnAttackEffect(f, name: name, def: def)
    }

    func spawnAttackEffect(_ f: Fighter, name: String, def: AttackDef) {
        let color: SKColor
        switch f.kind {
        case .caona: color = SKColor(red: 1, green: 0.80, blue: 0.25, alpha: 0.85)
        case .quebrantador: color = SKColor(red: 0.66, green: 0.30, blue: 1, alpha: 0.85)
        case .pollo: color = SKColor(red: 1, green: 0.45, blue: 0.20, alpha: 0.85)
        case .segis: color = SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 0.85)
        case .kaito: color = SKColor(red: 0.20, green: 0.85, blue: 0.80, alpha: 0.85)
        case .sazon: color = SKColor(red: 1, green: 0.55, blue: 0.20, alpha: 0.85)
        case .pepita: color = SKColor(red: 1, green: 0.75, blue: 0.25, alpha: 0.85)
        case .monty: color = SKColor(red: 1, green: 0.55, blue: 0.10, alpha: 0.85)
        }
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
        if name == "downA" && f.kind == .quebrantador {
            // Cristales que brotan a ambos lados.
            for side in [-1.0, 1.0] {
                spawnCrystal(at: CGPoint(x: f.pos.x + CGFloat(side) * 74,
                                         y: f.feetY + 22), scale: 1.1)
            }
        }
        if name == "upA" && f.kind == .quebrantador {
            spawnCrystal(at: CGPoint(x: f.pos.x, y: f.pos.y + f.height / 2 + 26), scale: 1.2)
        }
        if name == "downA" && f.kind == .caona {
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
        if defender.silenceTimer > 0 && attacker !== defender {
            // Modo silencio de Segis: contraataque con burbuja grande.
            defender.silenceTimer = 0
            announce(t("¡CONTRAATAQUE!", "COUNTER!"))
            spawnSpark(at: defender.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
            let facingSave = defender.facing
            defender.facing = attacker.pos.x >= defender.pos.x ? 1 : -1
            applyHit(attacker: defender, defender: attacker, damage: 11,
                     baseKB: 430, kbScale: 3.8, angle: 42)
            defender.facing = facingSave
            return
        }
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
        // Contador de combo: hits encadenados dentro de 1.25 s.
        if attacker !== defender && damage > 0 {
            if attacker.comboTimer <= 0 {
                attacker.comboCount = 0
                attacker.comboDamage = 0
            }
            attacker.comboCount += 1
            attacker.comboDamage += damage
            attacker.comboTimer = 1.25
            hitstopTimer = max(hitstopTimer, damage >= 11 ? 0.07 : 0.04)
            SoundEngine.shared.comboHit(count: attacker.comboCount, strong: damage >= 11)
            updateComboLabel(attacker)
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
        defender.hitstun = min(max(0.34, 0.22 + kb / 2600), 0.85)
        defender.onGround = false
        defender.charging = 0
        SoundEngine.shared.hit(strong: damage >= 11)
        spawnSpark(at: defender.pos,
                   color: attacker.kind == .caona ? .yellow
                       : attacker.kind == .pollo ? SKColor(red: 1, green: 0.55, blue: 0.25, alpha: 1)
                       : SKColor(red: 0.75, green: 0.45, blue: 1, alpha: 1))
        updateHUD()
    }

    func spawnSpark(at point: CGPoint, color: SKColor) {
        // Impacto anime tipo Jump: nucleo blanco que revienta, fragmentos
        // alargados radiales y lineas de velocidad.
        let core = SKShapeNode(circleOfRadius: 10)
        core.fillColor = .white; core.strokeColor = color; core.lineWidth = 3
        core.position = point; core.zPosition = 31
        worldNode.addChild(core)
        core.run(SKAction.sequence([
            SKAction.group([SKAction.scale(to: 2.6, duration: 0.16),
                            SKAction.fadeOut(withDuration: 0.16)]),
            SKAction.removeFromParent()]))
        for i in 0..<10 {
            let shard = SKSpriteNode(color: i % 2 == 0 ? color : .white,
                                     size: CGSize(width: 30, height: 5))
            shard.position = point; shard.zPosition = 30
            let angle = CGFloat(i) * CGFloat.pi / 5 + 0.3
            shard.zRotation = angle
            worldNode.addChild(shard)
            let dest = CGPoint(x: point.x + cos(angle) * 78,
                               y: point.y + sin(angle) * 78)
            shard.run(SKAction.sequence([
                SKAction.group([SKAction.move(to: dest, duration: 0.2),
                                SKAction.scaleX(to: 0.2, duration: 0.2),
                                SKAction.fadeOut(withDuration: 0.2)]),
                SKAction.removeFromParent()]))
        }
    }

    func spawnTrail(at point: CGPoint) {
        let dot = SKSpriteNode(color: SKColor(white: 1, alpha: 0.55),
                               size: CGSize(width: 12, height: 12))
        dot.position = point; dot.zPosition = 21
        worldNode.addChild(dot)
        dot.run(SKAction.sequence([
            SKAction.group([SKAction.scale(to: 0.2, duration: 0.22),
                            SKAction.fadeOut(withDuration: 0.22)]),
            SKAction.removeFromParent()]))
    }

    func spawnSpeedLines(at point: CGPoint, dir: CGFloat) {
        for i in 0..<5 {
            let line = SKSpriteNode(color: SKColor(white: 1, alpha: 0.75),
                                    size: CGSize(width: 64, height: 3))
            line.position = CGPoint(x: point.x - dir * 30,
                                    y: point.y + CGFloat(i - 2) * 16)
            line.zPosition = 29
            worldNode.addChild(line)
            line.run(SKAction.sequence([
                SKAction.group([SKAction.moveBy(x: -dir * 90, y: 0, duration: 0.18),
                                SKAction.fadeOut(withDuration: 0.18)]),
                SKAction.removeFromParent()]))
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
            // Arriba B: recuperación de cada personaje.
            guard f.cooldown("upB") <= 0 else { return }
            f.cooldowns["upB"] = 0.9
            if let def = attackDef(for: f, name: "upB") {
                beginAttack(f, name: "upB", def: def)
            }
            switch f.kind {
            case .caona:
                f.vel.dy = 820; f.vel.dx = f.facing * 190
                SoundEngine.shared.kuku()
                spawnSpark(at: f.pos, color: .yellow)
            case .quebrantador:
                f.vel.dy = 700; f.vel.dx = f.facing * 120
                spawnCrystal(at: CGPoint(x: f.pos.x, y: f.feetY), scale: 1.3)
            case .pollo:
                // Aleteo desesperado: sube aleteando, vulnerable.
                f.vel.dy = 760; f.vel.dx = f.facing * 150
                spawnSpark(at: f.pos, color: .white)
            case .kaito:
                // Salto de sombra con corte.
                f.vel.dy = 840; f.vel.dx = f.facing * 230
                spawnSpark(at: f.pos, color: SKColor(red: 0.2, green: 0.85, blue: 0.8, alpha: 1))
            case .sazon:
                // Chorro de vapor de la olla.
                f.vel.dy = 790; f.vel.dx = f.facing * 140
                spawnSpark(at: f.pos, color: .white)
                SoundEngine.shared.steam()
            case .pepita:
                // Explosión de dinamita controlada que la lanza golpeando.
                f.vel.dy = 860; f.vel.dx = f.facing * 170
                spawnSpark(at: f.pos, color: SKColor(red: 1, green: 0.5, blue: 0.15, alpha: 1))
                SoundEngine.shared.explosion()
            case .monty:
                // Propulsores con golpe de horquillas.
                f.vel.dy = 760; f.vel.dx = f.facing * 130
                spawnSpark(at: f.pos, color: SKColor(red: 1, green: 0.6, blue: 0.15, alpha: 1))
                SoundEngine.shared.thruster()
            case .segis:
                // Subir el volumen: onda de voz que lo impulsa.
                f.vel.dy = 800; f.vel.dx = f.facing * 140
                spawnSpark(at: f.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
                if let opp = opponent(of: f),
                   hypot(opp.pos.x - f.pos.x, opp.pos.y - f.pos.y) < 120 {
                    applyHit(attacker: f, defender: opp, damage: 5, baseKB: 300,
                             kbScale: 2.6, angle: 60)
                }
            }
            f.jumpsLeft = 0
            SoundEngine.shared.jump()
            return
        }
        if dirY < -0.45 {
            // Abajo B.
            switch f.kind {
            case .caona:
                // Piedra del Sol: carga mientras se mantiene B.
                if f.cooldown("downB") <= 0 && f.charging == 0 {
                    f.charging = 0.001
                }
            case .quebrantador:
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
            case .pollo:
                // Huevo granada: carga con B, al soltar rueda y explota.
                if f.cooldown("downB") <= 0 && f.charging == 0 {
                    f.charging = 0.001
                }
            case .kaito:
                // Bomba de humo: desaparece y reaparece detrás del rival.
                guard f.cooldown("downB") <= 0 else { return }
                f.cooldowns["downB"] = 3.6
                f.attackTimer = max(f.attackTimer, 0.4)
                f.attackName = "downB"
                spawnSpark(at: f.pos, color: .gray)
                if let opp = opponent(of: f) {
                    f.pos.x = min(max(opp.pos.x - opp.facing * 90, 40), W - 40)
                    f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                }
                spawnSpark(at: f.pos, color: .gray)
                SoundEngine.shared.smoke()
            case .sazon:
                // Sopa que cura: baja su % (con cooldown largo).
                guard f.cooldown("downB") <= 0 else { return }
                f.cooldowns["downB"] = 9.0
                f.attackTimer = max(f.attackTimer, 0.55)
                f.attackName = "downB"
                f.percent = max(f.percent - 9, 0)
                spawnSpark(at: f.pos, color: SKColor(red: 0.5, green: 1, blue: 0.55, alpha: 1))
                announce(t("¡SOPA! -9%", "SOUP! -9%"))
                SoundEngine.shared.heal()
                updateHUD()
            case .pepita:
                // Mina de dinamita bajo la plataforma.
                guard f.cooldown("downB") <= 0 else { return }
                f.cooldowns["downB"] = 3.4
                f.attackTimer = max(f.attackTimer, 0.45)
                f.attackName = "downB"
                let node = SKSpriteNode(color: SKColor(red: 0.85, green: 0.16, blue: 0.14, alpha: 1),
                                        size: CGSize(width: 26, height: 20))
                node.position = CGPoint(x: f.pos.x + f.facing * 52, y: f.feetY + 12)
                node.zPosition = 22
                worldNode.addChild(node)
                traps.append(Trap(node: node, owner: f, timer: 2.4, kind: "mina"))
                SoundEngine.shared.grab()
            case .monty:
                // Escáner láser: línea que golpea al frente.
                guard f.cooldown("downB") <= 0 else { return }
                f.cooldowns["downB"] = 3.2
                f.attackTimer = max(f.attackTimer, 0.5)
                f.attackName = "downB"
                let beam = SKSpriteNode(color: SKColor(red: 0.25, green: 0.9, blue: 1, alpha: 0.85),
                                        size: CGSize(width: 300, height: 7))
                beam.position = CGPoint(x: f.pos.x + f.facing * 190, y: f.pos.y + 16)
                beam.zPosition = 24
                worldNode.addChild(beam)
                beam.run(SKAction.sequence([
                    SKAction.fadeOut(withDuration: 0.28),
                    SKAction.removeFromParent(),
                ]))
                SoundEngine.shared.laser()
                if let opp = opponent(of: f),
                   abs(opp.pos.y - f.pos.y) < 70,
                   (opp.pos.x - f.pos.x) * f.facing > 0,
                   abs(opp.pos.x - f.pos.x) < 340 {
                    applyHit(attacker: f, defender: opp, damage: 9, baseKB: 360,
                             kbScale: 3.4, angle: 32)
                }
            case .segis:
                // Modo silencio: invisible 1 s; si lo atacan, contraataca.
                guard f.cooldown("downB") <= 0 else { return }
                f.cooldowns["downB"] = 5.0
                f.silenceTimer = 1.0
                f.attackTimer = max(f.attackTimer, 0.4)
                f.attackName = "downB"
                spawnSpark(at: f.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
            }
            return
        }
        if abs(dirX) > 0.45 {
            // Lado B.
            f.facing = dirX > 0 ? 1 : -1
            switch f.kind {
            case .caona:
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
            case .quebrantador:
                // Embestida de sombra: atraviesa escudos.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 2.8
                if let def = attackDef(for: f, name: "sideBdash") {
                    beginAttack(f, name: "sideBdash", def: def)
                }
                f.vel.dx = f.facing * 640
                if !f.onGround { f.vel.dy = max(f.vel.dy, 60) }
                SoundEngine.shared.hit(strong: false)
            case .pollo:
                // Rifle: tiro largo preciso, poco daño, cooldown largo.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 3.4
                f.attackTimer = max(f.attackTimer, 0.45)
                f.attackName = "sideB"
                spawnBullet(f, speed: 980, damage: 7, kb: 300, kind: "rifle",
                            color: SKColor(red: 1, green: 0.9, blue: 0.4, alpha: 1),
                            size: CGSize(width: 26, height: 6))
                SoundEngine.shared.hit(strong: true)
            case .kaito:
                // Corte relámpago: dash con kunai que atraviesa.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 2.6
                if let def = attackDef(for: f, name: "sideA") {
                    beginAttack(f, name: "sideBdash", def: def)
                }
                f.vel.dx = f.facing * 700
                if !f.onGround { f.vel.dy = max(f.vel.dy, 50) }
                SoundEngine.shared.smoke()
            case .sazon:
                // Sarténazo reflector: refleja proyectiles y golpea.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 2.8
                f.reflectTimer = 0.8
                if let def = attackDef(for: f, name: "sideA") {
                    beginAttack(f, name: "sideB", def: def)
                }
                SoundEngine.shared.panHit()
            case .pepita:
                // Túnel: se hunde y sale al otro lado del rival.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 3.4
                f.attackTimer = max(f.attackTimer, 0.45)
                f.attackName = "sideB"
                spawnSpark(at: CGPoint(x: f.pos.x, y: f.feetY + 8),
                           color: SKColor(red: 0.6, green: 0.45, blue: 0.25, alpha: 1))
                if let opp = opponent(of: f) {
                    f.pos.x = min(max(opp.pos.x + opp.facing * 96, 40), W - 40)
                    f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                    if f.onGround { f.pos.y = mainPlatform.maxY + f.height / 2 }
                }
                spawnSpark(at: CGPoint(x: f.pos.x, y: f.feetY + 8),
                           color: SKColor(red: 0.6, green: 0.45, blue: 0.25, alpha: 1))
                SoundEngine.shared.dig()
            case .monty:
                // Embestida de horquillas.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 3.0
                if let def = attackDef(for: f, name: "sideA") {
                    beginAttack(f, name: "sideBdash", def: def)
                }
                f.vel.dx = f.facing * 560
                SoundEngine.shared.thruster()
            case .segis:
                // Teletransporte de chat: desaparece y reaparece al lado.
                guard f.cooldown("sideB") <= 0 else { return }
                f.cooldowns["sideB"] = 3.0
                f.attackTimer = max(f.attackTimer, 0.35)
                f.attackName = "sideB"
                spawnSpark(at: f.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
                f.pos.x += f.facing * 190
                f.pos.x = min(max(f.pos.x, 40), W - 40)
                if !f.onGround { f.vel.dy = max(f.vel.dy, 40) }
                spawnSpark(at: f.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
                SoundEngine.shared.select()
            }
            return
        }
        // Neutral B.
        switch f.kind {
        case .caona:
            // Kukú, ¡ve!: proyectil que regresa.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 1.4
            f.attackTimer = max(f.attackTimer, 0.35)
            f.attackName = "neutralB"
            let node = SKSpriteNode(texture: Art02.texture("kuku"))
            node.texture?.filteringMode = .nearest
            node.size = CGSize(width: 40, height: 34)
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
        case .quebrantador:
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
        case .pollo:
            // Escopeta: abanico corto, daño alto de cerca.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 1.15
            f.attackTimer = max(f.attackTimer, 0.42)
            f.attackName = "neutralB"
            for i in -2...2 {
                spawnBullet(f, speed: 640, damage: 3.2, kb: 300, kind: "perdigon",
                            color: SKColor(red: 1, green: 0.65, blue: 0.25, alpha: 1),
                            size: CGSize(width: 14, height: 6),
                            angleOffset: CGFloat(i) * 0.11, life: 0.42)
            }
            f.vel.dx -= f.facing * 90   // retroceso
            SoundEngine.shared.hit(strong: true)
        case .kaito:
            // Kunai rápido y preciso.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 0.85
            f.attackTimer = max(f.attackTimer, 0.32)
            f.attackName = "neutralB"
            spawnBullet(f, speed: 900, damage: 5, kb: 260, kind: "kunai",
                        color: SKColor(red: 0.75, green: 0.95, blue: 0.95, alpha: 1),
                        size: CGSize(width: 24, height: 7), life: 0.8)
            SoundEngine.shared.swing(kind: .kaito, combo: 0)
        case .sazon:
            // Huevo explosivo en arco.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 1.6
            f.attackTimer = max(f.attackTimer, 0.4)
            f.attackName = "neutralB"
            let node = SKSpriteNode(color: SKColor(red: 0.98, green: 0.94, blue: 0.85, alpha: 1),
                                    size: CGSize(width: 22, height: 28))
            node.position = CGPoint(x: f.pos.x + f.facing * 48, y: f.pos.y + 34)
            node.zPosition = 22
            worldNode.addChild(node)
            projectiles.append(Projectile(node: node,
                                          vel: CGVector(dx: f.facing * 470, dy: 330),
                                          owner: f, damage: 10, kb: 400,
                                          kind: "dinamita", timer: 1.6))
            SoundEngine.shared.grab()
        case .pepita:
            // Dinamita lanzada que explota.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 1.9
            f.attackTimer = max(f.attackTimer, 0.42)
            f.attackName = "neutralB"
            let node = SKSpriteNode(color: SKColor(red: 0.85, green: 0.16, blue: 0.14, alpha: 1),
                                    size: CGSize(width: 28, height: 16))
            node.position = CGPoint(x: f.pos.x + f.facing * 50, y: f.pos.y + 30)
            node.zRotation = f.facing * 0.6
            node.zPosition = 22
            worldNode.addChild(node)
            projectiles.append(Projectile(node: node,
                                          vel: CGVector(dx: f.facing * 500, dy: 300),
                                          owner: f, damage: 12, kb: 450,
                                          kind: "dinamita", timer: 1.5))
            SoundEngine.shared.grab()
        case .monty:
            // Caja lanzada que rebota y golpea.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 1.8
            f.attackTimer = max(f.attackTimer, 0.45)
            f.attackName = "neutralB"
            let node = SKSpriteNode(color: SKColor(red: 0.78, green: 0.58, blue: 0.34, alpha: 1),
                                    size: CGSize(width: 42, height: 38))
            node.position = CGPoint(x: f.pos.x + f.facing * 62, y: f.pos.y + 36)
            node.zPosition = 22
            worldNode.addChild(node)
            projectiles.append(Projectile(node: node,
                                          vel: CGVector(dx: f.facing * 520, dy: 360),
                                          owner: f, damage: 11, kb: 440,
                                          kind: "dinamita", timer: 1.7))
            SoundEngine.shared.grab()
        case .segis:
            // Recordatorio: campana con homing suave que explota en sonido.
            guard f.cooldown("neutralB") <= 0 else { return }
            f.cooldowns["neutralB"] = 2.2
            f.attackTimer = max(f.attackTimer, 0.4)
            f.attackName = "neutralB"
            let node = SKSpriteNode(color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1),
                                    size: CGSize(width: 24, height: 24))
            node.position = CGPoint(x: f.pos.x + f.facing * 46, y: f.pos.y + 30)
            node.zPosition = 22
            worldNode.addChild(node)
            projectiles.append(Projectile(node: node,
                                          vel: CGVector(dx: f.facing * 380, dy: 90),
                                          owner: f, damage: 7, kb: 320,
                                          kind: "recordatorio", timer: 2.4))
            SoundEngine.shared.select()
        }
    }

    func spawnBullet(_ f: Fighter, speed: CGFloat, damage: CGFloat, kb: CGFloat,
                     kind: String, color: SKColor, size: CGSize,
                     angleOffset: CGFloat = 0, life: TimeInterval = 1.1) {
        let node = SKSpriteNode(color: color, size: size)
        node.position = CGPoint(x: f.pos.x + f.facing * 58, y: f.pos.y + 18)
        node.zRotation = f.facing > 0 ? angleOffset : CGFloat.pi - angleOffset
        node.zPosition = 22
        worldNode.addChild(node)
        projectiles.append(Projectile(
            node: node,
            vel: CGVector(dx: cos(angleOffset) * speed * f.facing,
                          dy: sin(angleOffset) * speed),
            owner: f, damage: damage, kb: kb, kind: kind, timer: life))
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

    func releaseEgg(_ f: Fighter) {
        let charge = min(f.charging, 1.4)
        f.charging = 0
        f.cooldowns["downB"] = 2.6
        let spicy = charge > 0.9
        let node = SKSpriteNode(color: spicy ? SKColor(red: 1, green: 0.35, blue: 0.15, alpha: 1)
                                             : SKColor(red: 0.98, green: 0.94, blue: 0.85, alpha: 1),
                                size: CGSize(width: 22, height: 28))
        node.position = CGPoint(x: f.pos.x + f.facing * 40, y: f.feetY + 16)
        node.zPosition = 22
        worldNode.addChild(node)
        traps.append(Trap(node: node, owner: f, timer: spicy ? 1.4 : 2.2,
                          kind: spicy ? "huevoPicante" : "huevo"))
        SoundEngine.shared.grab()
    }

    func performUltimate(_ f: Fighter) {
        guard f.ultCharge >= 100, ultSequence == nil else { return }
        f.ultCharge = 0
        updateHUD()
        SoundEngine.shared.ultimate()
        let flash = SKSpriteNode(color: SKColor(white: 1, alpha: 0.85),
                                 size: CGSize(width: W * 2, height: H * 2))
        flash.position = CGPoint(x: W / 2, y: H / 2)
        flash.zPosition = 60
        hudNode.addChild(flash)
        flash.run(SKAction.sequence([SKAction.fadeOut(withDuration: 0.28),
                                     SKAction.removeFromParent()]))
        spawnSpeedLines(at: f.pos, dir: f.facing)
        scatterFarmChickens()
        if f.kind == .caona {
            announce(t("¡CUATRO CIELOS!", "FOUR SKIES!"))
            SoundEngine.shared.kuku()
        } else if f.kind == .pollo {
            announce(t("¡MINIGUN DE MAÍZ!", "CORN MINIGUN!"))
        } else if f.kind == .segis {
            announce(t("¡RESUMEN DE LAS 6 A.M.!", "6 A.M. BRIEFING!"))
        } else if f.kind == .kaito {
            announce(t("¡MIL CORTES DE SOMBRA!", "THOUSAND SHADOW CUTS!"))
        } else if f.kind == .sazon {
            announce(t("¡EL BANQUETE FINAL!", "THE FINAL BANQUET!"))
        } else if f.kind == .pepita {
            announce(t("¡LA GRAN EXPLOSIÓN!", "THE BIG BLAST!"))
        } else if f.kind == .monty {
            announce(t("¡ENTREGA EXPRÉS!", "EXPRESS DELIVERY!"))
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

    func scatterFarmChickens() {
        for (i, hen) in farmChickens.enumerated() {
            hen.removeAllActions()
            let dir: CGFloat = i % 2 == 0 ? 1 : -1
            let hop = SKAction.sequence([
                SKAction.group([
                    SKAction.moveBy(x: dir * 130, y: 46, duration: 0.32),
                    SKAction.rotate(byAngle: dir * 0.5, duration: 0.32),
                ]),
                SKAction.moveBy(x: dir * 60, y: -46, duration: 0.3),
                SKAction.rotate(toAngle: 0, duration: 0.2),
            ])
            hop.timingMode = .easeOut
            hen.run(hop)
        }
    }

    func updateUltimate(dt: TimeInterval) {
        guard var seq = ultSequence else { return }
        if seq.fighter.kind == .kaito || seq.fighter.kind == .sazon
            || seq.fighter.kind == .pepita || seq.fighter.kind == .monty {
            seq.timer += dt
            let f = seq.fighter
            guard let opp = opponent(of: f) else { ultSequence = nil; return }
            let times: [TimeInterval] = [0.2, 0.45, 0.7, 0.95, 1.2]
            if seq.hitsDone < times.count && seq.timer >= times[seq.hitsDone] {
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                if f.kind == .kaito {
                    f.pos = CGPoint(x: opp.pos.x + (seq.hitsDone % 2 == 0 ? -84 : 84),
                                    y: max(opp.pos.y, mainPlatform.maxY + 52))
                    f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                    applyHit(attacker: f, defender: opp, damage: 5, baseKB: 170,
                             kbScale: 1.4, angle: 45)
                } else if f.kind == .monty {
                    spawnBullet(f, speed: 760, damage: 5, kb: 360, kind: "caja",
                                color: SKColor(red: 0.78, green: 0.58, blue: 0.34, alpha: 1),
                                size: CGSize(width: 34, height: 30), life: 0.9)
                } else {
                    let node = SKSpriteNode(
                        color: f.kind == .sazon ? SKColor(red: 0.98, green: 0.9, blue: 0.8, alpha: 1)
                                                : SKColor(red: 0.85, green: 0.16, blue: 0.14, alpha: 1),
                        size: CGSize(width: 26, height: 26))
                    node.position = CGPoint(x: opp.pos.x + CGFloat(seq.hitsDone - 2) * 44,
                                            y: opp.pos.y + 210)
                    node.zPosition = 24
                    worldNode.addChild(node)
                    node.run(SKAction.sequence([
                        SKAction.moveBy(x: 0, y: -210, duration: 0.3),
                        SKAction.removeFromParent(),
                    ]))
                    applyHit(attacker: f, defender: opp, damage: 6, baseKB: 210,
                             kbScale: 1.8, angle: 52)
                    SoundEngine.shared.explosion()
                }
                seq.hitsDone += 1
            } else if seq.hitsDone == times.count && seq.timer >= 1.5 {
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                applyHit(attacker: f, defender: opp, damage: 12, baseKB: 600,
                         kbScale: 4.8, angle: 46)
                spawnSpark(at: opp.pos, color: SKColor(red: 1, green: 0.8, blue: 0.3, alpha: 1))
                seq.hitsDone += 1
            }
            if seq.timer > 1.75 { ultSequence = nil } else { ultSequence = seq }
            return
        }
        seq.timer += dt
        let f = seq.fighter
        guard let opp = opponent(of: f) else { ultSequence = nil; return }
        if f.kind == .pollo {
            // Ráfaga de maíz dorado barriendo la arena.
            let times: [TimeInterval] = [0.15, 0.35, 0.55, 0.75, 0.95, 1.15, 1.35]
            if seq.hitsDone < times.count && seq.timer >= times[seq.hitsDone] {
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                for i in -1...1 {
                    spawnBullet(f, speed: 820, damage: 3.4, kb: 330, kind: "maiz",
                                color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1),
                                size: CGSize(width: 16, height: 8),
                                angleOffset: CGFloat(i) * 0.09, life: 1.0)
                }
                SoundEngine.shared.hit(strong: false)
                seq.hitsDone += 1
            }
            if seq.timer > 1.6 { ultSequence = nil } else { ultSequence = seq }
        } else if f.kind == .segis {
            // Lluvia de notificaciones, correos y eventos sobre el rival.
            let times: [TimeInterval] = [0.3, 0.6, 0.9, 1.2]
            if seq.hitsDone < times.count && seq.timer >= times[seq.hitsDone] {
                let drop = SKSpriteNode(color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1),
                                        size: CGSize(width: 30, height: 22))
                drop.position = CGPoint(x: opp.pos.x + CGFloat(seq.hitsDone - 1) * 36,
                                        y: opp.pos.y + 190)
                drop.zPosition = 24
                worldNode.addChild(drop)
                drop.run(SKAction.sequence([
                    SKAction.moveBy(x: 0, y: -190, duration: 0.32),
                    SKAction.removeFromParent(),
                ]))
                let facingSave = f.facing
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                applyHit(attacker: f, defender: opp, damage: 6, baseKB: 190,
                         kbScale: 1.6, angle: 55)
                f.facing = facingSave
                seq.hitsDone += 1
            } else if seq.hitsDone == times.count && seq.timer >= 1.55 {
                let facingSave = f.facing
                f.facing = opp.pos.x >= f.pos.x ? 1 : -1
                applyHit(attacker: f, defender: opp, damage: 11, baseKB: 580,
                         kbScale: 4.6, angle: 48)
                f.facing = facingSave
                spawnSpark(at: opp.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
                seq.hitsDone += 1
            }
            if seq.timer > 1.8 { ultSequence = nil } else { ultSequence = seq }
        } else if f.kind == .caona {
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
        pollControllers()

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
            if hitstopTimer > 0 {
                hitstopTimer -= dt
                for f in fighters { updateFighterVisual(f, dt: dt * 0.25) }
                return
            }
            if rule == .time {
                matchTimer -= dt
                if matchTimer <= 0 {
                    matchTimer = 0
                    endByTime()
                }
            }
            if mode != .twoPlayers && fighters.count == 2 {
                updateAI(dt: dt)
            }
            for (i, f) in fighters.enumerated() {
                handleInput(f, input: inputs[i], dt: dt)
            }
            updateUltimate(dt: dt)
            updateHazards(dt: dt)
            for f in fighters {
                if f.comboTimer > 0 {
                    f.comboTimer -= dt
                    if f.comboTimer <= 0 {
                        f.comboCount = 0
                        f.comboDamage = 0
                        updateComboLabel(f)
                    }
                }
                if f.bufferedTimer > 0 {
                    f.bufferedTimer -= dt
                    if f.bufferedTimer <= 0 { f.bufferedButton = "" }
                }
            }
            for f in fighters { stepFighter(f, dt: dt) }
            updateCamera(dt: dt)
            resolveAttackHits()
            updateProjectiles(dt: dt)
            updateItems(dt: dt)
            updateTraps(dt: dt)
            for f in fighters { updateFighterVisual(f, dt: dt) }
            updateHUD()
        default:
            break
        }
    }


    // Camara dinamica tipo Jump: sigue el punto medio con zoom leve
    // cuando los luchadores estan cerca; mucho aire en la arena.
    func updateCamera(dt: TimeInterval) {
        let alive = fighters.filter { !$0.eliminated }
        guard alive.count >= 1 else { return }
        let midX = alive.map { $0.pos.x }.reduce(0, +) / CGFloat(alive.count)
        let midY = alive.map { $0.pos.y }.reduce(0, +) / CGFloat(alive.count)
        let spread = alive.count > 1
            ? abs(alive[0].pos.x - alive[1].pos.x) : 300
        let targetScale: CGFloat = spread < 260 ? 1.07 : spread < 460 ? 1.03 : 1.0
        let tx = max(-30, min(30, (W / 2 - midX) * 0.16))
        let ty = max(-18, min(18, (H * 0.52 - midY) * 0.12))
        let k = CGFloat(min(1, dt * 5))
        worldNode.position.x += (tx - worldNode.position.x) * k
        worldNode.position.y += (ty - worldNode.position.y) * k
        let cs = worldNode.xScale + (targetScale - worldNode.xScale) * k
        worldNode.setScale(cs)
    }

    func handleInput(_ f: Fighter, input: InputState, dt: TimeInterval) {
        let pressed = input.consumePressed()
        if f.eliminated || f.respawnTimer > 0 { return }
        if f.heldBy != nil || f.rootHoldTimer > 0 { return }

        // Carga (Piedra del Sol / huevo granada): soltar B dispara.
        if f.charging > 0 {
            f.charging += dt
            if !input.held.contains("b") {
                if f.kind == .pollo { releaseEgg(f) } else { releaseSunCharge(f) }
            }
        }

        if f.hitstun > 0 { return }

        // Escudo / esquiva.
        let wantShield = input.held.contains("shield")
        if wantShield && f.onGround && f.attackTimer <= 0 {
            if abs(input.moveX) > 0.55 && f.dodgeTimer <= 0 {
                f.dodgeTimer = 0.38
                f.vel.dx = (input.moveX > 0 ? 1 : -1) * (f.kind == .quebrantador ? 400 : 520)
                f.shielding = false
                SoundEngine.shared.jump()
            } else {
                f.shielding = true
            }
        } else {
            f.shielding = false
        }
        if f.shielding { return }

        // Dash tipo Jump: doble empuje rapido en la misma direccion.
        if f.dashTimer > 0 { f.dashTimer -= dt }
        if abs(input.moveX) < 0.3 { f.moveWasNeutral = true }
        if f.moveWasNeutral && abs(input.moveX) > 0.85 && (f.onGround || !f.airDashUsed)
            && f.attackTimer <= 0 {
            let dir: CGFloat = input.moveX > 0 ? 1 : -1
            let now = CACurrentMediaTime()
            if dir == f.lastTapDir && now - f.lastTapTime < 0.30 {
                f.dashTimer = 0.22
                if !f.onGround { f.airDashUsed = true; f.vel.dy = max(f.vel.dy, 60) }
                f.vel.dx = dir * (f.kind == .quebrantador ? 560 : 700)
                f.facing = dir
                spawnSpeedLines(at: f.pos, dir: dir)
                SoundEngine.shared.jump()
            }
            f.lastTapDir = dir
            f.lastTapTime = now
            f.moveWasNeutral = false
        }

        // Buffer de combo: si presionas durante un golpe, se guarda y
        // sale en la ventana de cancelación (enlazar golpe -> golpe/especial).
        var buttons = pressed
        if buttons.isEmpty && !f.bufferedButton.isEmpty
            && (f.attackTimer <= 0.10 || (f.attackHasHit && f.attackTimer <= 0.16)) {
            buttons = [f.bufferedButton]
            f.bufferedButton = ""
        }
        for button in buttons {
            switch button {
            case "jump":
                if f.jumpsLeft > 0 && f.attackTimer <= 0.1 {
                    f.vel.dy = f.jumpVel * (f.jumpsLeft == 2 ? 1.0 : 0.88)
                    f.jumpsLeft -= 1
                    f.onGround = false
                    SoundEngine.shared.jump(double: f.jumpsLeft == 0)
                    spawnSpark(at: CGPoint(x: f.pos.x, y: f.feetY),
                               color: SKColor.white.withAlphaComponent(0.7))
                }
            case "a":
                if f.dashTimer > 0 { f.vel.dx = f.facing * 620 }
                if f.attackTimer > 0.16 || (f.attackTimer > 0.08 && !f.attackHasHit) {
                    f.bufferedButton = "a"
                    f.bufferedTimer = 0.45
                    break
                }
                let name: String
                if !f.onGround {
                    name = input.moveY < -0.45 ? "airDown" : "airA"
                    if name == "airDown" && f.kind == .quebrantador {
                        f.vel.dy = -780   // picada del Quebrantador
                    }
                    if name == "airDown" && f.kind == .segis {
                        f.vel.dy = -640   // caída ¡Ding!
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
                // Cadena de combos: A-A-A y variantes por dirección,
                // también en el aire. La etapa avanza si enlazas rápido.
                if f.cooldown("comboWindow") <= 0 { f.comboStage = 0 }
                f.cooldowns["comboWindow"] = 0.65
                if let def = attackDef(for: f, name: name) {
                    beginAttack(f, name: name, def: def)
                    f.comboStage = (f.comboStage + 1) % 3
                }
            case "b":
                if f.attackTimer <= 0.16 {
                    // Cancelación golpe -> especial.
                    performSpecial(f, input: input)
                } else {
                    f.bufferedButton = "b"
                    f.bufferedTimer = 0.45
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
        f.silenceTimer = max(f.silenceTimer - dt, 0)
        f.landTimer = max(f.landTimer - dt, 0)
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
                let prevCycle = f.walkCycle
                f.walkCycle += dt * (f.onGround ? 10 : 4)
                if f.onGround && Int(prevCycle / 3.14159) != Int(f.walkCycle / 3.14159) {
                    SoundEngine.shared.footstep(arena: arena, kind: f.kind,
                                                speed: abs(f.vel.dx))
                }
            } else if f.onGround && f.attackTimer <= 0 {
                f.vel.dx *= max(1 - 12 * CGFloat(dt), 0)
            }
            // Caída rápida.
            if !f.onGround && input.moveY < -0.65 && f.vel.dy < 60 {
                f.vel.dy = max(f.vel.dy - 2600 * CGFloat(dt), -980)
            }
            // Pollo planea manteniendo salto en el aire.
            if f.kind == .pollo && !f.onGround && input.held.contains("jump")
                && f.vel.dy < -130 {
                f.vel.dy = -130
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
            f.airDashUsed = false
            f.landTimer = 0.16   // frame de aterrizaje
            SoundEngine.shared.land(arena: arena, kind: f.kind)
        }
        f.onGround = grounded
        if grounded {
            f.jumpsLeft = 2
            f.airDashUsed = false
            if f.attackName == "airDown" && f.kind == .quebrantador {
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
                    if f.kind == .quebrantador {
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
        switch f.kind {
        case .caona:
            // Lanzamiento hacia arriba con ayuda de Kukú.
            SoundEngine.shared.kuku()
            applyHit(attacker: f, defender: opp, damage: 7, baseKB: 430,
                     kbScale: 3.8, angle: 82)
        case .quebrantador:
            applyHit(attacker: f, defender: opp, damage: 9, baseKB: 460,
                     kbScale: 4.0, angle: 45)
        case .pollo:
            // Agarre con el pico y patada de lanzamiento.
            applyHit(attacker: f, defender: opp, damage: 7, baseKB: 440,
                     kbScale: 3.8, angle: 40)
        case .segis:
            // Burbuja que encierra y lanza.
            spawnSpark(at: opp.pos, color: SKColor(red: 0.72, green: 0.45, blue: 1, alpha: 1))
            applyHit(attacker: f, defender: opp, damage: 8, baseKB: 450,
                     kbScale: 3.9, angle: 62)
        case .kaito:
            applyHit(attacker: f, defender: opp, damage: 7, baseKB: 440,
                     kbScale: 3.8, angle: 55)
        case .sazon:
            // Sarténazo de lanzamiento.
            SoundEngine.shared.panHit()
            applyHit(attacker: f, defender: opp, damage: 8, baseKB: 450,
                     kbScale: 3.9, angle: 48)
        case .pepita:
            applyHit(attacker: f, defender: opp, damage: 8, baseKB: 460,
                     kbScale: 4.0, angle: 65)
        case .monty:
            // Lo levanta con las horquillas y lo lanza como caja.
            applyHit(attacker: f, defender: opp, damage: 10, baseKB: 500,
                     kbScale: 4.2, angle: 58)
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
                spawnTrail(at: p.node.position)
                remaining.append(p)
            } else if p.kind == "cristal" || p.kind == "dinamita" {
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
            } else {
                // Balas, perdigones, maíz y recordatorio teledirigido.
                if p.kind == "recordatorio", let opp = opp, !opp.eliminated {
                    let dx = opp.pos.x - p.node.position.x
                    let dy = opp.pos.y - p.node.position.y
                    let dist = max(hypot(dx, dy), 1)
                    p.vel.dx += (dx / dist * 430 - p.vel.dx) * min(3.2 * CGFloat(dt), 1)
                    p.vel.dy += (dy / dist * 430 - p.vel.dy) * min(3.2 * CGFloat(dt), 1)
                }
                p.node.position.x += p.vel.dx * CGFloat(dt)
                p.node.position.y += p.vel.dy * CGFloat(dt)
                if p.timer <= 0 || p.node.position.x < -80 || p.node.position.x > W + 80
                    || p.node.position.y < -80 || p.node.position.y > H + 120 {
                    p.node.removeFromParent()
                    continue
                }
                if let opp = opp, !p.hasHit, p.node.frame.intersects(opp.bodyRect) {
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
                                 baseKB: p.kb, kbScale: 3.0, angle: 30)
                        p.owner.facing = facingSave
                        p.node.removeFromParent()
                        continue
                    }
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
            if trap.kind == "huevo" || trap.kind == "huevoPicante" || trap.kind == "mina" {
                // El huevo rueda un poco y explota (picante = más daño/radio).
                if trap.kind != "mina" { trap.node.position.x += trap.owner.facing * 130 * CGFloat(dt) }
                trap.node.zRotation -= trap.owner.facing * 4 * CGFloat(dt)
                let opp = opponent(of: trap.owner)
                let near = opp.map { hypot($0.pos.x - trap.node.position.x,
                                           $0.pos.y - trap.node.position.y) < 52 } ?? false
                if trap.timer <= 0 || near {
                    let spicy = trap.kind == "huevoPicante"
                    spawnSpark(at: trap.node.position,
                               color: spicy ? SKColor(red: 1, green: 0.4, blue: 0.15, alpha: 1)
                                            : SKColor(red: 1, green: 0.8, blue: 0.3, alpha: 1))
                    SoundEngine.shared.hit(strong: true)
                    if let opp = opp,
                       hypot(opp.pos.x - trap.node.position.x,
                             opp.pos.y - trap.node.position.y) < (spicy ? 150 : 115) {
                        let facingSave = trap.owner.facing
                        trap.owner.facing = opp.pos.x >= trap.node.position.x ? 1 : -1
                        applyHit(attacker: trap.owner, defender: opp,
                                 damage: spicy ? 13 : 9, baseKB: spicy ? 480 : 390,
                                 kbScale: 3.8, angle: 50)
                        trap.owner.facing = facingSave
                    }
                    trap.node.removeFromParent()
                    continue
                }
                remaining.append(trap)
                continue
            }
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


    // Items tipo Jump: corazon (-25%) y maiz dorado (+40% ultimate).
    func updateItems(dt: TimeInterval) {
        if itemNode == nil {
            itemTimer -= dt
            if itemTimer <= 0 {
                itemKind = Bool.random() ? "corazon" : "maiz"
                let node = SKSpriteNode(
                    color: itemKind == "corazon"
                        ? SKColor(red: 1, green: 0.25, blue: 0.4, alpha: 1)
                        : SKColor(red: 1, green: 0.82, blue: 0.2, alpha: 1),
                    size: CGSize(width: 26, height: 26))
                node.position = CGPoint(x: W * CGFloat.random(in: 0.3...0.7), y: H * 0.95)
                node.zPosition = 24
                node.zRotation = 0.785
                worldNode.addChild(node)
                itemNode = node
                itemTimer = 18
            }
            return
        }
        guard let node = itemNode else { return }
        node.position.y -= 95 * CGFloat(dt)
        node.zRotation += CGFloat(dt) * 2.2
        for f in fighters where !f.eliminated && f.respawnTimer <= 0 {
            if abs(f.pos.x - node.position.x) < 46
                && abs(f.pos.y - node.position.y) < 58 {
                if itemKind == "corazon" {
                    f.percent = max(0, f.percent - 25)
                    announce(t("¡CORAZÓN! -25%", "HEART! -25%"))
                } else {
                    f.ultCharge = min(100, f.ultCharge + 40)
                    announce(t("¡MAÍZ DORADO!", "GOLDEN CORN!"))
                }
                SoundEngine.shared.heal()
                spawnSpark(at: node.position, color: .white)
                node.removeFromParent(); itemNode = nil
                updateHUD()
                return
            }
        }
        if node.position.y < 30 { node.removeFromParent(); itemNode = nil }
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
        announce("¡KO!")
        updateHUD()
    }

    func respawn(_ f: Fighter) {
        f.pos = CGPoint(x: W / 2, y: H * 0.86)
        f.vel = .zero
        f.percent = 0
        f.jumpsLeft = 2
        f.airDashUsed = false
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
        let who = mode != .twoPlayers && winner.player == 1
            ? t("GANA LA CPU", "CPU WINS")
            : t("¡GANA EL JUGADOR \(winner.player + 1)!", "PLAYER \(winner.player + 1) WINS!")
        winnerText = "\(who)  \(fighterName(winner.kind))"
        SoundEngine.shared.ultimate()
        showEnd()
    }

    // Animación por frames de la hoja de sprites (9 poses por luchador)
    // con easing encima: respiración, inclinación al correr, squash al
    // aterrizar, estirón en el golpe. Brazos/piernas se mueven de verdad
    // entre frames; nada de recorte estático deslizándose.
    func updateFighterVisual(_ f: Fighter, dt: TimeInterval) {
        f.animTime += dt
        let speed = abs(f.vel.dx)
        // Elegir frame según estado.
        let frame: String
        if f.hitstun > 0 || f.heldBy != nil {
            frame = "hurt"
        } else if f.attackTimer > 0 {
            if let def = f.attackDef {
                let elapsed = def.duration - f.attackTimer
                if elapsed < def.activeStart {
                    frame = "windup"
                } else if f.comboStage == 2 && Art02.exists("\(f.artName)-strike2") {
                    frame = "strike2"
                } else {
                    frame = "strike"
                }
            } else {
                frame = f.attackName == "downB" ? "land" : "strike"
            }
        } else if f.charging > 0 {
            frame = "windup"
        } else if f.dodgeTimer > 0 {
            frame = Art02.exists("\(f.artName)-dodge") ? "dodge" : "land"
        } else if !f.onGround {
            frame = f.vel.dy > 60 ? "jump" : "fall"
        } else if f.landTimer > 0 {
            frame = "land"
        } else if speed > 40 {
            // Ciclo de correr: pasos alternando con frame intermedio.
            let cycle = f.animTime * (7.5 + Double(speed) / 48.0)
            let step = Int(cycle) % 4
            frame = Art02.exists("\(f.artName)-run3")
                ? ["run1", "run2", "run3", "run2"][step]
                : ["run1", "idle", "run2", "land"][step]
        } else {
            frame = "idle"
        }
        if frame != f.currentFrame {
            // Crossfade entre poses: fluidez sin saltos entre frames.
            if let prev = f.spritePrev {
                prev.texture = f.sprite.texture
                prev.size = f.sprite.size
                prev.xScale = f.sprite.xScale
                prev.yScale = f.sprite.yScale
                prev.zRotation = f.sprite.zRotation
                prev.position = f.sprite.position
                prev.alpha = 0.85
                f.frameBlend = 0
            }
            f.currentFrame = frame
            let skinName = f.skin > 0 ? "\(f.artName)s\(f.skin)-\(frame)" : ""
            f.sprite.texture = Art02.texture(
                !skinName.isEmpty && Art02.exists(skinName)
                    ? skinName : "\(f.artName)-\(frame)")
            f.sprite.texture?.filteringMode = .nearest
        }
        if f.frameBlend < 1 {
            f.frameBlend = min(f.frameBlend + CGFloat(dt) * 14, 1)
            f.spritePrev?.alpha = 0.85 * (1 - f.frameBlend)
            f.sprite.alpha = 0.55 + 0.45 * f.frameBlend
        } else {
            f.sprite.alpha = 1
            f.spritePrev?.alpha = 0
        }
        // Dirección (la hoja del Quebrantador mira a la izquierda).
        let targetScaleX = f.facing * f.baseFacing
        f.sprite.xScale += (targetScaleX - f.sprite.xScale) * min(CGFloat(dt) * 18, 1)
        if abs(f.sprite.xScale) < 0.25 { f.sprite.xScale = targetScaleX * 0.25 }
        // Easing corporal: respiración, rebote de pasos, squash/estirón.
        var scaleY: CGFloat = 1
        var lean: CGFloat = 0
        var bobY: CGFloat = 0
        if frame == "idle" && f.onGround {
            scaleY = 1 + sin(CGFloat(f.animTime) * 3.2) * 0.018
            bobY = sin(CGFloat(f.animTime) * 3.2) * 1.6
        } else if f.onGround && speed > 40 && f.attackTimer <= 0 {
            let cycle = CGFloat(f.animTime) * (6.0 + speed / 55.0)
            bobY = abs(sin(cycle * CGFloat.pi)) * 4.5
            lean = -0.07 * f.facing
            scaleY = 1 + sin(cycle * CGFloat.pi * 2) * 0.02
        } else if !f.onGround {
            lean = max(min(f.vel.dx / 2600, 0.16), -0.16)
            scaleY = f.vel.dy > 200 ? 1.045 : (f.vel.dy < -300 ? 0.985 : 1)
        }
        if f.landTimer > 0 {
            scaleY = 0.90 + (0.16 - CGFloat(f.landTimer)) / 0.16 * 0.10
        }
        if frame == "windup" { lean += 0.10 * f.facing; scaleY *= 0.96 }
        if frame == "strike" { lean += -0.12 * f.facing; scaleY *= 1.03 }
        if frame == "hurt" { lean += 0.16 * f.facing }
        if f.dodgeTimer > 0 { lean += -0.35 * f.facing }
        let k = min(CGFloat(dt) * 16, 1)
        f.sprite.yScale += (scaleY - f.sprite.yScale) * k
        f.sprite.zRotation += (lean - f.sprite.zRotation) * k
        f.sprite.position.y += (bobY - f.sprite.position.y) * k
        // Kukú en el hombro: aletea y rebota.
        if let kuku = f.kukuNode, !kuku.isHidden {
            let flap = sin(CGFloat(f.animTime) * 9) * 3.2
            kuku.position = CGPoint(x: -26 * f.facing, y: 36 + flap)
            kuku.xScale = f.facing
            kuku.zRotation = sin(CGFloat(f.animTime) * 9) * 0.12 * f.facing
        }
        // Modo silencio: casi invisible.
        if f.silenceTimer > 0 {
            f.node.alpha = 0.18
        } else if f.invuln > 0 || f.dodgeTimer > 0 {
            // Parpadeo de invencibilidad / esquiva.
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
        // Brillo de carga / reflejo / silencio.
        if f.charging > 0 {
            f.sprite.color = f.kind == .pollo
                ? SKColor(red: 1, green: 0.5, blue: 0.2, alpha: 1)
                : SKColor(red: 1, green: 0.8, blue: 0.3, alpha: 1)
            f.sprite.colorBlendFactor = min(0.25 + f.charging * 0.4, 0.75)
        } else if f.reflectTimer > 0 {
            f.sprite.color = SKColor(red: 0.7, green: 0.4, blue: 1, alpha: 1)
            f.sprite.colorBlendFactor = 0.45
        } else if f.skin > 0 && !Art02.exists("\(f.artName)s\(f.skin)-idle") {
            f.sprite.color = f.skin == 1
                ? SKColor(red: 1, green: 0.82, blue: 0.35, alpha: 1)
                : SKColor(red: 0.55, green: 0.45, blue: 1, alpha: 1)
            f.sprite.colorBlendFactor = 0.38
        } else {
            f.sprite.colorBlendFactor = 0
        }
    }

    // Contador de combo visible junto al HUD de cada jugador.
    func updateComboLabel(_ f: Fighter) {
        let i = f.player
        if comboLabels[i] == nil {
            let l = label("", size: 17, color: SKColor(red: 1, green: 0.82, blue: 0.25, alpha: 1))
            l.position = CGPoint(x: i == 0 ? W * 0.24 : W * 0.76, y: H - 118)
            l.zPosition = 510
            hudNode.addChild(l)
            comboLabels[i] = l
        }
        if f.comboCount >= 2 {
            comboLabels[i]?.text = "\(f.comboCount) HITS · \(Int(f.comboDamage))%"
            comboLabels[i]?.alpha = 1
            comboLabels[i]?.removeAllActions()
            comboLabels[i]?.setScale(1.25)
            comboLabels[i]?.run(SKAction.scale(to: 1.0, duration: 0.18))
        } else {
            comboLabels[i]?.alpha = 0
        }
    }

    // Peligros de arena (solo modo Regular).
    func updateHazards(dt: TimeInterval) {
        guard !arenaBasic, fighters.count == 2 else { return }
        if let node = hazardNode {
            // Mover el peligro activo y golpear una vez si toca a alguien.
            let speed: CGFloat = hazardKind == "zorro" ? 430
                : hazardKind == "vagoneta" ? 360 : 0
            if speed > 0 {
                node.position.x += (hazardKind == "zorro" ? speed : -speed) * CGFloat(dt)
            }
            if hazardKind == "roca" {
                node.position.y -= 620 * CGFloat(dt)
            }
            if !hazardHitDone {
                for f in fighters where !f.eliminated && f.respawnTimer <= 0 {
                    if hypot(f.pos.x - node.position.x, f.pos.y - node.position.y) < 62 {
                        hazardHitDone = true
                        let other = opponent(of: f) ?? f
                        let save = other.facing
                        other.facing = f.pos.x >= node.position.x ? 1 : -1
                        if hazardKind == "vapor" {
                            f.vel.dy = 880
                            announce(t("¡VAPOR!", "STEAM!"))
                        } else if hazardKind == "raices" {
                            f.rootHoldTimer = 0.9
                            spawnRoots(at: CGPoint(x: f.pos.x, y: f.feetY + 8))
                            announce(t("¡RAÍCES!", "ROOTS!"))
                        } else {
                            applyHit(attacker: other, defender: f, damage: 7,
                                     baseKB: 340, kbScale: 3.0, angle: 45)
                            announce(hazardKind == "zorro" ? t("¡EL ZORRO!", "THE FOX!")
                                     : hazardKind == "vagoneta" ? t("¡VAGONETA!", "MINE CART!")
                                     : t("¡DERRUMBE!", "ROCKFALL!"))
                        }
                        other.facing = save
                        SoundEngine.shared.hazard()
                        break
                    }
                }
            }
            if node.position.x < -90 || node.position.x > W + 90
                || node.position.y < mainPlatform.maxY - 10 {
                node.removeFromParent()
                hazardNode = nil
                hazardKind = ""
            }
            return
        }
        hazardTimer -= dt
        guard hazardTimer <= 0 else { return }
        hazardTimer = Double.random(in: 6.5...9.5)
        hazardHitDone = false
        let target = fighters.randomElement() ?? fighters[0]
        switch arena {
        case .ceiba:
            hazardKind = "raices"
            let node = SKNode()
            node.position = CGPoint(x: target.pos.x, y: mainPlatform.maxY + 30)
            worldNode.addChild(node)
            spawnRoots(at: CGPoint(x: target.pos.x, y: mainPlatform.maxY + 8))
            hazardNode = node
            hazardTimer = 0.1
            // Se resuelve al instante sobre el objetivo en tierra.
            if target.onGround {
                target.rootHoldTimer = 0.9
                announce(t("¡RAÍCES DE LA CEIBA!", "CEIBA ROOTS!"))
                SoundEngine.shared.hazard()
            }
            node.removeFromParent()
            hazardNode = nil
            hazardKind = ""
        case .farm:
            hazardKind = "zorro"
            let node = SKSpriteNode(color: SKColor(red: 0.92, green: 0.45, blue: 0.16, alpha: 1),
                                    size: CGSize(width: 64, height: 36))
            node.position = CGPoint(x: -60, y: mainPlatform.maxY + 26)
            node.zPosition = 15
            worldNode.addChild(node)
            hazardNode = node
            SoundEngine.shared.hazard()
        case .mina:
            if Bool.random() {
                hazardKind = "vagoneta"
                let node = SKSpriteNode(color: SKColor(red: 0.35, green: 0.28, blue: 0.24, alpha: 1),
                                        size: CGSize(width: 78, height: 48))
                node.position = CGPoint(x: W + 60, y: mainPlatform.maxY + 30)
                node.zPosition = 15
                worldNode.addChild(node)
                hazardNode = node
            } else {
                hazardKind = "roca"
                let node = SKSpriteNode(color: SKColor(red: 0.45, green: 0.40, blue: 0.44, alpha: 1),
                                        size: CGSize(width: 46, height: 42))
                node.position = CGPoint(x: target.pos.x, y: H * 0.94)
                node.zRotation = 0.4
                node.zPosition = 15
                worldNode.addChild(node)
                hazardNode = node
                announce(t("¡DERRUMBE!", "ROCKFALL!"))
            }
            SoundEngine.shared.hazard()
        case .cocina:
            hazardKind = "vapor"
            let node = SKSpriteNode(color: SKColor.white.withAlphaComponent(0.55),
                                    size: CGSize(width: 70, height: 150))
            node.position = CGPoint(x: mainPlatform.minX + 60, y: mainPlatform.maxY + 80)
            node.zPosition = 14
            worldNode.addChild(node)
            hazardNode = node
            SoundEngine.shared.steam()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                if self?.hazardKind == "vapor" {
                    self?.hazardNode?.removeFromParent()
                    self?.hazardNode = nil
                    self?.hazardKind = ""
                }
            }
        }
    }

    // MARK: - IA de la CPU

    func updateAI(dt: TimeInterval) {
        guard fighters.count == 2 else { return }
        let cpu = fighters[1]
        let human = fighters[0]
        let input = inputs[1]
        if cpu.eliminated || cpu.respawnTimer > 0 || cpu.heldBy != nil {
            input.moveX = 0; input.moveY = 0
            return
        }
        // Escala 1-9: inteligencia y reaccion, sin trampa de dano.
        let lvl = Double(effectiveDifficulty)          // 1...9
        let skill = (lvl - 1) / 8                      // 0...1
        let reaction: TimeInterval = 0.46 - skill * 0.38   // 0.46s -> 0.08s
        let aggression = 0.25 + skill * 0.70
        let blockChance = 0.05 + skill * 0.80
        let comboChance = 0.20 + skill * 0.78
        cpu.aiTimer -= dt
        let dx = human.pos.x - cpu.pos.x
        let dy = human.pos.y - cpu.pos.y
        let dist = abs(dx)
        let offStage = cpu.pos.x < mainPlatform.minX - 10
            || cpu.pos.x > mainPlatform.maxX + 10
            || cpu.pos.y < mainPlatform.maxY - 30
        if offStage {
            // Recuperacion experta segun nivel: salto, dash aereo, arriba+B.
            input.moveX = cpu.pos.x < W / 2 ? 0.95 : -0.95
            input.moveY = 0
            if cpu.vel.dy < -100 && cpu.pos.y < mainPlatform.maxY + 70 {
                if cpu.jumpsLeft > 0 {
                    input.press("jump")
                } else if !cpu.airDashUsed && skill > 0.3 {
                    cpu.airDashUsed = true
                    cpu.vel.dx = (cpu.pos.x < W / 2 ? 1 : -1) * 620
                    cpu.vel.dy = max(cpu.vel.dy, 80)
                    spawnSpeedLines(at: cpu.pos, dir: cpu.vel.dx > 0 ? 1 : -1)
                } else {
                    input.moveY = 0.9
                    input.press("b")
                }
            }
            return
        }
        // Distancia ideal por personaje: zoners lejos, rushdown cerca.
        let ideal: CGFloat
        switch cpu.kind {
        case .pollo, .monty, .sazon: ideal = 250
        case .segis, .pepita: ideal = 170
        case .quebrantador: ideal = 105
        default: ideal = 82
        }
        // No suicidarse: cerca del borde y rival lejos, vuelve al centro.
        let nearEdge = cpu.pos.x < mainPlatform.minX + 70
            || cpu.pos.x > mainPlatform.maxX - 70
        if nearEdge && dist > 240 {
            input.moveX = cpu.pos.x < W / 2 ? 0.9 : -0.9
        } else if dist > ideal + 26 {
            input.moveX = dx > 0 ? 0.95 : -0.95
            // Dash de acercamiento en niveles altos.
            if dist > 330 && cpu.onGround && skill > 0.45
                && Double.random(in: 0...1) < skill * 0.02 {
                cpu.vel.dx = (dx > 0 ? 1 : -1) * 680
                cpu.dashTimer = 0.22
                spawnSpeedLines(at: cpu.pos, dir: dx > 0 ? 1 : -1)
            }
        } else if dist < ideal - 40 && ideal > 120 {
            input.moveX = dx > 0 ? -0.85 : 0.85
        } else {
            // Variacion: pequeños pasos para no ser predecible.
            input.moveX = Double.random(in: 0...1) < 0.12
                ? (Bool.random() ? 0.5 : -0.5) : 0
        }
        input.moveY = 0
        // Evitar peligro de arena cercano.
        if let hz = hazardNode, skill > 0.25,
           hypot(cpu.pos.x - hz.position.x, cpu.pos.y - hz.position.y) < 130 {
            input.moveX = cpu.pos.x < hz.position.x ? -0.95 : 0.95
            if cpu.onGround && Double.random(in: 0...1) < skill {
                input.press("jump")
            }
        }
        if cpu.aiTimer > 0 { return }
        cpu.aiTimer = reaction * Double.random(in: 0.8...1.25)
        let roll = Double.random(in: 0...1)
        // Ultimate solo si puede conectar.
        if cpu.ultCharge >= 100 && dist < 300 + skill * 160
            && abs(dy) < 150 && roll < 0.35 + skill * 0.6 {
            input.press("ult")
            return
        }
        // Defensa: bloquear/esquivar ataque entrante segun nivel.
        let humanAttacking = human.attackTimer > 0.05 && dist < 190
        let projectileNear = projectiles.contains {
            $0.owner === human
                && hypot(cpu.pos.x - $0.node.position.x,
                         cpu.pos.y - $0.node.position.y) < 170
        }
        if (humanAttacking || projectileNear) && cpu.onGround
            && roll < blockChance {
            if roll < blockChance * 0.35 {
                // Esquiva hacia atras.
                input.moveX = dx > 0 ? -0.95 : 0.95
                input.press("shield")
            } else {
                input.moveX = 0
                input.press("shield")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak input] in
                input?.release("shield")
            }
            return
        }
        // Castigar fallo del rival.
        if human.attackTimer > 0.12 && !human.attackHasHit
            && dist < 150 && roll < skill {
            input.moveX = dx > 0 ? 0.9 : -0.9
            input.press("a")
            return
        }
        // Continuar combo: encadena golpes y remata con especial.
        if cpu.comboCount > 0 && dist < 165 && abs(dy) < 130 {
            if roll < comboChance {
                if cpu.comboCount >= 3 && roll < skill * 0.8 {
                    input.moveX = dx > 0 ? 0.9 : -0.9
                    input.press("b")
                } else {
                    input.moveY = dy > 60 ? 0.9 : (dy < -60 && !cpu.onGround ? -0.9 : 0)
                    input.press("a")
                }
                return
            }
        }
        if dist < 125 && abs(dy) < 100 {
            if roll < aggression {
                if dy > 70 {
                    input.moveY = 0.9; input.press("a")
                } else if roll < 0.10 + skill * 0.08 {
                    input.press("grab")
                } else if roll < 0.30 {
                    input.moveY = -0.9; input.press("b")   // abajo B
                } else {
                    input.moveX = dist > 74 ? (dx > 0 ? 0.9 : -0.9) : 0
                    input.press("a")
                }
            }
        } else if dist >= 125 && dist < 520 && abs(dy) < 150 {
            if roll < aggression * (0.4 + skill * 0.45) {
                // Especial con intencion segun distancia.
                if dist > 300 {
                    input.moveX = 0; input.press("b")       // neutral/proyectil
                } else {
                    input.moveX = dx > 0 ? 0.9 : -0.9
                    input.press("b")                        // lado B
                }
            } else if dy > 90 && roll < 0.5 + skill * 0.4 {
                input.press("jump")
            }
        }
        if dy > 115 && dist < 240 && roll < 0.45 + skill * 0.5 {
            input.press("jump")
        }
        if !cpu.onGround && dy < -40 && dist < 100 && roll < aggression {
            input.moveY = -0.9
            input.press("a")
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
