// Sorties réelles : Raspberry Pi (par SSH) et UltraStudio / DeckLink (SDI PAL), et image qui accompagne le télétexte.
import AppKit
import AVFoundation
import VideoToolbox

// MARK: - Raspberry Pi

/// Envoie les paquets au programme raspi-teletext du Pi, par l'entrée standard d'une connexion SSH.
final class LiaisonPi: @unchecked Sendable {
    enum Etat: Equatable { case connexion, prete, finie(String) }
    static var ssh = "/usr/bin/ssh"                          // remplacé par les essais
    /// Le Pi donne son modèle, puis dit s'il peut émettre. Pi 5 et claviers (400, 500) : sortie composite absente ou différente.
    static let verification = "M=$(tr -d '\\0' < /proc/device-tree/model); echo \"TXT-INJECT-MODELE:$M\"; case \"$M\" in *'Pi 5'*|*'Pi 400'*|*'Pi 500'*|*'Module 5'*) exit 5;; esac; test -x ~/raspi-teletext/teletext || exit 3; sudo -n true 2>/dev/null || exit 4; echo TXT-INJECT-PRET"

    /// utilisateur@adresse, sans rien qui puisse passer pour une option de ssh.
    static func valide(_ a: String) -> Bool { a.range(of: "^[A-Za-z0-9_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9.:-]*$", options: .regularExpression) != nil }

    private let p = Process(), entree = Pipe(), sortie = Pipe(), erreurs = Pipe()
    private let file = DispatchQueue(label: "txt-inject.pi"), verrou = NSLock()
    private var enAttente = 0, prete = false, arret = false, recu = ""
    /// Nom donné par le Pi, vide s'il n'a pas répondu.
    var modele: String { verrou.withLock { recu.components(separatedBy: "\n").first { $0.hasPrefix("TXT-INJECT-MODELE:") }.map { String($0.dropFirst(18)) } ?? "" } }
    private let suivi: @Sendable (Etat) -> Void

