// Affichage des pages repris de TXT-DIRECT (app/teletext.swift).
import SwiftUI
import AppKit
import CoreText

/// Page prête à afficher : 25 rangées de 40 octets.
struct TTPageData { var rows: [[UInt8]]; var national: Int }

func ttCharacter(_ b: UInt8, national: Int) -> Character {
    if let i = positionsNationales.firstIndex(of: b) {
        return jeuxNationaux[jeuxNationaux.indices.contains(national) ? national : 0][i]
    }
    return Character(UnicodeScalar(b))
}

// MARK: - Mise en page (attributs de la norme)

struct TTCell: Equatable {
    var ch: UInt8 = 0x20
    var fg: UInt8 = 7
    var bg: UInt8 = 0
    var mosaic = false
    var separated = false
    var flash = false
    var conceal = false
    var doubleHeight = false
    var hidden = false        // rangée masquée par une double hauteur au-dessus
}

/// Applique les attributs d'espacement (couleurs, mosaïques, double hauteur…) d'une page.
/// `headerPrefix` remplit les colonnes 0–7 de la rangée 0 (numéro de page affiché).
func layoutPage(_ d: TTPageData, headerPrefix: String) -> [[TTCell]] {
    var grid = [[TTCell]](repeating: [TTCell](repeating: TTCell(), count: 40), count: 25)
    var r = 0
    while r < 25 {
        var row = d.rows[r]
        if r == 0 {
            let pre = Array(headerPrefix.utf8.prefix(8))
            for i in 0..<8 { row[i] = i < pre.count ? pre[i] : 0x20 }
        }
        var fg: UInt8 = 7, bg: UInt8 = 0
        var mosaic = false, sep = false, flash = false, conceal = false, dh = false, hold = false
        var held: UInt8 = 0x20, heldSep = false
        var rowHasDH = false
        for c in 0..<40 {
            let b = row[c] & 0x7F
            switch b {                       // attributs « Set-At » : effet sur la case elle-même
            case 0x09: flash = false
            case 0x0C: if dh { held = 0x20 }; dh = false
            case 0x18: conceal = true
            case 0x19: sep = false
            case 0x1A: sep = true
            case 0x1C: bg = 0
            case 0x1D: bg = fg
            case 0x1E: hold = true
            default: break
            }
            var cell = TTCell(fg: fg, bg: bg, flash: flash, conceal: conceal, doubleHeight: dh)
            if b < 0x20 {
                if hold && mosaic && held != 0x20 { cell.ch = held; cell.mosaic = true; cell.separated = heldSep }
            } else if mosaic && (b & 0x20) != 0 {
                cell.ch = b; cell.mosaic = true; cell.separated = sep
                held = b; heldSep = sep
            } else {
                cell.ch = b
            }
            grid[r][c] = cell
            switch b {                       // attributs « Set-After » : effet à partir de la case suivante
            case 0x00...0x07:
                fg = b; if mosaic { held = 0x20 }; mosaic = false; conceal = false
            case 0x08: flash = true
            case 0x0D:
                if r > 0 && r < 23 { if !dh { held = 0x20 }; dh = true; rowHasDH = true }
            case 0x10...0x17:
                fg = b - 0x10; mosaic = true; conceal = false
            case 0x1F: hold = false
            default: break
            }
        }
        if rowHasDH {
            for c in 0..<40 { grid[r + 1][c] = TTCell(bg: grid[r][c].bg, hidden: true) }
            r += 2
        } else {
            r += 1
        }
    }
    return grid
}

// MARK: - Rendu

let ttPalette: [Color] = [
    Color(red: 0, green: 0, blue: 0), Color(red: 1, green: 0, blue: 0),
    Color(red: 0, green: 1, blue: 0), Color(red: 1, green: 1, blue: 0),
    Color(red: 0, green: 0, blue: 1), Color(red: 1, green: 0, blue: 1),
    Color(red: 0, green: 1, blue: 1), Color(red: 1, green: 1, blue: 1),
]

/// Contours des caractères de la police Bedstead (copie du générateur de caractères des téléviseurs),
/// normalisés dans une case unité (0…1, y vers le bas).
final class TTGlyphs: @unchecked Sendable {
    static let shared = TTGlyphs()
    private let lock = NSLock()
    private var cache: [Character: CGPath?] = [:]
    private let fonts: [CTFont]

