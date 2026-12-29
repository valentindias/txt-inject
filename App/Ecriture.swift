// Pose de texte en plusieurs tailles. Les deux premières sont celles du télétexte (normale et double hauteur) ;
// les trois autres sont dessinées en mosaïque, donc visibles sur tous les téléviseurs.
import CoreGraphics
import Foundation

enum Taille: Int, CaseIterable {
    case normale, haute, grande, tresGrande, geante
    var nom: String {
        switch self {
        case .normale: return tr("Normal", "Normal", "Normal", "Normal", "Normal", "Normale")
        case .haute: return tr("Haut", "Tall", "Alto", "Alto", "Hoch", "Alto")
        case .grande: return tr("Grand", "Large", "Grande", "Grande", "Groß", "Grande")
        case .tresGrande: return tr("Très grand", "Extra large", "Muito grande", "Muy grande", "Sehr groß", "Molto grande")
        case .geante: return tr("Géant", "Huge", "Gigante", "Gigante", "Riesig", "Gigante")
        }
    }
}

enum Ecriture {
    /// Petites capitales de 3 × 5 points : cinq chiffres octaux, un par ligne.
    private static let petites: [Character: String] = [
        "A": "25755", "B": "65656", "C": "34443", "D": "65556", "E": "74647", "F": "74644", "G": "34553", "H": "55755", "I": "72227", "J": "11152",
        "K": "55655", "L": "44447", "M": "57755", "N": "65555", "O": "25552", "P": "65644", "Q": "25573", "R": "65655", "S": "34216", "T": "72222",
        "U": "55557", "V": "55552", "W": "55775", "X": "55255", "Y": "55222", "Z": "71247",
        "0": "75557", "1": "26227", "2": "61247", "3": "61216", "4": "55711", "5": "74616", "6": "34757", "7": "71222", "8": "75757", "9": "75716",
        ".": "00002", ",": "00024", ":": "02020", ";": "02024", "!": "22202", "?": "61202", "-": "00700", "–": "00700", "+": "02720", "=": "07070",
        "/": "11244", "'": "22000", "’": "22000", "\"": "55000", "(": "12221", ")": "42224", "%": "51245", "*": "05250", "#": "57575", "€": "34643", "&": "25257", "°": "25200",
    ]

    /// Points d'un caractère, ligne par ligne.
    private static func points(_ c: Character, _ t: Taille) -> [[Bool]] {
        if t == .grande {
            let base = String(c).folding(options: .diacriticInsensitive, locale: nil).uppercased().first ?? c
            let g = petites[c] ?? petites[base] ?? (c == " " ? "00000" : petites["?"]!)
            return g.map { x in let v = x.wholeNumberValue!; return [v & 4 != 0, v & 2 != 0, v & 1 != 0, false] } + [[Bool](repeating: false, count: 4)]
        }
        // les caractères des téléviseurs étaient dessinés sur 6 × 10 points : on les relit au centre de chaque point
        let p = c == " " ? nil : TTGlyphs.shared.path(for: c), k = t == .geante ? 2 : 1
        return (0..<10 * k).map { y in (0..<6 * k).map { x in p?.contains(CGPoint(x: (Double(x / k) + 0.5) / 6, y: (Double(y / k) + 0.5) / 10)) ?? false } }
    }

    /// Couleur et mode (texte ou mosaïque) en vigueur avant une colonne.
    private static func etat(_ l: [UInt8], _ c: Int) -> UInt8 {
        l.prefix(c).last { (0x01...0x07).contains($0) || (0x11...0x17).contains($0) } ?? 0x07
    }

    private static func couper(_ texte: String, _ largeur: Int) -> [String] {
        var o: [String] = []
        for mot in texte.split(separator: " ") {
            var m = String(mot)
            if let d = o.last, d.count + 1 + m.count <= largeur { o[o.count - 1] = d + " " + m; continue }
            while m.count > largeur { o.append(String(m.prefix(largeur))); m = String(m.dropFirst(largeur)) }
            o.append(m)
        }
        return o
    }

