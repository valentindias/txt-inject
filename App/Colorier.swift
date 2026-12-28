// Pinceau : colorie un mot ou le fond d'une ligne en plaçant les codes de couleur du télétexte.
// Chaque code occupe une case ; un résultat qui changerait l'aspect du reste de la ligne est refusé.
import Foundation

enum Pinceau {
    /// Ligne modifiée, et nombre de cases dont le texte a dû être décalé vers la droite.
    typealias Resultat = (ligne: [UInt8], decalage: Int)

    private static func estCouleur(_ o: UInt8) -> Bool { o < 0x08 || (0x10...0x17).contains(o) }
    static func visible(_ o: UInt8) -> Bool { o > 0x20 }

    /// Code de couleur en vigueur à la colonne `c` (0x00-0x07 texte, 0x10-0x17 mosaïque).
    private static func code(_ l: [UInt8], _ c: Int) -> UInt8 { l[..<c].last(where: estCouleur) ?? 0x07 }

    /// Écrit des octets à la colonne `c` dans la couleur voulue (`code` : 0x01-0x07 lettres, 0x11-0x17 mosaïque).
    /// Le code se loge dans la case d'avant si elle est libre, sinon à la place du curseur. Renvoie la colonne du premier octet.
    static func ecrire(_ l: [UInt8], colonne c: Int, octets: [UInt8], code voulu: UInt8) -> (ligne: [UInt8], colonne: Int) {
        var n = l, d = c
        let ancien = code(l, c)
        if ancien != voulu {
            if c > 0, l[c - 1] == 0x20 || estCouleur(l[c - 1]) { n[c - 1] = voulu } else if c < 39 { n[c] = voulu; d = c + 1 }
        }
        for (i, o) in octets.enumerated() where d + i < 40 { n[d + i] = o }
        // rend sa couleur à la suite de la ligne, juste avant ce qui suit
        let fin = d + octets.count
        if ancien != voulu, fin < 40, let s = n[fin...].firstIndex(where: { $0 != 0x20 }), s > fin, !estCouleur(n[s]) { n[s - 1] = ancien }
        return (n, d)
    }

    /// Met ou retire un effet (double hauteur, clignotement, masque) juste avant le mot de la colonne `c`. nil = pas de place.
    static func effet(_ l: [UInt8], colonne c: Int, _ o: UInt8) -> (ligne: [UInt8], decalage: Int)? {
        var n = l
        guard let m = mot(l, c) else {                       // case vide : la frappe continue juste après le code
            if n[c] == o { n[c] = 0x20; return (n, 0) }
            if c > 0, n[c - 1] == o { n[c - 1] = 0x20; return (n, -1) }
            n[c] = o; return (n, 1)
        }
        let a = m.lowerBound, debut = (l[..<a].lastIndex(where: visible) ?? -1) + 1
        if let p = l[debut..<a].firstIndex(of: o) { n[p] = 0x20; return (n, 0) }
        if a > 0, l[a - 1] == 0x20 { n[a - 1] = o; return (n, 0) }
        guard l[39] == 0x20 else { return nil }
        n.removeLast(); n.insert(o, at: a); return (n, 1)
    }
    static func enMosaique(_ l: [UInt8], _ c: Int) -> Bool { code(l, c) >= 0x10 }

    private static func aspect(_ l: [UInt8], _ r: Int) -> [TTCell] {
        var rows = [[UInt8]](repeating: [UInt8](repeating: 0x20, count: 40), count: 25)
        rows[r] = l
        return layoutPage(TTPageData(rows: rows, national: 4), headerPrefix: "")[r]
    }
    private static func decaler(_ l: [UInt8], _ n: Int) -> [UInt8]? {
        l.suffix(n).allSatisfy { $0 == 0x20 } ? Array(repeating: 0x20, count: n) + l.dropLast(n) : nil
    }

    /// Colonnes du mot (suite de cases visibles) contenant `c`.
    static func mot(_ l: [UInt8], _ c: Int) -> ClosedRange<Int>? {
        guard visible(l[c]) else { return nil }
        var a = c, b = c
        while a > 0, visible(l[a - 1]) { a -= 1 }
        while b < 39, visible(l[b + 1]) { b += 1 }
        return a...b
    }

