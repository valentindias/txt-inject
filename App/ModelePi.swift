// Modèles de Raspberry Pi à sortie composite. Les réglages PAL sont communs ; la prise et le système changent.
import Foundation

enum ModelePi: String, CaseIterable, Identifiable {
    case un, deux, trois, quatre, zero, zero2
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .un: return "Pi 1 (A+ / B / B+)"
        case .deux: return "Pi 2 B"
        case .trois: return "Pi 3 (A+ / B / B+)"
        case .quatre: return "Pi 4 B"
        case .zero: return "Pi Zero / Zero W"
        case .zero2: return "Pi Zero 2 W"
        }
    }
    /// Prise à utiliser et système à installer.
    var aide: String {
        let jack = tr("jack 3,5 mm", "3.5 mm jack", "jack de 3,5 mm", "jack de 3,5 mm", "3,5-mm-Klinke", "jack da 3,5 mm")
        let prise: String
        switch self {
        case .un: prise = tr("prise RCA jaune (A, B) ou \(jack) (A+, B+)", "yellow RCA socket (A, B) or \(jack) (A+, B+)", "RCA amarela (A, B) ou \(jack) (A+, B+)", "RCA amarillo (A, B) o \(jack) (A+, B+)", "gelbe Cinchbuchse (A, B) oder \(jack) (A+, B+)", "presa RCA gialla (A, B) o \(jack) (A+, B+)")
        case .deux, .trois, .quatre: prise = jack
        case .zero: prise = tr("contacts « TV » à souder", "“TV” pads to solder", "contactos «TV» a soldar", "contactos «TV» para soldar", "„TV“-Kontakte zum Löten", "contatti «TV» da saldare")
        case .zero2: prise = tr("contacts à souder sous la carte", "pads to solder under the board", "contactos a soldar por baixo da placa", "contactos para soldar bajo la placa", "Kontakte zum Löten unter der Platine", "contatti da saldare sotto la scheda")
        }
        let bits = [.un, .deux, .zero].contains(self) ? "32-bit" : "64-bit"
        return prise + " · Raspberry Pi OS Lite (\(bits))" + (self == .un ? tr(" · 512 Mo minimum", " · 512 MB minimum", " · mínimo 512 MB", " · mínimo 512 MB", " · mindestens 512 MB", " · minimo 512 MB") : "")
    }
    /// D'après le nom que le Pi donne lui-même, par exemple « Raspberry Pi 3 Model B Plus Rev 1.3 ».
    static func reconnaitre(_ n: String) -> ModelePi? {
        if n.contains("Pi Zero 2") { return .zero2 }
        if n.contains("Pi Zero") { return .zero }
        for (t, m) in [("Pi 2 Model", ModelePi.deux), ("Pi 3 Model", .trois), ("Pi 4 Model", .quatre), ("Pi Model", .un)] where n.contains(t) { return m }
        return nil
    }
}
