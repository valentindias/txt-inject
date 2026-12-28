// Ordonne les pages en paquets, trame par trame : magazines en parallèle, sous-pages en rotation.
import Foundation

final class Emetteur {
    let lignesParTrame: Int
    var horloge = true                   // remplace les 8 derniers caractères de l'en-tête par l'heure
    var nom = "TXT-INJECT"
    /// Vrai si chaque bloc tombe exactement sur une trame. Sinon (Raspberry Pi : décalage inconnu), les rangées
    /// attendent un bloc de plus, pour ne jamais partager la trame de leur en-tête.
    var aligne = false
    /// Durée d'affichage d'une sous-page, en trames (50 par seconde).
    var dureeSousPage = 400
    var maintenant: () -> Date = { Date() }

    private struct Magazine {
        var pages: [[SousPage]]
        var iPage = 0
        var tours: [Int]                 // sous-page en cours de chaque page
        var depuis: [Int?]               // trame de sa première émission ; nil = à effacer puis émettre
        var file: [[UInt8]] = []         // paquets restants de la page en cours
        var attente = 0                  // blocs à attendre après l'en-tête avant d'émettre les rangées
    }
    private var mags: [Int: Magazine] = [:]
    private var tour = 0, trame = 0
    private var premiere = 0x100

    init(_ s: Service, lignesParTrame: Int = 16) {
        self.lignesParTrame = lignesParTrame
        actualiser(s)
    }

    /// Change l'ensemble des pages, y compris pendant l'émission.
    func actualiser(_ s: Service) {
        mags = [:]
        for m in 1...8 {
            let l = s.liste(magazine: m)
            if !l.isEmpty { mags[m] = Magazine(pages: l, tours: l.map { _ in 0 }, depuis: l.map { _ in nil }, attente: 2) }
        }
        premiere = s.pages.keys.min() ?? 0x100
    }

    /// Remplace une page déjà en émission et la fait passer en premier (édition, sous-titres).
    func remplacer(_ p: SousPage) {
        guard let i = mags[p.magazine]?.pages.firstIndex(where: { $0[0].numero == p.numero }),
              let k = mags[p.magazine]!.pages[i].firstIndex(where: { $0.code == p.code }) else { return }
        mags[p.magazine]!.pages[i][k] = p
        mags[p.magazine]!.tours[i] = k
        mags[p.magazine]!.depuis[i] = nil
        mags[p.magazine]!.iPage = i
    }

    /// Paquets d'une trame (1/50 s), 42 octets chacun.
    func trameSuivante() -> [[UInt8]] {
        for m in mags.keys { mags[m]!.attente = max(0, mags[m]!.attente - 1) }
        var r: [[UInt8]] = []
        if trame % 50 == 0 { r.append(paquet830()) }
        trame += 1
        let ordre = mags.keys.sorted()
        while r.count < lignesParTrame {
            if ordre.isEmpty { r.append(remplissage()); continue }
            var emis = false
            for _ in ordre.indices {
                let m = ordre[tour % ordre.count]; tour += 1
                if mags[m]!.attente > 0 { continue }
                r.append(suivant(m)); emis = true
                break
            }
            if !emis { r.append(remplissage()) }
        }
        return r
    }

    private func suivant(_ m: Int) -> [UInt8] {
        if !mags[m]!.file.isEmpty { return mags[m]!.file.removeFirst() }
        var g = mags[m]!
        let i = g.iPage, sous = g.pages[i]
        if sous.count > 1, let d = g.depuis[i], trame - d >= dureeSousPage {
            g.tours[i] = (g.tours[i] + 1) % sous.count
            g.depuis[i] = nil
        }
        let p = sous[g.tours[i]], neuve = g.depuis[i] == nil
        if neuve { g.depuis[i] = trame }
        g.iPage = (g.iPage + 1) % g.pages.count
        g.file = p.extras.keys.sorted().map { adresse(m, $0 / 16) + p.extras[$0]! }
            + p.rangees.keys.sorted().map { adresse(m, $0) + p.rangees[$0]! }
        g.attente = aligne ? 1 : 2
        mags[m] = g
        return entete(p, efface: neuve)
    }