    static func texte(_ origine: [UInt8], rangee r: Int, colonne: Int, couleur: UInt8) -> Resultat? {
        for d in 0...1 {
            guard let l = decaler(origine, d), let m = mot(l, colonne + d) else { return nil }
            let a = m.lowerBound, b = m.upperBound, avant = aspect(l, r)
            func bon(_ n: [UInt8]) -> Bool {
                let apres = aspect(n, r)
                return (0..<40).allSatisfy { c in
                    var x = avant[c]; let y = apres[c]
                    if m.contains(c) { x.fg = couleur }
                    return x.bg == y.bg && (x.ch == 0x20 && y.ch == 0x20 || x == y)
                }
            }
            if bon(l) { return (l, d) }
            let debut = (l[..<a].lastIndex(where: visible) ?? -1) + 1
            let voulu = couleur | (code(l, a) & 0x10)
            // de préférence remplacer le code déjà posé juste avant le mot, sinon prendre une case vide
            var places = (debut..<a).reversed().filter { estCouleur(l[$0]) }
            places += (debut..<a).reversed().filter { l[$0] == 0x20 }
            let suivant = l[(b + 1)...].firstIndex(where: visible) ?? 40
            for p in places {
                var n = l; n[p] = voulu
                if bon(n) { return (n, d) }
                // rendre sa couleur à la suite de la ligne
                for q in (b + 1)..<max(b + 1, suivant) where n[q] == 0x20 {
                    var k = n; k[q] = code(l, q)
                    if bon(k) { return (k, d) }
                }
            }
        }
        return nil
    }

    /// Fond de toute la ligne ; couleur 0 = sans fond.
    static func fond(_ origine: [UInt8], rangee r: Int, couleur: UInt8) -> Resultat? {
        for d in 0...3 {
            guard let l = decaler(origine, d) else { return nil }
            let avant = aspect(l, r)
            let premier = l.firstIndex(where: visible)
            if let p = premier, p < 2 { continue }
            var n = l
            n[0] = couleur == 0 ? 0x20 : couleur; n[1] = couleur == 0 ? 0x20 : 0x1D
            var essais = [n]
            if let p = premier { for q in 2..<max(2, p) where l[q] == 0x20 || estCouleur(l[q]) || l[q] == 0x1D { var k = n; k[q] = code(l, p); essais.append(k) } }
            for k in essais {
                let apres = aspect(k, r)
                if (0..<40).allSatisfy({ c in
                    var x = avant[c]; let y = apres[c]; x.bg = y.bg
                    return (c == 0 || y.bg == couleur) && (x.ch == 0x20 && y.ch == 0x20 || x == y)
                }) { return (k, d) }
            }
        }
        return nil
    }

    // MARK: Peindre des cases

    static func lettre(_ c: TTCell) -> Bool { !c.mosaic && c.ch != 0x20 && c.ch != 0x7F }   // 0x7F : pavé plein

