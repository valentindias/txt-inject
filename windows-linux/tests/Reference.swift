// Produit avec le code de l'app Mac les résultats auxquels la version Windows/Linux est comparée.
import Foundation
struct Hasard: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s ^ (s >> 29) } }
@main struct R { @MainActor static func main() {
    TT.registerFont()
    var h = Hasard(s: 7), o: [String: Any] = [:]
    let codes: [UInt8] = Array(0...7) + Array(0x10...0x17) + [0x08, 0x0C, 0x0D, 0x18, 0x1C, 0x1D, 0x1E, 0x1F]
    func rangee(_ libre: Double) -> [UInt8] { (0..<40).map { _ in let x = Double.random(in: 0...1, using: &h); return x < libre ? 0x20 : x < libre + 0.12 ? codes.randomElement(using: &h)! : UInt8.random(in: 0x21...0x7F, using: &h) } }
    func n(_ l: [UInt8]?) -> Any { l.map { $0.map(Int.init) } ?? NSNull() }
    // mise en page
    o["aspect"] = (0..<60).map { _ -> [String: Any] in
        var r = (0..<25).map { _ in rangee(0.3) }; r[0] = rangee(0.5)
        return ["rangees": r.map { n($0) }, "cases": layoutPage(TTPageData(rows: r, national: 4), headerPrefix: "   P123").flatMap { $0.map { c in [Int(c.ch), Int(c.fg), Int(c.bg), c.mosaic ? 1 : 0, c.separated ? 1 : 0, c.flash ? 1 : 0, c.conceal ? 1 : 0, c.doubleHeight ? 1 : 0, c.hidden ? 1 : 0] } }]
    }
    // pinceau
    o["pinceau"] = (0..<900).map { i -> [String: Any] in
        let l = rangee(0.75), c = Int.random(in: 0..<40, using: &h), v = UInt8.random(in: 0...7, using: &h), r = Int.random(in: 1...22, using: &h)
        let cases = Set((0..<Int.random(in: 1...9, using: &h)).map { min(39, c + $0) }), e: UInt8 = [0x0D, 0x08, 0x18][i % 3]
        let ec = Pinceau.ecrire(l, colonne: c, octets: [0x41], code: v == 0 ? 7 : v), ef = Pinceau.effet(l, colonne: c, e), te = Pinceau.texte(l, rangee: r, colonne: c, couleur: v == 0 ? 7 : v)
        let fo = Pinceau.fond(l, rangee: r, couleur: v), pe = Pinceau.peindre(l, rangee: r, cases: Dictionary(uniqueKeysWithValues: cases.map { ($0, v) }))
        return ["l": n(l), "c": c, "v": Int(v), "r": r, "cases": cases.sorted(), "e": Int(e), "ecrire": [n(ec.ligne), ec.colonne], "effet": n(ef?.ligne), "texte": n(te?.ligne), "fond": n(fo?.ligne), "exact": pe.map { $0.exact ? 1 : 0 } ?? -1]
    }
    // texte
    let phrases = ["Été à Paris", "GRÖSSE ñ 2026 !", "Bonjour tout le monde, voici un long texte", "€ & ’"]
    o["texte"] = (0..<200).map { i -> [String: Any] in
        let t = phrases[i % 4], s = i % 5, r = Int.random(in: 1...20, using: &h), c = Int.random(in: 0..<30, using: &h), g = Dictionary(uniqueKeysWithValues: (1...24).filter { _ in Bool.random(using: &h) }.map { ($0, rangee(0.8)) })
        let x = Ecriture.poser(t, taille: Taille(rawValue: s)!, couleur: UInt8(i % 8), rangees: g, r: r, c: c, jeu: i % 7)
        return ["t": t, "s": s, "r": r, "c": c, "v": i % 8, "jeu": i % 7, "g": Dictionary(uniqueKeysWithValues: g.map { ("\($0)", n($1)) }), "x": Dictionary(uniqueKeysWithValues: x.rangees.map { ("\($0)", n($1)) }), "complet": x.complet]
    }
    // images : points au hasard, comme après réduction
    o["image"] = (0..<6).map { i -> [String: Any] in
        let l = 12, k = 4, st = StyleImage.allCases[i % 3]
        let p = (0..<l * 2 * k * 3).map { q in SIMD3<Float>(Float((q % 24) / 8) / 2, Float(q / 24) / 12, Float.random(in: 0...1, using: &h) > 0.8 ? 1 : 0) }
        var g = ReglagesImage(); g.style = st; g.couleur = 3
        let x = ImageTeletexte.poser(ImageReduite(largeur: l, hauteur: k, points: p), g, rangees: [6: rangee(0.8)], r: 5, c: 6)
        return ["l": l, "h": k, "style": i % 3, "points": p.flatMap { [$0.x, $0.y, $0.z] }, "x": Dictionary(uniqueKeysWithValues: x.map { ("\($0)", n($1)) })]
    }
    // émission : démo, sous-pages, modification en cours de route
    func emission(_ aligne: Bool, _ lignes: Int, _ horloge: Bool) -> [String] {
        let s = Service(); try! s.charger(URL(fileURLWithPath: CommandLine.arguments[1]))
        for k in 1...3 { var p = SousPage(numero: 0x250, code: k); p.rangees[3] = ligne(coder("Sous-page \(k)", jeu: 4)); s.ajouter(p) }
        let e = Emetteur(s, lignesParTrame: lignes); e.aligne = aligne; e.horloge = horloge; e.dureeSousPage = 60
        var t = 0; e.maintenant = { Date(timeIntervalSince1970: 1_798_400_000 + Double(t) / 50) }
        return (0..<400).map { k in
            t = k; if k == 200 { var p = s.page(0x100, 0)!; p.rangees[9] = ligne(coder("Modifié", jeu: 4)); e.remplacer(p) }
            return e.trameSuivante().map { $0.map { String(format: "%02x", $0) }.joined() }.joined()
        }
    }
    o["emission"] = [emission(true, 16, true), emission(false, 16, true), emission(true, 4, false)]
    let s = Service(); try! s.charger(URL(fileURLWithPath: CommandLine.arguments[1])); o["tti"] = s.exporterTTI()
    // dates et contenu automatique, dans chaque langue
    var dates: [String: [String]] = [:], autos: [String: [Any]] = [:]
    let quand = Date(timeIntervalSince1970: 1_798_401_600)
    for l in Lang.allCases {
        appLang = l; Emetteur.langue = l.locale
        dates[l.rawValue] = (0..<366).map { Emetteur.format("EEE dd MMM", quand.addingTimeInterval(Double($0) * 86400)) }
        let liens = [(numero: 0x110, nom: TypeAuto.actualites.nom), (numero: 0x120, nom: TypeAuto.meteo.nom)]
        let jours = [0, 2, 3, 45, 55, 61].enumerated().map { (date: "2026-12-\(28 + $0 % 3)", code: $1, mini: -2.5 + Double($0), maxi: 7.4 + Double($0)) }
        let em = (0..<40).map { Emission(chaine: "Chaîne \($0)", titre: "Le grand film du soir numéro \($0)", debut: quand.addingTimeInterval(-600), fin: quand.addingTimeInterval(3600)) }
        let d: [(TypeAuto, DonneesAuto)] = [(.actualites, .titres("Le Journal – à la une", (0..<30).map { "Titre numéro \($0) : l'été sera chaud, d'après les prévisions de la météo nationale" })), (.meteo, .meteo(Meteo(ville: "Paris", maintenant: (6.5, 63, 12.5), jours: jours))), (.programmes, .emissions(em))]
        autos[l.rawValue] = d.map { t, x in Auto.composer(t, x, numero: 0x110, liens: liens, maj: quand, maintenant: quand).map { p in ["code": p.code, "jeu": p.jeu, "rangees": Dictionary(uniqueKeysWithValues: p.rangees.map { ("\($0)", n($1)) }), "extras": Dictionary(uniqueKeysWithValues: p.extras.map { ("\($0)", n($1)) })] as [String: Any] } }
    }
    o["dates"] = dates; o["autos"] = autos
    print(String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self))
} }
