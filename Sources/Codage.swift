// Codage des octets télétexte (ETS 300 706) : Hamming 8/4, parité impaire, jeux nationaux.
import Foundation

let hammingCodes: [UInt8] = [0x15, 0x02, 0x49, 0x5E, 0x64, 0x73, 0x38, 0x2F,
                             0xD0, 0xC7, 0x8C, 0x9B, 0xA1, 0xB6, 0xFD, 0xEA]

func ham(_ v: Int) -> UInt8 { hammingCodes[v & 15] }

/// Décodage Hamming 8/4 avec correction d'un bit ; nil si l'octet est irrécupérable.
func unham(_ b: UInt8) -> Int? { hammingCodes.firstIndex { ($0 ^ b).nonzeroBitCount <= 1 } }

func parite(_ b: UInt8) -> UInt8 {
    let c = b & 0x7F
    return c.nonzeroBitCount & 1 == 1 ? c : c | 0x80
}

/// Adresse d'un paquet : magazine (1 à 8) et rangée (0 à 31).
func adresse(_ mag: Int, _ rangee: Int) -> [UInt8] { [ham((mag & 7) | ((rangee & 1) << 3)), ham(rangee >> 1)] }

let positionsNationales: [UInt8] = [0x23, 0x24, 0x40, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60, 0x7B, 0x7C, 0x7D, 0x7E]
let jeuxNationaux: [[Character]] = [
    ["£", "$", "@", "←", "½", "→", "↑", "#", "―", "¼", "‖", "¾", "÷"],   // 0 anglais
    ["#", "$", "§", "Ä", "Ö", "Ü", "^", "_", "°", "ä", "ö", "ü", "ß"],   // 1 allemand
    ["#", "¤", "É", "Ä", "Ö", "Å", "Ü", "_", "é", "ä", "ö", "å", "ü"],   // 2 suédois / finnois
    ["£", "$", "é", "°", "ç", "→", "↑", "#", "ù", "à", "ò", "è", "ì"],   // 3 italien
    ["é", "ï", "à", "ë", "ê", "ù", "î", "#", "è", "â", "ô", "û", "ç"],   // 4 français
    ["ç", "$", "¡", "á", "é", "í", "ó", "ú", "¿", "ü", "ñ", "è", "à"],   // 5 espagnol / portugais
    ["#", "ů", "č", "ť", "ž", "ý", "í", "ř", "é", "á", "ě", "ú", "š"],   // 6 tchèque / slovaque
]

/// Texte → codes télétexte 7 bits. Un accent absent du jeu choisi perd son accent ; sinon « ? ».
func coder(_ texte: String, jeu: Int) -> [UInt8] {
    let table = jeuxNationaux[jeuxNationaux.indices.contains(jeu) ? jeu : 0]
    func un(_ c: Character) -> UInt8? {
        if let i = table.firstIndex(of: c) { return positionsNationales[i] }
        guard let a = c.asciiValue, a < 0x7F, !positionsNationales.contains(a) else { return nil }
        return a
    }
    return texte.map { c in
        if let b = un(c) { return b }
        if c == "’" { return 0x27 }
        let nu = String(c).folding(options: .diacriticInsensitive, locale: nil)
        return nu.count == 1 ? un(Character(nu)) ?? 0x3F : 0x3F
    }
}

/// Exactement `n` colonnes, complétées par des espaces, avec parité.
func ligne(_ codes: [UInt8], _ n: Int = 40) -> [UInt8] {
    (Array(codes.prefix(n)) + Array(repeating: 0x20, count: max(0, n - codes.count))).map(parite)
}
