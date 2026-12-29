// Fenêtre de TXT-INJECT, dans le style de TXT-DIRECT.
import SwiftUI
import AVKit

@main
struct TXTInjectApp: App {
    @NSApplicationDelegateAdaptor(Delegue.self) var delegue
    @StateObject var m = Modele(session: Modele.sessionHabituelle)
    var body: some Scene {
        WindowGroup("TXT-INJECT") { Fenetre(m: m) }
            .windowStyle(.hiddenTitleBar).windowResizability(.contentMinSize).defaultSize(width: 1200, height: 900)
            .commands { CommandGroup(replacing: .newItem) {
                Button(tr("Ajouter des pages…", "Add pages…", "Adicionar páginas…", "Añadir páginas…", "Seiten hinzufügen…", "Aggiungi pagine…")) { m.ouvrirPages() }.keyboardShortcut("o")
                Button(tr("Enregistrer les pages…", "Save pages…", "Guardar as páginas…", "Guardar las páginas…", "Seiten sichern…", "Salva le pagine…")) { m.enregistrer() }.keyboardShortcut("s")
            } }
    }
}
final class Delegue: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) { TT.registerFont() }
    func applicationDidFinishLaunching(_ n: Notification) {
        // essais : TXI_CLICS="x1,y1,x2,y2;…" (points depuis le coin haut gauche) simule des glissements dans cette fenêtre
        guard let t = ProcessInfo.processInfo.environment["TXI_CLICS"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let w = NSApp.windows.first(where: { $0.frame.height > 500 }) else { return }
            for (i, g) in t.split(separator: ";").enumerated() {
                let v = g.split(separator: ",").compactMap { Double($0) }; guard v.count == 4 else { continue }
                let etapes: [(NSEvent.EventType, Double, Double)] = [(.leftMouseDown, v[0], v[1]), (.leftMouseDragged, v[2], v[3]), (.leftMouseUp, v[2], v[3])]
                for (k, e) in etapes.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.6 + Double(k) * 0.12) {
                        if let n = NSEvent.mouseEvent(with: e.0, location: NSPoint(x: e.1, y: w.frame.height - e.2), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: w.windowNumber, context: nil, eventNumber: i, clickCount: 1, pressure: 1) { w.sendEvent(n) }
                    }
                }
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

struct Fenetre: View {
    @ObservedObject var m: Modele
    @State private var ecoute: Any?
    var body: some View {
        VStack(spacing: 0) {
            BarreTitre(m: m)
            GeometryReader { g in
                let large = ((g.size.width - 48) / 2).rounded(.down)
                VStack(spacing: 14) {
                    barreDiffusion
                    HStack(alignment: .top, spacing: 16) {
                        EcranImage(m: m).frame(width: large)
                        EcranTeletexte(m: m).frame(width: large)
                    }.fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 0) {
                        onglets
                        Rectangle().fill(m.onglet.couleur).frame(height: 3)
                        contenu.padding(.top, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            }
            BarreBas(m: m)
        }
        .background(TT.black).background(WindowConfigurator()).ignoresSafeArea(edges: .top)
        .frame(minWidth: 1200, minHeight: 860).preferredColorScheme(.dark).tint(TT.cyan)
        .onAppear { if ecoute == nil { ecoute = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in MainActor.assumeIsolated { m.touche(e) } ? nil : e } } }
    }

    var barreDiffusion: some View {
        HStack(spacing: 12) {
            if m.enDiffusion {
                Button(tr("■ ARRETER", "■ STOP", "■ PARAR", "■ DETENER", "■ STOPP", "■ ARRESTA")) { m.arreter() }.buttonStyle(TTButtonStyle(bg: TT.red, fg: TT.white, size: 16)).keyboardShortcut(".", modifiers: .command)
                if m.sortie == .simulation {
                    TTText(tr("● DIFFUSION SIMULEE", "● SIMULATED BROADCAST", "● EMISSAO SIMULADA", "● EMISION SIMULADA", "● SIMULIERTE SENDUNG", "● TRASMISSIONE SIMULATA"), size: 15, color: TT.red)
                } else {
                    TTText(m.enLiaison ? tr("CONNEXION…", "CONNECTING…", "A LIGAR…", "CONECTANDO…", "VERBINDUNG…", "CONNESSIONE…") : tr("● EN DIFFUSION", "● ON AIR", "● EM EMISSAO", "● EN EMISION", "● AUF SENDUNG", "● IN ONDA"), size: 15, color: m.enLiaison ? TT.yellow : TT.red)
                    TTText(m.sortie.nom, size: 13, color: TT.dim)
                }
            } else {
                Button(tr("► DIFFUSER", "► BROADCAST", "► EMITIR", "► EMITIR", "► SENDEN", "► TRASMETTI")) { m.demarrer() }.buttonStyle(TTButtonStyle(bg: TT.green, size: 16)).disabled(!m.sortiePrete).keyboardShortcut("r", modifiers: .command)
                TTText(!m.messageSortie.isEmpty ? m.messageSortie : m.sortie == .simulation ? tr("Simulation : pour découvrir l'app sans matériel", "Simulation: explore the app without hardware", "Simulação: para descobrir a app sem equipamento", "Simulación: para descubrir la app sin equipo", "Simulation: die App ohne Hardware kennenlernen", "Simulazione: per scoprire l'app senza hardware")
                       : m.sortie.nom + (m.sortiePrete ? "" : m.sortie == .raspberry ? " : " + tr("indique son adresse dans l'onglet 5", "enter its address in tab 5", "indica o endereço no separador 5", "indica su dirección en la pestaña 5", "Adresse in Tab 5 eingeben", "indica il suo indirizzo nella scheda 5")
                       : " : " + Antenne.raison(m.boitiers == nil ? "PILOTE" : "ABSENT")), size: 13, color: m.messageSortie.isEmpty && m.sortiePrete ? TT.dim : TT.yellow).lineLimit(1)
            }
            Spacer(minLength: 0)
        }.frame(height: 28)
    }

    var onglets: some View {
        HStack(spacing: 6) {
            ForEach(Onglet.allCases) { o in
                let actif = o == m.onglet
                Button { m.onglet = o } label: {
                    HStack(spacing: 0) {
                        Text(" \(o.rawValue) ").foregroundStyle(TT.black).background(o.couleur)
                        Text(" " + ttUpper(o.titre) + " ").foregroundStyle(actif ? TT.black : o.couleur)
                    }.font(TT.font(15)).padding(.vertical, 4).padding(.trailing, 2)
                        .background(actif ? o.couleur : TT.panel).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder var contenu: some View {
        switch m.onglet {
        case .sortie: OngletSortie(m: m)
        case .editeur: OngletEditeur(m: m)
        case .teletexte: OngletTeletexte(m: m)
        case .journal: OngletJournal(m: m)
        case .parametres: OngletParametres(m: m)
        }
    }
}

// MARK: - Barres

struct BarreTitre: View {
    @ObservedObject var m: Modele
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            HStack(spacing: 0) {
                Color.clear.frame(width: 78)
                TTText("P" + (m.saisie.isEmpty ? Modele.nom(m.page) : m.saisie.padding(toLength: 3, withPad: "-", startingAt: 0)), size: 18, color: m.saisie.isEmpty ? TT.white : TT.yellow)
                TTText("  TXT-INJECT  ", size: 18, color: TT.cyan)
                TTText(Modele.nom(m.page), size: 18)
                if m.enDiffusion { TTText(m.sortie == .simulation ? tr("  ● SIMULATION", "  ● SIMULATION", "  ● SIMULACAO", "  ● SIMULACION", "  ● SIMULATION", "  ● SIMULAZIONE") : tr("  ● ANTENNE", "  ● ON AIR", "  ● NO AR", "  ● EN EL AIRE", "  ● AUF SENDUNG", "  ● IN ONDA"), size: 18, color: TT.red) }
                Spacer()
                TTText(ttUpper(Emetteur.format("EEE dd MMM", t.date)) + " ", size: 18)
                TTText(Emetteur.format("HH:mm:ss", t.date), size: 18, color: TT.yellow)
            }.padding(.trailing, 18).frame(height: 38).background(TT.black)
                .overlay(alignment: .bottom) { Rectangle().fill(TT.blue).frame(height: 3) }
        }
    }
}

struct BarreBas: View {
    @ObservedObject var m: Modele
    var body: some View {
        HStack(spacing: 0) {
            case_(tr("Sortie", "Output", "Saída", "Salida", "Ausgabe", "Uscita"), m.sortie == .simulation ? "SIMUL." : m.sortie == .raspberry ? "RASPI" : "SDI", TT.yellow)
            case_(tr("Durée", "Time", "Duração", "Duración", "Zeit", "Durata"), m.enDiffusion ? Modele.duree(Double(m.trames) / 50) : "—")
            case_(tr("Trames", "Fields", "Campos", "Campos", "Halbbilder", "Semiquadri"), m.enDiffusion ? "\(m.trames)" : "—")
            case_(tr("Paquets", "Packets", "Pacotes", "Paquetes", "Pakete", "Pacchetti"), m.enDiffusion ? "\(m.lignesEmises * 50) /s" : "—", m.enDiffusion ? TT.green : TT.white)
            case_(tr("Pages", "Pages", "Páginas", "Páginas", "Seiten", "Pagine"), "\(m.numeros.count - m.exclues.count)")
            case_(tr("Cycle", "Cycle", "Ciclo", "Ciclo", "Zyklus", "Ciclo"), m.cycle < 0.1 ? "< " + secondes(0.1) : secondes(m.cycle), m.cycle > 25 ? TT.yellow : TT.white)
        }.padding(.horizontal, 16).frame(height: 36).background(TT.black)
            .overlay(alignment: .top) { Rectangle().fill(TT.blue).frame(height: 3) }
    }
    func secondes(_ s: Double) -> String { String(format: "%.1f s", locale: appLang.locale, s) }
    func case_(_ l: String, _ v: String, _ c: Color = TT.white) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TTText(l, size: 11, color: TT.cyan, upper: true).lineLimit(1)
            TTText(v, size: 16, color: c).lineLimit(1).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3)
    }
}

// MARK: - Écrans

struct EcranImage: View {
    @ObservedObject var m: Modele
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TTLabel(text: tr("IMAGE", "PICTURE", "IMAGEM", "IMAGEN", "BILD", "IMMAGINE"), bg: TT.blue, fg: TT.white)
                TTText(m.source == .video ? m.nomVideo : m.source.nom, size: 13).lineLimit(1)
                Spacer(minLength: 4)
                if m.source == .video { Button(m.muet ? tr("SON COUPE", "MUTED", "SEM SOM", "SIN SONIDO", "TON AUS", "AUDIO DISATTIVATO") : tr("SON", "SOUND", "SOM", "SONIDO", "TON", "AUDIO")) { m.muet.toggle() }.buttonStyle(TTButtonStyle(bg: m.muet ? TT.red : TT.green, fg: m.muet ? TT.white : TT.black, size: 12)) }
            }.frame(height: 24)
            TTScreenFrame {
                switch m.source {
                case .barres: Barres()
                case .grille: Grille()
                case .noir: TT.black
                case .video: if let l = m.lecteur { VueVideo(lecteur: l) } else { message(tr("Pas de vidéo", "No video", "Sem vídeo", "Sin vídeo", "Kein Video", "Nessun video"), tr("Choisis un fichier dans l'onglet 1.", "Choose a file in tab 1.", "Escolhe um ficheiro no separador 1.", "Elige un archivo en la pestaña 1.", "Wähle eine Datei in Tab 1.", "Scegli un file nella scheda 1.")) }
                case .ndi:
                    if m.ndiRecu { VueImage(image: m.mire) } else {
                        message("NDI", !SourceNDI.presente ? tr("Bibliothèque NDI absente :\ninstalle NDI Tools.", "NDI library missing:\ninstall NDI Tools.", "Biblioteca NDI em falta:\ninstala NDI Tools.", "Falta la biblioteca NDI:\ninstala NDI Tools.", "NDI-Bibliothek fehlt:\nNDI Tools installieren.", "Libreria NDI assente:\ninstalla NDI Tools.")
                                : m.nomNDI.isEmpty ? tr("Choisis une source dans l'onglet 1.", "Choose a source in tab 1.", "Escolhe uma fonte no separador 1.", "Elige una fuente en la pestaña 1.", "Wähle eine Quelle in Tab 1.", "Scegli una sorgente nella scheda 1.")
                                : tr("En attente de", "Waiting for", "À espera de", "Esperando a", "Warten auf", "In attesa di") + "\n" + m.nomNDI)
                    }
                }
            }
            HStack(spacing: 8) { TTChip(text: "VBI", bg: TT.magenta, size: 13); VBIStrip(image: m.vbi, frame: 0).id(m.lang) }.frame(height: 56)
        }
    }
    func message(_ t: String, _ d: String) -> some View {
        VStack(spacing: 14) { TTDoubleHeight(text: ttUpper(t), size: 18); TTText(d, size: 13, color: TT.dim).multilineTextAlignment(.center) }.padding(30)
    }
}

