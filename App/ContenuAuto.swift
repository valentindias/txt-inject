// Pages remplies toutes seules : actualités et sport (flux RSS), météo (Open-Meteo), programmes TV (fichier XMLTV).
import Foundation

enum TypeAuto: Int, CaseIterable, Codable {
    case actualites, meteo, programmes, sport
    var nom: String {
        switch self {
        case .actualites: return tr("Actualités", "News", "Notícias", "Noticias", "Nachrichten", "Notizie")
        case .meteo: return tr("Météo", "Weather", "Tempo", "Tiempo", "Wetter", "Meteo")
        case .programmes: return tr("Programmes", "TV guide", "Programas", "Programas", "Programm", "Programmi")
        case .sport: return tr("Sport", "Sport", "Desporto", "Deportes", "Sport", "Sport")
        }
    }
    var invite: String { self == .meteo ? tr("Ville", "City", "Cidade", "Ciudad", "Stadt", "Città") : self == .programmes ? "https://… (XMLTV)" : "https://… (RSS)" }
    /// Minutes entre deux téléchargements.
    var delai: Double { self == .programmes ? 360 : self == .meteo ? 30 : 10 }
    static let defauts = [ModuleAuto(numero: "110", source: "https://www.francetvinfo.fr/titres.rss"), ModuleAuto(numero: "120", source: ""),
                          ModuleAuto(numero: "130", source: "https://xmltvfr.fr/xmltv/xmltv_tnt.xml"), ModuleAuto(numero: "140", source: "https://www.francetvinfo.fr/sports.rss")]
}
struct ModuleAuto: Codable, Equatable { var actif = false; var numero: String; var source: String }

struct Emission { let chaine: String, titre: String, debut: Date, fin: Date }
struct Meteo { let ville: String, maintenant: (t: Double, code: Int, vent: Double), jours: [(date: String, code: Int, mini: Double, maxi: Double)] }
enum DonneesAuto { case titres(String, [String]), meteo(Meteo), emissions([Emission]) }

enum Auto {
    static func erreur(_ t: String) -> Erreur { Erreur(t) }
    static var vide: Erreur { erreur(tr("rien trouvé à cette adresse", "nothing found at this address", "nada encontrado neste endereço", "no se ha encontrado nada en esta dirección", "unter dieser Adresse nichts gefunden", "nessun risultato a questo indirizzo")) }

    // MARK: Téléchargement

