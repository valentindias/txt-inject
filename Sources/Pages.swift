// Pages télétexte et lecture des fichiers .t42 (TXT-DIRECT) et .tti (éditeurs de télétexte).
import Foundation

struct SousPage: Codable {
    var numero: Int                      // 0x100 à 0x8FF (chiffres hexadécimaux)
    var code: Int = 0                    // sous-code S1 à S4
    var jeu: Int = 4                     // C12 C13 C14
    var options: Int = 0                 // C5 à C10, un bit chacun à partir du bit 0
    var entete: [UInt8]?                 // 32 octets avec parité ; nil = en-tête du service
    var rangees: [Int: [UInt8]] = [:]    // 1 à 24, 40 octets avec parité
    var extras: [Int: [UInt8]] = [:]     // paquets 26 à 28, clé = rangée × 16 + désignation
    var magazine: Int { numero >> 8 }
}

final class Service {
    private(set) var pages: [Int: [Int: SousPage]] = [:]
    var nombre: Int { pages.values.reduce(0) { $0 + $1.count } }
    func ajouter(_ p: SousPage) { pages[p.numero, default: [:]][p.code] = p }
    func liste(magazine: Int) -> [[SousPage]] {
        pages.keys.filter { $0 >> 8 == magazine }.sorted().map { n in pages[n]!.keys.sorted().map { pages[n]![$0]! } }
    }

    func supprimer(_ numero: Int) { pages[numero] = nil }
    func page(_ numero: Int, _ code: Int) -> SousPage? { pages[numero]?[code] }
    func sans(_ exclues: Set<Int>) -> Service {
        let s = Service(); s.pages = pages.filter { !exclues.contains($0.key) }; return s
    }

    /// Fichier .tti de toutes les pages.
    func exporterTTI() -> String {
        var l = ["DE,TXT-INJECT"]
        for m in 1...8 { for sous in liste(magazine: m) { for (i, p) in sous.enumerated() {
            l += [String(format: "PN,%03X%02d", p.numero, sous.count > 1 ? min(i + 1, 99) : 0), String(format: "SC,%04X", p.code),
                  "RE,\(p.jeu)", String(format: "PS,%04X", 0x8000 | p.options)]
            for r in p.rangees.keys.sorted() {
                l.append("OL,\(r)," + p.rangees[r]!.map { o -> String in
                    let c = o & 0x7F
                    return c < 0x20 ? "\u{1B}" + String(UnicodeScalar(c + 0x40)) : String(UnicodeScalar(c))
                }.joined())
            }
            if let f = p.extras[27 * 16] { l.append("FL," + Service.liens(f, mag: m).map { String($0, radix: 16).uppercased() }.joined(separator: ",")) }
        } } }
        return l.joined(separator: "\n") + "\n"
    }

    /// Lecture inverse de `fastext`.
    static func liens(_ o: [UInt8], mag: Int) -> [Int] {
        (0..<6).map { i in
            let h = o[(1 + i * 6)..<(7 + i * 6)].map { unham($0) ?? 15 }
            let m = (mag ^ (h[3] >> 3 | (h[5] >> 2) << 1)) & 7
            return (m == 0 ? 8 : m) << 8 | h[1] << 4 | h[0]
        }
    }

    func charger(_ url: URL) throws {
        let d = try Data(contentsOf: url)
        switch url.pathExtension.lowercased() {
        case "t42": lireT42([UInt8](d))
        case "tti", "ttix": lireTTI(d)
        default: throw Erreur("\(url.lastPathComponent) : format non pris en charge (.t42 ou .tti)")
        }
    }

    // MARK: .t42 — paquets bruts de 42 octets

