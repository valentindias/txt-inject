import AppKit
@main struct Essai {
    @MainActor static func main() async {
        var ok = true
        func c(_ n: String, _ v: Bool) { ok = ok && v; print(v ? "✓" : "✗", n) }
        let m = Modele(); m.lang = .fr
        m.creerPage(m.numeroLibre); let a = m.page
        c("nouvelle page créée", m.courante != nil && a == 0x102)
        m.curseur = (5, 2); m.ecrire([0x01]); m.ecrire(coder("Été à Paris, ça va", jeu: 4))
        let r = m.courante!.rangees[5]!
        c("frappe au curseur, avec parité", r[2] & 0x7F == 0x01 && r.count == 40 && r.allSatisfy { $0.nonzeroBitCount & 1 == 1 } && m.curseur.c == 21)
        m.curseur = (6, 38); m.ecrire(coder("ABCDEF", jeu: 4))
        c("fin de ligne respectée", m.courante!.rangees[6]!.count == 40 && m.curseur.c == 39)
        m.annuler(); c("annuler", m.courante!.rangees[6] == nil)
        m.curseur = (8, 5); m.basculerEffet(0x0D); m.taper([0x41])
        c("effet sur une case vide, puis frappe", m.courante!.rangees[8]!.contains { $0 & 0x7F == 0x0D } && m.courante!.rangees[8]!.contains { $0 & 0x7F == 0x41 })
        m.basculerEffet(0x0D); m.annuler(); m.annuler(); m.annuler()
        m.curseur = (7, 0); m.ecrire([0x17]); m.basculerPave(0); m.basculerPave(5)
        c("pavé mosaïque", m.octetCurseur == 0x61)
        m.liensTexte = ["100", "200", "", "888"]; m.validerLiens()
        c("liens Fastext relus", m.liensTexte == ["100", "200", "", "888"])
        do {                                                 // bouton REMPLIR
            let avant = m.courante!; func l24() -> [UInt8] { m.courante!.rangees[24]!.map { $0 & 0x7F } }
            m.remplirLiens()
            c("remplir : lien vide complété, les autres gardés", m.liensTexte[0] == "100" && m.liensTexte[1] == "200" && m.liensTexte[3] == "888" && m.liensTexte[2].count == 3 && !["100", "102", "200", "888"].contains(m.liensTexte[2]))
            c("remplir : quatre noms en couleur, ligne 24", l24().count == 40 && [0, 10, 20, 30].map { l24()[$0] } == [1, 2, 3, 6] && String(decoding: l24()[1..<8], as: UTF8.self) == "Accueil")
            m.annuler(); c("remplir : un seul ANNULER", m.courante!.rangees == avant.rangees && m.liensTexte == ["100", "200", "", "888"])
            m.liensTexte = ["", "", "", ""]; m.validerLiens(); m.remplirLiens()
            c("remplir : tout vide", m.liensTexte[0] == "100" && Set(m.liensTexte).count == 4 && !m.liensTexte.contains("102") && !m.liensTexte.contains("888") && !m.liensTexte.contains(""))
            m.annuler(); m.annuler(); m.liensTexte = ["100", "200", "", "888"]; m.validerLiens()
        }
        m.nouvelleSousPage(); m.curseur = (9, 0); m.ecrire(coder("DEUX", jeu: 4))
        c("deux sous-pages", m.sous(a).map(\.code) == [1, 2])
        do {                                                 // palette unique, avec le curseur
            let depart = m.page; m.creerPage(0x733); m.outil = .curseur
            func v(_ r: Int) -> [TTCell] { m.cellules()!.cells[r] }
            func t(_ r: Int) -> String { String(v(r).map { Character(UnicodeScalar($0.ch)) }).trimmingCharacters(in: .whitespaces) }
            m.placerCurseur((4, 5)); m.choisirCouleur(3); m.placerCurseur((4, 10)); for x in "JAUNE" { m.taper(coder(String(x), jeu: 4)) }
            c("couleur puis frappe : texte jaune, au bon endroit", (10..<15).allSatisfy { v(4)[$0].fg == 3 } && t(4) == "JAUNE" && v(4)[10].ch == 0x4A)
            m.choisirCouleur(1); m.taper(coder("R", jeu: 4)); c("changer de couleur en cours de frappe", v(4)[14].fg == 3 && v(4)[16].ch == 0x52 && v(4)[16].fg == 1)
            m.placerCurseur((4, 12)); c("la palette suit le texte cliqué", m.couleurPinceau == 3)
            m.choisirCouleur(2); c("choisir une couleur recolore le mot", v(4)[10].fg == 2 && v(4)[14].fg == 2 && v(4)[16].fg == 1)
            m.annuler(); c("annuler la couleur", v(4)[10].fg == 3)
            m.placerCurseur((6, 20)); m.choisirCouleur(7); m.taper(coder("FIN", jeu: 4)); m.placerCurseur((6, 2)); m.choisirCouleur(6); m.taper(coder("DEB", jeu: 4))
            c("la suite de la ligne garde sa couleur", v(6)[2].fg == 6 && v(6)[20].ch == 0x46 && v(6)[20].fg == 7)
            m.placerCurseur((8, 5)); m.choisirCouleur(5); m.basculerPave(0); m.basculerPave(5)
            c("pavé sans préparation : mosaïque en couleur", v(8)[5].mosaic && v(8)[5].fg == 5 && v(8)[5].ch == 0x61)
            m.basculerPave(0); m.basculerPave(5); c("pavé éteint", v(8)[5].ch == 0x20)
            m.placerCurseur((4, 12)); m.basculerEffet(0x08); c("effet sur le mot, sans perdre de lettre", v(4).contains { $0.ch == 0x4A && $0.flash } && t(4).contains("JAUNE"))
            m.basculerEffet(0x08); c("second clic : effet enlevé", !v(4).contains { $0.flash } && t(4).contains("JAUNE"))
            m.placerCurseur((10, 0)); m.choisirCouleur(4); m.taper(coder("A", jeu: 4)); c("en début de ligne", v(10)[1].ch == 0x41 && v(10)[1].fg == 4)
            m.placerCurseur((12, 39)); m.choisirCouleur(1); m.taper(coder("Z", jeu: 4)); c("en bout de ligne", v(12)[39].ch == 0x5A && v(12)[39].fg == 1)
            m.retirer(0x733); m.aller(depart, sous: 1); m.couleurPinceau = 7
        }
        // pinceau
        func l(_ r: Int) -> [UInt8] { m.courante!.rangees[r]!.map { $0 & 0x7F } }
        func fg(_ r: Int, _ c: Int) -> UInt8 { m.cellules()!.cells[r][c].fg }
        func bg(_ r: Int, _ c: Int) -> UInt8 { m.cellules()!.cells[r][c].bg }
        m.onglet = .editeur
        m.curseur = (14, 1); m.ecrire(coder("UN DEUX TROIS", jeu: 4))
        m.outil = .texte; m.couleurPinceau = 1; m.colorier(de: (14, 5), a: (14, 5))
        c("clic : seul le mot cliqué change", fg(14, 4) == 1 && fg(14, 7) == 1 && fg(14, 1) == 7 && fg(14, 9) == 7 && l(14)[4] == 0x44)
        m.couleurPinceau = 2; m.colorier(de: (14, 5), a: (14, 5)); c("recolorier le même mot", fg(14, 4) == 2 && fg(14, 9) == 7)
        m.colorier(de: (14, 0), a: (14, 39)); c("glisser : tous les mots", fg(14, 1) == 2 && fg(14, 9) == 2)
        m.curseur = (15, 0); m.ecrire(coder("BORD", jeu: 4)); m.colorier(de: (15, 0), a: (15, 0))
        c("mot collé au bord : décalé d'une case", l(15)[1] == 0x42 && fg(15, 1) == 2)
        m.annuler(); c("un seul ANNULER suffit", l(15)[0] == 0x42)
        m.outil = .fond; m.couleurPinceau = 4; m.colorier(de: (14, 5), a: (14, 5))
        c("fond de ligne, texte conservé", bg(14, 1) == 4 && bg(14, 39) == 4 && String(m.cellules()!.cells[14].map { Character(UnicodeScalar($0.ch)) }).contains("UN DEUX TROIS"))
        m.outil = .texte; m.couleurPinceau = 6; let k = (0..<40).first { l(14)[$0] == 0x44 }!; m.colorier(de: (14, k), a: (14, k))
        c("mot colorié sur un fond", fg(14, k) == 6 && bg(14, k) == 4 && fg(14, k - 2) == 2 && fg(14, k + 5) == 2)
        m.outil = .fond; m.couleurPinceau = 0; m.colorier(de: (14, 5), a: (14, 5)); c("retirer le fond", bg(14, 20) == 0 && fg(14, k) == 6)
        let avant = m.courante!.rangees; m.outil = .texte; m.colorier(de: (18, 3), a: (18, 9))
        c("recolorer du vide : rien ne change", m.courante!.rangees == avant)
        // peindre des cases
        func cell(_ r: Int, _ c: Int) -> TTCell { m.cellules()!.cells[r][c] }
        func plein(_ r: Int, _ c: Int, _ k: UInt8) -> Bool { let x = cell(r, c); return x.mosaic && x.ch == 0x7F && x.fg == k }
        func trait(_ k: UInt8, _ p: [(Int, Int)]) -> Bool { m.couleurPinceau = k; let v = m.commencerTrait(p[0]); p.dropFirst().forEach { m.suivreTrait($0) }; m.finirTrait(); return v }
        c("clic dans le vide : une case peinte", trait(1, [(18, 10)]) && plein(18, 10, 1) && cell(18, 9).ch == 0x20 && cell(18, 11).ch == 0x20)
        _ = trait(1, [(18, 11), (18, 15)]); c("glisser : trait continu", (10...15).allSatisfy { plein(18, $0, 1) })
        _ = trait(4, [(18, 16), (18, 20)]); c("couleur voisine collée, sans trou", (10...15).allSatisfy { plein(18, $0, 1) } && (16...20).allSatisfy { plein(18, $0, 4) })
        _ = trait(2, [(18, 9), (18, 5)]); c("peindre vers la gauche", (5...9).allSatisfy { plein(18, $0, 2) } && plein(18, 20, 4))
        m.annuler(); c("annuler tout le trait", cell(18, 5).ch == 0x20 && plein(18, 15, 1))
        _ = trait(0, [(18, 12), (18, 13)]); c("noir = gomme", cell(18, 12).ch == 0x20 && cell(18, 13).ch == 0x20 && plein(18, 11, 1) && plein(18, 14, 1))
        _ = trait(3, [(19, 5), (22, 11)]); c("trait en biais sur plusieurs lignes", (19...22).allSatisfy { r in (0..<40).contains { plein(r, $0, 3) } })
        c("clic sur une lettre : recolore, ne peint pas", !m.commencerTrait((14, k)))
        var abime = 0, exacts = 0, peints = 0
        for _ in 0..<250 {
            var o = [UInt8](repeating: 0x20, count: 40)
            for q in 0..<40 where Bool.random() { o[q] = [UInt8](arrayLiteral: 0x20, 0x20, 0x41, 0x42, 0x01, 0x12, 0x7F, 0x35, 0x1E, 0x1D).randomElement()! }
            let q = Int.random(in: 0..<36), w = Dictionary(uniqueKeysWithValues: (q...(q + 3)).map { ($0, UInt8.random(in: 0...7)) })
            func vu(_ l: [UInt8]) -> [TTCell] { var y = [[UInt8]](repeating: [UInt8](repeating: 0x20, count: 40), count: 25); y[10] = l; return layoutPage(TTPageData(rows: y, national: 4), headerPrefix: "")[10] }
            guard let n = Pinceau.peindre(o, rangee: 10, cases: w) else { continue }
            peints += 1; let a = vu(o), b = vu(n.ligne)
            for z in 0..<40 where Pinceau.lettre(a[z]) != Pinceau.lettre(b[z]) || Pinceau.lettre(a[z]) && a[z] != b[z] { abime += 1 }
            if n.exact { exacts += 1; for (z, k) in w where !Pinceau.lettre(a[z]) { if k == 0 ? b[z].ch != 0x20 : !(b[z].mosaic && b[z].fg == k) { abime += 1 } } }
        }
        c("250 peintures au hasard : aucune lettre abîmée (\(peints) peintes, \(exacts) exactes)", abime == 0 && peints > 50)
        let t0 = Date(); for _ in 0..<20 { _ = Pinceau.peindre([UInt8](repeating: 0x20, count: 40), rangee: 10, cases: [10: 1, 11: 2, 12: 3, 20: 4]) }
        print("  (\(Int(Date().timeIntervalSince(t0) * 50)) ms par ligne, sans optimisation)")
        // au hasard : jamais de résultat qui abîme la ligne (contrôle indépendant du texte visible)
        var g = SystemRandomNumberGenerator(), casse = 0, faits = 0
        for _ in 0..<3000 {
            let o = (0..<40).map { _ in [UInt8](arrayLiteral: 0x20, 0x20, 0x41, 0x42, 0x43, 0x01, 0x03, 0x12, 0x1D, 0x08, 0x0D).randomElement(using: &g)! }
            guard let p = (0..<40).filter({ o[$0] > 0x20 }).randomElement(using: &g), let n = Pinceau.texte(o, rangee: 10, colonne: p, couleur: 5) else { continue }
            faits += 1
            if n.ligne.count != 40 || n.ligne.filter({ $0 > 0x20 }) != o.filter({ $0 > 0x20 }) { casse += 1 }
        }
        c("3000 lignes au hasard : texte intact (\(faits) coloriées)", casse == 0 && faits > 500)
        m.outil = .curseur; m.onglet = .sortie
        let s = Service(); s.lireTTI(Data(m.service.exporterTTI().utf8))
        var pareil = s.pages.count == m.service.pages.count
        for (n, l) in m.service.pages { for (k, p) in l { let q = s.page(n, k)
            pareil = pareil && q?.rangees == p.rangees && q?.extras == p.extras && q?.jeu == p.jeu && q?.options == p.options } }
        c("fichier .tti enregistré puis relu à l'identique", pareil)
        let st = Modele.analyserSRT("1\r\n00:00:01,500 --> 00:00:03,000\r\n<i>Bonjour</i>\r\ntoi\r\n\r\n2\r\n00:01:00,000 --> 00:01:02,250\r\nFin\r\n")
        c("lecture .srt", st.count == 2 && st[0].debut == 1.5 && st[0].lignes == ["Bonjour", "toi"] && st[1].fin == 62.25)
        let long = Modele.rangeesSousTitre([String(repeating: "mot ", count: 40)], jeu: 4)
        c("sous-titre long coupé en 2 lignes", long.keys.sorted() == [20, 22] && long.values.allSatisfy { $0.count == 40 })
        m.demarrer(); m.aller(a); try? await Task.sleep(for: .seconds(1.5))
        c("page reçue pendant la diffusion", m.recepteur.recue && m.recepteur.rangees[5] == r)
        m.curseur = (12, 0); m.ecrire(coder("EN DIRECT", jeu: 4)); try? await Task.sleep(for: .seconds(0.6))
        c("modification visible en direct", m.recepteur.rangees[12] == m.courante!.rangees[12])
        m.basculer(0x100); m.aller(0x100); try? await Task.sleep(for: .seconds(0.6))
        c("page décochée non diffusée", !m.service.pages.isEmpty && !m.recepteur.recue)
        m.arreter(); m.demarrer(); try? await Task.sleep(for: .seconds(0.5))
        c("on peut relancer après un arrêt", m.enDiffusion && m.trames > 10); m.arreter()
        // création et copie
        m.aller(0x100); m.proposerPage(copie: false); let libre = m.numeroVoulu
        c("numéro libre proposé", m.numeroChoisi.numero != nil && Int(libre, radix: 16)! > 0x100)
        for v in ["100", "99", "900", "1A0", "", "abc"] { m.numeroVoulu = v; if m.numeroChoisi.numero != nil || m.numeroChoisi.refus.isEmpty { c("numéro \(v) refusé", false) } }
        let nAvant = m.service.pages.count; m.numeroVoulu = "100"; m.validerCreation(); c("numéros pris ou faux refusés", m.service.pages.count == nAvant && m.page == 0x100)
        m.numeroVoulu = "4567"; c("trois chiffres au plus", m.numeroVoulu == "456"); m.validerCreation()
        c("page 456 créée, entièrement vide", m.page == 0x456 && m.creation == nil && m.courante!.rangees.isEmpty && m.cellules()!.cells[1...24].allSatisfy { $0.allSatisfy { $0.ch == 0x20 && $0.bg == 0 } })
        m.aller(a); let orig = m.sous(a), lo = m.liensTexte
        m.proposerPage(copie: true); m.numeroVoulu = "523"; m.validerCreation(); let cop = m.sous(0x523)
        c("copie : sous-pages et contenu identiques", m.page == 0x523 && cop.count == orig.count && zip(cop, orig).allSatisfy { $0.rangees == $1.rangees && $0.code == $1.code && $0.jeu == $1.jeu })
        m.aller(0x523); c("copie dans un autre magazine : mêmes liens Fastext", m.liensTexte == lo && lo.contains("100"))
        m.curseur = (15, 0); m.ecrire(coder("COPIE", jeu: 4)); c("modifier la copie ne touche pas l'original", m.sous(a)[0].rangees == orig[0].rangees)
        var h = SousPage(numero: 0x610); h.entete = ligne(coder("CANAL 610 lun 28", jeu: 4), 32); m.service.ajouter(h); m.aller(0x610); m.dupliquerPage(vers: 0x611)
        c("en-tête capturé : numéro mis à jour", String(decoding: m.courante!.entete!.map { $0 & 0x7F }, as: UTF8.self).hasPrefix("CANAL 611 lun"))
        let fv = URL(fileURLWithPath: NSTemporaryDirectory() + "txi-vide.tti"); try! m.service.exporterTTI().write(to: fv, atomically: true, encoding: .utf8)
        let sv = Service(); try! sv.charger(fv); c("page vide enregistrée puis relue", sv.pages[0x456] != nil && sv.pages.count == m.service.pages.count)
        m.aller(0x456); m.demarrer(); try? await Task.sleep(for: .seconds(0.8)); c("page vide reçue pendant la diffusion", m.recepteur.recue && m.recepteur.rangees.isEmpty); m.arreter()
        // gomme
        do {
        m.creerPage(0x700); m.curseur = (4, 0); m.ecrire([0x01] + coder("ROUGE", jeu: 4) + [0x02] + coder("VERT", jeu: 4))
        let g0 = m.courante!.rangees, v0 = m.cellules()!.cells[4]
        func gomme(_ p: [(Int, Int)]) { m.outil = .gomme; _ = m.commencerTrait(p[0]); p.dropFirst().forEach { m.suivreTrait($0) }; m.finirTrait() }
        gomme([(4, 2)]); var g = m.cellules()!.cells[4]
        c("gomme : une seule lettre effacée", g[2].ch == 0x20 && (0..<40).allSatisfy { $0 == 2 || g[$0].ch == v0[$0].ch && g[$0].fg == v0[$0].fg })
        gomme([(4, 0), (4, 6)]); g = m.cellules()!.cells[4]
        c("gomme en glissant : le mot voisin garde sa couleur", (0...6).allSatisfy { g[$0].ch == 0x20 } && g[7...10].allSatisfy { $0.fg == 2 && $0.ch != 0x20 })
        m.annuler(); m.annuler(); c("annuler la gomme", m.courante!.rangees == g0)
        gomme([(4, 0), (4, 39)]); c("ligne vidée : supprimée", m.courante!.rangees[4] == nil)
        m.curseur = (6, 0); m.ecrire([0x03, 0x0D] + coder("GRAND", jeu: 4)); m.curseur = (7, 0); m.ecrire(coder("DESSOUS", jeu: 4))
        gomme([(7, 0), (7, 12)]); c("double hauteur effacée par sa moitié basse, la ligne du dessous réapparaît", m.courante!.rangees[6] == nil && m.cellules()!.cells[7][0].ch == 0x44)
        m.outil = .texte; m.couleurPinceau = 5; _ = m.commencerTrait((12, 5)); m.suivreTrait((12, 20)); m.finirTrait()
        gomme([(12, 10), (12, 12)]); g = m.cellules()!.cells[12]
        c("gomme dans un dessin", (5...20).allSatisfy { (i: Int) -> Bool in (10...12).contains(i) ? g[i].ch == 0x20 : (g[i].ch == 0x7F && g[i].fg == 5) })
        m.annuler(); let avantVide = m.peutAnnuler; gomme([(20, 3)]); c("gommer du vide ne change rien", m.peutAnnuler == avantVide && m.courante!.rangees[20] == nil)
        var rates = 0
        for _ in 0..<250 {
            var o = [UInt8](repeating: 0x20, count: 40)
            for q in 0..<40 where Bool.random() { o[q] = [UInt8](arrayLiteral: 0x20, 0x41, 0x42, 0x01, 0x12, 0x7F, 0x35, 0x1E, 0x1D).randomElement()! }
            func vu(_ l: [UInt8]) -> [TTCell] { var y = [[UInt8]](repeating: [UInt8](repeating: 0x20, count: 40), count: 25); y[10] = l; return layoutPage(TTPageData(rows: y, national: 4), headerPrefix: "")[10] }
            let q = Int.random(in: 0..<36), z = Set(q...(q + 3)), a = vu(o), b = vu(Pinceau.gommer(o, rangee: 10, colonnes: z) ?? [UInt8](repeating: 0x20, count: 40))
            for k in 0..<40 { if z.contains(k) ? Pinceau.lettre(b[k]) : Pinceau.lettre(a[k]) && (b[k].ch != a[k].ch || b[k].fg != a[k].fg) { rates += 1 } }
        }
        c("250 coups de gomme au hasard : les autres lettres restent (\(rates))", rates == 0); m.outil = .curseur
        }
        // image
        do {
            func dessiner(_ w: Int, _ h: Int, _ f: (CGContext) -> Void) -> URL {
                let x = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                f(x); let u = URL(fileURLWithPath: NSTemporaryDirectory() + "txi-\(UUID().uuidString).png")
                try! NSBitmapImageRep(cgImage: x.makeImage()!).representation(using: .png, properties: [:])!.write(to: u); return u
            }
            func couleurVue(_ x: TTCell) -> UInt8? { x.ch == 0x20 ? x.bg : x.ch == 0x7F ? x.fg : x.fg == x.bg ? x.fg : nil }
            let u = dessiner(400, 400) { x in
                x.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); x.fill(CGRect(x: 0, y: 0, width: 200, height: 400))
                x.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); x.fill(CGRect(x: 200, y: 0, width: 200, height: 400))
            }
            m.creerPage(0x710); m.reglagesImage.grandeur = .page; m.poserImage(u)
            var e = m.cellules()!.cells
            let l0 = (0..<40).first { couleurVue(e[10][$0]) == 1 } ?? 0
            let rouge = (l0..<l0 + 13).allSatisfy { couleurVue(e[10][$0]) == 1 }, bleu = (l0 + 15..<l0 + 27).allSatisfy { couleurVue(e[10][$0]) == 4 }
            c("image rouge et bleue : bonnes couleurs, sans trou", l0 > 0 && rouge && bleu)
            m.annuler(); c("ANNULER enlève l'image", m.courante!.rangees.isEmpty)
            m.outil = .curseur; m.curseur = (12, 0); m.ecrire([0x03] + coder("AVANT", jeu: 4)); m.curseur = (12, 34); m.ecrire(coder("APRES", jeu: 4))
            m.reglagesImage.grandeur = .petite; m.poserImage(u); e = m.cellules()!.cells
            let gauche = String(e[12][1...5].map { Character(UnicodeScalar($0.ch)) }), droite = String(e[12][34...38].map { Character(UnicodeScalar($0.ch)) })
            c("texte autour de l'image gardé, avec sa couleur", gauche == "AVANT" && droite == "APRES" && e[12][34...38].allSatisfy { $0.fg == 3 && $0.bg == 0 && !$0.mosaic })
            m.deplacerImage(centre: (3, 5)); e = m.cellules()!.cells
            c("déplacer l'image", couleurVue(e[3][3]) == 1 && String(e[12][1...5].map { Character(UnicodeScalar($0.ch)) }) == "AVANT" && e[12][18].ch == 0x20)
            m.terminerImage(); c("terminer : l'image reste", m.outil == .curseur && m.pose == nil && !m.courante!.rangees.isEmpty)
            m.creerPage(0x711); m.curseur = (12, 0); m.ecrire([0x17, 0x7F, 0x7F, 0x7F]); m.couleurPinceau = 3
            m.reglagesImage.style = .uneCouleur; m.reglagesImage.grandeur = .grande; m.reglagesImage.luminosite = 1; m.poserImage(u); let vus = m.cellules()!.cells
            c("une seule couleur, même sur un ancien dessin", (4...20).allSatisfy { r in vus[r][10...28].allSatisfy { $0.ch == 0x20 || $0.fg == 3 } && vus[r][10...28].contains { $0.ch != 0x20 } })
            m.reglagesImage = ReglagesImage(); m.outil = .curseur
            var hors = 0
            for _ in 0..<12 {
                let v = dessiner(.random(in: 1...900), .random(in: 1...900)) { x in for _ in 0..<20 { x.setFillColor(CGColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 1)); x.fillEllipse(in: CGRect(x: .random(in: -100...800), y: .random(in: -100...800), width: 200, height: 200)) } }
                let i = ImageTeletexte.lire(v)!; var g = ReglagesImage(); g.style = StyleImage.allCases.randomElement()!; g.grandeur = GrandeurImage.allCases.randomElement()!; g.inverser = .random()
                let o = ImageTeletexte.poser(ImageTeletexte.reduire(i, g)!, g, rangees: [:], r: .random(in: -5...30), c: .random(in: -5...50))
                if o.isEmpty || o.contains(where: { !(1...23).contains($0.key) || $0.value.count != 40 || $0.value.contains { $0 > 0x7F } }) { hors += 1 }
            }
            c("images de toutes proportions : jamais hors de la page", hors == 0)
            let faux = URL(fileURLWithPath: NSTemporaryDirectory() + "txi-faux.png"); try! Data("rien".utf8).write(to: faux)
            let av = m.courante!.rangees; m.poserImage(faux); c("fichier illisible refusé", m.courante!.rangees == av && m.pose == nil)
            m.outil = .curseur
        }
        // texte en plusieurs tailles
        m.creerPage(m.numeroLibre); m.outil = .ecrit; m.couleurPinceau = 6; let vierge = m.courante!.rangees
        func occupe() -> [Int] { let e = m.cellules()!.cells; return (2...23).filter { e[$0].contains { $0.ch != 0x20 } } }
        m.poserTexte((5, 4)); c("texte vide : rien n'est posé", m.pose == nil && m.courante!.rangees == vierge)
        m.texte = "TITRE"; m.taille = .normale; m.poserTexte((5, 4))
        let e1 = m.cellules()!.cells[5]
        c("taille normale, à la case cliquée, en couleur", e1[4].ch == 0x54 && e1[4].fg == 6 && e1[8].ch == 0x45 && occupe() == [5])
        m.taille = .haute; c("double hauteur", m.courante!.rangees[5]!.contains { $0 & 0x7F == 0x0D } && m.cellules()!.cells[5][4].ch == 0x54)
        m.taille = .grande; c("grand : 2 lignes, lettres de 2 cases", occupe() == [5, 6] && m.cellules()!.cells[5][4].mosaic)
        m.taille = .tresGrande; c("très grand : 3 lignes", occupe() == [5, 6, 7])
        m.taille = .geante; c("géant : 5 lignes", occupe() == [5, 6, 7, 8, 9])
        m.poserTexte((12, 0)); c("déplacer : l'ancien emplacement se vide", occupe() == [12, 13, 14, 15, 16])
        m.annuler(); c("un seul ANNULER enlève le texte", m.courante!.rangees == vierge && m.pose == nil)
        m.texte = "un deux trois quatre cinq six sept"; m.taille = .tresGrande; m.poserTexte((3, 1)); c("retour à la ligne entre les mots", occupe().count > 8)
        m.poserTexte((21, 1)); c("manque de place signalé", m.infoEditeur.hasPrefix("Tout ne tient pas")); m.annuler()
        m.outil = .curseur; m.curseur = (10, 20); m.ecrire([0x02] + coder("FIN", jeu: 4)); let suite = m.cellules()!.cells[10][21...23]
        m.outil = .ecrit; m.texte = "AB"; m.taille = .grande; m.poserTexte((10, 5)); c("le texte voisin garde sa couleur", m.cellules()!.cells[10][21...23] == suite)
        m.taille = .haute; m.poserTexte((10, 14)); c("le texte voisin reste lisible", String(m.cellules()!.cells[10][21...23].map { Character(UnicodeScalar($0.ch)) }) == "FIN"); m.terminerTexte()
        var hors = 0
        for t in Taille.allCases { for _ in 0..<60 {
            let x = Ecriture.poser("Été à Paris 2026 !", taille: t, couleur: 3, rangees: [:], r: .random(in: 1...23), c: .random(in: 0...39), jeu: 4)
            if x.rangees.contains(where: { !(1...23).contains($0.key) || $0.value.count != 40 || $0.value.contains { $0 > 0x7F } }) { hors += 1 }
        } }
        c("300 poses au hasard : jamais hors de la page", hors == 0); m.outil = .curseur
        c("sous-titres : accents français gardés, interface en anglais", jeuPour("déjà là", defaut: 0) == 4 && jeuPour("hello", defaut: 0) == 0)
        // langues
        var journaux = Set<String>(), onglets = Set<String>()
        for l in Lang.allCases { m.lang = l; journaux.insert(m.journal[0].texte); onglets.insert(Onglet.allCases.map(\.titre).joined()) }
        c("journal déjà écrit retraduit dans les 6 langues", journaux.count == 6 && !journaux.contains(""))
        c("onglets dans les 6 langues", onglets.count == 6)
        let nPages = m.service.pages.count, jeuA = m.sous(a)[0].jeu
        m.lang = .es; m.creerPage(m.numeroLibre); m.ecrire(coder("ñ¿áé", jeu: m.courante!.jeu))
        c("page créée en espagnol : ñ ¿ á", m.courante!.jeu == 5 && m.titre(m.page) .contains("ñ¿áé") && m.service.pages.count == nPages + 1)
        m.lang = .de; m.creerPage(m.numeroLibre); m.ecrire(coder("äöüß", jeu: m.courante!.jeu))
        c("page créée en allemand : ä ö ü ß", m.titre(m.page).contains("äöüß"))
        m.lang = .it; m.creerPage(m.numeroLibre); m.ecrire(coder("àèéìòù", jeu: m.courante!.jeu))
        c("page créée en italien : à è é ì ò ù", m.courante!.jeu == 3 && m.titre(m.page).contains("àèéìòù")); m.lang = .de
        c("les pages existantes gardent leurs accents", m.sous(a)[0].jeu == jeuA)
        c("jours et mois de la diffusion dans la langue", Emetteur.format("EEEE", Date(timeIntervalSince1970: 0)) == "Donnerstag")
        let jours = Lang.allCases.flatMap { l -> [String] in m.lang = l; return (0..<7).map { Emetteur.format("EEE dd", Date(timeIntervalSince1970: Double($0) * 86400)) } }
        c("date de l'en-tête : 6 caractères au plus dans les 6 langues", jours.allSatisfy { $0.count <= 6 }); m.lang = .de
        c("langue mémorisée", UserDefaults.standard.string(forKey: "lang") == "de"); m.lang = .fr
        exit(ok ? 0 : 1)
    }
}
