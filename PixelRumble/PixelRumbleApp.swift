import SwiftUI
import SpriteKit
import UIKit

// Pixel Rumble — Alpha 0.1 (0.1.0)
// Pelea en plataformas estilo Smash Bros., pixel art ultra pixelado,
// landscape. La vista se monta una sola vez con SKView clásico, igual que
// Cluck or Die: la escena no se recrea con re-renders de SwiftUI.

@main
struct PixelRumbleApp: App {
    var body: some Scene {
        WindowGroup {
            GameContainerView()
                .ignoresSafeArea()
                .statusBarHidden(true)
        }
    }
}

struct GameContainerView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> GameViewController {
        return GameViewController()
    }
    func updateUIViewController(_ uiViewController: GameViewController, context: Context) {}
}

final class GameViewController: UIViewController {

    private var didPresentScene = false
    private weak var gameScene: GameScene?

    override func loadView() {
        // SKView con tamaño real desde el nacimiento (lección de Cluck or Die:
        // un SKView con bounds cero encoge la escena a 0x0 y crashea).
        view = SKView(frame: UIScreen.main.bounds)
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return .landscape
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SmokeLog.reset()
        SmokeLog.log("PIXEL_SMOKE boot ok")
        view.backgroundColor = UIColor(red: 0.16, green: 0.08, blue: 0.28, alpha: 1)
        guard let skView = view as? SKView else { return }
        skView.ignoresSiblingOrder = true
        skView.preferredFramesPerSecond = 60
        skView.isMultipleTouchEnabled = true
        skView.allowsTransparency = false
        skView.isOpaque = true
        skView.shouldCullNonVisibleNodes = true
        presentGameIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        presentGameIfNeeded()
        gameScene?.applySafeAreaInsets(effectiveSafeAreaInsets())
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        gameScene?.applySafeAreaInsets(effectiveSafeAreaInsets())
    }

    private func effectiveSafeAreaInsets() -> UIEdgeInsets {
        let v = view.safeAreaInsets
        let w = view.window?.safeAreaInsets ?? .zero
        return UIEdgeInsets(top: max(v.top, w.top), left: max(v.left, w.left),
                            bottom: max(v.bottom, w.bottom),
                            right: max(v.right, w.right))
    }

    private func presentGameIfNeeded() {
        if didPresentScene { return }
        guard let skView = view as? SKView else { return }
        let bounds = skView.bounds.size
        if SmokeLog.enabled {
            // En el simulador headless la rotacion a landscape puede no
            // llegar nunca y la escena no se presentaba (run #3: app viva,
            // cero marcadores). En smoke presentamos con tamano landscape.
            if bounds.width < 150 || bounds.height < 150 { return }
            didPresentScene = true
            let size = CGSize(width: max(bounds.width, bounds.height),
                              height: min(bounds.width, bounds.height))
            let scene = GameScene(size: size)
            scene.scaleMode = .resizeFill
            gameScene = scene
            skView.presentScene(scene)
            scene.applySafeAreaInsets(effectiveSafeAreaInsets())
            return
        }
        // Landscape: esperamos a tener ancho mayor que alto de verdad.
        if bounds.width < 300 || bounds.height < 150 || bounds.width <= bounds.height { return }
        didPresentScene = true
        let scene = GameScene(size: bounds)
        scene.scaleMode = .resizeFill
        gameScene = scene
        skView.presentScene(scene)
        scene.applySafeAreaInsets(effectiveSafeAreaInsets())
    }
}
