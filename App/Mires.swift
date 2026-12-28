// Images fixes envoyées avec le télétexte.
import SwiftUI

struct Barres: View {
    let c: [(Double, Double, Double)] = [(1, 1, 1), (0.75, 0.75, 0), (0, 0.75, 0.75), (0, 0.75, 0), (0.75, 0, 0.75), (0.75, 0, 0), (0, 0, 0.75), (0, 0, 0)]
    var body: some View {
        ZStack {
            HStack(spacing: 0) { ForEach(c.indices, id: \.self) { i in Rectangle().fill(Color(red: c[i].0, green: c[i].1, blue: c[i].2)) } }
            TTText(" TXT-INJECT ", size: 26).padding(.vertical, 6).background(TT.black)
        }
    }
}
struct Grille: View {
    var body: some View {
        Canvas { x, s in
            var p = Path()
            for i in 0...16 { let a = s.width * CGFloat(i) / 16; p.move(to: CGPoint(x: a, y: 0)); p.addLine(to: CGPoint(x: a, y: s.height)) }
            for i in 0...12 { let a = s.height * CGFloat(i) / 12; p.move(to: CGPoint(x: 0, y: a)); p.addLine(to: CGPoint(x: s.width, y: a)) }
            let d = s.height * 5 / 6
            p.addEllipse(in: CGRect(x: (s.width - d) / 2, y: (s.height - d) / 2, width: d, height: d))
            x.stroke(p, with: .color(.white), lineWidth: 1.5)
        }
    }
}