    /// `essai` : vérifie seulement que le Pi est prêt.
    init(_ adresse: String, essai: Bool = false, suivi: @escaping @Sendable (Etat) -> Void) {
        self.suivi = suivi
        signal(SIGPIPE, SIG_IGN)                             // une connexion coupée ne doit pas fermer l'app
        p.executableURL = URL(fileURLWithPath: LiaisonPi.ssh)
        p.arguments = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "ServerAliveInterval=3", "-o", "ServerAliveCountMax=3", "-o", "StrictHostKeyChecking=accept-new",
                       adresse, LiaisonPi.verification + (essai ? "" : "; exec sudo -n ~/raspi-teletext/teletext -")]
        p.standardInput = entree; p.standardOutput = sortie; p.standardError = erreurs
        sortie.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            guard let s = self else { return }
            let nouvelle = s.verrou.withLock { () -> Bool in     // la réponse peut arriver en plusieurs morceaux
                if s.prete { return false }
                s.recu += String(decoding: d, as: UTF8.self); s.prete = s.recu.contains("TXT-INJECT-PRET"); return s.prete
            }
            if nouvelle && !essai { suivi(.prete) }
        }
        p.terminationHandler = { [weak self] q in
            guard let s = self else { return }
            Thread.sleep(forTimeInterval: 0.1)               // laisse arriver la dernière réponse
            let (ok, voulu) = s.verrou.withLock { (s.prete, s.arret) }
            if voulu { return }
            if essai && ok { suivi(.prete); return }
            let t = String(decoding: s.erreurs.fileHandleForReading.availableData, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? ""
            suivi(.finie(q.terminationStatus == 5 && !ok ? LiaisonPi.incompatible(s.modele) : LiaisonPi.raison(q.terminationStatus, t, connectee: ok)))
        }
        do { try p.run() } catch { suivi(.finie(error.localizedDescription)) }
        if essai { try? entree.fileHandleForWriting.close() }
    }

    static func incompatible(_ m: String) -> String { tr("\(m) : modèle non compatible, prends un Pi 1 à 4 ou un Zero", "\(m): model not compatible, use a Pi 1 to 4 or a Zero", "\(m): modelo não compatível, usa um Pi 1 a 4 ou um Zero", "\(m): modelo no compatible, usa un Pi 1 a 4 o un Zero", "\(m): Modell nicht kompatibel, nimm Pi 1 bis 4 oder Zero", "\(m): modello non compatibile, usa un Pi da 1 a 4 o uno Zero") }
    static func raison(_ code: Int32, _ detail: String, connectee: Bool) -> String {
        if connectee { return tr("la liaison avec le Pi s'est interrompue", "the link to the Pi was interrupted", "a ligação ao Pi foi interrompida", "se ha cortado la conexión con el Pi", "die Verbindung zum Pi wurde unterbrochen", "il collegamento con il Pi si è interrotto") }
        switch code {
        case 3: return tr("raspi-teletext n'est pas installé sur le Pi (voir pi/installer.sh)", "raspi-teletext is not installed on the Pi (see pi/installer.sh)", "o raspi-teletext não está instalado no Pi (ver pi/installer.sh)", "raspi-teletext no está instalado en el Pi (ver pi/installer.sh)", "raspi-teletext ist auf dem Pi nicht installiert (siehe pi/installer.sh)", "raspi-teletext non è installato sul Pi (vedi pi/installer.sh)")
        case 4: return tr("sudo demande un mot de passe sur le Pi", "sudo asks for a password on the Pi", "o sudo pede uma palavra-passe no Pi", "sudo pide una contraseña en el Pi", "sudo verlangt auf dem Pi ein Passwort", "sudo chiede una password sul Pi")
        default:
            if detail.contains("Permission denied") { return tr("le Pi refuse la connexion : clé SSH à installer (ssh-copy-id)", "the Pi refuses the connection: install an SSH key (ssh-copy-id)", "o Pi recusa a ligação: instalar uma chave SSH (ssh-copy-id)", "el Pi rechaza la conexión: instala una clave SSH (ssh-copy-id)", "der Pi lehnt ab: SSH-Schlüssel einrichten (ssh-copy-id)", "il Pi rifiuta la connessione: chiave SSH da installare (ssh-copy-id)") }
            return tr("Pi injoignable", "Pi unreachable", "Pi inacessível", "Pi inaccesible", "Pi nicht erreichbar", "Pi irraggiungibile") + (detail.isEmpty ? "" : " (\(detail))")
        }
    }

    /// Faux si le Pi ne suit plus (plus de 5 secondes en attente).
    func envoyer(_ paquets: [[UInt8]]) -> Bool {
        let d = Data(paquets.joined())
        let retard = verrou.withLock { () -> Int in enAttente += d.count; return enAttente }
        let fd = entree.fileHandleForWriting.fileDescriptor
        file.async { [self] in
            d.withUnsafeBytes { b in
                var k = 0
                while k < b.count, !verrou.withLock({ arret }) { let n = write(fd, b.baseAddress! + k, b.count - k); if n > 0 { k += n } else if n < 0 && errno == EINTR { continue } else { break } }
            }
            verrou.withLock { enAttente -= d.count }
        }
        return retard < 42 * 16 * 50 * 5
    }
    func fermer() {
        verrou.withLock { arret = true }
        if p.isRunning { p.terminate() }                     // coupe la connexion ; le Pi arrête l'émission en fin d'entrée
        file.async { [self] in try? entree.fileHandleForWriting.close() }
    }
}

// MARK: - Image

/// Image courante, lue depuis n'importe quel fil.
final class ImageCourante: @unchecked Sendable {
    private let verrou = NSLock()
    private var image: CGImage?, rapport = 4.0 / 3, video: (AVPlayer, AVPlayerItemVideoOutput)?
    func fixer(_ i: CGImage?, rapport r: Double? = nil) { verrou.withLock { image = i; rapport = r ?? i.map { Double($0.width) / Double($0.height) } ?? 4.0 / 3; video = nil } }
    func fixer(_ l: AVPlayer, _ s: AVPlayerItemVideoOutput) { verrou.withLock { image = nil; video = (l, s) } }
    func lire() -> (CGImage, Double)? {
        verrou.withLock {
            if let (_, s) = video {
                let t = s.itemTime(forHostTime: CACurrentMediaTime())
                if s.hasNewPixelBuffer(forItemTime: t), let b = s.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) {
                    var c: CGImage?; VTCreateCGImageFromCVPixelBuffer(b, options: nil, imageOut: &c)
                    if let c { image = c; rapport = Double(c.width) / Double(max(1, c.height)) }
                }
            }
            return image.map { ($0, rapport) }
        }
    }
}