    /// Peint des cases (colonne → couleur, 0 = effacer) avec des mosaïques. Les lettres ne changent jamais.
    /// Cherche, code par code, la ligne la plus proche du dessin voulu ; le « maintien de mosaïque » (0x1E) permet
    /// de cacher un changement de couleur dans une case déjà peinte. `exact` est faux si une case a dû être sacrifiée.
    static func peindre(_ l: [UInt8], rangee r: Int, cases: [Int: UInt8]) -> (ligne: [UInt8], exact: Bool)? {
        struct Etat: Hashable { var mosaique: Bool, fg: UInt8, maintien: Bool, tenu: UInt8 }
        let avant = aspect(l, r)
        // les effets (fond, double hauteur, clignotement…) et ce qui les précède restent tels quels
        let speciaux: Set<UInt8> = [0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D]
        let debut = (l.lastIndex(where: speciaux.contains) ?? -1) + 1
        guard debut < 40, cases.keys.contains(where: { $0 >= debut }) else { return nil }
        var voulu = avant
        for c in 0..<40 where voulu[c].ch == 0x7F { voulu[c].mosaic = true }
        for (c, couleur) in cases where !lettre(avant[c]) {
            if couleur == 0 { voulu[c].ch = 0x20; voulu[c].mosaic = false } else {
                voulu[c].ch = avant[c].mosaic && avant[c].ch != 0x20 ? avant[c].ch : 0x7F
                voulu[c].mosaic = true; voulu[c].fg = couleur
            }
        }
        /// Effet d'un octet : case affichée et état suivant.
        func pas(_ e: Etat, _ o: UInt8) -> (ch: UInt8, mosaique: Bool, fg: UInt8, suite: Etat) {
            var s = e
            if o < 0x20 {
                if o == 0x1E { s.maintien = true }
                let tient = s.maintien && s.mosaique && s.tenu != 0x20
                let vu = (tient ? s.tenu : 0x20, tient, s.fg)
                if o < 0x08 { s.fg = o; if s.mosaique { s.tenu = 0x20 }; s.mosaique = false }
                else if (0x10...0x17).contains(o) { s.fg = o - 0x10; s.mosaique = true }
                else if o == 0x1F { s.maintien = false }
                return (vu.0, vu.1, vu.2, s)
            }
            let m = e.mosaique && o & 0x20 != 0
            if m { s.tenu = o }
            return (o, m, e.fg, s)
        }
        var e0 = Etat(mosaique: false, fg: 7, maintien: false, tenu: 0x20)
        for c in 0..<debut { e0 = pas(e0, l[c]).suite }
        let codes: [UInt8] = Array(0x01...0x07) + Array(0x11...0x17) + [0x1E, 0x1F]
        var tables: [[Etat: (cout: Int, avant: Etat, octet: UInt8)]] = [], front: [Etat: Int] = [e0: 0]
        for c in debut..<40 {
            var t: [Etat: (cout: Int, avant: Etat, octet: UInt8)] = [:]
            let v = voulu[c], lettreVoulue = lettre(v), cible = cases[c] != nil
            for (e, cout) in front {
                for o in codes + (v.ch == 0x20 ? [0x20] : [0x20, v.ch]) {
                    let x = pas(e, o)
                    let videVu = x.ch == 0x20, videVoulu = v.ch == 0x20
                    var k = 0
                    if lettreVoulue { if x.ch != v.ch || x.mosaique || x.fg != v.fg { k = 1_000_000 } }
                    else if videVu != videVoulu { k = cible ? 6000 : 3000 }
                    else if !videVu, x.ch != v.ch || x.fg != v.fg || !x.mosaique { k = cible ? 5000 : 1200 }
                    if !lettreVoulue, !videVu, !x.mosaique, x.ch != 0x7F { k = 1_000_000 }   // un dessin ne devient jamais un caractère
                    if o != l[c] { k += 1 }
                    if t[x.suite].map({ cout + k < $0.cout }) ?? true { t[x.suite] = (cout + k, e, o) }
                }
            }
            tables.append(t); front = t.mapValues(\.cout)
        }
        guard var fin = front.min(by: { $0.value < $1.value }), fin.value < 1_000_000 else { return nil }
        let total = fin.value
        var n = l
        for i in tables.indices.reversed() { let x = tables[i][fin.key]!; n[debut + i] = x.octet; fin = (x.avant, 0) }
        // contrôle final avec le vrai rendu : les lettres n'ont pas bougé
        let apres = aspect(n, r)
        guard (0..<40).allSatisfy({ !lettre(avant[$0]) || avant[$0] == apres[$0] }) else { return nil }
        return (n, total < 1000 && cases.keys.allSatisfy { $0 >= debut })
    }

    /// Gomme : vide les cases, lettres comprises, sans changer la couleur de ce qui reste.
    /// nil = ligne entièrement vide, à supprimer (un code « double hauteur » oublié masquerait la ligne du dessous).
    static func gommer(_ l: [UInt8], rangee r: Int, colonnes: Set<Int>) -> [UInt8]? {
        var n = l
        let avant = aspect(l, r)
        for c in colonnes where lettre(avant[c]) { n[c] = 0x20 }
        if colonnes.contains(where: { !lettre(avant[$0]) && avant[$0].ch != 0x20 }) {
            let dessins = Dictionary(uniqueKeysWithValues: colonnes.map { ($0, UInt8(0)) })
            if let p = peindre(n, rangee: r, cases: dessins)?.ligne { n = p }
            let reste = aspect(n, r)
            for c in colonnes where reste[c].ch != 0x20 && n[c] >= 0x20 { n[c] = 0x20 }
        }
        return aspect(n, r).allSatisfy { $0.ch == 0x20 && $0.bg == 0 } ? nil : n
    }
}