    private func entete(_ p: SousPage, efface: Bool) -> [UInt8] {
        let c = p.code, j = p.jeu
        let h = [p.numero, p.numero >> 4, c, (c >> 4 & 7) | (efface ? 8 : 0), c >> 8,
                 (c >> 12 & 3) | (p.options & 3) << 2, p.options >> 2,
                 (j >> 2 & 1) << 1 | (j >> 1 & 1) << 2 | (j & 1) << 3]    // C11 = 0 : magazines en parallèle
        var t = p.entete ?? ligne(coder(" \(nom) ".padding(toLength: 13, withPad: " ", startingAt: 0)
            + String(p.numero, radix: 16).uppercased() + " " + Emetteur.format(horloge ? "EEE dd" : "EEE dd MMM", maintenant()), jeu: j), 32)
        if horloge { t.replaceSubrange(24..<32, with: ligne(Array(Emetteur.format("HH:mm:ss", maintenant()).utf8), 8)) }
        return adresse(p.magazine, 0) + h.map(ham) + t
    }

    /// En-tête de page FF (aucune page) dans un magazine libre ; à défaut, paquet 31, ignoré des téléviseurs.
    private func remplissage() -> [UInt8] {
        if let m = (1...8).first(where: { mags[$0] == nil }) {
            return adresse(m, 0) + [0xF, 0xF, 0xF, 7, 0xF, 3, 0, 0].map(ham) + ligne([], 32)
        }
        return adresse(8, 31) + Array(repeating: ham(0), count: 40)
    }

    /// Paquet 8/30 format 1 : page d'accueil, date et heure, nom du service.
    private func paquet830() -> [UInt8] {
        let d = maintenant(), s = Int(d.timeIntervalSince1970)
        let mjd = s / 86400 + 40587, h = s % 86400
        func bcd(_ n: Int, _ k: Int) -> [Int] { String(format: "%0\(k)d", n).map { Int(String($0))! + 1 } }
        let j = bcd(mjd, 5), u = bcd(h / 3600, 2) + bcd(h / 60 % 60, 2) + bcd(h % 60, 2)
        let demi = TimeZone.current.secondsFromGMT(for: d) / 1800
        let m = premiere >> 8 & 7
        var o = adresse(8, 30) + [ham(0), ham(premiere), ham(premiere >> 4), ham(0xF), ham(7 | (m & 1) << 3), ham(0xF), ham(3 | (m >> 1) << 2)]
        o += [0, 0, UInt8(0x81 | abs(demi) << 1 | (demi < 0 ? 0x40 : 0))]
        o += [UInt8(0xF0 | j[0]), UInt8(j[1] << 4 | j[2]), UInt8(j[3] << 4 | j[4])]
        o += [UInt8(u[0] << 4 | u[1]), UInt8(u[2] << 4 | u[3]), UInt8(u[4] << 4 | u[5]), 0, 0, 0, 0]
        return o + ligne(coder(nom, jeu: 0), 20)
    }

    /// Langue des jours et des mois.
    static var langue = Locale(identifier: "fr_FR") { didSet { formats = [:] } }
    private static var formats: [String: DateFormatter] = [:]
    static func format(_ f: String, _ d: Date) -> String {
        let x = formats[f] ?? { let n = DateFormatter(); n.locale = langue; n.dateFormat = f; formats[f] = n; return n }()
        var t = x.string(from: d).replacingOccurrences(of: ".", with: "")
        // le portugais n'abrège pas les jours : trois lettres au plus, comme la place prévue dans l'en-tête
        if f.hasPrefix("EEE "), let i = t.firstIndex(of: " ") { t = String(t[..<i].prefix(3)) + String(t[i...]) }
        return t
    }
}