    private init() {
        var list: [CTFont] = []
        let candidates = [Bundle.main.url(forResource: "bedstead", withExtension: "otf"),
                          Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("bedstead.otf")]
        for u in candidates.compactMap({ $0 }) {
            if let descs = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor],
               let d = descs.first {
                list.append(CTFontCreateWithFontDescriptor(d, 100, nil))
                break
            }
        }
        list.append(CTFontCreateWithName("Menlo" as CFString, 100, nil))
        fonts = list
    }

    func path(for ch: Character) -> CGPath? {
        lock.lock(); defer { lock.unlock() }
        if let p = cache[ch] { return p }
        var result: CGPath? = nil
        let utf16 = Array(String(ch).utf16)
        for font in fonts {
            var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
            guard CTFontGetGlyphsForCharacters(font, utf16, &glyphs, utf16.count), glyphs[0] != 0 else { continue }
            var adv = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, &adv, 1)
            let asc = CTFontGetAscent(font), desc = CTFontGetDescent(font)
            guard adv.width > 0, asc + desc > 0 else { continue }
            var t = CGAffineTransform(a: 1 / adv.width, b: 0, c: 0, d: -1 / (asc + desc), tx: 0, ty: asc / (asc + desc))
            result = CTFontCreatePathForGlyph(font, glyphs[0], &t)
            break
        }
        cache[ch] = result
        return result
    }
}

/// Dessin d'une page, indépendant de la cible : `fill(chemin, couleur 0–7)`.
/// Utilisé par l'écran (SwiftUI) et par la sortie NDI (CGContext hors écran).
func teletextShapes(size: CGSize, cells: [[TTCell]], national: Int, reveal: Bool, flashOn: Bool,
                    fill: (CGPath, Int) -> Void) {
    let cw = size.width / 40, chh = size.height / 25
    // fonds
    for r in 0..<25 {
        for c in 0..<40 {
            let bg = Int(cells[r][c].bg)
            guard bg != 0 else { continue }
            fill(CGPath(rect: CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * chh, width: cw + 0.5, height: chh + 0.5), transform: nil), bg)
        }
    }
    // caractères et mosaïques
    let bits: [UInt8] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x40]
    let ys: [CGFloat] = [0, 0.3, 0.7, 1.0]
    for r in 0..<25 {
        for c in 0..<40 {
            let cell = cells[r][c]
            if cell.hidden || cell.ch == 0x20 { continue }
            if cell.flash && !flashOn { continue }
            if cell.conceal && !reveal { continue }
            let h = cell.doubleHeight ? chh * 2 : chh
            let rect = CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * chh, width: cw, height: h)
            let fg = Int(cell.fg)
            if cell.mosaic {
                let p = CGMutablePath()
                for i in 0..<6 where cell.ch & bits[i] != 0 {
                    let col = CGFloat(i % 2), row = i / 2
                    var bx = rect.minX + col * cw / 2, bw = cw / 2
                    let by = rect.minY + ys[row] * h
                    var bh = (ys[row + 1] - ys[row]) * h
                    if cell.separated { bx += cw / 6; bw -= cw / 6; bh -= h / 10 }
                    p.addRect(CGRect(x: bx, y: by, width: bw + (cell.separated ? 0 : 0.3), height: bh + (cell.separated ? 0 : 0.3)))
                }
                fill(p, fg)
            } else if cell.ch == 0x7F {
                fill(CGPath(rect: rect, transform: nil), fg)
            } else if let g = TTGlyphs.shared.path(for: ttCharacter(cell.ch, national: national)) {
                var t = CGAffineTransform(a: rect.width, b: 0, c: 0, d: rect.height, tx: rect.minX, ty: rect.minY)
                if let moved = g.copy(using: &t) { fill(moved, fg) }
            }
        }
    }
}

func drawTeletext(_ ctx: inout GraphicsContext, size: CGSize, cells: [[TTCell]], national: Int,
                  reveal: Bool, flashOn: Bool) {
    let c = ctx
    teletextShapes(size: size, cells: cells, national: national, reveal: reveal, flashOn: flashOn) { p, i in
        c.fill(Path(p), with: .color(ttPalette[i]))
    }
}

/// Écran télétexte (format 4:3), redessiné deux fois par seconde pour le clignotement.
struct TeletextScreen: View {
    let cells: [[TTCell]]?
    let national: Int
    let reveal: Bool
    let placeholder: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { tl in
            let flashOn = Int(tl.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            Canvas { ctx, size in
                if let cells {
                    drawTeletext(&ctx, size: size, cells: cells, national: national, reveal: reveal, flashOn: flashOn)
                }
            }
        }
        .background(Color.black)
        .overlay {
            if let placeholder {
                Text(placeholder)
                    .font(TT.font(16))
                    .foregroundStyle(TT.cyan)
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
    }
}