/// Réception d'une source NDI.
final class SourceNDI: @unchecked Sendable {
    static var presente: Bool { ndi_present() != 0 }
    static func liste() -> [String] {
        var b = [CChar](repeating: 0, count: 16384); _ = ndi_sources(&b, 16384)
        return String(cString: b).split(separator: "\n").map(String.init).sorted()
    }
    private let verrou = NSLock(), fini = DispatchSemaphore(value: 0)
    private var arret = false, derniere = Date.distantPast
    var enDirect: Bool { verrou.withLock { Date().timeIntervalSince(derniere) < 3 } }

    init?(_ nom: String, vers c: ImageCourante) {
        guard let r = ndi_ouvrir(nom) else { return nil }
        Thread.detachNewThread { [self] in
            while !verrou.withLock({ arret }) { autoreleasepool {
                var p: UnsafePointer<UInt8>?, l: Int32 = 0, h: Int32 = 0, pas: Int32 = 0, a: Float = 0
                guard ndi_image(r, 200, &p, &l, &h, &pas, &a) == 1, let p, l > 0, h > 0, pas >= l * 4 else { return }
                let d = Data(bytes: p, count: Int(pas) * Int(h)); ndi_rendre(r)
                guard let f = CGDataProvider(data: d as CFData),
                      let i = CGImage(width: Int(l), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Int(pas), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                      provider: f, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
                if verrou.withLock({ derniere = Date(); return !arret }) { c.fixer(i, rapport: Double(a)) }
            } }
            ndi_fermer(r); fini.signal()
        }
    }
    func fermer() { verrou.withLock { arret = true }; fini.wait() }
}

// MARK: - UltraStudio / DeckLink

/// Fabrique les images SDI : le boîtier donne le rythme, l'app garde une demi-seconde de paquets d'avance.
final class Antenne: @unchecked Sendable {
    private let verrou = NSLock(), image: ImageCourante
    private var trames: [[[UInt8]]] = [], prises = 0, manques = 0
    private var boitier: UnsafeMutableRawPointer?
    private let toile = CGContext(data: nil, width: 720, height: 576, bitsPerComponent: 8, bytesPerRow: 2880, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    private(set) var lignes = 16
    var consommees: Int { verrou.withLock { prises } }
    var retards: Int { (boitier.map { Int(dl_retards($0)) } ?? 0) + verrou.withLock { manques } }

    /// Noms des boîtiers avec une sortie, et leur rang ; nil si le pilote Desktop Video est absent.
    static func liste() -> [(nom: String, rang: Int32)]? {
        var b = [CChar](repeating: 0, count: 8192)
        guard dl_liste(&b, 8192) >= 0 else { return nil }
        return String(cString: b).split(separator: "\n").enumerated().filter { $0.element.hasPrefix("+") }.map { (String($0.element.dropFirst()), Int32($0.offset)) }
    }
    static func raison(_ c: String) -> String {
        switch c {
        case "PILOTE": return tr("le pilote Desktop Video n'est pas installé", "the Desktop Video driver is not installed", "o controlador Desktop Video não está instalado", "el controlador Desktop Video no está instalado", "der Treiber Desktop Video ist nicht installiert", "il driver Desktop Video non è installato")
        case "ABSENT", "SORTIE": return tr("aucun boîtier Blackmagic avec sortie n'est branché", "no Blackmagic device with an output is connected", "nenhum equipamento Blackmagic com saída está ligado", "no hay ningún equipo Blackmagic con salida conectado", "kein Blackmagic-Gerät mit Ausgang angeschlossen", "nessun dispositivo Blackmagic con uscita è collegato")
        case "PAL": return tr("ce boîtier ne sort pas de PAL 625i", "this device cannot output PAL 625i", "este equipamento não tem saída PAL 625i", "este equipo no tiene salida PAL 625i", "dieses Gerät gibt kein PAL 625i aus", "questo dispositivo non esce in PAL 625i")
        case "VBI": return tr("ce boîtier refuse les lignes du télétexte", "this device refuses the teletext lines", "este equipamento recusa as linhas do teletexto", "este equipo rechaza las líneas del teletexto", "dieses Gerät lehnt die Videotextzeilen ab", "questo dispositivo rifiuta le righe del teletext")
        default: return tr("le boîtier est peut-être utilisé par une autre app", "the device may be in use by another app", "o equipamento talvez esteja a ser usado por outra app", "puede que otra app esté usando el equipo", "das Gerät wird vielleicht von einer anderen App benutzt", "il dispositivo è forse usato da un'altra app")
        }
    }

    init(_ i: ImageCourante) { image = i }
    /// nil si tout va bien, sinon la cause.
    func ouvrir(_ rang: Int32) -> String? {
        var e = [CChar](repeating: 0, count: 64)
        boitier = dl_ouvrir(rang, { c, im, pas, vbi, n in
            Unmanaged<Antenne>.fromOpaque(c!).takeUnretainedValue().remplir(im!, Int(pas), vbi!, Int(n))
        }, Unmanaged.passUnretained(self).toOpaque(), &e, 64)
        guard let b = boitier else { return String(cString: e) }
        lignes = Int(dl_lignes(b)); return nil
    }
    func fermer() { if let b = boitier { dl_fermer(b); boitier = nil } }
    func ajouter(_ t: [[UInt8]]) { verrou.withLock { trames.append(t) } }

    /// Une image : deux trames de paquets et l'image courante.
    func remplir(_ im: UnsafeMutablePointer<UInt8>, _ pas: Int, _ vbi: UnsafeMutablePointer<UInt8>, _ n: Int) { autoreleasepool {
        let deux = verrou.withLock { () -> [[[UInt8]]] in
            let d = Array(trames.prefix(2)); trames.removeFirst(d.count); prises += 2
            if d.count < 2 && prises > 60 { manques += 1 }
            return d
        }
        for t in 0..<2 { for k in 0..<n {
            let q = vbi + (t * n + k) * 1440
            let y = t < deux.count && k < deux[t].count ? Signal.sd.rendre(deux[t][k]) : Signal.sd.vide
            for x in 0..<720 { q[x * 2] = 128; q[x * 2 + 1] = y[x] }
        } }
        toile.setFillColor(.black); toile.fill(CGRect(x: 0, y: 0, width: 720, height: 576))
        if let (i, r) = image.lire() {
            // image entière dans un écran 4:3, bandes noires si besoin
            let l = r >= 4.0 / 3 ? 720 : 720 * r * 3 / 4, h = r >= 4.0 / 3 ? 576 * 4 / 3 / r : 576
            toile.interpolationQuality = .medium
            toile.draw(i, in: CGRect(x: (720 - l) / 2, y: (576 - h) / 2, width: l, height: h))
        }
        Antenne.uyvy(toile.data!.assumingMemoryBound(to: UInt8.self), toile.bytesPerRow, im, pas)
    } }

    /// BGRA → UYVY, BT.601, niveaux vidéo.
    static func uyvy(_ s: UnsafePointer<UInt8>, _ ps: Int, _ d: UnsafeMutablePointer<UInt8>, _ pd: Int) {
        for y in 0..<576 {
            let a = s + y * ps, b = d + y * pd
            var x = 0
            while x < 720 {
                let p = a + x * 4, b0 = Int(p[0]), g0 = Int(p[1]), r0 = Int(p[2]), b1 = Int(p[4]), g1 = Int(p[5]), r1 = Int(p[6])
                let r = r0 + r1, g = g0 + g1, bl = b0 + b1, q = b + x * 2
                q[0] = UInt8(clamping: (-38 * r - 74 * g + 112 * bl + 65792) >> 9)
                q[1] = UInt8(clamping: (66 * r0 + 129 * g0 + 25 * b0 + 4224) >> 8)
                q[2] = UInt8(clamping: (112 * r - 94 * g - 18 * bl + 65792) >> 9)
                q[3] = UInt8(clamping: (66 * r1 + 129 * g1 + 25 * b1 + 4224) >> 8)
                x += 2
            }
        }
    }
}
