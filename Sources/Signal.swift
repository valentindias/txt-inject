// Paquet de 42 octets → ligne vidéo échantillonnée (PAL système B, 6,9375 Mbit/s).
import Foundation

struct Signal {
    static let debit = 6_937_500.0
    /// Échantillonnage, taille de ligne, et instant du premier échantillon après le front de synchro (µs).
    let frequence: Double, taille: Int, debut: Double
    /// Luminance 8 bits : noir 16, niveau haut du télétexte à 66 % de l'écart noir-blanc.
    let noir = 16.0, haut = 16.0 + 0.66 * 219
    /// L'avant-dernier bit à 1 de la synchro de bits (n° 14) est attendu 12,0 µs (−1,0 / +0,4) après la synchro ligne.
    static let reference = 12.2

    /// Lignes de sortie SD (DeckLink) : 720 points à 13,5 MHz.
    static let sd = Signal(frequence: 13_500_000, taille: 720, debut: 132 / 13.5)
    /// Format .vbi de TXT-DIRECT : 1440 points à 27 MHz.
    static let txtDirect = Signal(frequence: 27_000_000, taille: 1440, debut: 132 / 13.5)

    var vide: [UInt8] { Array(repeating: UInt8(noir), count: taille) }

    /// Pour chaque échantillon : premier bit à prendre en compte et poids des suivants.
    private let poids: [(debut: Int, valeurs: [Double])]
    init(frequence: Double, taille: Int, debut: Double) {
        self.frequence = frequence; self.taille = taille; self.debut = debut
        let origine = Signal.reference - debut - 14e6 / Signal.debit     // centre du bit 0, µs
        poids = (0..<taille).map { n in
            let x = (Double(n) / frequence * 1e6 - origine) * Signal.debit / 1e6
            let c = Int(x.rounded()), bas = max(0, c - 6), fin = min(359, c + 6)
            return (bas, bas <= fin ? (bas...fin).map { Signal.impulsion(x - Double($0)) } : [])
        }
    }

    func rendre(_ paquet: [UInt8]) -> [UInt8] {
        let bits = ([0x55, 0x55, 0x27] + paquet).flatMap { o in (0..<8).map { o >> $0 & 1 } }
        return poids.map { p in
            var v = 0.0
            for (k, w) in p.valeurs.enumerated() where bits[p.debut + k] > 0 { v += w }
            return UInt8(max(1, min(254, (noir + (haut - noir) * v).rounded())))
        }
    }

    /// Cosinus surélevé, coefficient 0,4 : spectre nul au-delà de 4,9 MHz.
    static func impulsion(_ t: Double) -> Double {
        let b = 0.4
        if abs(t) < 1e-9 { return 1 }
        let s = sin(.pi * t) / (.pi * t), d = 1 - pow(2 * b * t, 2)
        return abs(d) < 1e-9 ? .pi / 4 * sin(.pi / (2 * b)) / (.pi / (2 * b)) : s * cos(.pi * b * t) / d
    }
}