    func lireT42(_ o: [UInt8]) {
        var enCours: [Int: SousPage] = [:]
        func ranger(_ mag: Int) {
            guard let p = enCours.removeValue(forKey: mag), !p.rangees.isEmpty else { return }
            // une répétition incomplète complète la copie déjà connue au lieu de la remplacer
            var f = pages[p.numero]?[p.code] ?? p
            f.rangees.merge(p.rangees) { ancien, neuf in
                neuf.filter { $0.nonzeroBitCount & 1 == 0 }.count <= ancien.filter { $0.nonzeroBitCount & 1 == 0 }.count ? neuf : ancien
            }
            f.extras.merge(p.extras) { $1 }
            ajouter(f)
        }
        for i in stride(from: 0, to: o.count - 41, by: 42) {
            let q = Array(o[i..<i + 42])
            guard let a = unham(q[0]), let b = unham(q[1]) else { continue }
            let mag = a & 7 == 0 ? 8 : a & 7, r = a >> 3 | b << 1
            if r == 0 {
                ranger(mag)
                let h = q[2..<10].compactMap(unham)
                guard h.count == 8, h[0] < 10 || h[1] < 15, !(h[0] == 15 && h[1] == 15) else { continue }
                var p = SousPage(numero: mag << 8 | h[1] << 4 | h[0])
                p.code = h[2] | (h[3] & 7) << 4 | h[4] << 8 | (h[5] & 3) << 12
                p.options = h[5] >> 2 | h[6] << 2
                p.jeu = (h[7] >> 1 & 1) << 2 | (h[7] >> 2 & 1) << 1 | h[7] >> 3
                p.entete = Array(q[10..<42])
                enCours[mag] = p
            } else if (1...24).contains(r) {
                enCours[mag]?.rangees[r] = Array(q[2..<42])
            } else if (26...28).contains(r), let d = unham(q[2]) {
                enCours[mag]?.extras[r * 16 + d] = Array(q[2..<42])
            }
        }
        (1...8).forEach(ranger)
    }

    // MARK: .tti — format texte des éditeurs de télétexte

    func lireTTI(_ d: Data) {
        // UTF-8 si possible, sinon un octet = un caractère
        let texte = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
        var p: SousPage?
        var jeu = 4
        func ranger() { if let q = p { ajouter(q) } }
        for brut in texte.split(whereSeparator: { $0.isNewline }) {
            let l = String(brut)
            guard let v = l.firstIndex(of: ",") else { continue }
            let cle = l[..<v], val = String(l[l.index(after: v)...])
            switch cle {
            case "PN":
                ranger()
                guard let n = Int(val, radix: 16) else { p = nil; continue }
                let numero = val.count > 3 ? n >> 8 : n
                guard (0x100...0x8FE).contains(numero), numero & 0xFF != 0xFF else { p = nil; continue }
                p = SousPage(numero: numero, code: val.count > 3 ? n & 0xFF : 0, jeu: jeu)
            case "SC": if let n = Int(val, radix: 16) { p?.code = n & 0x3F7F }
            case "RE": if let n = Int(val), n < 8 { jeu = n; p?.jeu = n }
            case "PS":
                guard let n = Int(val, radix: 16) else { continue }
                p?.options = n & 0x3F            // C5 à C10
                if n & 0x380 != 0 { p?.jeu = (n >> 9 & 1) << 2 | (n >> 8 & 1) << 1 | n >> 7 & 1 }
            case "OL":
                guard let s = val.firstIndex(of: ","), let r = Int(val[..<s]), let q = p else { continue }
                let codes = Service.codesTTI(String(val[val.index(after: s)...]), jeu: q.jeu)
                if (1...24).contains(r) { p?.rangees[r] = ligne(codes) }
            case "FL":
                let liens = val.split(separator: ",").map { Int($0, radix: 16) ?? 0x8FF }
                if let q = p { p?.extras[27 * 16] = Service.fastext(liens, mag: q.magazine) }
            default: break
            }
        }
        ranger()
    }

    /// Codes de contrôle : ESC + lettre (code + 0x40) ou caractères 0x80 à 0x9F.
    static func codesTTI(_ s: String, jeu: Int) -> [UInt8] {
        var r: [UInt8] = [], echap = false
        for c in s {
            let u = c.unicodeScalars.first!.value
            if echap { r.append(UInt8(u & 0x1F)); echap = false }
            else if u == 0x1B { echap = true }
            else if u < 0x20 || (0x80..<0xA0).contains(u) { r.append(UInt8(u & 0x1F)) }
            else if u <= 0x7F { r.append(UInt8(u)) }     // ASCII : code télétexte tel quel (mosaïques comprises)
            else { r += coder(String(c), jeu: jeu) }
        }
        return r
    }

    /// Paquet X/27/0 : liens des touches rouge, verte, jaune, bleue, puis index.
    static func fastext(_ liens: [Int], mag: Int) -> [UInt8] {
        var o = [ham(0)]
        for i in 0..<6 {
            var n = i < liens.count ? liens[i] : 0x8FF
            if n < 0x100 { n = 0x8FF }
            let rel = (n >> 8 ^ mag) & 7                 // magazine relatif, réparti dans M1 à M3
            o += [ham(n), ham(n >> 4), ham(0xF), ham(7 | (rel & 1) << 3), ham(0xF), ham(3 | (rel >> 1) << 2)]
        }
        return o + [ham(0xF), 0, 0]                      // rangée 24 affichée, CRC non calculé
    }
}

struct Erreur: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }
