// État de l'application : pages, diffusion simulée, « téléviseur » de contrôle, éditeur, sous-titres.
import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

enum Onglet: Int, CaseIterable, Identifiable {
    case sortie = 1, editeur, teletexte, journal, parametres
    var id: Int { rawValue }
    var titre: String { [tr("Sortie / Image", "Output / Picture", "Saída / Imagem", "Salida / Imagen", "Ausgabe / Bild", "Uscita / Immagine"), tr("Éditeur", "Editor", "Editor", "Editor", "Editor", "Editor"), tr("Télétexte", "Teletext", "Teletexto", "Teletexto", "Videotext", "Teletext"), tr("Journal", "Log", "Registo", "Registro", "Protokoll", "Registro"), tr("Paramètres", "Settings", "Definições", "Ajustes", "Einstellungen", "Impostazioni")][rawValue - 1] }
    var couleur: Color { [TT.cyan, TT.green, TT.yellow, TT.magenta, TT.red][rawValue - 1] }
}

enum Sortie: String, CaseIterable, Identifiable, Codable {
    case simulation, raspberry, blackmagic
    var id: String { rawValue }
    var nom: String {
        switch self { case .simulation: tr("Simulation", "Simulation", "Simulação", "Simulación", "Simulation", "Simulazione"); case .raspberry: "Raspberry Pi"; case .blackmagic: "UltraStudio Monitor 3G" }
    }
    var detail: String {
        switch self {
        case .simulation: tr("Aucun matériel · tout reste sur ce Mac", "No hardware · everything stays on this Mac", "Sem equipamento · tudo fica neste Mac", "Sin equipo · todo se queda en este Mac", "Keine Hardware · alles bleibt auf diesem Mac", "Nessun hardware · tutto resta su questo Mac")
        case .raspberry: tr("Composite PAL · Pi 1 à 4 et Zero · réseau (SSH)", "Composite PAL · Pi 1 to 4 and Zero · network (SSH)", "PAL composto · Pi 1 a 4 e Zero · rede (SSH)", "PAL compuesto · Pi 1 a 4 y Zero · red (SSH)", "Composite PAL · Pi 1 bis 4 und Zero · Netzwerk (SSH)", "Composito PAL · Pi da 1 a 4 e Zero · rete (SSH)")
        case .blackmagic: "SDI PAL 625i · Thunderbolt 3"
        }
    }
}

enum SourceImage: String, CaseIterable, Codable {
    case barres, grille, noir, video, ndi
    var nom: String { switch self { case .barres: tr("Mire à barres", "Colour bars", "Barras de cor", "Barras de color", "Farbbalken", "Barre di colore"); case .grille: tr("Grille", "Grid", "Grelha", "Rejilla", "Gitter", "Griglia"); case .noir: tr("Noir", "Black", "Preto", "Negro", "Schwarz", "Nero"); case .video: tr("Fichier vidéo", "Video file", "Ficheiro de vídeo", "Archivo de vídeo", "Videodatei", "File video"); case .ndi: tr("Source NDI", "NDI source", "Fonte NDI", "Fuente NDI", "NDI-Quelle", "Sorgente NDI") } }
}

/// Reçoit les paquets comme un téléviseur : attend le passage de la page demandée.
final class Recepteur {
    var demande = 0x100 { didSet { if demande != oldValue { recue = false; capture = false; rangees = [:] } } }
    private(set) var recue = false, code = 0, jeu = 4
    private(set) var rangees: [Int: [UInt8]] = [:]
    private(set) var entete = ligne([], 32)
    private var capture = false
    func vider() { recue = false; capture = false; rangees = [:]; entete = ligne([], 32) }
    func lire(_ q: [UInt8]) {
        guard let a = unham(q[0]), let b = unham(q[1]) else { return }
        let mag = a & 7 == 0 ? 8 : a & 7, r = a >> 3 | b << 1
        if r == 0 {
            let h = q[2..<10].compactMap(unham)
            guard h.count == 8 else { return }
            let n = mag << 8 | h[1] << 4 | h[0]
            if n & 0xFF != 0xFF, !recue || n == demande { entete = Array(q[10..<42]) }   // l'en-tête défile pendant la recherche
            if n == demande {
                if h[3] & 8 != 0 { rangees = [:] }
                capture = true; recue = true
                code = h[2] | (h[3] & 7) << 4 | h[4] << 8 | (h[5] & 3) << 12
                jeu = (h[7] >> 1 & 1) << 2 | (h[7] >> 2 & 1) << 1 | h[7] >> 3
            } else if mag == demande >> 8 { capture = false }
        } else if capture, mag == demande >> 8, (1...24).contains(r) { rangees[r] = Array(q[2..<42]) }
    }
}

enum Outil: Hashable { case curseur, texte, fond, ecrit, gomme, image }

struct SousTitre { let debut: Double, fin: Double, lignes: [String] }
/// Rédigée dans toutes les langues : changer de langue retraduit aussi le journal déjà affiché.
struct LigneJournal: Identifiable {
    let id = UUID(), date = Date()
    let textes: [Lang: String], erreur: Bool
    var texte: String { textes[appLang] ?? "" }
}

@MainActor
final class Modele: ObservableObject {
    @Published var onglet: Onglet = .sortie
    @Published var lang: Lang = appLang { didSet {
        appLang = lang; UserDefaults.standard.set(lang.rawValue, forKey: "lang")
        Emetteur.langue = lang.locale; infoEditeur = ""; version += 1
    } }
    @Published var sortie: Sortie = .simulation { didSet { messageSortie = ""; aEnregistrer = true } }
    @Published var messageSortie = ""                        // dernier problème, affiché à côté de DIFFUSER
    @Published var boitiers: [(nom: String, rang: Int32)]? = []
    @Published var enLiaison = false                         // Pi : connexion en cours
    @Published var essaiPi = ""
    private var liaison: LiaisonPi?, essaiLiaison: LiaisonPi?, antenne: Antenne?
    // Image envoyée avec le télétexte
    let mire = ImageCourante()
    @Published var sourcesNDI: [String] = []
    @Published var nomNDI = "" { didSet { if nomNDI != oldValue { aEnregistrer = true; majImage() } } }
    @Published var ndiRecu = false
    private var ndi: SourceNDI?
    private var sortieVideo: AVPlayerItemVideoOutput?
    // Contenu automatique
    @Published var auto = TypeAuto.defauts { didSet { aEnregistrer = true } }
    @Published var etatAuto: [TypeAuto: (texte: String, erreur: Bool)] = [:]
    private var donneesAuto: [TypeAuto: (donnees: DonneesAuto, date: Date)] = [:], essaiAuto: [TypeAuto: Date] = [:], enCours: Set<TypeAuto> = [], pagesAuto: [TypeAuto: Int] = [:]
    // Session reprise au lancement suivant
    private let fichierSession: URL?
    var aEnregistrer = false
    @Published var modelePi = ModelePi(rawValue: UserDefaults.standard.string(forKey: "modelePi") ?? "") ?? .quatre { didSet { UserDefaults.standard.set(modelePi.rawValue, forKey: "modelePi") } }
    @Published var adressePi = UserDefaults.standard.string(forKey: "adressePi") ?? "" { didSet { UserDefaults.standard.set(adressePi, forKey: "adressePi") } }
    @Published var lignesParTrame = 16 { didSet { aEnregistrer = true } }
    @Published var dureeSousPage = 8 { didSet { emetteur?.dureeSousPage = dureeSousPage * 50; aEnregistrer = true } }
    @Published var nomService = "TXT-INJECT" { didSet { emetteur?.nom = nomService; aEnregistrer = true } }
    @Published var horloge = true { didSet { emetteur?.horloge = horloge; aEnregistrer = true } }

    @Published var source: SourceImage = .barres { didSet { if source != oldValue { aEnregistrer = true; majImage() } } }
    @Published var lecteur: AVPlayer?
    @Published var nomVideo = ""
    @Published var muet = true { didSet { lecteur?.isMuted = muet } }
    private var boucle: NSObjectProtocol?

    let service = Service()
    @Published var version = 0                   // change à chaque modification des pages ou de l'écran
    @Published var exclues: Set<Int> = []
    @Published var origine: [Int: String] = [:]
    @Published var journal: [LigneJournal] = []

    @Published var enDiffusion = false
    @Published var debut = Date()
    @Published var trames = 0
    @Published var vbi: NSImage?
    private var emetteur: Emetteur?
    let recepteur = Recepteur()
    private var horlogeDiffusion: Timer?
    private var secondes = 0
    @Published var lignesEmises = 16

    @Published var page = 0x100
    @Published var iSous = 0
    @Published var saisie = ""
    @Published var reveler = false

    @Published var curseur = (r: 1, c: 0)
    @Published var outil: Outil = .curseur { didSet { pose = nil; if outil != .image { image = nil } } }
    @Published var couleurPinceau: UInt8 = 7 { didSet { recomposer() } }
    // Outil Texte : le texte posé suit les réglages tant qu'il n'est pas terminé.
    @Published var texte = "" { didSet { recomposer() } }
    @Published var taille: Taille = .haute { didSet { recomposer() } }
    // Outil Image : même principe.
    private var image: CGImage?
    @Published private(set) var nomImage = ""
    @Published var reglagesImage = ReglagesImage() { didSet { recomposer() } }
    @Published private(set) var pose: (depart: SousPage, r: Int, c: Int)?
    @Published var infoEditeur = ""
    enum Creation { case vierge, copie }
    @Published var creation: Creation?
    @Published var numeroVoulu = "" { didSet { if numeroVoulu.count > 3 { numeroVoulu = String(numeroVoulu.prefix(3)) } } }
    @Published var liensTexte = Array(repeating: "", count: 4)
    private var annulations: [SousPage] = []
    @Published var peutAnnuler = false

