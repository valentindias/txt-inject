// Interface « façon télétexte » : fond noir, police Bedstead (générateur de caractères des téléviseurs),
// les 8 couleurs du télétexte, bandeaux de rubrique, touches Fastext colorées.
// Thème repris de TXT-DIRECT (app/ui.swift).
import SwiftUI
import AppKit
import CoreText

var langue: Locale { appLang.locale }

// MARK: - Thème

/// Majuscules sans accents : la police des téléviseurs n'a pas de capitales accentuées dignes de ce nom
/// (le télétexte français écrivait d'ailleurs « TELETEXTE » en capitales).
func ttUpper(_ s: String) -> String {
    s.uppercased(with: langue).folding(options: .diacriticInsensitive, locale: langue)
}

enum TT {
    static let black   = Color(red: 0, green: 0, blue: 0)
    static let red     = Color(red: 1, green: 0.13, blue: 0.13)
    static let green   = Color(red: 0.1, green: 1, blue: 0.1)
    static let yellow  = Color(red: 1, green: 1, blue: 0.1)
    static let blue    = Color(red: 0.1, green: 0.25, blue: 1)
    static let magenta = Color(red: 1, green: 0.15, blue: 1)
    static let cyan    = Color(red: 0.1, green: 1, blue: 1)
    static let orange  = Color(red: 1, green: 0.6, blue: 0.1)
    static let white   = Color(red: 1, green: 1, blue: 1)
    static let dim     = Color(white: 0.55)
    static let panel   = Color(white: 0.09)

    /// Police Bedstead (enregistrée au lancement) ; repli sur Menlo.
    static func font(_ size: CGFloat) -> Font { fontRegistered ? .custom("Bedstead", size: size) : .system(size: size, design: .monospaced) }
    nonisolated(unsafe) static var fontRegistered = false

    static func registerFont() {
        let candidates = [Bundle.main.url(forResource: "bedstead", withExtension: "otf"),
                          Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("bedstead.otf")]
        for u in candidates.compactMap({ $0 }) where FileManager.default.fileExists(atPath: u.path) {
            var err: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(u as CFURL, .process, &err) || NSFont(name: "Bedstead", size: 12) != nil {
                fontRegistered = true
                return
            }
        }
    }
}

/// Texte télétexte : police Bedstead, majuscules facultatives.
struct TTText: View {
    let text: String
    var size: CGFloat = 14
    var color: Color = TT.white
    var upper = false
    init(_ text: String, size: CGFloat = 14, color: Color = TT.white, upper: Bool = false) {
        self.text = text; self.size = size; self.color = color; self.upper = upper
    }
    var body: some View {
        Text(upper ? ttUpper(text) : text)
            .font(TT.font(size))
            .foregroundStyle(color)
    }
}

/// Texte en double hauteur, comme le code de contrôle 0x0D du télétexte.
struct TTDoubleHeight: View {
    let text: String
    var size: CGFloat = 16
    var color: Color = TT.yellow
    var body: some View {
        Text(text)
            .font(TT.font(size))
            .foregroundStyle(color)
            .scaleEffect(x: 1, y: 2, anchor: .center)
            .frame(height: size * 2.1)
    }
}

/// Bande décorative en mosaïques (« sextants ») qui s'effiloche vers la droite, comme les bandeaux des pages d'accueil.
struct MosaicStrip: View {
    let color: Color
    var seed: UInt64 = 7
    // motifs de 6 cellules (bits : haut-g, haut-d, milieu-g, milieu-d, bas-g, bas-d), du plein au vide
    private static let ramp: [Int] = [0x3F, 0x3F, 0x3F, 0x2F, 0x3D, 0x2D, 0x1E, 0x25, 0x1A, 0x24, 0x09, 0x20, 0x02, 0x10, 0x00]
    var body: some View {
        Canvas { ctx, size in
            let cw: CGFloat = 10, h = size.height
            let n = Int(size.width / cw)
            guard n > 0 else { return }
            var p = Path()
            for i in 0..<n {
                // position dans la rampe, avec un léger décalage propre à chaque bandeau
                let t = Double(i) / Double(n)
                let k = min(MosaicStrip.ramp.count - 1, Int(t * Double(MosaicStrip.ramp.count) + Double((seed + UInt64(i)) % 2)))
                let bits = MosaicStrip.ramp[k]
                for b in 0..<6 where bits & (1 << b) != 0 {
                    let col = CGFloat(b % 2), row = CGFloat(b / 2)
                    p.addRect(CGRect(x: CGFloat(i) * cw + col * cw / 2, y: row * h / 3, width: cw / 2 + 0.3, height: h / 3 + 0.3))
                }
            }
            ctx.fill(p, with: .color(color))
        }
        .frame(height: 18)
    }
}

/// Bouton plein façon touche Fastext.
struct TTButtonStyle: ButtonStyle {
    var bg: Color
    var fg: Color = TT.black
    var size: CGFloat = 14
    var wide = false
    func makeBody(configuration: Configuration) -> some View {
        TTButtonBody(configuration: configuration, bg: bg, fg: fg, size: size, wide: wide)
    }
    private struct TTButtonBody: View {
        let configuration: Configuration
        let bg: Color, fg: Color, size: CGFloat, wide: Bool
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(TT.font(size))
                .foregroundStyle(fg)
                .padding(.horizontal, wide ? 16 : 9)
                .padding(.vertical, wide ? 8 : 4)
                .background(bg.opacity(configuration.isPressed ? 0.65 : 1))
                .opacity(enabled ? 1 : 0.3)
                .contentShape(Rectangle())
        }
    }
}

