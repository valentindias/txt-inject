// txt-inject : moteur en ligne de commande.
import Foundation

setvbuf(stdout, nil, _IOFBF, 1 << 16)
signal(SIGPIPE, SIG_DFL)

func aide() -> Never {
    FileHandle.standardError.write(Data("""
    txt-inject liste   <fichiers .t42 / .tti>
    txt-inject emettre <fichiers…> [--sortie t42|vbi] [--trames N] [--lignes 1-16] [--sans-horloge] [--duree SECONDES par sous-page] [--nom NOM] [--date SECONDES]
      t42 : paquets de 42 octets, à envoyer à « teletext - » (raspi-teletext) sur un Raspberry Pi
      vbi : lignes vidéo au format .vbi de TXT-DIRECT
      --trames 0 (par défaut) : sans fin, au rythme du lecteur

    """.utf8)); exit(2)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let commande = args.first else { aide() }
args.removeFirst()
var fichiers: [String] = [], sortie = "t42", trames = 0, lignes = 16, horloge = true, aligne = false, duree = 400, nom = "TXT-INJECT"
var dateFixe: Date?                     // --date : secondes depuis 1970, pour des essais reproductibles
while !args.isEmpty {
    let a = args.removeFirst()
    func valeur() -> String { if args.isEmpty { aide() }; return args.removeFirst() }
    switch a {
    case "--sortie": sortie = valeur()
    case "--trames": trames = Int(valeur()) ?? -1
    case "--lignes": lignes = Int(valeur()) ?? 0
    case "--sans-horloge": horloge = false
    case "--aligne": aligne = true
    case "--duree": duree = Int((Double(valeur()) ?? 8) * 50)
    case "--nom": nom = valeur()
    case "--date": dateFixe = Double(valeur()).map { Date(timeIntervalSince1970: $0) }
    default: if a.hasPrefix("--") { aide() }; fichiers.append(a)
    }
}
guard !fichiers.isEmpty, ["t42", "vbi"].contains(sortie), trames >= 0, (1...16).contains(lignes) else { aide() }

let service = Service()
do {
    for f in fichiers { try service.charger(URL(fileURLWithPath: f)) }
    guard service.nombre > 0 else { throw Erreur("Aucune page trouvée.") }
} catch { FileHandle.standardError.write(Data("Erreur : \(error)\n".utf8)); exit(1) }

switch commande {
case "liste":
    for m in 1...8 { for p in service.liste(magazine: m) {
        print(String(p[0].numero, radix: 16).uppercased(), "·", p.count, "sous-page(s) ·", p[0].rangees.count, "rangées")
    } }
case "emettre":
    let e = Emetteur(service, lignesParTrame: lignes)
    e.horloge = horloge; e.nom = nom; e.dureeSousPage = duree; e.aligne = aligne || sortie == "vbi"
    if let d = dateFixe { e.maintenant = { d } }
    let s = Signal.txtDirect
    var n = 0
    while trames == 0 || n < trames {
        let paquets = e.trameSuivante()
        var o: [UInt8] = []
        if sortie == "t42" { o = paquets.flatMap { $0 } }
        else {                                   // 18 lignes par trame : 6 à 23 ; le télétexte va de 7 à 22
            o = s.vide
            for i in 0..<17 { o += i < paquets.count ? s.rendre(paquets[i]) : s.vide }
        }
        fwrite(o, 1, o.count, stdout)
        n += 1
    }
    fflush(stdout)
default: aide()
}