struct VueVideo: NSViewRepresentable {
    let lecteur: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.controlsStyle = .none; v.player = lecteur; return v }
    func updateNSView(_ v: AVPlayerView, context: Context) { v.player = lecteur }
}

/// Affiche l'image courante 25 fois par seconde, comme elle partira vers la sortie.
struct VueImage: NSViewRepresentable {
    let image: ImageCourante
    final class Vue: NSView {
        var horloge: Timer?
        func lancer(_ i: ImageCourante) {
            wantsLayer = true; layer?.backgroundColor = .black; layer?.contentsGravity = .resizeAspect
            guard horloge == nil else { return }
            let h = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let x = i.lire() { self?.layer?.contents = x.0 } } }
            RunLoop.main.add(h, forMode: .common); horloge = h
        }
        override func viewWillMove(toWindow w: NSWindow?) { if w == nil { horloge?.invalidate(); horloge = nil } }
    }
    func makeNSView(context: Context) -> Vue { Vue() }
    func updateNSView(_ v: Vue, context: Context) { v.lancer(image) }
}

struct EcranTeletexte: View {
    @ObservedObject var m: Modele
    var edition: Bool { m.onglet == .editeur }
    var body: some View {
        let _ = (m.version, m.trames)
        let e = m.cellules()
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TTLabel(text: edition ? tr("EDITION", "EDITING", "EDICAO", "EDICION", "BEARBEITEN", "MODIFICA") : tr("TELETEXTE", "TELETEXT", "TELETEXTO", "TELETEXTO", "VIDEOTEXT", "TELETEXT"), bg: edition ? TT.green : TT.yellow)
                TTText(edition ? m.aideEditeur : m.enDiffusion ? tr("Reçu comme sur un téléviseur", "Received as on a TV set", "Recebido como num televisor", "Recibido como en un televisor", "Empfang wie am Fernseher", "Come su un televisore") : tr("Aperçu", "Preview", "Pré-visualização", "Vista previa", "Vorschau", "Anteprima"), size: 13, color: TT.dim).lineLimit(1)
                Spacer(minLength: 4)
                if m.enDiffusion && !edition { TTChip(text: m.recepteur.recue ? tr("RECUE", "RECEIVED", "RECEBIDA", "RECIBIDA", "EMPFANGEN", "RICEVUTA") : tr("RECHERCHE", "SEARCHING", "A PROCURAR", "BUSCANDO", "SUCHE", "RICERCA"), bg: m.recepteur.recue ? TT.green : TT.red, fg: m.recepteur.recue ? TT.black : TT.white, size: 12) }
                if m.sous(m.page).count > 1 {
                    let l = m.sous(m.page)
                    let i = m.enDiffusion && !edition ? l.firstIndex { $0.code == m.recepteur.code } ?? 0 : m.iSous
                    TTText("\(i + 1)/\(l.count)", size: 14, color: TT.cyan)
                }
            }.frame(height: 24)
            TTScreenFrame {
                TeletextScreen(cells: e?.cells, national: e?.jeu ?? 4, reveal: m.reveler || edition,
                               placeholder: e == nil ? tr("Page \(Modele.nom(m.page)) absente.\n\nTape un autre numéro\nou crée-la dans l'éditeur.", "Page \(Modele.nom(m.page)) not found.\n\nType another number\nor create it in the editor.", "Página \(Modele.nom(m.page)) inexistente.\n\nEscreve outro número\nou cria-a no editor.", "La página \(Modele.nom(m.page)) no existe.\n\nEscribe otro número\no créala en el editor.", "Seite \(Modele.nom(m.page)) fehlt.\n\nAndere Nummer eingeben\noder im Editor anlegen.", "Pagina \(Modele.nom(m.page)) assente.\n\nDigita un altro numero\no creala nell'editor.") : nil)
                if edition && e != nil { Curseur(m: m) }
            }
            HStack(spacing: 6) {
                Button("◄ P-") { m.pas(-1) }.buttonStyle(TTButtonStyle(bg: TT.red, fg: TT.white, size: 13))
                Button("P+ ►") { m.pas(1) }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13))
                Button(tr("◄ SOUS-P", "◄ SUB-P", "◄ SUBP", "◄ SUBP", "◄ UNTERS", "◄ SOTTOP")) { m.pasSous(-1) }.buttonStyle(TTButtonStyle(bg: TT.yellow, size: 13)).disabled(m.sous(m.page).count < 2 || m.enDiffusion && !edition)
                Button(tr("SOUS-P ►", "SUB-P ►", "SUBP ►", "SUBP ►", "UNTERS ►", "SOTTOP ►")) { m.pasSous(1) }.buttonStyle(TTButtonStyle(bg: TT.cyan, size: 13)).disabled(m.sous(m.page).count < 2 || m.enDiffusion && !edition)
                Spacer(minLength: 6)
                Button(tr("?REVELER", "?REVEAL", "?REVELAR", "?REVELAR", "?AUFDECKEN", "?RIVELA")) { m.reveler.toggle() }.buttonStyle(TTButtonStyle(bg: m.reveler ? TT.magenta : TT.panel, fg: m.reveler ? TT.black : TT.magenta, size: 13))
            }.frame(height: 28)
        }
    }
}