    /// Rangées modifiées (codes 7 bits). Le texte commence à la case demandée ; les codes se logent juste avant s'il y a de la place.
    /// `complet` est faux s'il n'y a pas assez de lignes pour tout écrire (la rangée 24 reste réservée au Fastext).
    static func poser(_ texte: String, taille: Taille, couleur: UInt8, rangees: [Int: [UInt8]], r: Int, c: Int, jeu: Int) -> (rangees: [Int: [UInt8]], complet: Bool) {
        let teinte = couleur == 0 ? 7 : couleur
        let codes: [UInt8] = taille == .normale ? [teinte] : taille == .haute ? [0x0D, teinte] : [0x10 + teinte]
        let large = [1, 1, 2, 3, 6][taille.rawValue]
        func composer(_ x0: Int) -> (contenu: [Int: [UInt8]], complet: Bool) {
            guard x0 + large <= 40 else { return ([:], false) }
            let lignes = couper(texte, (40 - x0) / large)
            var o: [Int: [UInt8]] = [:], y = r
            // hauteur utile commune à tout le texte
            let tous = taille.rawValue < 2 ? [] : Set(texte).map { points($0, taille) }
            let vues = Set(tous.flatMap { g in g.indices.filter { g[$0].contains(true) } })
            let haut = taille == .grande ? 0 : vues.min() ?? 0, bas = taille == .grande ? 5 : vues.max() ?? 0
            let h = taille == .normale ? 1 : taille == .haute ? 2 : (bas - haut) / 3 + 1
            for l in lignes {
                guard y + h - 1 <= 23 else { return (o, false) }
                if taille.rawValue < 2 { o[y] = coder(l, jeu: jeu) } else {
                    let g = l.map { points($0, taille) }
                    func allume(_ i: Int, _ x: Int, _ y: Int) -> Bool { y <= bas && g[i][y][x] }
                    for k in 0..<h {
                        o[y + k] = g.indices.flatMap { i in (0..<large).map { q -> UInt8 in
                            var b: UInt8 = 0x20
                            for (n, bit) in [0x01, 0x02, 0x04, 0x08, 0x10, 0x40].enumerated() where allume(i, q * 2 + n % 2, haut + k * 3 + n / 2) { b |= UInt8(bit) }
                            return b
                        } }
                    }
                }
                y += h
            }
            return (o, true)
        }
        func ligneDe(_ n: Int) -> [UInt8] { (rangees[n] ?? []).map { $0 & 0x7F } + [UInt8](repeating: 0x20, count: max(0, 40 - (rangees[n]?.count ?? 0))) }
        var x0 = max(c, codes.count), t = composer(x0)
        if t.contenu.keys.contains(where: { n in ligneDe(n)[(x0 - codes.count)..<max(x0 - codes.count, min(c, x0))].contains { $0 != 0x20 } }) {
            x0 = c + codes.count; t = composer(x0)
        }
        var o: [Int: [UInt8]] = [:]
        for (n, contenu) in t.contenu {
            let avant = ligneDe(n); var l = avant
            l.replaceSubrange((x0 - codes.count)..<x0, with: codes)
            l.replaceSubrange(x0..<(x0 + contenu.count), with: contenu)
            // ce qui suit sur la ligne retrouve sa taille et sa couleur
            let fin = x0 + contenu.count
            if let i = avant.indices.first(where: { $0 >= fin && avant[$0] != 0x20 }) {
                var reprise: [UInt8] = taille == .haute ? [0x0C] : []
                if !((0x01...0x07).contains(avant[i]) || (0x11...0x17).contains(avant[i])) { reprise.append(etat(avant, fin)) }
                for (k, b) in reprise.enumerated() where fin + k < 40 { l[fin + k] = b }
            }
            o[n] = l
        }
        return (o, t.complet)
    }
}

/// Jeu de caractères qui contient le plus de lettres accentuées du texte ; à égalité, celui proposé.
func jeuPour(_ texte: String, defaut: Int) -> Int {
    let s = texte.filter { !$0.isASCII }
    func n(_ j: Int) -> Int { s.filter { jeuxNationaux[j].contains($0) }.count }
    return [4, 1, 5, 3, 2, 6, 0].reduce(defaut) { n($1) > n($0) ? $1 : $0 }
}
