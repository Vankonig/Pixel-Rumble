import SpriteKit
import UIKit

// Pixel Rumble Alpha 0.1 — sprites ultra pixelados definidos como mapas de
// píxeles y renderizados con píxel duro (nearest-neighbor). Likeness de
// Borikén: Caona (pelo negro largo, cinta tejida con disco de oro, pintura
// roja/blanca, collares de concha con pendiente de piedra, top tejido,
// plumas, descalza), Kukú (coquí dorado-marrón, barriga crema, ojos ámbar,
// sin collar) y El Quebrantador arreglo A (guerrero de raíces negras,
// brazos largos con garras separados, piernas de raíz claras, cuernos de
// rama, ojos y núcleo violeta).
enum PixelSprites {

    private static let palette: [Character: UIColor] = [
        "K": UIColor(red: 0.07, green: 0.05, blue: 0.08, alpha: 1),
        "k": UIColor(red: 0.16, green: 0.13, blue: 0.19, alpha: 1),
        "S": UIColor(red: 0.78, green: 0.49, blue: 0.31, alpha: 1),
        "s": UIColor(red: 0.63, green: 0.36, blue: 0.21, alpha: 1),
        "R": UIColor(red: 0.80, green: 0.13, blue: 0.13, alpha: 1),
        "W": UIColor(red: 0.96, green: 0.94, blue: 0.88, alpha: 1),
        "G": UIColor(red: 0.91, green: 0.69, blue: 0.13, alpha: 1),
        "g": UIColor(red: 0.69, green: 0.49, blue: 0.08, alpha: 1),
        "T": UIColor(red: 0.77, green: 0.62, blue: 0.36, alpha: 1),
        "t": UIColor(red: 0.55, green: 0.41, blue: 0.20, alpha: 1),
        "F": UIColor(red: 0.84, green: 0.25, blue: 0.19, alpha: 1),
        "f": UIColor(red: 0.94, green: 0.90, blue: 0.82, alpha: 1),
        "B": UIColor(red: 0.57, green: 0.40, blue: 0.20, alpha: 1),
        "b": UIColor(red: 0.41, green: 0.27, blue: 0.13, alpha: 1),
        "C": UIColor(red: 0.94, green: 0.87, blue: 0.70, alpha: 1),
        "A": UIColor(red: 1.00, green: 0.69, blue: 0.13, alpha: 1),
        "V": UIColor(red: 0.66, green: 0.25, blue: 1.00, alpha: 1),
        "v": UIColor(red: 0.41, green: 0.13, blue: 0.71, alpha: 1),
        "P": UIColor(red: 0.90, green: 0.75, blue: 1.00, alpha: 1),
        "E": UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 1),
        "N": UIColor(red: 0.47, green: 0.33, blue: 0.24, alpha: 1),
    ]

    static let caonaRows: [String] = [
        ".........KKKKKKKKKK...........",
        ".......KKKKKKKKKKKKKK.........",
        "......KKKKKKKKKKKKKKKK........",
        ".....KKKKtTtTtTtTtTKKK........",
        "....KKKKTTtTGGGGtTTTKK........",
        "...KKKKKTTTGGGGGGTTTKK........",
        "...KKKKKKTTtGGGGtTTKKK........",
        "..KKKKKKKKTTTTTTTTKK..........",
        "..KKKKKKSSSSSSSSSSSS..........",
        "..KKKKKSSSSSSSSSSSSS..........",
        ".FKKKKKSSSSSSSSSSSS...........",
        ".FFKKKKSSSSESSSRWRSS..........",
        "..fKKKKSSSSSSSRWRSS...........",
        "...KKKKSSSSSSSRWRSS...........",
        "...KKKKSSSSSSSRWRSS...........",
        "...KKKKWSSSSSSSSS.............",
        "....KKKWWSSSSSS...............",
        "....KKKWWSWWSSWW..............",
        "....KKKWSWWNWWWS..............",
        "...KKKKWWWWNWWWW....GGG.......",
        "...KKKKTTTTTTTTTT..GGGGG......",
        "..KKKKTTTTTTTTTTTSSGGgGG......",
        "..KKKTTTTTTTTTTTTSS.GGG.......",
        "..KKKTTTTTTTTTTT..............",
        "..KKKSSSSSSSSSSS..............",
        "..KKKSSSSSSSSSSS..............",
        "..KKKTTTTTTTTTTT..............",
        "..KKKTtTtTtTtTtT..............",
        "..KKKTTTTTTTTTTT..............",
        "...KKTtTtTtTtTt...............",
        "...KKSSSS.SSSSS...............",
        "...KKSSS...SSSSS..............",
        "..KKKSS.....SSSS..............",
        "..KKSS.......SSS..............",
        "..KSSS........SSS.............",
        ".KSSSS.........SSS............",
        ".SSSS...........SSSS..........",
        "SSSSSS..........SSSSSS........",
    ]

    static let kukuRows: [String] = [
        "....BBBBBB....",
        "..BBBBBBBBBB..",
        ".BBBBBBBBBBBB.",
        ".BBAABBBBBAAB.",
        ".BAEEBBBBEEAB.",
        ".BBBBBBBBBBBB.",
        "..BbBBBBBBbB..",
        ".BBBCCCCCCBBB.",
        "BBBBCCCCCCBBBB",
        "BBbBCCCCCCBbBB",
        ".bb.BBBBBB.bb.",
        "....bb..bb....",
    ]

    static let quebrantadorRows: [String] = [
        "...K.....K.......K.....K......",
        "..KK....KK......KK....KK......",
        "..KKK...KK......KK...KKK......",
        "...KKK..KKK....KKK..KKK.......",
        "....KKK.KKKK..KKKK.KKK........",
        ".....KKKKKKKKKKKKKKKK.........",
        "..K...KKKKKKKKKKKKKK...K......",
        ".KKK.KKKKKKKKKKKKKKKK.KKK.....",
        "..KKKKKKKKKKKKKKKKKKKKKK......",
        "....KKKKKKKKKKKKKKKKKK........",
        ".....KKKKKKKKKKKKKKKK.........",
        ".....KKKVVKKKKKKVVKKK.........",
        ".....KKKVVKKKKKKVVKKK.........",
        "......KKKKKKKKKKKKKK..........",
        ".......KKKKKKKKKKKK...........",
        "..KKKKKKKKKKKKKKKKKKKKKK......",
        ".KKKKKKKKKKKKKKKKKKKKKKKK.....",
        ".KKK.KKKKKKKvvKKKKKKKK.KKK....",
        ".KK..KKKKKKvPPvKKKKKKK..KK....",
        "KK...KKKKKvPPPPvKKKKKK...KK...",
        "KK...KKKKKKvPPvKKKKKKK...KK...",
        "K....KKKKKKKvvKKKKKKKK....K...",
        "K....kKKKKKKKKKKKKKKKKk...K...",
        "K....KKKKvKKKKKKKKvKKKK...K...",
        ".....KKKKKKKKKKKKKKKKKK.......",
        "....KKKKKKKKKKKKKKKKKKKK......",
        "....KKKKKK.KKKKKK.KKKKKK......",
        "...KKKKKK..KKKKKK..KKKKKK.....",
        "...KKKKK....KKKK....KKKKK.....",
        "..KKKKK.....KKKK.....KKKKK....",
        "..KKKK.......KK.......KKKK....",
        ".KKKKK.......KK.......KKKKK...",
        ".KKKK........KK........KKKK...",
        "KKKKK........KK........KKKKK..",
        "KKKK....................KKKK..",
    ]

    static func texture(from rows: [String]) -> SKTexture {
        let h = rows.count
        let w = rows.map { $0.count }.max() ?? 1
        let scale: CGFloat = 6
        let size = CGSize(width: CGFloat(w) * scale, height: CGFloat(h) * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let color = palette[ch] else { continue }
                    ctx.cgContext.setFillColor(color.cgColor)
                    ctx.cgContext.fill(CGRect(x: CGFloat(x) * scale,
                                              y: CGFloat(y) * scale,
                                              width: scale, height: scale))
                }
            }
        }
        let tex = SKTexture(image: image)
        tex.filteringMode = .nearest
        return tex
    }

    static var caona: SKTexture { texture(from: caonaRows) }
    static var kuku: SKTexture { texture(from: kukuRows) }
    static var quebrantador: SKTexture { texture(from: quebrantadorRows) }
}