/// Choix exclusif sous forme de pavés colorés.
struct TTChoice<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var color: Color = TT.cyan
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let (v, label) = options[i]
                Button { selection = v } label: { Text(ttUpper(label)) }
                    .buttonStyle(TTButtonStyle(bg: selection == v ? color : TT.panel, fg: selection == v ? TT.black : color, size: 13))
            }
        }
    }
}

/// Case à cocher télétexte.
struct TTCheck: View {
    @Binding var isOn: Bool
    let label: String
    var color: Color = TT.green
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 8) {
                ZStack {
                    Rectangle().stroke(color, lineWidth: 2).frame(width: 14, height: 14)
                    if isOn { Rectangle().fill(color).frame(width: 8, height: 8) }
                }
                TTText(label, size: 13, color: isOn ? TT.white : TT.dim)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Rubrique : bandeau coloré numéroté + contenu.
struct TTSection<Content: View>: View {
    let number: Int
    let title: String
    let color: Color
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(" \(number) ")
                    .font(TT.font(17)).foregroundStyle(TT.black)
                    .padding(.vertical, 3)
                    .background(color)
                Text("  " + ttUpper(title))
                    .font(TT.font(17)).foregroundStyle(color)
                    .fixedSize()
                MosaicStrip(color: color, seed: UInt64(number * 97))
                    .padding(.leading, 10)
            }
            VStack(alignment: .leading, spacing: 11) { content }
                .padding(.top, 12)
                .padding(.leading, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TTStat: View {
    let label: String
    let value: String
    var color: Color = TT.white
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            TTText(label, size: 11, color: TT.cyan, upper: true).lineLimit(1)
            TTText(value, size: 19, color: color).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TTHint: View {
    let text: String
    var color: Color = TT.dim
    var body: some View {
        Text(text).font(TT.font(12)).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Bande du signal VBI, sous l'écran vidéo : trame 1 (lignes 6–23) en haut, trame 2 (318–335) en bas.
struct VBIStrip: View {
    let image: NSImage?
    let frame: Int64
    var body: some View {
        ZStack {
            Rectangle().fill(TT.panel)
            if let img = image {
                Image(nsImage: img)          // remplacée sur place, sans fondu
                    .interpolation(.none)
                    .resizable()
            }
            GeometryReader { g in
                Rectangle().fill(TT.magenta.opacity(0.8)).frame(height: 1).offset(y: g.size.height / 2)
            }
        }
        .overlay(Rectangle().stroke(TT.magenta.opacity(0.5), lineWidth: 1))
        .help(tr("Lignes télétexte du signal : trame 1 en haut, trame 2 en bas.", "Teletext lines of the signal: field 1 on top, field 2 below.", "Linhas de teletexto do sinal: campo 1 em cima, campo 2 em baixo.", "Líneas de teletexto de la señal: campo 1 arriba, campo 2 abajo.", "Videotextzeilen des Signals: Halbbild 1 oben, Halbbild 2 unten.", "Righe teletext del segnale: semiquadro 1 in alto, semiquadro 2 in basso."))
    }
}

/// Écran carré à contour gris, commun à la vidéo et au télétexte.
struct TTScreenFrame<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack { Rectangle().fill(TT.black); content }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .clipped()
            .padding(2)
            .overlay(Rectangle().stroke(Color(white: 0.45), lineWidth: 2))
    }
}

/// Étiquette pleine (« chip ») façon télétexte.
struct TTChip: View {
    let text: String
    var bg: Color
    var fg: Color = TT.black
    var size: CGFloat = 14
    var body: some View {
        Text(" " + text + " ").font(TT.font(size)).foregroundStyle(fg).padding(.vertical, 1).background(bg)
    }
}

/// Étiquette de même gabarit que les boutons (TTButtonStyle, taille 12) : VIDÉO, TÉLÉTEXTE.
struct TTLabel: View {
    let text: String
    var bg: Color
    var fg: Color = TT.black
    var body: some View {
        Text(text).font(TT.font(12)).foregroundStyle(fg)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(bg)
    }
}

/// Réglages de la fenêtre que SwiftUI n'expose pas : format 4:3 imposé, déplacement par le fond,
/// barre de titre transparente (remplacée par la ligne d'en-tête télétexte).
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.styleMask.insert(.fullSizeContentView)
            w.isMovableByWindowBackground = true
            w.backgroundColor = .black
            // la barre de titre fait partie du contenu (fullSizeContentView) : le 4:3 porte sur la fenêtre entière
            w.aspectRatio = NSSize(width: 4, height: 3)
            w.minSize = NSSize(width: 1200, height: 900)
            var f = w.frame
            let h = (f.width * 3 / 4).rounded()
            if abs(f.height - h) > 0.5 {
                f.origin.y += f.height - h
                f.size.height = h
                w.setFrame(f, display: true)
            }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