struct Curseur: View {
    @ObservedObject var m: Modele
    @State private var glisse: (a: (r: Int, c: Int), b: (r: Int, c: Int))?
    @State private var peint = false
    var body: some View {
        GeometryReader { g in
            let w = g.size.width / 40, h = g.size.height / 25
            if m.outil == .curseur {
                Rectangle().fill(.white.opacity(0.25)).overlay(Rectangle().stroke(TT.green, lineWidth: 2))
                    .frame(width: w, height: h).offset(x: w * CGFloat(m.curseur.c), y: h * CGFloat(m.curseur.r))
            } else if let s = glisse {
                let c1 = m.outil == .fond ? 0 : min(s.a.c, s.b.c), c2 = m.outil == .fond ? 39 : max(s.a.c, s.b.c), r1 = min(s.a.r, s.b.r), r2 = max(s.a.r, s.b.r)
                Rectangle().fill(ttPalette[Int(m.couleurPinceau)].opacity(0.35)).overlay(Rectangle().stroke(TT.white, lineWidth: 1))
                    .frame(width: w * CGFloat(c2 - c1 + 1), height: h * CGFloat(r2 - r1 + 1)).offset(x: w * CGFloat(c1), y: h * CGFloat(r1))
            }
            ZoneSouris(croix: m.outil != .curseur) { debut, p, etape in
                let b = position(p, w, h), fini = etape == .fin
                if m.outil == .curseur { m.placerCurseur(b); return }
                if m.outil == .ecrit { m.poserTexte(b); return }
                if m.outil == .image { m.deplacerImage(centre: b); return }
                if etape == .debut { peint = m.commencerTrait(b) }
                if peint {
                    if etape == .suite { m.suivreTrait(b) }
                    if fini { m.finirTrait(); peint = false }
                    return
                }
                glisse = (position(debut, w, h), b)
                if fini, let s = glisse { m.colorier(de: s.a, a: s.b); glisse = nil }
            }
        }
    }
    func position(_ p: CGPoint, _ w: CGFloat, _ h: CGFloat) -> (r: Int, c: Int) { (min(24, max(1, Int(p.y / h))), min(39, max(0, Int(p.x / w)))) }
}

/// Souris sur l'écran d'édition. Vue AppKit : la fenêtre se déplace par son fond et prendrait sinon les glissements.
struct ZoneSouris: NSViewRepresentable {
    var croix: Bool
    var action: (_ debut: CGPoint, _ position: CGPoint, _ etape: Etape) -> Void
    enum Etape { case debut, suite, fin }
    final class Vue: NSView {
        var croix = false, action: ((CGPoint, CGPoint, Etape) -> Void)?, debut = CGPoint.zero
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func resetCursorRects() { if croix { addCursorRect(bounds, cursor: .crosshair) } }
        private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
        override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(nil); debut = point(e); action?(debut, debut, .debut) }
        override func mouseDragged(with e: NSEvent) { action?(debut, point(e), .suite) }
        override func mouseUp(with e: NSEvent) { action?(debut, point(e), .fin) }
    }
    func makeNSView(context: Context) -> Vue { Vue() }
    func updateNSView(_ v: Vue, context: Context) {
        v.action = action
        if v.croix != croix { v.croix = croix; v.window?.invalidateCursorRects(for: v) }
    }
}

// MARK: - Onglets