    static func telecharger(_ u: URL) async throws -> Data {
        guard u.scheme == "https" else { throw erreur(tr("l'adresse doit commencer par https://", "the address must start with https://", "o endereço deve começar por https://", "la dirección debe empezar por https://", "die Adresse muss mit https:// beginnen", "l'indirizzo deve iniziare con https://")) }
        var r = URLRequest(url: u, timeoutInterval: 30); r.setValue("TXT-INJECT", forHTTPHeaderField: "User-Agent")
        let (d, rep) = try await URLSession.shared.data(for: r)
        guard let h = rep as? HTTPURLResponse, h.statusCode == 200 else { throw erreur(tr("le site a refusé la demande", "the site refused the request", "o site recusou o pedido", "el sitio ha rechazado la petición", "die Website hat die Anfrage abgelehnt", "il sito ha rifiutato la richiesta")) }
        return d
    }
    static func lire(_ t: TypeAuto, _ source: String) async throws -> DonneesAuto {
        let s = source.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { throw erreur(t == .meteo ? tr("indique une ville", "enter a city", "indica uma cidade", "indica una ciudad", "Stadt angeben", "indica una città") : tr("indique une adresse", "enter an address", "indica um endereço", "indica una dirección", "Adresse angeben", "indica un indirizzo")) }
        if t == .meteo { return .meteo(try await meteo(s)) }
        guard let u = URL(string: s) else { throw vide }
        let d = try await telecharger(u)
        if t == .programmes { let e = xmltv(d, autour: Date()); if e.isEmpty { throw vide }; return .emissions(e) }
        let (nom, l) = rss(d); if l.isEmpty { throw vide }
        return .titres(nom, l)
    }
    static func meteo(_ ville: String) async throws -> Meteo {
        var g = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        g.queryItems = [.init(name: "name", value: ville), .init(name: "count", value: "1"), .init(name: "language", value: appLang.rawValue)]
        struct Lieux: Decodable { struct L: Decodable { let name: String, latitude: Double, longitude: Double }; let results: [L]? }
        guard let l = try JSONDecoder().decode(Lieux.self, from: await telecharger(g.url!)).results?.first else { throw erreur(tr("ville introuvable", "city not found", "cidade não encontrada", "ciudad no encontrada", "Stadt nicht gefunden", "città non trovata")) }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [.init(name: "latitude", value: "\(l.latitude)"), .init(name: "longitude", value: "\(l.longitude)"), .init(name: "current", value: "temperature_2m,weather_code,wind_speed_10m"),
                        .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"), .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "6")]
        return try lireMeteo(await telecharger(c.url!), l.name)
    }
    static func lireMeteo(_ d: Data, _ ville: String) throws -> Meteo {
        struct R: Decodable {
            struct C: Decodable { let temperature_2m: Double, weather_code: Int, wind_speed_10m: Double }
            struct J: Decodable { let time: [String], weather_code: [Int], temperature_2m_max: [Double], temperature_2m_min: [Double] }
            let current: C, daily: J
        }
        let r = try JSONDecoder().decode(R.self, from: d), j = r.daily
        let n = min(j.time.count, j.weather_code.count, j.temperature_2m_max.count, j.temperature_2m_min.count)
        return Meteo(ville: ville, maintenant: (r.current.temperature_2m, r.current.weather_code, r.current.wind_speed_10m),
                     jours: (0..<n).map { (j.time[$0], j.weather_code[$0], j.temperature_2m_min[$0], j.temperature_2m_max[$0]) })
    }

    // MARK: XML

    /// Titres d'un flux RSS ou Atom, et nom du flux.
    static func rss(_ d: Data) -> (nom: String, titres: [String]) {
        final class L: NSObject, XMLParserDelegate {
            var nom = "", titres: [String] = [], texte = "", dans = false, pile: [String] = []
            func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) { pile.append(e); texte = ""; if e == "item" || e == "entry" { dans = true } }
            func parser(_ p: XMLParser, foundCharacters s: String) { texte += s }
            func parser(_ p: XMLParser, foundCDATA b: Data) { texte += String(decoding: b, as: UTF8.self) }
            func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
                pile.removeLast()
                if e == "item" || e == "entry" { dans = false }
                guard e == "title" else { return }
                let t = Auto.propre(texte)
                if dans, pile.last == "item" || pile.last == "entry" { if !t.isEmpty, titres.count < 40 { titres.append(t) } }
                else if nom.isEmpty, pile.last == "channel" || pile.last == "feed" { nom = t }
            }
        }
        let l = L(), p = XMLParser(data: d); p.delegate = l; p.parse(); return (l.nom, l.titres)
    }
    /// Émissions de la veille au lendemain.
    static func xmltv(_ d: Data, autour: Date) -> [Emission] {
        final class L: NSObject, XMLParserDelegate {
            let f: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMddHHmmss Z"; return f }()
            var autour = Date(), noms: [String: String] = [:], ordre: [String: Int] = [:], o: [(String, String, Date, Date)] = []
            var chaine = "", emission: (String, Date, Date)?, titre = "", texte = ""
            func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
                texte = ""
                if e == "channel" { chaine = a["id"] ?? "" }
                if e == "programme" {
                    titre = ""; emission = nil
                    if let c = a["channel"], let s = a["start"].flatMap(f.date), abs(s.timeIntervalSince(autour)) < 36 * 3600 { emission = (c, s, a["stop"].flatMap(f.date) ?? s.addingTimeInterval(3600)) }
                }
            }
            func parser(_ p: XMLParser, foundCharacters s: String) { texte += s }
            func parser(_ p: XMLParser, foundCDATA b: Data) { texte += String(decoding: b, as: UTF8.self) }
            func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
                if e == "display-name", noms[chaine] == nil { noms[chaine] = Auto.propre(texte); ordre[chaine] = ordre.count }
                if e == "title", titre.isEmpty { titre = Auto.propre(texte) }
                if e == "programme", let m = emission, !titre.isEmpty { o.append((m.0, titre, m.1, m.2)) }
            }
        }
        let l = L(); l.autour = autour; let p = XMLParser(data: d); p.delegate = l; p.parse()
        return l.o.sorted { (l.ordre[$0.0] ?? 9999, $0.2) < (l.ordre[$1.0] ?? 9999, $1.2) }.map { Emission(chaine: l.noms[$0.0] ?? $0.0, titre: $0.1, debut: $0.2, fin: $0.3) }
    }
    /// Texte simple, avec des caractères que le télétexte connaît.
    static func propre(_ t: String) -> String {
        var s = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (a, b) in [("’", "'"), ("‘", "'"), ("“", "\""), ("”", "\""), ("„", "\""), ("«", "\""), ("»", "\""), ("…", "..."), ("–", "-"), ("—", "-"), ("œ", "oe"), ("Œ", "Oe"), ("æ", "ae"),
                       ("€", " euros"), ("°C", " C"), ("°", ""), ("\u{A0}", " "), ("\u{202F}", " "), ("&amp;", "&"), ("&quot;", "\""), ("&#039;", "'"), ("&nbsp;", " ")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.precomposedStringWithCanonicalMapping.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    // MARK: Mise en page

    typealias Rang = (couleur: UInt8, texte: String)
    /// Coupe un texte entre les mots, `l` caractères au plus.
    static func couper(_ t: String, _ l: Int) -> [String] {
        var o: [String] = []
        for mot in t.split(separator: " ") {
            var m = String(mot)
            if let d = o.last, d.count + 1 + m.count <= l { o[o.count - 1] = d + " " + m; continue }
            while m.count > l { o.append(String(m.prefix(l))); m = String(m.dropFirst(l)) }
            o.append(m)
        }
        return o
    }
    static func colonne(_ t: String, _ l: Int) -> String { t.count > l ? String(t.prefix(l - 1)) + "." : t.padding(toLength: l, withPad: " ", startingAt: 0) }

    /// Une page par bloc de rangées : titre sur fond bleu, contenu dès la rangée 4, source en rangée 23, liens en rangée 24.
    static func pages(_ numero: Int, _ titre: String, _ blocs: [[[Rang]]], pied: String, liens: [(numero: Int, nom: String)]) -> [SousPage] {
        let tout = titre + pied + blocs.joined().joined().map(\.texte).joined() + liens.map(\.nom).joined()
        let jeu = jeuPour(tout, defaut: appLang.jeu)
        return blocs.enumerated().map { i, rangs in
            var p = SousPage(numero: numero, code: blocs.count > 1 ? (i + 1) / 10 << 4 | (i + 1) % 10 : 0, jeu: jeu)
            let n = blocs.count > 1 ? " \(i + 1)/\(blocs.count)" : ""
            p.rangees[1] = ligne([0x04, 0x1D, 0x03, 0x0D] + coder(colonne(titre, 35 - n.count) + n, jeu: jeu)).map { $0 }
            for (k, morceaux) in rangs.prefix(19).enumerated() where !morceaux.isEmpty { p.rangees[4 + k] = ligne(Array(morceaux.flatMap { [$0.couleur] + coder($0.texte, jeu: jeu) }.prefix(40))) }
            p.rangees[23] = ligne([0x06] + Array(coder(pied, jeu: jeu).prefix(39)))
            if liens.count > 1 {
                p.rangees[24] = ligne(Array(liens.prefix(4).enumerated().flatMap { [[0x01, 0x02, 0x03, 0x06][$0.offset]] + coder(colonne($0.element.nom, 9), jeu: jeu) }.prefix(40)))
                p.extras[27 * 16] = Service.fastext(liens.prefix(4).map(\.numero) + Array(repeating: 0x8FF, count: 4 - min(4, liens.count)) + [0x8FF, 0x100], mag: p.magazine)
            }
            return p
        }
    }

    /// Titre en capitales, sans accents : le télétexte français n'a pas de capitales accentuées.
    static func titre(_ t: TypeAuto) -> String { appLang == .de ? t.nom.uppercased() : t.nom.folding(options: .diacriticInsensitive, locale: nil).uppercased() }

    static func composer(_ t: TypeAuto, _ d: DonneesAuto, numero: Int, liens: [(numero: Int, nom: String)], maj: Date, maintenant: Date) -> [SousPage] {
        let heure = Emetteur.format("HH:mm", maj)
        switch d {
        case .titres(let nom, let titres):
            var blocs: [[[Rang]]] = [[]]
            for (i, x) in titres.enumerated() {
                let l = couper(x, 39).prefix(4).map { [(couleur: UInt8(i % 2 == 0 ? 7 : 6), texte: $0)] }
                if blocs[blocs.count - 1].count + l.count > 19 { if blocs.count == 4 { break }; blocs.append([]) }
                blocs[blocs.count - 1] += l + [[]]
            }
            return pages(numero, titre(t), blocs, pied: "\(nom.prefix(30)) · \(heure)".replacingOccurrences(of: "·", with: "-"), liens: liens)
        case .meteo(let m):
            var r: [[Rang]] = [[(3, m.ville)], []]
            r.append([(7, tr("Maintenant", "Now", "Agora", "Ahora", "Jetzt", "Adesso") + " : \(Int(m.maintenant.t.rounded())) C, " + ciel(m.maintenant.code).lowercased())])
            r.append([(7, tr("Vent", "Wind", "Vento", "Viento", "Wind", "Vento") + " : \(Int(m.maintenant.vent.rounded())) km/h")]); r.append([])
            r.append([(2, colonne("", 27) + colonne("Min", 5) + "Max")])
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            for j in m.jours {
                let jour = f.date(from: j.date).map { Emetteur.format("EEE dd", $0) } ?? j.date
                r.append([(3, colonne(jour, 7)), (7, colonne(ciel(j.code), 18)), (6, colonne("\(Int(j.mini.rounded()))", 4)), (1, "\(Int(j.maxi.rounded())) C")]); r.append([])
            }
            return pages(numero, titre(t), [r], pied: "Open-Meteo.com - \(heure)", liens: liens)
        case .emissions(let l):
            func tableau(_ titre: String, _ x: [Emission]) -> [[[Rang]]] {
                let r: [[Rang]] = x.map { e -> [Rang] in [(6, colonne(e.chaine, 12)), (3, Emetteur.format("HH:mm", e.debut)), (7, colonne(e.titre, 20))] }
                return stride(from: 0, to: r.count, by: 17).map { [[(couleur: UInt8(2), texte: titre)], []] + r[$0..<min(r.count, $0 + 17)] }
            }
            let direct = l.filter { $0.debut <= maintenant && maintenant < $0.fin }
            // ce soir : première émission d'au moins 35 minutes qui commence entre 20 h 40 et 22 h
            let c = Calendar.current, h0 = c.date(bySettingHour: 20, minute: 40, second: 0, of: maintenant)!, h1 = c.date(bySettingHour: 22, minute: 0, second: 0, of: maintenant)!
            var vues = Set<String>()
            let soir = l.filter { $0.debut >= h0 && $0.debut < h1 && $0.fin.timeIntervalSince($0.debut) >= 2100 && vues.insert($0.chaine).inserted }
            let b = tableau(tr("En ce moment", "On now", "Agora", "Ahora", "Jetzt", "Ora in onda"), direct) + tableau(tr("Ce soir", "Tonight", "Esta noite", "Esta noche", "Heute Abend", "Stasera"), soir)
            return b.isEmpty ? [] : pages(numero, titre(t), b, pied: "XMLTV - \(heure)", liens: liens)
        }
    }
    /// Codes météo de l'OMM.
    static func ciel(_ c: Int) -> String {
        switch c {
        case 0: return tr("Ensoleillé", "Clear", "Céu limpo", "Despejado", "Klar", "Sereno")
        case 1, 2: return tr("Éclaircies", "Sunny spells", "Abertas", "Claros", "Heiter", "Schiarite")
        case 3: return tr("Couvert", "Overcast", "Encoberto", "Cubierto", "Bedeckt", "Coperto")
        case 45, 48: return tr("Brouillard", "Fog", "Nevoeiro", "Niebla", "Nebel", "Nebbia")
        case 51...57: return tr("Bruine", "Drizzle", "Chuvisco", "Llovizna", "Sprühregen", "Pioviggine")
        case 61, 63: return tr("Pluie", "Rain", "Chuva", "Lluvia", "Regen", "Pioggia")
        case 65: return tr("Forte pluie", "Heavy rain", "Chuva forte", "Lluvia fuerte", "Starkregen", "Pioggia forte")
        case 66, 67: return tr("Pluie verglaçante", "Freezing rain", "Chuva gelada", "Lluvia helada", "Gefr. Regen", "Pioggia gelata")
        case 71...77, 85, 86: return tr("Neige", "Snow", "Neve", "Nieve", "Schnee", "Neve")
        case 80...82: return tr("Averses", "Showers", "Aguaceiros", "Chubascos", "Schauer", "Rovesci")
        case 95...99: return tr("Orages", "Thunderstorms", "Trovoada", "Tormentas", "Gewitter", "Temporali")
        default: return "-"
        }
    }
}
