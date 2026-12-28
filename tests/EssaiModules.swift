// Sorties, image, contenu automatique et session, sans matériel ni Internet.
import AppKit
@_silgen_name("essai_ndi") func essai_ndi(_ nom: UnsafePointer<CChar>, _ images: Int32) -> Int32

@main struct EssaiModules {
    @MainActor static func attendre(_ s: Double, _ f: () -> Bool) async -> Bool { let fin = Date().addingTimeInterval(s); while Date() < fin { if f() { return true }; try? await Task.sleep(for: .seconds(0.05)) }; return f() }
    @MainActor static func main() async {
        var ok = true
        func c(_ n: String, _ v: Bool) { ok = ok && v; print(v ? "✓" : "✗", n) }
        let dossier = CommandLine.arguments[1], ici = CommandLine.arguments[2]
        let adresse = UserDefaults.standard.string(forKey: "adressePi"), modele = UserDefaults.standard.string(forKey: "modelePi")
        let m = Modele(); m.lang = .fr
        try! m.service.charger(URL(fileURLWithPath: ici + "/exemples/demo.tti")); m.aller(0x100)

        // Raspberry Pi
        c("adresses du Pi", ["pi@192.168.1.5", "pi@rasp.local"].allSatisfy(LiaisonPi.valide) && ["", "pi", "-oProxyCommand=x@y", "pi@-x", "pi@h;ls", "pi@a b", "a@$(x)"].allSatisfy { !LiaisonPi.valide($0) })
        LiaisonPi.ssh = ici + "/tests/faux-ssh.sh"
        let recus = dossier + "/recus.t42"; setenv("TXI_PAQUETS", recus, 1)
        m.sortie = .raspberry; m.adressePi = ""; c("Pi sans adresse : pas de diffusion", !m.sortiePrete)
        m.adressePi = "pi@bon"; m.lignesParTrame = 4; m.demarrer()
        c("Pi : connexion puis émission", m.enLiaison)
        _ = await attendre(3) { !m.enLiaison }
        try? await Task.sleep(for: .seconds(2)); m.arreter(); try? await Task.sleep(for: .seconds(0.4))
        let d = [UInt8]((try? Data(contentsOf: URL(fileURLWithPath: recus))) ?? Data()), n = d.count / 672
        c("Pi : 16 paquets par trame, au bon rythme (\(n) trames en 2 s)", d.count % 42 == 0 && (105...160).contains(n))
        let relu = Service(); try? relu.charger(URL(fileURLWithPath: recus))
        c("Pi : pages reçues identiques", Set(relu.pages.keys) == Set(m.numeros) && relu.pages[0x100]?[0]?.rangees[1] == m.sous(0x100)[0].rangees[1])
        for (h, mot) in [("absent", "installer.sh"), ("motdepasse", "sudo"), ("refus", "ssh-copy-id"), ("coupe", "interrompue")] {
            m.adressePi = "pi@" + h; m.demarrer(); let r = await attendre(5) { !m.enDiffusion }
            c("Pi « \(h) » : arrêt et explication", r && m.messageSortie.contains(mot))
        }
        m.adressePi = "pi@bon"; m.essayerPi(); _ = await attendre(3) { m.essaiPi.contains("prêt") }; c("bouton ESSAYER", m.essaiPi == "Raspberry Pi : prêt.")
        let noms: [(String, ModelePi?)] = [("Raspberry Pi Model B Plus Rev 1.2", .un), ("Raspberry Pi 2 Model B Rev 1.1", .deux), ("Raspberry Pi 3 Model A Plus Rev 1.0", .trois), ("Raspberry Pi 4 Model B Rev 1.4", .quatre), ("Raspberry Pi Zero W Rev 1.1", .zero), ("Raspberry Pi Zero 2 W Rev 1.0", .zero2), ("Raspberry Pi 5 Model B Rev 1.0", nil), ("Raspberry Pi 400 Rev 1.0", nil)]
        c("modèles de Pi reconnus", noms.allSatisfy { ModelePi.reconnaitre($0.0) == $0.1 })
        func installeur(_ n: String) -> Bool { let q = Process(); q.executableURL = URL(fileURLWithPath: "/bin/bash"); q.arguments = [ici + "/pi/installer.sh", "--modele", n]; try! q.run(); q.waitUntilExit(); return q.terminationStatus == 0 }
        c("installeur : mêmes modèles acceptés", noms.allSatisfy { installeur($0.0) == ($0.1 != nil) })
        m.modelePi = .quatre; m.adressePi = "pi@trois"; m.essayerPi(); _ = await attendre(3) { m.essaiPi.contains("prêt") }
        c("modèle corrigé d'après la réponse du Pi", m.modelePi == .trois && m.essaiPi == "Raspberry Pi 3 Model B Plus Rev 1.3 : prêt.")
        m.adressePi = "pi@cinq"; m.essayerPi(); _ = await attendre(3) { m.essaiPi.contains("compatible") }; c("Pi 5 refusé avec explication", m.essaiPi.contains("Raspberry Pi 5") && m.modelePi == .trois)
        // la vraie commande de vérification, avec un faux fichier de modèle
        func distant(_ n: String) -> (Int32, String) {
            let f = dossier + "/modele"; try! Data((n + "\0").utf8).write(to: URL(fileURLWithPath: f))
            let q = Process(), o = Pipe(); q.executableURL = URL(fileURLWithPath: "/bin/sh"); q.arguments = ["-c", LiaisonPi.verification.replacingOccurrences(of: "/proc/device-tree/model", with: f)]
            q.environment = ["HOME": dossier, "PATH": "/usr/bin:/bin"]; q.standardOutput = o; try! q.run(); q.waitUntilExit(); return (q.terminationStatus, String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        }
        c("commande envoyée au Pi", distant("Raspberry Pi 5 Model B") == (5, "TXT-INJECT-MODELE:Raspberry Pi 5 Model B\n") && distant("Raspberry Pi 3 Model B").0 == 3)
        UserDefaults.standard.set(adresse, forKey: "adressePi"); UserDefaults.standard.set(modele, forKey: "modelePi")

        // Blackmagic : l'image et les lignes fabriquées pour le boîtier
        m.sortie = .blackmagic; m.demarrer()
        c("Blackmagic non branché : refusé avec explication", m.boitiers?.isEmpty != true || (!m.enDiffusion && !m.sortiePrete)); m.arreter()
        let im = ImageCourante(), a = Antenne(im)
        let rouge = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        rouge.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [1, 0, 0, 1])!); rouge.fill(CGRect(x: 0, y: 0, width: 640, height: 360)); im.fixer(rouge.makeImage())
        let e = Emetteur(m.service); e.aligne = true; let t1 = e.trameSuivante(), t2 = e.trameSuivante(); a.ajouter(t1); a.ajouter(t2)
        var img = [UInt8](repeating: 0, count: 1440 * 576), vbi = [UInt8](repeating: 0, count: 32 * 1440)
        a.remplir(&img, 1440, &vbi, 16)
        func px(_ x: Int, _ y: Int) -> [UInt8] { let k = y * 1440 + x * 2; return Array(img[k..<k + 4]) }
        func pres(_ a: [UInt8], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs(Int($0) - $1) <= 2 } }
        c("SDI : rouge en BT.601, bandes noires en 16:9", pres(px(360, 288), [90, 81, 240, 81]) && pres(px(360, 10), [128, 16, 128, 16]) && pres(px(360, 565), [128, 16, 128, 16]))
        func luma(_ l: Int) -> [UInt8] { (0..<720).map { vbi[l * 1440 + $0 * 2 + 1] } }
        c("SDI : lignes des deux trames dans l'ordre", (0..<16).allSatisfy { luma($0) == Signal.sd.rendre(t1[$0]) && luma(16 + $0) == Signal.sd.rendre(t2[$0]) } && a.consommees == 2)
        let t0 = Date(); for _ in 0..<50 { a.ajouter(t1); a.ajouter(t2); a.remplir(&img, 1440, &vbi, 16) }
        let ms = Date().timeIntervalSince(t0) * 20; print("  (\(String(format: "%.1f", ms)) ms par image sur 40 disponibles)"); c("SDI : assez rapide", ms < 25)
        a.remplir(&img, 1440, &vbi, 16); c("SDI : sans paquets, lignes noires", luma(3).allSatisfy { $0 == 16 })

        // NDI
        if SourceNDI.presente {
            let nom = "TXI-ESSAI-\(getpid())"
            Thread.detachNewThread { _ = essai_ndi(nom, 300) }
            m.source = .ndi; var trouve: String?
            _ = await attendre(8) { m.chercherNDI(); trouve = m.sourcesNDI.first { $0.contains(nom) }; return trouve != nil }
            c("NDI : source trouvée", trouve != nil)
            if let trouve { m.nomNDI = trouve; let r = await attendre(5) { m.mire.lire()?.0.width == 640 }; c("NDI : image reçue en 16:9", r && abs((m.mire.lire()?.1 ?? 0) - 16.0 / 9) < 0.01) }
            m.source = .barres; c("NDI fermé, retour à la mire", m.mire.lire()?.0.width == 768)
        } else { print("- NDI absent : essai sauté") }

        // Fichier vidéo : rouge puis bleu, lu en boucle pendant la diffusion
        let film = dossier + "/film.mp4", ff = "/opt/homebrew/bin/ffmpeg"
        if FileManager.default.fileExists(atPath: ff) {
            let q = Process(); q.executableURL = URL(fileURLWithPath: ff)
            q.arguments = ["-v", "error", "-f", "lavfi", "-i", "color=red:s=320x240:r=25:d=1", "-f", "lavfi", "-i", "color=blue:s=320x240:r=25:d=1", "-filter_complex", "concat=n=2", "-pix_fmt", "yuv420p", film]
            try! q.run(); q.waitUntilExit()
            func teinte() -> Int { guard let (i, _) = m.mire.lire() else { return -1 }; let x = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                x.draw(i, in: CGRect(x: 0, y: 0, width: 1, height: 1)); let o = x.data!.assumingMemoryBound(to: UInt8.self); return o[0] > 150 && o[2] < 80 ? 0 : o[2] > 150 && o[0] < 80 ? 2 : -1 }
            m.sortie = .simulation; m.ouvrirVideo(URL(fileURLWithPath: film)); m.demarrer()
            let r1 = await attendre(4) { teinte() == 0 }, b = await attendre(4) { teinte() == 2 }, r2 = await attendre(4) { teinte() == 0 }
            c("vidéo : images lues, puis reprise en boucle", r1 && b && r2); m.arreter(); m.source = .barres
        } else { print("- ffmpeg absent : essai vidéo sauté") }

        // Contenu automatique
        let rss = Data("<?xml version=\"1.0\"?><rss><channel><title>Le Flux</title><image><title>non</title></image><item><title><![CDATA[L’été à Paris… « ça » <b>chauffe</b>]]></title></item>\((1...30).map { "<item><title>Titre numéro \($0) avec un texte assez long pour passer à la ligne suivante</title></item>" }.joined())</channel></rss>".utf8)
        let (nomFlux, titres) = Auto.rss(rss)
        c("RSS lu, texte nettoyé", nomFlux == "Le Flux" && titres.count == 31 && titres[0] == "L'été à Paris... \" ça \" chauffe")
        c("Atom lu", Auto.rss(Data("<feed><title>F</title><entry><title>Un</title></entry></feed>".utf8)).titres == ["Un"])
        m.auto[0].actif = true; m.poserDonnees(.actualites, .titres(nomFlux, titres))
        let p = m.sous(0x110)
        c("actualités : page 110, sous-pages, 40 colonnes", p.count > 1 && p.count <= 4 && p.allSatisfy { $0.rangees.values.allSatisfy { $0.count == 40 } && $0.rangees.keys.allSatisfy { (1...24).contains($0) } })
        m.aller(0x110); let v = m.cellules()!.cells
        c("actualités : accents et mise en page", String(v[4].map { ttCharacter($0.ch, national: p[0].jeu) }).contains("L'été à Paris... \" ça \" chauffe") && v[1].contains { $0.bg == 4 })
        let meteo = Data(#"{"current":{"temperature_2m":9.3,"weather_code":61,"wind_speed_10m":11.3},"daily":{"time":["2026-12-28","2026-12-29"],"weather_code":[61,3],"temperature_2m_max":[11.1,9.4],"temperature_2m_min":[-8.5,6.9]}}"#.utf8)
        m.auto[1].actif = true; m.auto[1].source = "Paris"; m.poserDonnees(.meteo, .meteo(try! Auto.lireMeteo(meteo, "Paris")))
        m.aller(0x120); let w = m.cellules()!.cells.map { String($0.map { ttCharacter($0.ch, national: m.courante!.jeu) }) }
        c("météo : prévisions lues", w[4].contains("Paris") && w[6].contains("9 C, pluie") && w.contains { $0.contains("lun 28") && $0.contains("Pluie") && $0.contains("11 C") })
        m.auto[0].actif = true; m.actualiserAuto(); c("liens Fastext entre les modules", m.sous(0x120)[0].extras[27 * 16].map { Service.liens($0, mag: 1).prefix(2) == [0x110, 0x120] } ?? false)
        let f = DateFormatter(); f.dateFormat = "yyyyMMddHHmmss Z"; let h = Date()
        let tv = "<tv><channel id=\"b\"><display-name>Chaîne B</display-name></channel><channel id=\"a\"><display-name>A</display-name></channel><programme start=\"\(f.string(from: h - 600))\" stop=\"\(f.string(from: h + 600))\" channel=\"a\"><title>En direct A</title></programme><programme start=\"\(f.string(from: h - 60))\" stop=\"\(f.string(from: h + 60))\" channel=\"b\"><title>En direct B</title></programme><programme start=\"20010101000000 +0000\" channel=\"a\"><title>Vieux</title></programme></tv>"
        let em = Auto.xmltv(Data(tv.utf8), autour: h); c("XMLTV : ordre des chaînes, vieux programmes écartés", em.map(\.titre) == ["En direct B", "En direct A"] && em[0].chaine == "Chaîne B")
        m.auto[2].actif = true; m.poserDonnees(.programmes, .emissions(em)); c("programmes : « en ce moment »", m.sous(0x130).first?.rangees[6] != nil)
        m.auto[3].numero = "100"; m.auto[3].actif = true; let avant = m.sous(0x100)[0].rangees; m.poserDonnees(.sport, .titres("S", ["x"]))
        c("page déjà prise : jamais écrasée", m.sous(0x100)[0].rangees == avant && m.etatAuto[.sport]?.erreur == true)
        m.auto[0].numero = "115"; m.poserDonnees(.actualites, .titres(nomFlux, titres)); c("changer de numéro déplace la page", m.sous(0x110).isEmpty && !m.sous(0x115).isEmpty)
        m.auto[0].actif = false; m.actualiserAuto(); c("décocher enlève la page", m.sous(0x115).isEmpty)
        var refus = ""; do { _ = try await Auto.telecharger(URL(string: "file:///etc/hosts")!) } catch { refus = "\(error)" }; c("adresse non https refusée", refus.contains("https"))
        for t in TypeAuto.allCases { m.auto[t.rawValue].actif = false }; m.actualiserAuto()

        // Session
        let u = URL(fileURLWithPath: dossier + "/session/session.json")
        let s1 = Modele(session: u); s1.lang = .fr; s1.creerPage(0x345); s1.curseur = (5, 0); s1.ecrire(coder("GARDÉ", jeu: 4)); s1.nomService = "ESSAI"; s1.source = .grille; s1.basculer(0x345); s1.enregistrerSession()
        let s2 = Modele(session: u)
        c("session reprise : pages et réglages", s2.sous(0x345).first?.rangees[5] == s1.sous(0x345)[0].rangees[5] && s2.nomService == "ESSAI" && s2.source == .grille && s2.exclues == [0x345] && s2.numeros == s1.numeros)
        s2.viderPages(); s2.enregistrerSession(); c("tout retirer", Modele(session: u).numeros.isEmpty)
        try! Data("abîmé".utf8).write(to: u); let s3 = Modele(session: u)
        c("session abîmée : mise de côté, l'app démarre", s3.journal.contains { $0.erreur } && (try! FileManager.default.contentsOfDirectory(atPath: dossier + "/session")).contains { $0.contains("illisible") })
        exit(ok ? 0 : 1)
    }
}