struct Champ: View {
    @Binding var texte: String
    var invite = "", largeur: CGFloat = 200, couleur = TT.cyan
    var valider: () -> Void = {}
    var body: some View {
        TextField(invite, text: $texte).textFieldStyle(.plain).font(TT.font(14)).foregroundStyle(TT.white)
            .padding(6).frame(width: largeur).background(TT.panel).overlay(Rectangle().stroke(couleur.opacity(0.6), lineWidth: 1))
            .onSubmit { valider(); NSApp.keyWindow?.makeFirstResponder(nil) }
    }
}
/// Titre de colonne.
struct Rubrique<C: View>: View {
    let titre: String, couleur: Color
    @ViewBuilder var contenu: C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { TTText(titre, size: 13, color: couleur, upper: true); contenu }.frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct OngletSortie: View {
    @ObservedObject var m: Modele
    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            Rubrique(titre: tr("Où envoyer le signal", "Where to send the signal", "Para onde enviar o sinal", "Adónde enviar la señal", "Wohin mit dem Signal", "Dove inviare il segnale"), couleur: TT.cyan) {
                ForEach(Sortie.allCases) { s in
                    let actif = s == m.sortie
                    Button { m.sortie = s } label: {
                        HStack(spacing: 10) {
                            ZStack { Rectangle().stroke(TT.cyan, lineWidth: 2).frame(width: 14, height: 14); if actif { Rectangle().fill(TT.cyan).frame(width: 8, height: 8) } }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 10) { TTText(s.nom, size: 16); puce(m.etat(s)) }
                                TTText(s.detail, size: 12, color: TT.dim)
                            }
                            Spacer(minLength: 0)
                        }.padding(8).background(actif ? TT.blue.opacity(0.35) : TT.panel).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(m.enDiffusion && !actif)
                }
            }
            Rubrique(titre: tr("Image envoyée avec le télétexte", "Picture sent with the teletext", "Imagem enviada com o teletexto", "Imagen enviada con el teletexto", "Bild zum Videotext", "Immagine inviata con il teletext"), couleur: TT.cyan) {
                TTChoice(selection: $m.source, options: [(.barres, tr("Barres", "Bars", "Barras", "Barras", "Balken", "Barre")), (.grille, tr("Grille", "Grid", "Grelha", "Rejilla", "Gitter", "Griglia")), (.noir, tr("Noir", "Black", "Preto", "Negro", "Schwarz", "Nero"))])
                HStack(spacing: 8) {
                    TTChoice(selection: $m.source, options: [(.video, tr("Fichier vidéo", "Video file", "Ficheiro de vídeo", "Archivo de vídeo", "Videodatei", "File video"))])
                    Button(tr("CHOISIR…", "CHOOSE…", "ESCOLHER…", "ELEGIR…", "WAHLEN…", "SCEGLI…")) { m.ouvrirVideo() }.buttonStyle(TTButtonStyle(bg: TT.white, size: 13))
                    TTText(m.nomVideo.isEmpty ? tr("aucun fichier", "no file", "nenhum ficheiro", "ningún archivo", "keine Datei", "nessun file") : m.nomVideo, size: 12, color: TT.dim).lineLimit(1)
                }
                HStack(spacing: 8) {
                    TTChoice(selection: $m.source, options: [(.ndi, tr("Source NDI", "NDI source", "Fonte NDI", "Fuente NDI", "NDI-Quelle", "Sorgente NDI"))])
                    Menu {
                        ForEach(m.sourcesNDI, id: \.self) { n in Button(n) { m.nomNDI = n; m.source = .ndi } }
                        if m.sourcesNDI.isEmpty { Text(tr("Aucune source trouvée", "No source found", "Nenhuma fonte encontrada", "No se encontró ninguna fuente", "Keine Quelle gefunden", "Nessuna sorgente trovata")) }
                    } label: { Text(m.nomNDI.isEmpty ? tr("choisir…", "choose…", "escolher…", "elegir…", "wählen…", "scegli…") : m.nomNDI) }.frame(maxWidth: 300)
                }
                TTHint(text: tr("La vidéo démarre avec DIFFUSER et tourne en boucle.", "The video starts with BROADCAST and loops.", "O vídeo começa com EMITIR e repete-se.", "El vídeo empieza con EMITIR y se repite en bucle.", "Das Video startet mit SENDEN und läuft in Schleife.", "Il video parte con TRASMETTI e si ripete in continuo."))
                if m.sortie == .blackmagic { TTHint(text: tr("Image et télétexte en SDI, sans le son. Pour un téléviseur : convertisseur vers composite conservant le télétexte.", "Picture and teletext over SDI, without sound. For a TV set: a converter to composite that keeps the teletext.", "Imagem e teletexto em SDI, sem som. Para um televisor: conversor para composto que conserve o teletexto.", "Imagen y teletexto por SDI, sin sonido. Para un televisor: conversor a compuesto que conserve el teletexto.", "Bild und Videotext über SDI, ohne Ton. Für einen Fernseher: Composite-Wandler, der den Videotext erhält.", "Immagine e teletext in SDI, senza audio. Per un televisore: convertitore verso composito che conservi il teletext.")) }
                if m.sortie == .raspberry { TTHint(text: tr("Le Pi reçoit le télétexte seul : cette image reste sur le Mac. Son adresse se règle dans l'onglet 5.", "The Pi only receives the teletext: this picture stays on the Mac. Set its address in tab 5.", "O Pi só recebe o teletexto: esta imagem fica no Mac. O endereço define-se no separador 5.", "El Pi solo recibe el teletexto: esta imagen se queda en el Mac. Su dirección se ajusta en la pestaña 5.", "Der Pi erhält nur den Videotext: dieses Bild bleibt auf dem Mac. Adresse in Tab 5.", "Il Pi riceve solo il teletext: questa immagine resta sul Mac. Il suo indirizzo si imposta nella scheda 5.")) }
            }
        }.onAppear { if !m.enDiffusion { m.chercherBoitiers() }; m.chercherNDI() }
    }
    func puce(_ e: Modele.EtatSortie) -> some View {
        switch e {
        case .prete: return TTChip(text: tr("PRET", "READY", "PRONTO", "LISTO", "BEREIT", "PRONTO"), bg: TT.green, size: 13)
        case .aRegler: return TTChip(text: tr("A REGLER", "TO SET UP", "A DEFINIR", "POR AJUSTAR", "EINRICHTEN", "DA IMPOSTARE"), bg: TT.yellow, size: 13)
        case .absente: return TTChip(text: tr("NON DETECTE", "NOT DETECTED", "NAO DETETADO", "NO DETECTADO", "NICHT ERKANNT", "NON RILEVATO"), bg: TT.red, fg: TT.white, size: 13)
        }
    }
}

struct OngletParametres: View {
    @ObservedObject var m: Modele
    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            VStack(alignment: .leading, spacing: 10) {
                TTText(tr("Langue", "Language", "Idioma", "Idioma", "Sprache", "Lingua"), size: 13, color: TT.red, upper: true)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Lang.allCases) { l in
                        Button { m.lang = l } label: { Text(ttUpper(l.label)).frame(width: 110, alignment: .leading) }
                            .buttonStyle(TTButtonStyle(bg: m.lang == l ? TT.red : TT.panel, fg: m.lang == l ? TT.black : TT.red, size: 13))
                    }
                }
            }.fixedSize()
            Rubrique(titre: tr("Signal", "Signal", "Sinal", "Señal", "Signal", "Segnale"), couleur: TT.red) {
                reglage(tr("Lignes par trame", "Lines per field", "Linhas por campo", "Líneas por campo", "Zeilen pro Halbbild", "Righe per semiquadro")) { TTChoice(selection: $m.lignesParTrame, options: [(4, "4"), (8, "8"), (12, "12"), (16, "16")], color: TT.red).disabled(m.enDiffusion) }
                reglage(tr("Sous-page affichée", "Subpage shown for", "Duração da subpágina", "Duración de subpágina", "Unterseite sichtbar", "Sottopagina visibile per")) { TTChoice(selection: $m.dureeSousPage, options: [(4, "4 s"), (8, "8 s"), (15, "15 s"), (30, "30 s")], color: TT.red) }
                TTHint(text: tr("Moins de lignes : pages plus lentes à arriver. Se règle à l'arrêt.", "Fewer lines: pages take longer to arrive. Set while stopped.", "Menos linhas: as páginas demoram mais a chegar. Ajusta-se com a emissão parada.", "Menos líneas: las páginas tardan más en llegar. Se ajusta con la emisión detenida.", "Weniger Zeilen: Seiten kommen langsamer an. Nur im Stillstand einstellbar.", "Meno righe: pagine più lente ad arrivare. Si imposta a trasmissione ferma."))
            }
            Rubrique(titre: tr("Service", "Service", "Serviço", "Servicio", "Dienst", "Servizio"), couleur: TT.red) {
                reglage(tr("Nom du service", "Service name", "Nome do serviço", "Nombre del servicio", "Name des Dienstes", "Nome del servizio")) { Champ(texte: $m.nomService, couleur: TT.red) }
                reglage(tr("Adresse du Pi", "Pi address", "Endereço do Pi", "Dirección del Pi", "Adresse des Pi", "Indirizzo del Pi")) { Champ(texte: $m.adressePi, invite: "pi@192.168.1.50", couleur: TT.red); Button(tr("ESSAYER", "TEST", "TESTAR", "PROBAR", "TESTEN", "PROVA")) { m.essayerPi() }.buttonStyle(TTButtonStyle(bg: TT.white, size: 13)).disabled(m.enDiffusion) }
                reglage(tr("Modèle du Pi", "Pi model", "Modelo do Pi", "Modelo del Pi", "Pi-Modell", "Modello del Pi")) {
                    Menu(m.modelePi.nom) { ForEach(ModelePi.allCases) { p in Button(p.nom) { m.modelePi = p; m.essaiPi = "" } } }.frame(width: 200).disabled(m.enDiffusion)
                }
                if m.essaiPi.isEmpty { TTHint(text: m.modelePi.aide) } else { TTHint(text: m.essaiPi, color: TT.yellow) }
                TTCheck(isOn: $m.horloge, label: tr("Heure du Mac dans l'en-tête", "Mac time in the header", "Hora do Mac no cabeçalho", "Hora del Mac en la cabecera", "Uhrzeit des Mac in der Kopfzeile", "Ora del Mac nell'intestazione"), color: TT.red)
            }
        }
    }
    func reglage<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { HStack { TTText(t, size: 13).frame(width: 170, alignment: .leading); c() } }
}

/// Pages à gauche, contenu automatique à droite.
struct OngletTeletexte: View {
    @ObservedObject var m: Modele
    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            ListePages(m: m).frame(maxWidth: .infinity, alignment: .topLeading)
            ContenuAuto(m: m).frame(width: 390, alignment: .topLeading)
        }
    }
}

struct ListePages: View {
    @ObservedObject var m: Modele
    var body: some View {
        let _ = m.version
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button(tr("+ AJOUTER .T42 / .TTI…", "+ ADD .T42 / .TTI…", "+ ADICIONAR .T42 / .TTI…", "+ ANADIR .T42 / .TTI…", "+ .T42 / .TTI LADEN…", "+ AGGIUNGI .T42 / .TTI…")) { m.ouvrirPages() }.buttonStyle(TTButtonStyle(bg: TT.yellow, size: 13))
                Button(tr("ENREGISTRER TOUT…", "SAVE ALL…", "GUARDAR TUDO…", "GUARDAR TODO…", "ALLES SICHERN…", "SALVA TUTTO…")) { m.enregistrer() }.buttonStyle(TTButtonStyle(bg: TT.white, size: 13)).disabled(m.numeros.isEmpty)
                Button(tr("TOUT RETIRER…", "REMOVE ALL…", "RETIRAR TUDO…", "QUITAR TODO…", "ALLE ENTFERNEN…", "RIMUOVI TUTTO…")) { m.toutRetirer() }.buttonStyle(TTButtonStyle(bg: TT.panel, fg: TT.red, size: 13)).disabled(m.numeros.isEmpty)
                TTText(tr("Case cochée = page diffusée", "Ticked = page broadcast", "Marcada = página emitida", "Marcada = página emitida", "Angekreuzt = wird gesendet", "Casella spuntata = pagina trasmessa"), size: 12, color: TT.dim)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 6) {
                    ForEach(m.numeros, id: \.self) { n in
                        let actif = n == m.page, on = !m.exclues.contains(n)
                        HStack(spacing: 8) {
                            TTCheck(isOn: Binding(get: { on }, set: { _ in m.basculer(n) }), label: "", color: TT.yellow).fixedSize()
                            Button { m.aller(n) } label: {
                                HStack(spacing: 8) {
                                    TTText(Modele.nom(n), size: 16, color: TT.yellow)
                                    VStack(alignment: .leading, spacing: 2) {
                                        TTText(m.titre(n), size: 12, color: on ? TT.white : TT.dim).lineLimit(1)
                                        TTText(m.nomOrigine(m.origine[n] ?? "") + (m.sous(n).count > 1 ? tr(" · \(m.sous(n).count) sous-pages", " · \(m.sous(n).count) subpages", " · \(m.sous(n).count) subpáginas", " · \(m.sous(n).count) subpáginas", " · \(m.sous(n).count) Unterseiten", " · \(m.sous(n).count) sottopagine") : ""), size: 10, color: TT.dim).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button("×") { m.retirer(n) }.buttonStyle(.plain).font(TT.font(16)).foregroundStyle(TT.red).help(tr("Retirer de la liste", "Remove from the list", "Retirar da lista", "Quitar de la lista", "Aus der Liste entfernen", "Rimuovi dall'elenco"))
                        }.padding(6).background(actif ? TT.blue.opacity(0.35) : TT.panel)
                    }
                }
            }.scrollIndicators(.automatic)
        }
    }
}