    @Published var sousTitres: [SousTitre] = []
    @Published var nomSRT = ""
    private var sousTitreAffiche: Int?

    /// Session dans le dossier de l'utilisateur, sauf pendant les essais.
    static var sessionHabituelle: URL? {
        if ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("TXI_") }) { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("TXT-INJECT/session.json")
    }

    init(session: URL? = nil) {
        fichierSession = session
        Emetteur.langue = appLang.locale
        noter(tr("Bienvenue dans TXT-INJECT. Aucun matériel nécessaire : choisis « Simulation » puis DIFFUSER.", "Welcome to TXT-INJECT. No hardware needed: choose “Simulation”, then BROADCAST.", "Bem-vindo ao TXT-INJECT. Não é preciso equipamento: escolhe «Simulação» e depois EMITIR.", "Te damos la bienvenida a TXT-INJECT. No hace falta equipo: elige «Simulación» y luego EMITIR.", "Willkommen bei TXT-INJECT. Keine Hardware nötig: „Simulation“ wählen, dann SENDEN.", "Benvenuto in TXT-INJECT. Non serve alcun hardware: scegli «Simulazione» e poi TRASMETTI."))
        let reprise = reprendreSession()
        if !reprise, let u = Bundle.main.url(forResource: "demo", withExtension: "tti") { charger(u, nom: "#demo") }
        let env = ProcessInfo.processInfo.environment            // pour les captures d'écran d'essai
        if let n = env["TXI_ONGLET"].flatMap(Int.init), let o = Onglet(rawValue: n) { onglet = o }
        if let n = env["TXI_PAGE"].flatMap({ Int($0, radix: 16) }) { aller(n) }
        if let f = env["TXI_SRT"] { lireSRT(URL(fileURLWithPath: f)) }
        if let t = env["TXI_TEXTE"] {                            // "texte|taille|couleur|rangée|colonne;…"
            outil = .ecrit
            for (i, g) in t.split(separator: ";").enumerated() {
                let v = g.split(separator: "|").map(String.init); if i > 0 { terminerTexte() }
                texte = v[0]; taille = Taille(rawValue: Int(v[1])!)!; couleurPinceau = UInt8(v[2])!; poserTexte((Int(v[3])!, Int(v[4])!))
            }
        }
        if let t = env["TXI_IMAGE"] {                            // "fichier|style|grandeur"
            let v = t.split(separator: "|").map(String.init)
            reglagesImage.style = StyleImage.allCases[Int(v[1])!]; reglagesImage.grandeur = GrandeurImage(rawValue: Int(v[2])!)!
            poserImage(URL(fileURLWithPath: v[0]))
        }
        if let c = env["TXI_CREER"] { proposerPage(copie: c == "copie") }
        if let v = env["TXI_AUTO"] { auto[1].source = v; for i in auto.indices { auto[i].actif = true } }   // ville pour la météo
        if let v = env["TXI_SORTIE"].flatMap(Sortie.init(rawValue:)) { sortie = v }
        if env["TXI_FASTEXT"] != nil { lireLiens(); remplirLiens() }
        if env["TXI_DIFFUSER"] != nil { demarrer() }
        lireLiens()
        majImage(); chercherBoitiers()
        aEnregistrer = false
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enregistrerSession(); self?.arreter() }
        }
        // l'heure de l'aperçu avance aussi à l'arrêt
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let m = self else { return }
                m.secondes += 1
                if !m.enDiffusion, m.horloge { m.version += 1 }
                if m.source == .ndi { m.suivreNDI() }
                if m.secondes % 3 == 0 { m.enregistrerSession() }
                if m.secondes % 10 == 1 { m.actualiserAuto() }
            }
        }
    }

    /// Origine d'une page : nom de fichier, ou « Démo » / « Éditeur » dans la langue choisie.
    func nomOrigine(_ o: String) -> String { o == "#auto" ? tr("Automatique", "Automatic", "Automático", "Automático", "Automatisch", "Automatico") : o == "#demo" ? tr("Démo", "Demo", "Demo", "Demo", "Demo", "Demo") : o == "#editeur" ? tr("Éditeur", "Editor", "Editor", "Editor", "Editor", "Editor")
        : o.hasPrefix("#copie") ? tr("Copie de \(o.dropFirst(6))", "Copy of \(o.dropFirst(6))", "Cópia de \(o.dropFirst(6))", "Copia de \(o.dropFirst(6))", "Kopie von \(o.dropFirst(6))", "Copia di \(o.dropFirst(6))") : o }

    func noter(_ t: @autoclosure () -> String, erreur: Bool = false) {
        let choisie = appLang; var textes: [Lang: String] = [:]
        for l in Lang.allCases { appLang = l; textes[l] = t() }
        appLang = choisie
        journal.append(LigneJournal(textes: textes, erreur: erreur))
        if journal.count > 300 { journal.removeFirst() }
    }

    // MARK: Pages

    var numeros: [Int] { service.pages.keys.sorted() }
    func sous(_ n: Int) -> [SousPage] { (service.pages[n] ?? [:]).keys.sorted().map { service.pages[n]![$0]! } }
    var courante: SousPage? { let l = sous(page); return l.isEmpty ? nil : l[min(iSous, l.count - 1)] }
    static func nom(_ n: Int) -> String { String(format: "%03X", n) }

    func titre(_ n: Int) -> String {
        guard let p = sous(n).first else { return "" }
        for r in p.rangees.keys.sorted() {
            var dessin = false                               // les mosaïques ne sont pas des lettres
            let t = String(p.rangees[r]!.map { o -> Character in
                let c = o & 0x7F
                if c < 0x20 { if c < 8 { dessin = false } else if (0x11...0x17).contains(c) { dessin = true }; return " " }
                return dessin ? " " : ttCharacter(c, national: p.jeu)
            })
                .split(separator: " ").joined(separator: " ")
            if t.filter(\.isLetter).count >= 3 { return t }
        }
        return tr("(sans texte)", "(no text)", "(sem texto)", "(sin texto)", "(ohne Text)", "(senza testo)")
    }

    private func charger(_ u: URL, nom: String) {
        let s = Service()
        do { try s.charger(u) } catch { noter(tr("\(nomOrigine(nom)) : fichier illisible ou format non pris en charge (.t42 ou .tti).", "\(nomOrigine(nom)): unreadable file or unsupported format (.t42 or .tti).", "\(nomOrigine(nom)): ficheiro ilegível ou formato não suportado (.t42 ou .tti).", "\(nomOrigine(nom)): archivo ilegible o formato no compatible (.t42 o .tti).", "\(nomOrigine(nom)): Datei unlesbar oder Format nicht unterstützt (.t42 oder .tti).", "\(nomOrigine(nom)): file illeggibile o formato non supportato (.t42 o .tti)."), erreur: true); return }
        guard s.nombre > 0 else { noter(tr("\(nomOrigine(nom)) : aucune page trouvée.", "\(nomOrigine(nom)): no page found.", "\(nomOrigine(nom)): nenhuma página encontrada.", "\(nomOrigine(nom)): no se encontró ninguna página.", "\(nomOrigine(nom)): keine Seite gefunden.", "\(nomOrigine(nom)): nessuna pagina trovata."), erreur: true); return }
        for (n, l) in s.pages { l.values.forEach(service.ajouter); origine[n] = nom }
        noter(tr("\(nomOrigine(nom)) : \(s.pages.count) pages ajoutées.", "\(nomOrigine(nom)): \(s.pages.count) pages added.", "\(nomOrigine(nom)): \(s.pages.count) páginas adicionadas.", "\(nomOrigine(nom)): \(s.pages.count) páginas añadidas.", "\(nomOrigine(nom)): \(s.pages.count) Seiten hinzugefügt.", "\(nomOrigine(nom)): \(s.pages.count) pagine aggiunte."))
        if service.pages[page] == nil { aller(numeros.first ?? 0x100) }
        pagesChangees()
    }

    func ouvrirPages() {
        let p = NSOpenPanel()
        p.allowedContentTypes = ["t42", "tti"].compactMap { UTType(filenameExtension: $0) }
        p.allowsMultipleSelection = true
        p.message = tr("Captures TXT-DIRECT (.t42, de préférence -squash) ou pages .tti", "TXT-DIRECT captures (.t42, preferably -squash) or .tti pages", "Capturas do TXT-DIRECT (.t42, de preferência -squash) ou páginas .tti", "Capturas de TXT-DIRECT (.t42, preferiblemente -squash) o páginas .tti", "TXT-DIRECT-Aufnahmen (.t42, möglichst -squash) oder .tti-Seiten", "Catture TXT-DIRECT (.t42, preferibilmente -squash) o pagine .tti")
        if p.runModal() == .OK { p.urls.forEach { charger($0, nom: $0.lastPathComponent) } }
    }

    func enregistrer() {
        let p = NSSavePanel()
        p.nameFieldStringValue = tr("mes-pages.tti", "my-pages.tti", "as-minhas-paginas.tti", "mis-paginas.tti", "meine-seiten.tti", "mie-pagine.tti")
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try service.exporterTTI().write(to: u, atomically: true, encoding: .utf8); noter(tr("Pages enregistrées : \(u.lastPathComponent)", "Pages saved: \(u.lastPathComponent)", "Páginas guardadas: \(u.lastPathComponent)", "Páginas guardadas: \(u.lastPathComponent)", "Seiten gesichert: \(u.lastPathComponent)", "Pagine salvate: \(u.lastPathComponent)")) }
        catch { noter(tr("Enregistrement impossible : \(error.localizedDescription)", "Could not save: \(error.localizedDescription)", "Não foi possível guardar: \(error.localizedDescription)", "No se pudo guardar: \(error.localizedDescription)", "Sichern nicht möglich: \(error.localizedDescription)", "Impossibile salvare: \(error.localizedDescription)"), erreur: true) }
    }

    /// Retire toutes les pages, après confirmation.
    func toutRetirer() {
        let a = NSAlert(); a.alertStyle = .warning
        a.messageText = tr("Retirer les \(numeros.count) pages ?", "Remove all \(numeros.count) pages?", "Retirar as \(numeros.count) páginas?", "¿Quitar las \(numeros.count) páginas?", "Alle \(numeros.count) Seiten entfernen?", "Rimuovere le \(numeros.count) pagine?")
        a.informativeText = tr("Les pages non enregistrées dans un fichier seront perdues.", "Pages not saved to a file will be lost.", "As páginas não guardadas num ficheiro serão perdidas.", "Las páginas no guardadas en un archivo se perderán.", "Nicht in einer Datei gesicherte Seiten gehen verloren.", "Le pagine non salvate in un file andranno perse.")
        a.addButton(withTitle: tr("Annuler", "Cancel", "Cancelar", "Cancelar", "Abbrechen", "Annulla")); a.addButton(withTitle: tr("Retirer", "Remove", "Retirar", "Quitar", "Entfernen", "Rimuovi"))
        if a.runModal() == .alertSecondButtonReturn { viderPages() }
    }
    func viderPages() {
        for n in numeros { service.supprimer(n) }
        exclues = []; origine = [:]; sousTitres = []; nomSRT = ""
        for t in TypeAuto.allCases { auto[t.rawValue].actif = false }; pagesAuto = [:]; etatAuto = [:]
        aller(0x100); pagesChangees()
    }

    func basculer(_ n: Int) { if exclues.remove(n) == nil { exclues.insert(n) }; pagesChangees() }
    func retirer(_ n: Int) {
        if let t = pagesAuto.first(where: { $0.value == n })?.key { auto[t.rawValue].actif = false; pagesAuto[t] = nil; etatAuto[t] = nil }
        service.supprimer(n); exclues.remove(n); origine[n] = nil
        noter(tr("Page \(Modele.nom(n)) retirée de la liste (le fichier d'origine n'est pas touché).", "Page \(Modele.nom(n)) removed from the list (the original file is untouched).", "Página \(Modele.nom(n)) retirada da lista (o ficheiro original não é alterado).", "Página \(Modele.nom(n)) quitada de la lista (el archivo original no se modifica).", "Seite \(Modele.nom(n)) aus der Liste entfernt (die Originaldatei bleibt unverändert).", "Pagina \(Modele.nom(n)) rimossa dall'elenco (il file originale non viene toccato)."))
        if n == page { aller(numeros.first ?? 0x100) }
        pagesChangees()
    }
    private func pagesChangees() { aEnregistrer = true; emetteur?.actualiser(service.sans(exclues)); version += 1 }

    func aller(_ n: Int, sous: Int = 0) {
        page = n; iSous = sous; saisie = ""; recepteur.demande = n; infoEditeur = ""
        curseur = (1, 0); annulations = []; peutAnnuler = false; pose = nil; creation = nil
        lireLiens(); version += 1
    }
    func pas(_ d: Int) {
        let l = numeros; guard !l.isEmpty else { return }
        let i = l.firstIndex(of: page) ?? 0
        aller(l[(i + d + l.count) % l.count])
    }
    func pasSous(_ d: Int) { let k = sous(page).count; if k > 1 { aller(page, sous: (iSous + d + k) % k) } }

    // MARK: Diffusion

    enum EtatSortie { case prete, aRegler, absente }
    func etat(_ s: Sortie) -> EtatSortie {
        switch s {
        case .simulation: return .prete
        case .raspberry: return LiaisonPi.valide(adressePi) ? .prete : .aRegler
        case .blackmagic: return boitiers?.isEmpty == false ? .prete : .absente
        }
    }
    var sortiePrete: Bool { etat(sortie) == .prete }
    func chercherBoitiers() { boitiers = Antenne.liste() }

    func demarrer() {
        guard sortiePrete, !enDiffusion else { return }
        messageSortie = ""
        var lignes = lignesParTrame
        if sortie == .blackmagic {
            chercherBoitiers()
            let a = Antenne(mire)
            if let e = boitiers?.first.map({ a.ouvrir($0.rang) }) ?? "ABSENT" { echec(Antenne.raison(e)); return }
            antenne = a; lignes = min(lignes, a.lignes)
        }
        if sortie == .raspberry {
            lignes = 16; enLiaison = true                       // le Pi prend toujours 16 paquets par trame
            liaison = LiaisonPi(adressePi) { [weak self] e in Task { @MainActor in self?.suivreLiaison(e) } }
        }
        let e = Emetteur(service.sans(exclues), lignesParTrame: lignes)
        e.nom = nomService; e.horloge = horloge; e.dureeSousPage = dureeSousPage * 50; e.aligne = sortie != .raspberry
        emetteur = e; lignesEmises = lignes
        recepteur.vider(); recepteur.demande = page
        trames = 0; debut = Date(); enDiffusion = true; sousTitreAffiche = nil
        lecteur?.seek(to: .zero); lecteur?.play()
        let n = numeros.count - exclues.count
        noter(sortie == .simulation
              ? tr("Diffusion simulée démarrée : \(n) pages, \(lignes) lignes par trame.", "Simulated broadcast started: \(n) pages, \(lignes) lines per field.", "Emissão simulada iniciada: \(n) páginas, \(lignes) linhas por campo.", "Emisión simulada iniciada: \(n) páginas, \(lignes) líneas por campo.", "Simulierte Sendung gestartet: \(n) Seiten, \(lignes) Zeilen pro Halbbild.", "Trasmissione simulata avviata: \(n) pagine, \(lignes) righe per semiquadro.")
              : tr("Diffusion vers \(sortie.nom) : \(n) pages, \(lignes) lignes par trame.", "Broadcasting to \(sortie.nom): \(n) pages, \(lignes) lines per field.", "Emissão para \(sortie.nom): \(n) páginas, \(lignes) linhas por campo.", "Emisión hacia \(sortie.nom): \(n) páginas, \(lignes) líneas por campo.", "Sendung an \(sortie.nom): \(n) Seiten, \(lignes) Zeilen pro Halbbild.", "Trasmissione verso \(sortie.nom): \(n) pagine, \(lignes) righe per semiquadro."))
        // mode commun : l'émission continue pendant l'ouverture d'un menu ou d'un choix de fichier
        let h = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.avancer() } }
        RunLoop.main.add(h, forMode: .common); horlogeDiffusion = h
    }

    func arreter() {
        guard enDiffusion else { return }
        horlogeDiffusion?.invalidate(); horlogeDiffusion = nil
        enDiffusion = false; enLiaison = false; emetteur = nil; vbi = nil
        liaison?.fermer(); liaison = nil
        if let a = antenne { if a.retards > 0 { let r = a.retards; noter(tr("\(r) images en retard pendant la diffusion.", "\(r) late frames during the broadcast.", "\(r) imagens atrasadas durante a emissão.", "\(r) imágenes con retraso durante la emisión.", "\(r) verspätete Bilder während der Sendung.", "\(r) fotogrammi in ritardo durante la trasmissione."), erreur: true) }; a.fermer(); antenne = nil }
        lecteur?.pause()
        let d = Modele.duree(Date().timeIntervalSince(debut))
        noter(tr("Diffusion arrêtée après \(d).", "Broadcast stopped after \(d).", "Emissão parada após \(d).", "Emisión detenida tras \(d).", "Sendung nach \(d) gestoppt.", "Trasmissione terminata dopo \(d)."))
        version += 1
    }
    private func echec(_ raison: @autoclosure () -> String) {
        messageSortie = raison()
        noter("\(sortie.nom) : \(raison())", erreur: true)
    }
    private func suivreLiaison(_ e: LiaisonPi.Etat) {
        guard enDiffusion, sortie == .raspberry else { return }
        switch e {
        case .connexion: break
        case .prete:
            enLiaison = false; debut = Date(); trames = 0         // le rythme part de la connexion
            let n = retenirModele(liaison)
            noter(tr("\(n) connecté.", "\(n) connected.", "\(n) ligado.", "\(n) conectado.", "\(n) verbunden.", "\(n) connesso."))
        case .finie(let r): arreter(); echec(r)
        }
    }
    /// Corrige le modèle choisi d'après la réponse du Pi, et renvoie son nom.
    private func retenirModele(_ l: LiaisonPi?) -> String {
        let n = l?.modele ?? ""
        if let v = ModelePi.reconnaitre(n), v != modelePi { modelePi = v }
        return n.isEmpty ? "Raspberry Pi" : n
    }
    /// Vérifie la connexion au Pi sans rien diffuser.
    func essayerPi() {
        guard LiaisonPi.valide(adressePi) else { essaiPi = tr("Adresse attendue : utilisateur@adresse", "Expected: user@address", "Formato: utilizador@endereço", "Formato: usuario@dirección", "Erwartet: benutzer@adresse", "Indirizzo atteso: utente@indirizzo"); return }
        essaiPi = tr("Essai…", "Testing…", "A testar…", "Probando…", "Test läuft…", "Prova in corso…")
        essaiLiaison = LiaisonPi(adressePi, essai: true) { [weak self] e in Task { @MainActor in
            guard let m = self else { return }
            if case .finie(let r) = e { m.essaiPi = r } else { let n = m.retenirModele(m.essaiLiaison); m.essaiPi = tr("\(n) : prêt.", "\(n): ready.", "\(n): pronto.", "\(n): listo.", "\(n): bereit.", "\(n): pronto.") }
            m.essaiLiaison = nil
        } }
    }

    private func avancer() {
        guard enDiffusion, let e = emetteur, !enLiaison else { return }
        majSousTitre()
        // le boîtier SDI donne son rythme ; sinon l'horloge du Mac. Une demi-seconde d'avance vers une vraie sortie.
        let voulu = antenne.map { $0.consommees + 25 } ?? Int(Date().timeIntervalSince(debut) * 50) + (liaison == nil ? 0 : 25)
        var dernieres: [[[UInt8]]] = []
        let n = min(50, voulu - trames)                      // rattrapage limité à une seconde (Mac en veille)
        guard n > 0 else { return }
        for k in 0..<n {
            let t = e.trameSuivante()
            t.forEach(recepteur.lire)
            antenne?.ajouter(t)
            if let l = liaison, !l.envoyer(t.map { $0 }) { arreter(); echec(LiaisonPi.raison(255, "", connectee: true)); return }
            if k >= n - 2 { dernieres.append(t) }
        }
        trames = voulu
        if dernieres.count == 2, trames / 5 % 2 == 0 { vbi = Modele.imageVBI(dernieres) }
    }

    /// Vraies lignes du signal : 18 par trame (la première et la dernière sont vides).
    private static func imageVBI(_ t: [[[UInt8]]]) -> NSImage? {
        let s = Signal.sd
        var o: [UInt8] = []
        for trame in t { o += s.vide; for i in 0..<17 { o += i < trame.count ? s.rendre(trame[i]) : s.vide } }
        guard let d = CGDataProvider(data: Data(o) as CFData),
              let c = CGImage(width: 720, height: 36, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 720, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGBitmapInfo(rawValue: 0), provider: d, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: c, size: NSSize(width: 720, height: 36))
    }

    /// Temps pour émettre une fois toutes les pages.
    var cycle: Double {
        let p = numeros.filter { !exclues.contains($0) }.compactMap { sous($0).first }.reduce(0) { $0 + 1 + $1.rangees.count + $1.extras.count }
        return Double(p) / Double((enDiffusion ? lignesEmises : lignesParTrame) * 50)
    }
    static func duree(_ s: Double) -> String { let n = max(0, Int(s)); return String(format: "%02d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) }

    // MARK: Écran de contrôle

    func cellules() -> (cells: [[TTCell]], jeu: Int)? {
        var rangees: [Int: [UInt8]], entete: [UInt8], jeu: Int
        if enDiffusion && onglet != .editeur {
            rangees = recepteur.rangees; entete = recepteur.entete; jeu = recepteur.jeu
        } else {
            guard let p = courante else { return nil }
            rangees = p.rangees; jeu = p.jeu
            entete = p.entete ?? ligne(coder(" \(nomService) ".padding(toLength: 13, withPad: " ", startingAt: 0) + Modele.nom(p.numero) + " "
                + Emetteur.format(horloge ? "EEE dd" : "EEE dd MMM", Date()), jeu: jeu), 32)
            if horloge { entete.replaceSubrange(24..<32, with: ligne(Array(Emetteur.format("HH:mm:ss", Date()).utf8), 8)) }
        }
        let vide = [UInt8](repeating: 0x20, count: 40)
        var r = [[UInt8](repeating: 0x20, count: 8) + entete]
        for i in 1...24 { r.append(rangees[i] ?? vide) }
        let p = saisie.isEmpty ? Modele.nom(page) : saisie.padding(toLength: 3, withPad: "-", startingAt: 0)
        return (layoutPage(TTPageData(rows: r, national: jeu), headerPrefix: "   P" + p), jeu)
    }

    // MARK: Éditeur

    private func modifier(_ f: (inout SousPage) -> Void) {
        guard var p = courante else { return }
        pose = nil
        annulations.append(p); if annulations.count > 200 { annulations.removeFirst() }
        peutAnnuler = true
        f(&p)
        poser(p)
    }
    private func poser(_ p: SousPage) { aEnregistrer = true; service.ajouter(p); emetteur?.remplacer(p); version += 1 }

    func annuler() { pose = nil; if let p = annulations.popLast() { poser(p); lireLiens() }; peutAnnuler = !annulations.isEmpty }

    var octetCurseur: UInt8 { (courante?.rangees[curseur.r]?[curseur.c] ?? 0x20) & 0x7F }

    func ecrire(_ codes: [UInt8], avancer: Bool = true) {
        guard !codes.isEmpty else { return }
        let (r, c) = curseur
        modifier { p in
            var l = p.rangees[r] ?? ligne([])
            for (i, o) in codes.enumerated() where c + i < 40 { l[c + i] = parite(o) }
            p.rangees[r] = l
        }
        if avancer { curseur.c = min(39, c + codes.count) }
    }
    func effacerAvant() {
        guard curseur.c > 0 else { return }
        curseur.c -= 1
        ecrire([0x20], avancer: false)
    }
    func effacerRangee() { let r = curseur.r; modifier { $0.rangees[r] = nil }; curseur.c = 0 }
    func deplacer(_ dr: Int, _ dc: Int) { placerCurseur((min(24, max(1, curseur.r + dr)), min(39, max(0, curseur.c + dc)))) }

    private func rangee(_ r: Int) -> [UInt8] { (courante?.rangees[r] ?? ligne([])).map { $0 & 0x7F } }

    /// Déplace le curseur. Sur un texte, la palette prend sa couleur ; dans le vide, elle garde la couleur choisie.
    func placerCurseur(_ p: (r: Int, c: Int)) {
        curseur = p; infoEditeur = ""
        guard outil == .curseur, let e = cellules()?.cells[p.r] else { return }
        if let x = [p.c, p.c - 1].first(where: { $0 >= 0 && e[$0].ch != 0x20 && !e[$0].hidden }), e[x].fg != 0 { couleurPinceau = e[x].fg }
    }
    /// Couleur choisie dans la palette : avec le curseur, elle s'applique aussitôt au mot désigné, puis à la frappe.
    func choisirCouleur(_ i: UInt8) {
        infoEditeur = ""; couleurPinceau = i
        guard outil == .curseur else { return }
        if Pinceau.mot(rangee(curseur.r), curseur.c) != nil { colorier(de: curseur, a: curseur) }
        else { infoEditeur = tr("Couleur prête : tape ton texte", "Colour ready: type your text", "Cor pronta: escreve o texto", "Color listo: escribe el texto", "Farbe bereit: Text eintippen", "Colore pronto: digita il testo") }
    }
    /// Frappe au clavier, dans la couleur de la palette.
    func taper(_ octets: [UInt8]) {
        infoEditeur = ""
        let (r, c) = curseur, v = couleurPinceau == 0 ? 7 : couleurPinceau
        if octets == [0x20] { ecrire(octets); return }
        let x = Pinceau.ecrire(rangee(r), colonne: c, octets: octets, code: v)
        modifier { $0.rangees[r] = x.ligne.map(parite) }
        curseur.c = min(39, x.colonne + octets.count)
    }
    /// Effet sur le mot désigné ; un second clic l'enlève.
    func basculerEffet(_ o: UInt8) {
        outil = .curseur
        let r = curseur.r
        guard let x = Pinceau.effet(rangee(r), colonne: curseur.c, o) else {
            infoEditeur = tr("Ligne pleine : pas de case libre pour l'effet", "Row full: no free cell for the effect", "Linha cheia: sem célula livre para o efeito", "Línea llena: no hay celda libre para el efecto", "Zeile voll: keine freie Zelle für den Effekt", "Riga piena: nessuna casella libera per l'effetto"); return
        }
        modifier { $0.rangees[r] = x.ligne.map(parite) }
        curseur.c = min(39, curseur.c + x.decalage)
    }

    func basculerPave(_ bit: Int) {
        let masques: [UInt8] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x40], (r, c) = curseur
        let x = Pinceau.ecrire(rangee(r), colonne: c, octets: [(octetPave ^ masques[bit]) | 0x20], code: 0x10 | (couleurPinceau == 0 ? 7 : couleurPinceau))
        modifier { $0.rangees[r] = x.ligne.map(parite) }
        curseur.c = x.colonne
    }
    /// Mosaïque sous le curseur ; une lettre ou un code compte comme une case vide.
    var octetPave: UInt8 {
        let l = rangee(curseur.r), o = l[curseur.c]
        return Pinceau.enMosaique(l, curseur.c) && o & 0x20 != 0 ? o : 0x20
    }

    /// Message au-dessus de la page : résultat du dernier geste, sinon mode d'emploi de l'outil.
    var aideEditeur: String {
        if !infoEditeur.isEmpty { return infoEditeur }
        switch outil {
        case .curseur: return tr("Clique une case, choisis une couleur, puis tape", "Click a cell, pick a colour, then type", "Clica numa célula, escolhe uma cor e escreve", "Haz clic en una celda, elige un color y escribe", "Zelle anklicken, Farbe wählen, dann tippen", "Clicca una casella, scegli un colore e poi digita")
        case .texte: return tr("Clique ou glisse pour peindre ; clique un mot pour le recolorer", "Click or drag to paint; click a word to recolour it", "Clica ou arrasta para pintar; clica numa palavra: muda a cor", "Clic o arrastra para pintar; clic en palabra: cambia su color", "Klicken oder ziehen zum Malen; Wort anklicken zum Umfärben", "Clicca o trascina per dipingere; clicca una parola per ricolorarla")
        case .fond: return tr("Clique une ligne pour colorier son fond", "Click a row to colour its background", "Clica numa linha para colorir o fundo", "Haz clic en una línea para colorear su fondo", "Zeile anklicken, um den Hintergrund zu färben", "Clicca una riga per colorarne lo sfondo")
        case .ecrit: return tr("Écris ton texte en bas, puis clique où le poser", "Type your text below, then click where to place it", "Escreve o texto em baixo e clica onde o colocar", "Escribe el texto abajo y haz clic donde ponerlo", "Unten Text eingeben, dann Position anklicken", "Scrivi il testo in basso, poi clicca dove inserirlo")
        case .image: return tr("Choisis une image en bas à droite", "Choose a picture at the bottom right", "Escolhe uma imagem em baixo à direita", "Elige una imagen abajo a la derecha", "Unten rechts ein Bild wählen", "Scegli un'immagine in basso a destra")
        case .gomme: return tr("Clique ou glisse pour effacer textes et dessins", "Click or drag to erase text and drawings", "Clica ou arrasta para apagar textos e desenhos", "Clic o arrastra para borrar textos y dibujos", "Klicken oder ziehen löscht Texte und Zeichnungen", "Clicca o trascina per cancellare testi e disegni")
        }
    }

    /// Rangée réelle d'une case : la moitié basse d'un texte double hauteur appartient à la ligne du dessus.
    private func rangeeReelle(_ r: Int) -> Int {
        r > 1 && r < 24 && courante?.rangees[r - 1]?.contains(where: { $0 & 0x7F == 0x0D }) == true ? r - 1 : r
    }

    /// Pose le texte, ou déplace celui qui vient d'être posé.
    func poserTexte(_ p: (r: Int, c: Int)) {
        guard !texte.trimmingCharacters(in: .whitespaces).isEmpty else {
            infoEditeur = tr("Écris d'abord ton texte en bas à droite", "First type your text at the bottom right", "Escreve primeiro o texto em baixo à direita", "Escribe primero el texto abajo a la derecha", "Erst unten rechts den Text eingeben", "Scrivi prima il testo in basso a destra"); return
        }
        guard let d = pose?.depart ?? courante else { return }
        if pose == nil { annulations.append(d); if annulations.count > 200 { annulations.removeFirst() }; peutAnnuler = true }
        // la moitié basse d'une ligne en double hauteur ne s'affiche pas : on passe dessous
        let cachee = p.r > 1 && d.rangees[p.r - 1]?.contains { $0 & 0x7F == 0x0D } == true
        pose = (d, min(23, cachee ? p.r + 1 : p.r), p.c)
        recomposer()
    }
    private func recomposer() {
        guard let t = pose else { return }
        var q = t.depart
        if outil == .image {
            guard let image else { return }
            var g = reglagesImage; g.couleur = couleurPinceau
            guard let r = ImageTeletexte.reduire(image, g) else { return }
            for (n, l) in ImageTeletexte.poser(r, g, rangees: q.rangees, r: t.r, c: t.c) { q.rangees[n] = l.map(parite) }
            poser(q)
            infoEditeur = tr("Glisse pour déplacer ; Entrée pour terminer", "Drag to move; Enter to finish", "Arrasta para mover; Enter para terminar", "Arrastra para mover; Intro para terminar", "Ziehen zum Verschieben; Enter zum Beenden", "Trascina per spostare; Invio per terminare")
            return
        }
        let x = Ecriture.poser(texte, taille: taille, couleur: couleurPinceau, rangees: q.rangees, r: t.r, c: t.c, jeu: q.jeu)
        for (n, l) in x.rangees { q.rangees[n] = l.map(parite) }
        poser(q)
        infoEditeur = x.complet ? tr("Glisse pour déplacer ; Entrée pour terminer", "Drag to move; Enter to finish", "Arrasta para mover; Enter para terminar", "Arrastra para mover; Intro para terminar", "Ziehen zum Verschieben; Enter zum Beenden", "Trascina per spostare; Invio per terminare")
            : tr("Tout ne tient pas : monte le texte ou réduis la taille", "It does not all fit: move the text up or choose a smaller size", "Não cabe tudo: sobe o texto ou reduz o tamanho", "No cabe todo: sube el texto o reduce el tamaño", "Passt nicht ganz: Text höher setzen oder kleiner wählen", "Non ci sta tutto: alza il testo o riduci la dimensione")
    }
    func ouvrirImage() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]
        p.message = tr("Image à transformer en mosaïque de télétexte", "Picture to turn into a teletext mosaic", "Imagem a transformar em mosaico de teletexto", "Imagen que se convertirá en mosaico de teletexto", "Bild, das in ein Videotext-Mosaik verwandelt wird", "Immagine da trasformare in mosaico teletext")
        if p.runModal() == .OK, let u = p.url { poserImage(u) }
    }
    /// Place l'image au milieu de la page affichée ; remplace celle qui est en cours de réglage.
    func poserImage(_ u: URL) {
        guard courante != nil else { return }
        guard let i = ImageTeletexte.lire(u) else {
            noter(tr("\(u.lastPathComponent) : image illisible.", "\(u.lastPathComponent): unreadable picture.", "\(u.lastPathComponent): imagem ilegível.", "\(u.lastPathComponent): imagen ilegible.", "\(u.lastPathComponent): Bild nicht lesbar.", "\(u.lastPathComponent): immagine illeggibile."), erreur: true)
            infoEditeur = tr("Image illisible", "Unreadable picture", "Imagem ilegível", "Imagen ilegible", "Bild nicht lesbar", "Immagine illeggibile"); return
        }
        if outil != .image { outil = .image; if couleurPinceau == 0 { couleurPinceau = 7 } }
        image = i; nomImage = u.lastPathComponent
        deplacerImage(centre: (12, 20))
    }
    func deplacerImage(centre p: (r: Int, c: Int)) {
        guard let image, let d = pose?.depart ?? courante else { return }
        if pose == nil { annulations.append(d); if annulations.count > 200 { annulations.removeFirst() }; peutAnnuler = true }
        let t = ImageTeletexte.taille(image, reglagesImage.grandeur)
        let r = min(24 - t.h, max(1, p.r - t.h / 2)), c = min(40 - t.l, max(1, p.c - t.l / 2))
        // une ligne en double hauteur juste au-dessus cacherait la première ligne de l'image
        let cachee = r > 1 && d.rangees[r - 1]?.contains { $0 & 0x7F == 0x0D } == true
        pose = (d, cachee ? min(24 - t.h, r + 1) : r, c)
        recomposer()
    }
    func terminerImage() { outil = .curseur }

    func terminerTexte() {
        guard pose != nil else { poserTexte(curseur); return }
        pose = nil; texte = ""; infoEditeur = ""
    }

    // Trait de pinceau : recalculé depuis la page d'origine à chaque case, un seul ANNULER pour tout le trait.
    private var trait: (depart: SousPage, cases: [Int: [Int: UInt8]], derniere: (r: Int, c: Int))?

    /// Vrai si un clic ici peint des cases ; faux s'il vise un mot, à recolorer en entier.
    func commencerTrait(_ p: (r: Int, c: Int)) -> Bool {
        guard outil == .texte || outil == .gomme, let d = courante, let e = cellules() else { return false }
        let r = rangeeReelle(p.r)
        if outil == .texte, Pinceau.lettre(e.cells[r][p.c]) { return false }
        trait = (d, [:], (r, p.c))
        annulations.append(d); if annulations.count > 200 { annulations.removeFirst() }
        peutAnnuler = true
        suivreTrait(p)
        return true
    }
    func suivreTrait(_ p: (r: Int, c: Int)) {
        guard var t = trait else { return }
        let b = (r: rangeeReelle(p.r), c: p.c), n = max(abs(b.r - t.derniere.r), abs(b.c - t.derniere.c))
        for i in 0...n {                                    // toutes les cases entre deux positions de la souris
            let f = n == 0 ? 0 : Double(i) / Double(n)
            t.cases[Int((Double(t.derniere.r) + f * Double(b.r - t.derniere.r)).rounded()), default: [:]][Int((Double(t.derniere.c) + f * Double(b.c - t.derniere.c)).rounded())] = couleurPinceau
        }
        t.derniere = b; trait = t
        if outil == .gomme {
            var q = t.depart
            for (r, cases) in t.cases { if let l = t.depart.rangees[r] { q.rangees[r] = Pinceau.gommer(l.map { $0 & 0x7F }, rangee: r, colonnes: Set(cases.keys))?.map(parite) } }
            poser(q)
            infoEditeur = q.rangees == t.depart.rangees ? "" : tr("Effacé", "Erased", "Apagado", "Borrado", "Gelöscht", "Cancellato")
            return
        }
        var q = t.depart, exact = true
        for (r, cases) in t.cases {
            if let n = Pinceau.peindre((t.depart.rangees[r] ?? ligne([])).map { $0 & 0x7F }, rangee: r, cases: cases) {
                q.rangees[r] = n.ligne.map(parite); exact = exact && n.exact
            } else { exact = false }
        }
        poser(q)
        infoEditeur = exact ? (couleurPinceau == 0 ? tr("Effacé", "Erased", "Apagado", "Borrado", "Gelöscht", "Cancellato") : tr("Peint", "Painted", "Pintado", "Pintado", "Gemalt", "Dipinto")) : tr("Peint au plus proche : il manque une case pour un code couleur", "Painted as closely as possible: no cell left for a colour code", "Pintado o mais próximo possível: falta uma célula para um código de cor", "Pintado lo más parecido posible: falta una celda para un código de color", "So genau wie möglich gemalt: Eine Zelle für einen Farbcode fehlt", "Dipinto nel punto più vicino: manca una casella per un codice colore")
    }
    func finirTrait() {
        if let t = trait, t.depart.rangees == courante?.rangees { annulations.removeLast(); peutAnnuler = !annulations.isEmpty }
        trait = nil
    }

    /// Recolore des mots ou des fonds de ligne, d'une case à une autre.
    func colorier(de a: (r: Int, c: Int), a b: (r: Int, c: Int)) {
        guard let p = courante, outil == .texte || outil == .fond || outil == .curseur else { return }
        if outil == .texte, couleurPinceau == 0 { infoEditeur = tr("Le noir efface les dessins, pas le texte", "Black erases drawings, not text", "O preto apaga os desenhos, não o texto", "El negro borra los dibujos, no el texto", "Schwarz löscht Zeichnungen, nicht den Text", "Il nero cancella i disegni, non il testo"); return }
        var rangees = Set(min(a.r, b.r)...max(a.r, b.r))
        // la moitié basse d'un texte double hauteur appartient à la ligne du dessus
        for r in rangees where r > 1 && r < 24 && p.rangees[r - 1]?.contains(where: { $0 & 0x7F == 0x0D }) == true { rangees.remove(r); rangees.insert(r - 1) }
        var neuves: [Int: [UInt8]] = [:], refus = 0, decale = false, vu = false
        for r in rangees.sorted() {
            var l = (p.rangees[r] ?? ligne([])).map { $0 & 0x7F }
            let depart = l
            if outil == .fond {
                vu = true
                if let n = Pinceau.fond(l, rangee: r, couleur: couleurPinceau) { l = n.ligne; decale = decale || n.decalage > 0 } else { refus += 1 }
            } else {
                var c = min(a.c, b.c), fin = max(a.c, b.c)
                while c <= min(39, fin) {
                    guard let m = Pinceau.mot(l, c) else { c += 1; continue }
                    vu = true
                    var suite = m.upperBound + 1
                    if let n = Pinceau.texte(l, rangee: r, colonne: c, couleur: couleurPinceau) {
                        l = n.ligne; suite += n.decalage; fin += n.decalage; decale = decale || n.decalage > 0
                    } else { refus += 1 }
                    c = suite
                }
            }
            if l != depart { neuves[r] = l.map(parite) }
        }
        if !neuves.isEmpty { modifier { $0.rangees.merge(neuves) { $1 } } }
        infoEditeur = !vu ? tr("Rien à colorier ici : clique sur un mot", "Nothing to colour here: click a word", "Nada para colorir aqui: clica numa palavra", "Nada que colorear aquí: haz clic en una palabra", "Hier gibt es nichts zu färben: Wort anklicken", "Niente da colorare qui: clicca su una parola")
            : refus > 0 ? tr("Pas de case libre pour la couleur : ajoute un espace avant", "No free cell for the colour: add a space before it", "Sem célula livre para a cor: acrescenta um espaço antes", "No hay celda libre para el color: añade un espacio delante", "Keine freie Zelle für die Farbe: Leerzeichen davor einfügen", "Nessuna casella libera per il colore: aggiungi uno spazio prima")
            : decale ? tr("Colorié ; texte décalé pour loger la couleur", "Coloured; text shifted to fit the colour", "Colorido; texto deslocado para caber a cor", "Coloreado; texto desplazado para alojar el color", "Gefärbt; Text für die Farbe verschoben", "Colorato; testo spostato per fare posto al colore") : neuves.isEmpty ? tr("Déjà de cette couleur", "Already this colour", "Já tem esta cor", "Ya tiene este color", "Hat schon diese Farbe", "Già di questo colore") : tr("Colorié", "Coloured", "Colorido", "Coloreado", "Gefärbt", "Colorato")
    }

    /// Premier numéro libre après la page affichée, proposé à la création.
    var numeroLibre: Int {
        if service.pages[page] == nil { return page }
        var n = page
        repeat { n += 1; if n & 0xF > 9 { n = (n & 0xFF0) + 0x10 }; if n & 0xF0 > 0x90 { n = (n & 0xF00) + 0x100 }; if n > 0x899 { n = 0x100 } }
        while service.pages[n] != nil && n != page
        return n
    }
    /// Ouvre le choix du numéro, pour une page vierge ou une copie de la page affichée.
    func proposerPage(copie: Bool) { numeroVoulu = Modele.nom(numeroLibre); creation = copie ? .copie : .vierge }
    /// Numéro saisi s'il est utilisable (100 à 899 et libre), sinon la raison.
    var numeroChoisi: (numero: Int?, refus: String) {
        guard numeroVoulu.count == 3, numeroVoulu.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(numeroVoulu, radix: 16), (0x100...0x899).contains(n) else {
            return (nil, tr("Choisis un numéro de 100 à 899.", "Choose a number from 100 to 899.", "Escolhe um número de 100 a 899.", "Elige un número de 100 a 899.", "Nummer von 100 bis 899 wählen.", "Scegli un numero da 100 a 899."))
        }
        return service.pages[n] == nil ? (n, "") : (nil, tr("La page \(numeroVoulu) existe déjà.", "Page \(numeroVoulu) already exists.", "A página \(numeroVoulu) já existe.", "La página \(numeroVoulu) ya existe.", "Seite \(numeroVoulu) gibt es schon.", "La pagina \(numeroVoulu) esiste già."))
    }
    func validerCreation() {
        guard let c = creation, let n = numeroChoisi.numero else { return }
        if c == .vierge { creerPage(n) } else { dupliquerPage(vers: n) }
    }
    func creerPage(_ n: Int) {
        guard service.pages[n] == nil else { return }
        service.ajouter(SousPage(numero: n, jeu: appLang.jeu)); origine[n] = "#editeur"
        aller(n); pagesChangees()
        noter(tr("Page \(Modele.nom(n)) créée.", "Page \(Modele.nom(n)) created.", "Página \(Modele.nom(n)) criada.", "Página \(Modele.nom(n)) creada.", "Seite \(Modele.nom(n)) angelegt.", "Pagina \(Modele.nom(n)) creata."))
    }
    /// Copie toutes les sous-pages, avec leurs couleurs et leurs liens Fastext.
    func dupliquerPage(vers n: Int) {
        let source = page, l = sous(source), i = iSous
        guard !l.isEmpty, service.pages[n] == nil else { return }
        for var p in l {
            let mag = p.magazine
            p.numero = n
            if mag != p.magazine {                              // les liens sont codés par rapport au magazine de la page
                let liens = p.extras[27 * 16].flatMap { $0.count == 40 ? Service.liens($0, mag: mag) : nil }
                p.extras = p.extras.filter { $0.key / 16 != 27 }
                if let liens { p.extras[27 * 16] = Service.fastext(liens, mag: p.magazine) }
            }
            // en-tête capturé : remplace l'ancien numéro par le nouveau
            if var e = p.entete {
                let a = Array(Modele.nom(source).utf8), b = Array(Modele.nom(n).utf8)
                if let k = (0...(e.count - 3)).first(where: { k in (0..<3).allSatisfy { e[k + $0] & 0x7F == a[$0] } }) { for q in 0..<3 { e[k + q] = parite(b[q]) } }
                p.entete = e
            }
            service.ajouter(p)
        }
        origine[n] = "#copie" + Modele.nom(source)
        aller(n, sous: i); pagesChangees()
        noter(tr("Page \(Modele.nom(source)) dupliquée en \(Modele.nom(n)).", "Page \(Modele.nom(source)) duplicated as \(Modele.nom(n)).", "Página \(Modele.nom(source)) duplicada como \(Modele.nom(n)).", "Página \(Modele.nom(source)) duplicada como \(Modele.nom(n)).", "Seite \(Modele.nom(source)) als \(Modele.nom(n)) dupliziert.", "Pagina \(Modele.nom(source)) duplicata in \(Modele.nom(n))."))
    }
    func nouvelleSousPage() {
        let l = sous(page); guard var p = l.last else { return }
        if l.count == 1, p.code == 0 { service.supprimer(page); p.code = 1; service.ajouter(p) }
        p.code += 1; if p.code & 0xF > 9 { p.code = (p.code & 0xF0) + 0x10 }
        service.ajouter(p); aller(page, sous: l.count); pagesChangees()
    }

    private func lireLiens() {
        guard let p = courante, let x = p.extras[27 * 16], x.count == 40 else { liensTexte = Array(repeating: "", count: 4); return }
        liensTexte = Service.liens(x, mag: p.magazine).prefix(4).map { $0 & 0xFF == 0xFF ? "" : Modele.nom($0) }
    }
    func validerLiens() {
        let l = liensTexte.map { Int($0, radix: 16).flatMap { (0x100...0x899).contains($0) ? $0 : nil } ?? 0x8FF }
        modifier { p in p.extras[27 * 16] = Service.fastext(l + [0x8FF, 0x100], mag: p.magazine) }
        lireLiens()
    }

    /// Pages proposées pour les liens vides : l'accueil, puis les pages qui suivent celle-ci, en boucle.
    private var pagesALier: [Int] {
        let l = numeros.filter { $0 != page && $0 != 0x888 && !exclues.contains($0) }
        return l.filter { $0 == 0x100 } + l.filter { $0 > page && $0 != 0x100 } + l.filter { $0 < page && $0 != 0x100 }
    }
    var peutRemplirLiens: Bool { courante != nil && !pagesALier.isEmpty }

    /// Complète les liens vides et écrit les quatre noms en couleur sur la ligne 24. Les liens déjà saisis sont gardés.
    func remplirLiens() {
        guard peutRemplirLiens else { return }
        var l = liensTexte.map { t in t.count == 3 ? Int(t, radix: 16).flatMap { (0x100...0x899).contains($0) ? $0 : nil } : nil }
        var libres = pagesALier.filter { !l.contains($0) }
        for i in 0..<4 where l[i] == nil && !libres.isEmpty { l[i] = libres.removeFirst() }
        let noms = l.map { $0.map(nomLien) ?? "" }
        modifier { p in
            p.extras[27 * 16] = Service.fastext(l.map { $0 ?? 0x8FF } + [0x8FF, 0x100], mag: p.magazine)
            p.rangees[24] = ligne(noms.enumerated().flatMap { i, n in [[0x01, 0x02, 0x03, 0x06][i]] + coder(Auto.colonne(n, 9), jeu: p.jeu) })
        }
        lireLiens()
    }
    private func nomLien(_ n: Int) -> String {
        if n == 0x100 { return tr("Accueil", "Home", "Início", "Inicio", "Start", "Home") }
        guard !sous(n).isEmpty else { return Modele.nom(n) }
        let t = titre(n).replacingOccurrences(of: " [0-9]+/[0-9]+$", with: "", options: .regularExpression)
        return t.hasPrefix("(") ? Modele.nom(n) : t
    }

    // MARK: Clavier

    func touche(_ e: NSEvent) -> Bool {
        if NSApp.keyWindow?.firstResponder is NSText { return false }
        let mod = e.modifierFlags.intersection([.command, .control])
        if onglet == .editeur, mod == .command, e.charactersIgnoringModifiers == "z" { annuler(); return true }
        guard mod.isEmpty else { return false }
        if onglet == .editeur, outil == .image, courante != nil {
            switch e.keyCode {
            case 36, 76: terminerImage(); return true
            case 123, 124, 125, 126:
                guard let p = pose, let image else { return false }
                let t = ImageTeletexte.taille(image, reglagesImage.grandeur), k = e.keyCode
                deplacerImage(centre: (p.r + t.h / 2 + (k == 125 ? 1 : k == 126 ? -1 : 0), p.c + t.l / 2 + (k == 124 ? 1 : k == 123 ? -1 : 0))); return true
            default: return false
            }
        }
        if onglet == .editeur, outil == .ecrit, courante != nil {       // le texte continue à se taper après un clic sur la page
            switch e.keyCode {
            case 123, 124, 125, 126:
                guard let p = pose else { return false }
                poserTexte((min(23, max(1, p.r + (e.keyCode == 125 ? 1 : e.keyCode == 126 ? -1 : 0))), min(39, max(0, p.c + (e.keyCode == 124 ? 1 : e.keyCode == 123 ? -1 : 0)))))
            case 36, 76: terminerTexte()
            case 51: if !texte.isEmpty { texte.removeLast() }
            default:
                guard let t = e.characters, let u = t.unicodeScalars.first, u.value >= 0x20, u.value != 0x7F, u.value < 0xF700 else { return false }
                texte += t
            }
            return true
        }
        if onglet == .editeur, courante != nil {
            switch e.keyCode {
            case 123: deplacer(0, -1); case 124: deplacer(0, 1); case 125: deplacer(1, 0); case 126: deplacer(-1, 0)
            case 36, 76: curseur = (min(24, curseur.r + 1), 0); infoEditeur = ""
            case 51: effacerAvant()
            case 117: ecrire([0x20], avancer: false)
            default:
                guard let t = e.characters, let u = t.unicodeScalars.first, u.value >= 0x20, u.value != 0x7F, u.value < 0xF700 else { return false }
                taper(coder(t, jeu: courante!.jeu))
            }
            return true
        }
        switch e.keyCode {
        case 123: pasSous(-1); return true
        case 124: pasSous(1); return true
        case 125: pas(-1); return true
        case 126: pas(1); return true
        default: break
        }
        guard let c = e.characters?.first, e.characters?.count == 1 else { return false }
        if c.isASCII, c.isNumber {
            if saisie.isEmpty, c == "0" || c == "9" { return true }
            saisie.append(c)
            if saisie.count == 3 { aller(Int(saisie, radix: 16)!) } else { version += 1 }
            return true
        }
        if c == "r" || c == "R" { reveler.toggle(); return true }
        return false
    }

    // MARK: Image

    /// Met à jour l'image envoyée à la sortie et ouvre ou ferme la réception NDI.
    func majImage() {
        if source != .ndi || ndi != nil { ndi?.fermer(); ndi = nil; ndiRecu = false }
        func dessin<V: View>(_ v: V) -> CGImage? { ImageRenderer(content: v.frame(width: 768, height: 576)).cgImage }
        switch source {
        case .barres: mire.fixer(dessin(Barres()))
        case .grille: mire.fixer(dessin(Grille().background(.black)))
        case .noir: mire.fixer(nil)
        case .video: if let l = lecteur, let s = sortieVideo { mire.fixer(l, s) } else { mire.fixer(nil) }
        case .ndi: mire.fixer(nil); chercherNDI(); if !nomNDI.isEmpty { ndi = SourceNDI(nomNDI, vers: mire) }
        }
    }
    func chercherNDI() { let l = SourceNDI.liste(); if l != sourcesNDI { sourcesNDI = l } }
    private func suivreNDI() {
        chercherNDI()
        let r = ndi?.enDirect ?? false
        if r != ndiRecu { ndiRecu = r }
    }

    func ouvrirVideo() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.movie]
        if p.runModal() == .OK, let u = p.url { ouvrirVideo(u) }
    }
    func ouvrirVideo(_ u: URL) {
        let l = AVPlayer(url: u); l.isMuted = muet
        let s = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        l.currentItem?.add(s); sortieVideo = s
        if let b = boucle { NotificationCenter.default.removeObserver(b) }
        boucle = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: l.currentItem, queue: .main) { _ in
            l.seek(to: .zero); l.play()
        }
        lecteur = l; nomVideo = u.lastPathComponent; source = .video; majImage()
        if enDiffusion { l.play() }
        noter(tr("Vidéo choisie : \(nomVideo)", "Video chosen: \(nomVideo)", "Vídeo escolhido: \(nomVideo)", "Vídeo elegido: \(nomVideo)", "Video gewählt: \(nomVideo)", "Video scelto: \(nomVideo)"))
    }

    // MARK: Sous-titres

    func ouvrirSRT() {
        let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        if p.runModal() == .OK, let u = p.url { lireSRT(u) }
    }
    func lireSRT(_ u: URL) {
        guard let d = try? Data(contentsOf: u), let t = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) else {
            noter(tr("Sous-titres illisibles.", "Unreadable subtitles.", "Legendas ilegíveis.", "Subtítulos ilegibles.", "Untertitel nicht lesbar.", "Sottotitoli illeggibili."), erreur: true); return
        }
        sousTitres = Modele.analyserSRT(t)
        guard !sousTitres.isEmpty else { nomSRT = ""; noter(tr("\(u.lastPathComponent) : aucun sous-titre trouvé.", "\(u.lastPathComponent): no subtitle found.", "\(u.lastPathComponent): nenhuma legenda encontrada.", "\(u.lastPathComponent): no se encontró ningún subtítulo.", "\(u.lastPathComponent): keine Untertitel gefunden.", "\(u.lastPathComponent): nessun sottotitolo trovato."), erreur: true); return }
        nomSRT = u.lastPathComponent
        var p = SousPage(numero: 0x888); p.jeu = jeuPour(t, defaut: appLang.jeu); p.options = 0b10                  // C6 : sous-titres
        p.rangees[24] = ligne([])
        service.supprimer(0x888); service.ajouter(p); origine[0x888] = nomSRT; sousTitreAffiche = nil
        pagesChangees()
        noter(tr("\(nomSRT) : \(sousTitres.count) sous-titres, page 888.", "\(nomSRT): \(sousTitres.count) subtitles, page 888.", "\(nomSRT): \(sousTitres.count) legendas, página 888.", "\(nomSRT): \(sousTitres.count) subtítulos, página 888.", "\(nomSRT): \(sousTitres.count) Untertitel, Seite 888.", "\(nomSRT): \(sousTitres.count) sottotitoli, pagina 888."))
    }
    static func analyserSRT(_ t: String) -> [SousTitre] {
        func s(_ x: Substring) -> Double? {
            let p = x.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":").compactMap { Double($0.prefix(6)) }
            return p.count == 3 ? p[0] * 3600 + p[1] * 60 + p[2] : nil
        }
        return t.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap { bloc in
            let l = bloc.split(separator: "\n").map(String.init)
            guard let i = l.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let h = l[i].components(separatedBy: "-->")
            guard let a = s(Substring(h[0])), let b = s(Substring(h[1])) else { return nil }
            return SousTitre(debut: a, fin: b, lignes: l[(i + 1)...].map { $0.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression) })
        }
    }
    static func rangeesSousTitre(_ l: [String], jeu: Int) -> [Int: [UInt8]] {
        // coupe à 34 colonnes, deux lignes au plus, en double hauteur dans un cadre (codes 0B / 0A)
        var lignes: [String] = []
        for mot in l.joined(separator: "\n").replacingOccurrences(of: "\n", with: " \n ").split(separator: " ") {
            if mot == "\n" { lignes.append(""); continue }
            if let d = lignes.last, d.count + mot.count + 1 <= 34 { lignes[lignes.count - 1] = d.isEmpty ? String(mot) : d + " " + mot } else { lignes.append(String(mot)) }
        }
        lignes = Array(lignes.filter { !$0.isEmpty }.prefix(2))
        var r: [Int: [UInt8]] = [:]
        for (i, t) in lignes.enumerated() {
            let c = Array(coder(t, jeu: jeu).prefix(34))
            r[lignes.count == 1 ? 22 : 20 + i * 2] = ligne(Array(repeating: 0x20, count: (36 - c.count) / 2) + [0x0D, 0x0B, 0x0B] + c + [0x0A])
        }
        return r
    }
    private func majSousTitre() {
        guard !sousTitres.isEmpty, var p = service.page(0x888, 0) else { return }
        let t = Date().timeIntervalSince(debut)
        let i = sousTitres.firstIndex { $0.debut <= t && t < $0.fin }
        guard i != sousTitreAffiche else { return }
        sousTitreAffiche = i
        p.rangees = i.map { Modele.rangeesSousTitre(sousTitres[$0].lignes, jeu: p.jeu) } ?? [24: ligne([])]
        poser(p)
    }
    var sousTitreCourant: String? { sousTitreAffiche.map { sousTitres[$0].lignes.joined(separator: " / ") } }

    // MARK: Contenu automatique

    /// Télécharge ce qui est dû et refait les pages ; `tout` force le téléchargement.
    func actualiserAuto(tout: Bool = false) {
        for t in TypeAuto.allCases {
            let c = auto[t.rawValue]
            guard c.actif else { enleverAuto(t); continue }
            let du = tout || essaiAuto[t].map { Date().timeIntervalSince($0) > (donneesAuto[t] == nil ? 60 : t.delai * 60) } ?? true
            if du, !enCours.contains(t) {
                enCours.insert(t); essaiAuto[t] = Date()
                if donneesAuto[t] == nil { etatAuto[t] = (tr("chargement…", "loading…", "a carregar…", "cargando…", "wird geladen…", "caricamento…"), false) }
                Task { [weak self] in
                    let r: Result<DonneesAuto, Error>
                    do { r = .success(try await Task.detached { try await Auto.lire(t, c.source) }.value) } catch { r = .failure(error) }
                    self?.recevoirAuto(t, c, r)
                }
            } else if donneesAuto[t] != nil { composerAuto(t) }           // « en ce moment » change sans télécharger
        }
    }
    private func recevoirAuto(_ t: TypeAuto, _ demande: ModuleAuto, _ r: Result<DonneesAuto, Error>) {
        enCours.remove(t)
        guard auto[t.rawValue].actif else { return }
        guard auto[t.rawValue].source == demande.source else { essaiAuto[t] = nil; return }     // réglage changé entre-temps
        switch r {
        case .success(let d): donneesAuto[t] = (d, Date()); composerAuto(t)
        case .failure(let e):
            let m = (e as? Erreur)?.description ?? (e is DecodingError ? Auto.vide.description : e.localizedDescription)
            if etatAuto[t]?.texte != m { noter("\(t.nom) : \(m)", erreur: true) }
            etatAuto[t] = (m, true)
        }
    }
    /// Source modifiée : on repart de zéro.
    func relancerAuto(_ t: TypeAuto) { donneesAuto[t] = nil; essaiAuto[t] = nil; etatAuto[t] = nil; actualiserAuto() }

    /// Pour les essais : pose des données sans réseau.
    func poserDonnees(_ t: TypeAuto, _ d: DonneesAuto, date: Date = Date()) { donneesAuto[t] = (d, date); essaiAuto[t] = Date(); composerAuto(t) }

    private func composerAuto(_ t: TypeAuto) {
        guard let d = donneesAuto[t] else { return }
        let c = auto[t.rawValue]
        guard c.numero.count == 3, c.numero.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(c.numero, radix: 16), (0x100...0x899).contains(n) else {
            etatAuto[t] = (tr("numéro de 100 à 899", "number from 100 to 899", "número de 100 a 899", "número de 100 a 899", "Nummer von 100 bis 899", "numero da 100 a 899"), true); return
        }
        if let a = pagesAuto[t], a != n { enleverAuto(t) }
        if service.pages[n] != nil, origine[n] != "#auto" || pagesAuto.contains(where: { $0.key != t && $0.value == n }) {
            etatAuto[t] = (tr("la page \(c.numero) est déjà prise", "page \(c.numero) is already used", "a página \(c.numero) já está ocupada", "la página \(c.numero) ya está ocupada", "Seite \(c.numero) ist schon belegt", "la pagina \(c.numero) è già in uso"), true); return
        }
        let liens = TypeAuto.allCases.filter { auto[$0.rawValue].actif }.compactMap { x in Int(auto[x.rawValue].numero, radix: 16).map { (numero: $0, nom: x.nom) } }
        let l = Auto.composer(t, d.donnees, numero: n, liens: liens, maj: d.date, maintenant: Date())
        guard !l.isEmpty else { etatAuto[t] = (Auto.vide.description, true); return }
        let anciennes = sous(n)
        if anciennes.map(\.code) == l.map(\.code) {
            for (a, p) in zip(anciennes, l) where a.rangees != p.rangees || a.extras != p.extras || a.jeu != p.jeu { poser(p) }
        } else { service.supprimer(n); l.forEach(service.ajouter); if page == n { iSous = 0 }; pagesChangees() }
        origine[n] = "#auto"; pagesAuto[t] = n
        let h = Emetteur.format("HH:mm", d.date)
        if etatAuto[t]?.erreur != false || etatAuto[t]?.texte.contains(h) != true { etatAuto[t] = (tr("à jour, \(h)", "updated \(h)", "atualizado, \(h)", "al día, \(h)", "Stand \(h)", "aggiornato, \(h)"), false) }
    }
    private func enleverAuto(_ t: TypeAuto) {
        guard let n = pagesAuto.removeValue(forKey: t) else { return }
        etatAuto[t] = nil
        guard origine[n] == "#auto" else { return }
        service.supprimer(n); origine[n] = nil; exclues.remove(n)
        if n == page { aller(numeros.first ?? 0x100) }
        pagesChangees()
    }

    // MARK: Session

    private struct Session: Codable {
        var pages: [SousPage], exclues: [Int], origine: [Int: String], nomService: String, horloge: Bool, lignes: Int, duree: Int
        var source: SourceImage, nomNDI: String, sortie: Sortie, auto: [ModuleAuto], page: Int
    }
    func enregistrerSession() {
        guard aEnregistrer, let u = fichierSession else { return }
        let s = Session(pages: service.pages.values.flatMap(\.values), exclues: Array(exclues), origine: origine, nomService: nomService, horloge: horloge, lignes: lignesParTrame, duree: dureeSousPage,
                        source: source == .video ? .barres : source, nomNDI: nomNDI, sortie: sortie, auto: auto, page: page)
        do {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(s).write(to: u, options: .atomic); aEnregistrer = false
        } catch {
            aEnregistrer = false                             // nouvel essai à la prochaine modification
            noter(tr("Sauvegarde automatique impossible : \(error.localizedDescription)", "Autosave failed: \(error.localizedDescription)", "Gravação automática impossível: \(error.localizedDescription)", "Guardado automático imposible: \(error.localizedDescription)", "Automatisches Sichern nicht möglich: \(error.localizedDescription)", "Salvataggio automatico non riuscito: \(error.localizedDescription)"), erreur: true)
        }
    }
    private func reprendreSession() -> Bool {
        guard let u = fichierSession, let d = try? Data(contentsOf: u) else { return false }
        guard let s = try? JSONDecoder().decode(Session.self, from: d) else {
            try? FileManager.default.moveItem(at: u, to: u.deletingPathExtension().appendingPathExtension("illisible-\(Int(Date().timeIntervalSince1970)).json"))
            noter(tr("Session précédente illisible, mise de côté.", "Previous session unreadable, set aside.", "Sessão anterior ilegível, posta de parte.", "Sesión anterior ilegible, apartada.", "Vorherige Sitzung unlesbar, beiseitegelegt.", "Sessione precedente illeggibile, messa da parte."), erreur: true); return false
        }
        s.pages.forEach(service.ajouter); exclues = Set(s.exclues); origine = s.origine
        nomService = s.nomService; horloge = s.horloge; lignesParTrame = s.lignes; dureeSousPage = s.duree
        nomNDI = s.nomNDI; source = s.source; sortie = s.sortie
        if s.auto.count == TypeAuto.allCases.count { auto = s.auto }
        for t in TypeAuto.allCases { if let n = Int(auto[t.rawValue].numero, radix: 16), origine[n] == "#auto" { pagesAuto[t] = n } }
        aller(service.pages[s.page] != nil ? s.page : numeros.first ?? 0x100)
        let n = numeros.count
        noter(tr("Session précédente reprise : \(n) pages.", "Previous session restored: \(n) pages.", "Sessão anterior retomada: \(n) páginas.", "Sesión anterior recuperada: \(n) páginas.", "Vorherige Sitzung wiederhergestellt: \(n) Seiten.", "Sessione precedente ripristinata: \(n) pagine."))
        return true
    }
}
