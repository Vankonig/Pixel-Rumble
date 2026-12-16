import SpriteKit
import UIKit

// Arte Alpha 0.2: hojas de sprites de 9 frames por luchador + arenas,
// en base64 dentro del recurso art02.b64 del bundle (una línea por asset:
// "nombre base64"). Viaja como texto en el repo; el workflow no se tocó.
// No va embebido en Swift porque compilar 4 MB de literales era lentísimo.
enum Art02 {
    private static var cache: [String: SKTexture] = [:]
    private static var data: [String: String] = [:]
    private static var loaded = false

    private static func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let url = Bundle.main.url(forResource: "art02", withExtension: "b64"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2 {
                data[String(parts[0])] = String(parts[1])
            }
        }
    }

    static func texture(_ name: String) -> SKTexture {
        if let t = cache[name] { return t }
        loadIfNeeded()
        var tex = SKTexture()
        if let b64 = data[name], let d = Data(base64Encoded: b64),
           let img = UIImage(data: d) {
            tex = SKTexture(image: img)
        }
        tex.filteringMode = .nearest
        cache[name] = tex
        return tex
    }
}