struct OngletEditeur: View {
    @ObservedObject var m: Modele
    var noms: [String] { [tr("Noir", "Black", "Preto", "Negro", "Schwarz", "Nero"), tr("Rouge", "Red", "Vermelho", "Rojo", "Rot", "Rosso"), tr("Vert", "Green", "Verde", "Verde", "Grün", "Verde"), tr("Jaune", "Yellow", "Amarelo", "Amarillo", "Gelb", "Giallo"), tr("Bleu", "Blue", "Azul", "Azul", "Blau", "Blu"), tr("Magenta", "Magenta", "Magenta", "Magenta", "Magenta", "Magenta"), tr("Cyan", "Cyan", "Ciano", "Cian", "Cyan", "Ciano"), tr("Blanc", "White", "Branco", "Blanco", "Weiß", "Bianco")] }
    var body: some View {
        let _ = m.version
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Button(tr("+ PAGE", "+ PAGE", "+ PAGINA", "+ PAGINA", "+ SEITE", "+ PAGINA")) { m.proposerPage(copie: false) }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13))
                    Group {
                    Button(tr("DUPLIQUER", "DUPLICATE", "DUPLICAR", "DUPLICAR", "DUPLIZIEREN", "DUPLICA")) { m.proposerPage(copie: true) }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13))
                    Button(tr("IMAGE…", "PICTURE…", "IMAGEM…", "IMAGEN…", "BILD…", "IMMAGINE…")) { m.ouvrirImage() }.buttonStyle(TTButtonStyle(bg: TT.cyan, size: 13))
                    Button(tr("+ SOUS-PAGE", "+ SUBPAGE", "+ SUBPAGINA", "+ SUBPAGINA", "+ UNTERSEITE", "+ SOTTOPAGINA")) { m.nouvelleSousPage() }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13))
                    Button(tr("ANNULER", "UNDO", "ANULAR", "DESHACER", "ZURUCK", "ANNULLA")) { m.annuler() }.buttonStyle(TTButtonStyle(bg: TT.white, size: 13)).disabled(!m.peutAnnuler)
                    Button(tr("VIDER LA LIGNE", "CLEAR ROW", "LIMPAR LINHA", "VACIAR LINEA", "ZEILE LEEREN", "SVUOTA RIGA")) { m.effacerRangee() }.buttonStyle(TTButtonStyle(bg: TT.red, fg: TT.white, size: 13))
                    }.disabled(m.courante == nil)
                }
                Group {
                HStack(spacing: 5) {
                    TTText(tr("Souris", "Mouse", "Rato", "Ratón", "Maus", "Mouse"), size: 12, color: TT.green).frame(width: 74, alignment: .leading)
                    TTChoice(selection: $m.outil, options: [(.curseur, tr("Curseur", "Cursor", "Cursor", "Cursor", "Cursor", "Cursore")), (.texte, tr("Colorier", "Paint", "Pintar", "Pintar", "Malen", "Colora")), (.fond, tr("Fond", "Fill", "Fundo", "Fondo", "Grund", "Sfondo")), (.ecrit, tr("Texte", "Text", "Texto", "Texto", "Text", "Testo")), (.gomme, tr("Gomme", "Eraser", "Borracha", "Goma", "Radierer", "Gomma"))], color: TT.green)
                }.onChange(of: m.outil) { _, o in m.infoEditeur = ""; if o != .texte && o != .fond && m.couleurPinceau == 0 { m.couleurPinceau = 7 } }
                palette
                HStack(spacing: 5) {
                    TTText(tr("Effets", "Effects", "Efeitos", "Efectos", "Effekte", "Effetti"), size: 12, color: TT.green).frame(width: 74, alignment: .leading)
                    effet(tr("DOUBLE", "DOUBLE", "DUPLA", "DOBLE", "DOPPELT", "DOPPIA"), 0x0D); effet(tr("CLIGNOTE", "FLASH", "PISCAR", "PARPADEO", "BLINKEN", "LAMPEGGIA"), 0x08); effet(tr("MASQUE", "CONCEAL", "OCULTO", "OCULTO", "VERDECKT", "NASCOSTO"), 0x18)
                }
                HStack(spacing: 5) {
                    TTText("Fastext", size: 12, color: TT.green).frame(width: 74, alignment: .leading)
                    ForEach(0..<4, id: \.self) { i in Champ(texte: $m.liensTexte[i], invite: "---", largeur: 58, couleur: [TT.red, TT.green, TT.yellow, TT.cyan][i]) { m.validerLiens() } }
                    Button(tr("VALIDER", "APPLY", "APLICAR", "APLICAR", "OK", "APPLICA")) { m.validerLiens(); NSApp.keyWindow?.makeFirstResponder(nil) }.buttonStyle(TTButtonStyle(bg: TT.panel, fg: TT.white, size: 12))
                    Button(tr("REMPLIR", "FILL IN", "PREENCHER", "RELLENAR", "AUSFULLEN", "COMPILA")) { NSApp.keyWindow?.makeFirstResponder(nil); m.remplirLiens() }.buttonStyle(TTButtonStyle(bg: TT.green, size: 12)).disabled(!m.peutRemplirLiens)
                        .help(tr("Complète les liens vides et écrit leurs noms sur la ligne 24", "Fills the empty links and writes their names on row 24", "Preenche as ligações vazias e escreve os nomes na linha 24", "Rellena los enlaces vacíos y escribe sus nombres en la línea 24", "Füllt leere Links und schreibt ihre Namen in Zeile 24", "Completa i link vuoti e scrive i loro nomi sulla riga 24"))
                }
                }.disabled(m.courante == nil)
            }.frame(width: 612, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 8) {
                if m.creation != nil { PanneauCreation(m: m) } else { Group { if m.outil == .ecrit { panneauTexte } else if m.outil == .image { PanneauImage(m: m) } else { pave } }.disabled(m.courante == nil) }
            }.frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
    @ViewBuilder var pave: some View {
                TTText(tr("Pavé mosaïque", "Mosaic pad", "Bloco de mosaico", "Bloque de mosaico", "Mosaikblock", "Tastierino mosaico"), size: 13, color: TT.green, upper: true)
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 3) { ForEach(0..<3, id: \.self) { r in HStack(spacing: 3) { ForEach(0..<2, id: \.self) { c in
                        let i = r * 2 + c, plein = m.octetPave & [0x01, 0x02, 0x04, 0x08, 0x10, 0x40][i] != 0
                        Button { m.basculerPave(i) } label: { Rectangle().fill(plein ? ttPalette[Int(m.couleurPinceau)] : TT.panel).frame(width: 34, height: 28).overlay(Rectangle().stroke(TT.dim, lineWidth: 1)) }.buttonStyle(.plain)
                    } } } }
                    VStack(alignment: .leading, spacing: 7) {
                        TTText(tr("Ligne \(m.curseur.r) · colonne \(m.curseur.c)", "Row \(m.curseur.r) · column \(m.curseur.c)", "Linha \(m.curseur.r) · coluna \(m.curseur.c)", "Línea \(m.curseur.r) · columna \(m.curseur.c)", "Zeile \(m.curseur.r) · Spalte \(m.curseur.c)", "Riga \(m.curseur.r) · colonna \(m.curseur.c)"), size: 13)
                        TTHint(text: tr("Couleur : change le mot sous le curseur et le texte que tu tapes.", "Colour: changes the word under the cursor and the text you type.", "Cor: muda a palavra sob o cursor e o texto que escreves.", "Color: cambia la palabra bajo el cursor y el texto que escribes.", "Farbe: ändert das Wort unter dem Cursor und den Text, den du tippst.", "Colore: cambia la parola sotto il cursore e il testo che digiti."))
                        TTHint(text: tr("Pavé : dessine dans la case, avec la même couleur.", "Pad: draws in the cell, with the same colour.", "Bloco: desenha na célula, com a mesma cor.", "Bloque: dibuja en la celda, con el mismo color.", "Block: zeichnet in der Zelle, in derselben Farbe.", "Tastierino: disegna nella casella, con lo stesso colore."))
                        TTHint(text: tr("Effets : du mot sous le curseur à la fin de la ligne ; reclique pour enlever.", "Effects: from the word under the cursor to the end of the row; click again to remove.", "Efeitos: da palavra sob o cursor ao fim da linha; clica de novo para retirar.", "Efectos: de la palabra bajo el cursor al final de la línea; vuelve a hacer clic para quitar.", "Effekte: vom Wort unter dem Cursor bis zum Zeilenende; erneut klicken zum Entfernen.", "Effetti: dalla parola sotto il cursore a fine riga; clicca di nuovo per togliere."))
                    }
                }
    }
    @ViewBuilder var panneauTexte: some View {
        TTText(tr("Texte à poser", "Text to place", "Texto a colocar", "Texto a colocar", "Text einsetzen", "Testo da inserire"), size: 13, color: TT.green, upper: true)
        Champ(texte: $m.texte, invite: tr("Ton texte ici", "Your text here", "O teu texto aqui", "Tu texto aquí", "Dein Text hier", "Il tuo testo qui"), largeur: 510, couleur: TT.green) { m.terminerTexte() }
        TTChoice(selection: $m.taille, options: Taille.allCases.map { ($0, $0.nom) }, color: TT.green)
        TTHint(text: m.taille == .normale ? tr("1 ligne de haut.", "1 row high.", "1 linha de altura.", "1 línea de alto.", "1 Zeile hoch.", "Alto 1 riga.")
               : m.taille == .haute ? tr("Double hauteur du télétexte, 2 lignes.", "Teletext double height, 2 rows.", "Altura dupla do teletexto, 2 linhas.", "Doble altura del teletexto, 2 líneas.", "Doppelte Höhe des Videotexts, 2 Zeilen.", "Doppia altezza del teletext, 2 righe.")
               : m.taille == .grande ? tr("Capitales en mosaïque, 2 lignes, 19 lettres de large.", "Mosaic capitals, 2 rows, 19 letters wide.", "Maiúsculas em mosaico, 2 linhas, 19 letras de largura.", "Mayúsculas en mosaico, 2 líneas, 19 letras de ancho.", "Großbuchstaben als Mosaik, 2 Zeilen, 19 Zeichen breit.", "Maiuscole in mosaico, 2 righe, 19 lettere in larghezza.")
               : m.taille == .tresGrande ? tr("En mosaïque, 3 ou 4 lignes, 13 lettres de large.", "Mosaic, 3 or 4 rows, 13 letters wide.", "Em mosaico, 3 ou 4 linhas, 13 letras de largura.", "En mosaico, 3 o 4 líneas, 13 letras de ancho.", "Als Mosaik, 3 oder 4 Zeilen, 13 Zeichen breit.", "In mosaico, 3 o 4 righe, 13 lettere in larghezza.")
               : tr("En mosaïque, 5 à 7 lignes, 6 lettres de large.", "Mosaic, 5 to 7 rows, 6 letters wide.", "Em mosaico, 5 a 7 linhas, 6 letras de largura.", "En mosaico, de 5 a 7 líneas, 6 letras de ancho.", "Als Mosaik, 5 bis 7 Zeilen, 6 Zeichen breit.", "In mosaico, da 5 a 7 righe, 6 lettere in larghezza."))
        HStack(spacing: 6) {
            Button(tr("TERMINER", "DONE", "TERMINAR", "TERMINAR", "FERTIG", "FINE")) { m.terminerTexte() }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13)).disabled(m.pose == nil)
            Button(tr("ENLEVER", "REMOVE", "RETIRAR", "QUITAR", "ENTFERNEN", "RIMUOVI")) { m.annuler() }.buttonStyle(TTButtonStyle(bg: TT.red, fg: TT.white, size: 13)).disabled(m.pose == nil)
        }
    }
    /// Une seule palette pour tous les outils. Le noir efface (Colorier) ou enlève le fond (Fond).
    var palette: some View {
        let sert = m.outil != .gomme && (m.outil != .image || m.reglagesImage.style == .uneCouleur)
        let noir = m.outil == .texte || m.outil == .fond
        return HStack(spacing: 5) {
            TTText(tr("Couleur", "Colour", "Cor", "Color", "Farbe", "Colore"), size: 12, color: TT.green).frame(width: 74, alignment: .leading)
            ForEach([1, 2, 3, 4, 5, 6, 7, 0], id: \.self) { i in
                let choisie = sert && Int(m.couleurPinceau) == i
                Button { m.choisirCouleur(UInt8(i)) } label: {
                    Rectangle().fill(ttPalette[i]).frame(width: 40, height: 26)
                        .overlay { if i == 0 { TTText("×", size: 14, color: TT.white) } }
                        .overlay(Rectangle().inset(by: 3).stroke(TT.black, lineWidth: choisie ? 2 : 0))
                        .overlay(Rectangle().stroke(choisie ? TT.white : TT.dim.opacity(0.5), lineWidth: choisie ? 4 : 1))
                }.buttonStyle(.plain).disabled(!sert || i == 0 && !noir).opacity(!sert || i == 0 && !noir ? 0.25 : 1)
                    .help(i == 0 ? (m.outil == .fond ? tr("Sans fond", "No background", "Sem fundo", "Sin fondo", "Ohne Hintergrund", "Senza sfondo") : tr("Effacer", "Erase", "Apagar", "Borrar", "Löschen", "Cancella")) : noms[i])
            }
        }
    }
    func effet(_ t: String, _ c: UInt8) -> some View { Button(t) { m.basculerEffet(c) }.buttonStyle(TTButtonStyle(bg: TT.panel, fg: TT.white, size: 12)) }
}

/// Réglages de l'image posée ; la page se met à jour à chaque changement.
struct PanneauImage: View {
    @ObservedObject var m: Modele
    var body: some View {
        HStack(spacing: 10) {
            TTText(tr("Image en télétexte", "Picture as teletext", "Imagem em teletexto", "Imagen en teletexto", "Bild als Videotext", "Immagine in teletext"), size: 13, color: TT.green, upper: true)
            TTText(m.nomImage, size: 12, color: TT.dim).lineLimit(1)
        }
        TTChoice(selection: $m.reglagesImage.style, options: StyleImage.allCases.map { ($0, $0.nom) }, color: TT.green)
        TTChoice(selection: $m.reglagesImage.grandeur, options: GrandeurImage.allCases.map { ($0, $0.nom) }, color: TT.green)
        HStack(spacing: 10) {
            TTText(tr("Luminosité", "Brightness", "Luminosidade", "Brillo", "Helligkeit", "Luminosità"), size: 13)
            Slider(value: $m.reglagesImage.luminosite, in: -1...1).tint(TT.green).frame(width: 170)
            TTCheck(isOn: $m.reglagesImage.inverser, label: tr("Inverser", "Invert", "Inverter", "Invertir", "Umkehren", "Inverti")).fixedSize()
        }
        TTHint(text: tr("Dessin : couleurs nettes. Photo : trame de points.", "Drawing: clean colours. Photo: dot pattern.", "Desenho: cores nítidas. Foto: trama de pontos.", "Dibujo: colores nítidos. Foto: trama de puntos.", "Zeichnung: klare Farben. Foto: Punktraster.", "Disegno: colori netti. Foto: retino di punti."))
        HStack(spacing: 6) {
            Button(tr("TERMINER", "DONE", "TERMINAR", "TERMINAR", "FERTIG", "FINE")) { m.terminerImage() }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13))
            Button(tr("ENLEVER", "REMOVE", "RETIRAR", "QUITAR", "ENTFERNEN", "RIMUOVI")) { m.annuler(); m.terminerImage() }.buttonStyle(TTButtonStyle(bg: TT.red, fg: TT.white, size: 13)).disabled(m.pose == nil)
            Button(tr("AUTRE IMAGE…", "OTHER PICTURE…", "OUTRA IMAGEM…", "OTRA IMAGEN…", "ANDERES BILD…", "ALTRA IMMAGINE…")) { m.ouvrirImage() }.buttonStyle(TTButtonStyle(bg: TT.white, size: 13))
        }
    }
}

