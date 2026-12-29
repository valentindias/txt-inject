// Transforme une image en mosaïques de télétexte : 2 × 3 points par case, 8 couleurs, deux couleurs au plus par case.
// Chaque changement de couleur occupe une case. Pour chaque ligne, on cherche la suite de codes dont l'affichage
// ressemble le plus à l'image ; le « maintien de mosaïque » (0x1E) cache les changements de couleur dans le dessin.
import CoreGraphics
import Foundation
import ImageIO

enum StyleImage: CaseIterable {
    case dessin, photo, uneCouleur
    var nom: String {
        switch self {
        case .dessin: return tr("Dessin / logo", "Drawing / logo", "Desenho / logo", "Dibujo / logo", "Zeichnung / Logo", "Disegno / logo")
        case .photo: return tr("Photo", "Photo", "Foto", "Foto", "Foto", "Foto")
        case .uneCouleur: return tr("Une couleur", "One colour", "Uma cor", "Un color", "Eine Farbe", "Un colore")
        }
    }
}
enum GrandeurImage: Int, CaseIterable {
    case petite = 6, moyenne = 11, grande = 17, page = 23          // hauteur maximale en lignes
    var nom: String {
        switch self {
        case .petite: return tr("Petite", "Small", "Pequena", "Pequeña", "Klein", "Piccola")
        case .moyenne: return tr("Moyenne", "Medium", "Média", "Mediana", "Mittel", "Media")
        case .grande: return tr("Grande", "Large", "Grande", "Grande", "Groß", "Grande")
        case .page: return tr("Page", "Page", "Página", "Página", "Seite", "Pagina")
        }
    }
}

struct ReglagesImage: Equatable {
    var style: StyleImage = .dessin
    var grandeur: GrandeurImage = .grande
    var luminosite = 0.0            // -1 à 1
    var inverser = false
    var couleur: UInt8 = 7          // style « une couleur »
}

/// Image réduite à la grille du télétexte : 6 points par case, trois composantes de 0 à 1.
struct ImageReduite {
    let largeur: Int, hauteur: Int                       // en cases
    var points: [SIMD3<Float>]                           // (largeur × 2) × (hauteur × 3)
}

