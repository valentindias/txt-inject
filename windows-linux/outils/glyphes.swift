// Relit les lettres de l'app Mac sur 6 × 10 points → app/glyphes.json (une valeur de 6 bits par ligne).
import Foundation
@main struct G { @MainActor static func main() {
    TT.registerFont()
    var o: [String: [Int]] = [:]
    for u in Array(0x21...0x7E) + Array(0xA1...0x17F) + [0x2013, 0x2014, 0x2019, 0x2022, 0x2026, 0x20AC, 0x2190, 0x2191, 0x2192, 0x2193] {
        let c = Character(UnicodeScalar(u)!)
        guard let p = TTGlyphs.shared.path(for: c) else { continue }
        o[String(c)] = (0..<10).map { y in (0..<6).reduce(0) { $0 << 1 | (p.contains(CGPoint(x: (Double($1) + 0.5) / 6, y: (Double(y) + 0.5) / 10)) ? 1 : 0) } }
    }
    print(String(decoding: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), as: UTF8.self))
} }