/// Choix du numéro d'une page vierge ou d'une copie.
struct PanneauCreation: View {
    @ObservedObject var m: Modele
    @FocusState private var saisie: Bool
    var body: some View {
        let copie = m.creation == .copie, choix = m.numeroChoisi, source = Modele.nom(m.page)
        TTText(copie ? tr("Dupliquer la page \(source)", "Duplicate page \(source)", "Duplicar a página \(source)", "Duplicar la página \(source)", "Seite \(source) duplizieren", "Duplica la pagina \(source)")
               : tr("Nouvelle page vierge", "New blank page", "Nova página vazia", "Nueva página en blanco", "Neue leere Seite", "Nuova pagina vuota"), size: 13, color: TT.green, upper: true)
        HStack(spacing: 12) {
            TTText(tr("Numéro de la page", "Page number", "Número da página", "Número de página", "Seitennummer", "Numero della pagina"), size: 13)
            TextField("---", text: $m.numeroVoulu).textFieldStyle(.plain).font(TT.font(20)).foregroundStyle(TT.yellow)
                .padding(6).frame(width: 64).background(TT.panel).overlay(Rectangle().stroke(choix.numero == nil ? TT.red : TT.green, lineWidth: 1))
                .focused($saisie).onSubmit { m.validerCreation() }.onExitCommand { m.creation = nil }
        }
        TTHint(text: !choix.refus.isEmpty ? choix.refus
               : copie ? tr("Tout est copié : textes, couleurs, sous-pages et liens Fastext.", "Everything is copied: text, colours, subpages and Fastext links.", "Tudo é copiado: textos, cores, subpáginas e ligações Fastext.", "Se copia todo: textos, colores, subpáginas y enlaces Fastext.", "Alles wird kopiert: Texte, Farben, Unterseiten und Fastext-Links.", "Viene copiato tutto: testi, colori, sottopagine e link Fastext.")
               : tr("Numéro libre. La page sera entièrement vide.", "Number available. The page will be completely empty.", "Número livre. A página ficará totalmente vazia.", "Número libre. La página estará totalmente vacía.", "Nummer frei. Die Seite ist ganz leer.", "Numero libero. La pagina sarà completamente vuota."), color: choix.numero == nil ? TT.yellow : TT.dim)
        HStack(spacing: 6) {
            Button(copie ? tr("DUPLIQUER", "DUPLICATE", "DUPLICAR", "DUPLICAR", "DUPLIZIEREN", "DUPLICA") : tr("CREER", "CREATE", "CRIAR", "CREAR", "ANLEGEN", "CREA")) { m.validerCreation() }.buttonStyle(TTButtonStyle(bg: TT.green, size: 13)).disabled(choix.numero == nil)
            Button(tr("FERMER", "CLOSE", "FECHAR", "CERRAR", "SCHLIESSEN", "CHIUDI")) { m.creation = nil }.buttonStyle(TTButtonStyle(bg: TT.panel, fg: TT.white, size: 13))
        }.onAppear { saisie = true }
    }
}

struct ContenuAuto: View {
    @ObservedObject var m: Modele
    @State private var sousTitres = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TTChoice(selection: $sousTitres, options: [(false, tr("Pages automatiques", "Automatic pages", "Páginas automáticas", "Páginas automáticas", "Automatik-Seiten", "Pagine automatiche")), (true, tr("Sous-titres", "Subtitles", "Legendas", "Subtítulos", "Untertitel", "Sottotitoli"))], color: TT.yellow)
            if sousTitres { srt } else { ForEach(TypeAuto.allCases, id: \.self) { LigneAuto(m: m, t: $0) } }
        }.onAppear { sousTitres = !m.nomSRT.isEmpty }
    }
    var srt: some View {
        VStack(alignment: .leading, spacing: 14) {
            Rubrique(titre: tr("Sous-titres (page 888)", "Subtitles (page 888)", "Legendas (página 888)", "Subtítulos (página 888)", "Untertitel (Seite 888)", "Sottotitoli (pagina 888)"), couleur: TT.yellow) {
                HStack(spacing: 8) {
                    Button(tr("CHOISIR UN .SRT…", "CHOOSE AN .SRT…", "ESCOLHER UM .SRT…", "ELEGIR UN .SRT…", ".SRT WAHLEN…", "SCEGLI UN .SRT…")) { m.ouvrirSRT() }.buttonStyle(TTButtonStyle(bg: TT.yellow, size: 13))
                    TTText(m.nomSRT.isEmpty ? tr("aucun fichier", "no file", "nenhum ficheiro", "ningún archivo", "keine Datei", "nessun file") : tr("\(m.nomSRT) · \(m.sousTitres.count) sous-titres", "\(m.nomSRT) · \(m.sousTitres.count) subtitles", "\(m.nomSRT) · \(m.sousTitres.count) legendas", "\(m.nomSRT) · \(m.sousTitres.count) subtítulos", "\(m.nomSRT) · \(m.sousTitres.count) Untertitel", "\(m.nomSRT) · \(m.sousTitres.count) sottotitoli"), size: 12, color: TT.dim).lineLimit(1)
                }
                if !m.nomSRT.isEmpty { Button(tr("VOIR LA PAGE 888", "VIEW PAGE 888", "VER A PAGINA 888", "VER LA PAGINA 888", "SEITE 888 ZEIGEN", "VEDI LA PAGINA 888")) { m.aller(0x888) }.buttonStyle(TTButtonStyle(bg: TT.panel, fg: TT.white, size: 13)) }
                TTText(m.sousTitreCourant ?? (m.enDiffusion && !m.nomSRT.isEmpty ? tr("(aucun sous-titre en ce moment)", "(no subtitle right now)", "(nenhuma legenda neste momento)", "(ningún subtítulo en este momento)", "(gerade kein Untertitel)", "(nessun sottotitolo in questo momento)") : ""), size: 13, color: TT.yellow).lineLimit(2)
                TTHint(text: tr("Le minutage commence quand tu cliques sur DIFFUSER.", "Timing starts when you click BROADCAST.", "O tempo começa a contar quando clicas em EMITIR.", "El tiempo empieza al hacer clic en EMITIR.", "Die Zeit läuft ab dem Klick auf SENDEN.", "I tempi partono quando clicchi su TRASMETTI."))
            }
        }
    }
}
struct LigneAuto: View {
    @ObservedObject var m: Modele
    let t: TypeAuto
    @State private var source = ""
    @State private var numero = ""
    var body: some View {
        let e = m.etatAuto[t]
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                TTCheck(isOn: Binding(get: { m.auto[t.rawValue].actif }, set: { m.auto[t.rawValue].actif = $0; valider(force: true) }), label: t.nom, color: TT.yellow).frame(width: 125, alignment: .leading)
                Champ(texte: $numero, invite: "100", largeur: 46, couleur: TT.yellow) { valider() }
                Champ(texte: $source, invite: t.invite, largeur: 172, couleur: TT.yellow) { valider() }
                Button("↻") { valider(force: true) }.buttonStyle(TTButtonStyle(bg: TT.panel, fg: TT.yellow, size: 13)).disabled(!m.auto[t.rawValue].actif)
            }
            TTText(e?.texte ?? " ", size: 11, color: e?.erreur == true ? TT.red : TT.green).lineLimit(1).padding(.leading, 24)
        }.onAppear { source = m.auto[t.rawValue].source; numero = m.auto[t.rawValue].numero }
    }
    func valider(force: Bool = false) {
        let c = m.auto[t.rawValue], change = c.source != source
        if change || c.numero != numero { m.auto[t.rawValue].source = source; m.auto[t.rawValue].numero = numero }
        if change || force { m.relancerAuto(t) } else { m.actualiserAuto() }
    }
}

struct OngletJournal: View {
    @ObservedObject var m: Modele
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(m.journal.reversed()) { l in
                    HStack(alignment: .top, spacing: 10) {
                        TTText(Emetteur.format("HH:mm:ss", l.date), size: 12, color: TT.cyan)
                        TTText(l.texte, size: 12, color: l.erreur ? TT.red : TT.white)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
        }.background(TT.panel)
    }
}