enum ImageTeletexte {
    /// Lit une image, orientation de l'appareil photo comprise.
    static func lire(_ u: URL) -> CGImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                         kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary)
    }

    /// Taille en cases, proportions gardées : une case mesure 1/30 × 1/25 d'un écran 4:3.
    static func taille(_ i: CGImage, _ g: GrandeurImage) -> (l: Int, h: Int) {
        let a = Double(i.width) / Double(max(1, i.height)) * 1.2
        var h = Double(g.rawValue), l = a * h
        if l > 39 { l = 39; h = l / a }
        return (min(39, max(1, Int(l.rounded()))), min(23, max(1, Int(h.rounded()))))
    }

    static func reduire(_ i: CGImage, _ r: ReglagesImage) -> ImageReduite? {
        let (l, h) = taille(i, r.grandeur), w = l * 2, k = h * 3
        var o = [UInt8](repeating: 0, count: w * k * 4)
        let ok = o.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: k, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high                                   // le transparent devient noir
            c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: k)); return true
        }
        guard ok else { return nil }
        var p = (0..<w * k).map { SIMD3<Float>(Float(o[$0 * 4]), Float(o[$0 * 4 + 1]), Float(o[$0 * 4 + 2])) / 255 }
        func gris(_ v: SIMD3<Float>) -> Float { v.x * 0.3 + v.y * 0.59 + v.z * 0.11 }
        if r.style == .uneCouleur { p = p.map { SIMD3(repeating: gris($0)) } }
        // étire les niveaux : les images douces donneraient surtout du noir ou du blanc
        if r.style != .dessin {
            let n = p.map { ($0.x + $0.y + $0.z) / 3 }.sorted(), bas = n[n.count / 50], haut = n[n.count - 1 - n.count / 50]
            if haut - bas > 0.1 { p = p.map { ($0 - bas) / (haut - bas) } }
        }
        let lum = Float(r.luminosite) * 0.5
        let bayer: [Float] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        for y in 0..<k { for x in 0..<w {
            var v = p[y * w + x]
            if r.inverser { v = 1 - v }
            if r.style == .photo { let m = gris(v); v = m + (v - m) * 1.5 }                  // couleurs plus franches
            v += lum
            if r.style != .dessin { v += (bayer[(y & 3) * 4 + (x & 3)] / 15 - 0.5) * (r.style == .photo ? 0.55 : 0.8) }      // trame
            p[y * w + x] = v.clamped(lowerBound: .zero, upperBound: .one)
        } }
        return ImageReduite(largeur: l, hauteur: h, points: p)
    }

    private struct Etat: Hashable { var mosaique = false, fg: UInt8 = 7, bg: UInt8 = 0, maintien = false, tenu: UInt8 = 0x20 }
    private static let bits: [UInt8] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x40]

    /// Codes d'une ligne de l'image, à partir de la case qui précède le dessin. `queue` cases noires suivent, pour rendre la main au reste de la ligne.
    private static func ligne(_ im: ImageReduite, _ y: Int, _ r: ReglagesImage, depart: Etat, queue: Int) -> (octets: [UInt8], fin: Etat) {
        let n = 1 + im.largeur + queue, seule = r.style == .uneCouleur
        let teintes: [UInt8] = seule ? [r.couleur == 0 ? 7 : r.couleur] : Array(1...7)
        let poids = SIMD3<Float>(0.8, 1.2, 0.6)
        // écart de chaque point de chaque case à chacune des 8 couleurs
        var ecart = [Float](repeating: 0, count: n * 48)
        for c in 0..<n { for q in 0..<6 {
            let dedans = c >= 1 && c <= im.largeur
            let v = dedans ? im.points[(y * 3 + q / 2) * im.largeur * 2 + (c - 1) * 2 + q % 2] : .zero
            for k in 0..<8 {
                let t = seule ? SIMD3<Float>(repeating: k == 0 ? 0 : 1) : SIMD3<Float>(k & 1 != 0 ? 1 : 0, k & 2 != 0 ? 1 : 0, k & 4 != 0 ? 1 : 0)
                let d = v - t; ecart[c * 48 + q * 8 + k] = (d * d * poids).sum()
            }
        } }
        func cout(_ c: Int, _ motif: UInt8, _ fg: UInt8, _ bg: UInt8) -> Float {
            var s: Float = 0
            for q in 0..<6 { s += ecart[c * 48 + q * 8 + Int(motif & bits[q] != 0 ? fg : bg)] }
            return s
        }
        // une seule couleur : elle doit toujours être posée, même si la ligne contenait déjà un dessin d'une autre couleur
        var depart = depart
        if seule, depart.fg != teintes[0] { depart.mosaique = false }
        typealias Pas = (cout: Float, avant: Etat, octet: UInt8)
        var tables: [[Etat: Pas]] = [], front: [Etat: Float] = [depart: 0]
        for c in 0..<n {
            var t: [Etat: Pas] = [:]
            t.reserveCapacity(600)
            func essai(_ de: Etat, _ s: Float, _ vers: Etat, _ o: UInt8, _ k: Float) { if let x = t[vers], x.cout <= s + k { return }; t[vers] = (s + k, de, o) }
            for (e, s) in front {
                let montre: UInt8 = e.maintien && e.mosaique ? e.tenu : 0x20
                let ici = cout(c, montre, e.fg, e.bg) + 0.002
                for f in teintes where !e.mosaique || f != e.fg { var v = e; v.mosaique = true; v.fg = f; essai(e, s, v, 0x10 + f, ici) }
                guard e.mosaique else { essai(e, s, e, 0x20, cout(c, 0x20, e.fg, e.bg)); continue }
                if !e.maintien { var v = e; v.maintien = true; essai(e, s, v, 0x1E, cout(c, e.tenu, e.fg, e.bg) + 0.002) }
                if !seule {
                    if e.bg != e.fg { var v = e; v.bg = e.fg; essai(e, s, v, 0x1D, cout(c, montre, e.fg, e.fg) + 0.002) }
                    if e.bg != 0 { var v = e; v.bg = 0; essai(e, s, v, 0x1C, cout(c, montre, e.fg, 0) + 0.002) }
                }
                var m: UInt8 = 0x20
                if e.fg != e.bg { for q in 0..<6 where ecart[c * 48 + q * 8 + Int(e.fg)] < ecart[c * 48 + q * 8 + Int(e.bg)] { m |= bits[q] } }
                var v = e; v.tenu = m; essai(e, s, v, m, cout(c, m, e.fg, e.bg))
            }
            // garde les pistes les plus prometteuses
            if t.count > 160 { let limite = t.values.map(\.cout).sorted()[160]; t = t.filter { $0.value.cout <= limite } }
            tables.append(t); front = t.mapValues(\.cout)
        }
        let libres = queue == 0 ? front : front.filter { $0.key.bg == 0 && $0.key.tenu == 0x20 }
        guard let fin = libres.min(by: { $0.value < $1.value })?.key else { return ([UInt8](repeating: 0x20, count: n), depart) }
        var o = [UInt8](repeating: 0x20, count: n), e = fin
        for c in (0..<n).reversed() { let x = tables[c][e]!; o[c] = x.octet; e = x.avant }
        return (o, fin)
    }

    /// Rangées modifiées (codes 7 bits), coin haut gauche du dessin en (r, c). Le texte voisin est gardé, sauf sur une ligne à effets (fond, double hauteur…).
    static func poser(_ im: ImageReduite, _ reg: ReglagesImage, rangees: [Int: [UInt8]], r: Int, c: Int) -> [Int: [UInt8]] {
        let y0 = min(24 - im.hauteur, max(1, r)), x0 = min(40 - im.largeur, max(1, c))
        var sortie = [[UInt8]](repeating: [], count: im.hauteur)
        sortie.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            DispatchQueue.concurrentPerform(iterations: im.hauteur) { y in
                var l = (rangees[y0 + y] ?? []).map { $0 & 0x7F }; l += [UInt8](repeating: 0x20, count: max(0, 40 - l.count))
                func couleur(_ o: UInt8) -> Bool { (0x01...0x07).contains(o) || (0x11...0x17).contains(o) }
                if l.contains(where: { $0 < 0x20 && !couleur($0) }) { l = [UInt8](repeating: 0x20, count: 40) }
                let debut = x0 - 1, fin = x0 + im.largeur
                let avant = l
                func etat(_ n: Int) -> Etat { var e = Etat(); if let k = avant.prefix(n).last(where: couleur) { e.mosaique = k > 0x10; e.fg = k & 7 }; return e }
                let x = ligne(im, y, reg, depart: etat(debut), queue: min(3, 40 - fin))
                l.replaceSubrange(debut..<(debut + x.octets.count), with: x.octets)
                let k = debut + x.octets.count
                if let i = avant.indices.first(where: { $0 >= k && avant[$0] != 0x20 }) {
                    var reprise: [UInt8] = x.fin.maintien ? [0x1F] : []
                    if !couleur(avant[i]) { let e = etat(k); reprise.append(e.mosaique ? 0x10 + e.fg : e.fg) }
                    for (q, o) in reprise.enumerated() where k + q < 40 { l[k + q] = o }
                }
                b[y] = l
            }
        }
        return Dictionary(uniqueKeysWithValues: sortie.enumerated().map { (y0 + $0.offset, $0.element) })
    }
}
