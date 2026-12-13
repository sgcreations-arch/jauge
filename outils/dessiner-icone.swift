// Dessine l'icône de Jauge (étape 6c, le cadran choisi le 12/12/2026) et l'assemble en
// .icns : un demi-cercle vert, orange, rouge, l'aiguille à 82 %, sur un carré arrondi sombre.
// Aucune image externe : l'icône est ce code. Rejouable ; n'écrit que le fichier demandé.
//   swift outils/dessiner-icone.swift Donnees/AppIcon.icns
import AppKit
import SwiftUI

struct Cadran: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 185, style: .continuous)
        .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.18, blue: 0.24), Color(red: 0.07, green: 0.08, blue: 0.11)],
                             startPoint: .top, endPoint: .bottom))
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.28), radius: 18, y: 10)
      ZStack {
        ForEach(0..<3) { i in
          Circle()
            .trim(from: 0.5 + Double(i) / 6 + 0.005, to: 0.5 + Double(i + 1) / 6 - 0.005)
            .stroke([Color.green, Color.orange, Color.red][i], style: StrokeStyle(lineWidth: 70, lineCap: .butt))
            .frame(width: 560, height: 560)
        }
        Capsule().fill(.white).frame(width: 26, height: 250)
          .offset(y: -125).rotationEffect(.degrees(-90 + 0.82 * 180))
        Circle().fill(.white).frame(width: 70, height: 70)
      }
      .offset(y: 130)
    }
    .frame(width: 1024, height: 1024)
  }
}

guard CommandLine.arguments.count == 2, CommandLine.arguments[1].hasSuffix(".icns") else {
  print("Usage : swift outils/dessiner-icone.swift <fichier.icns>")
  exit(2)
}
let sortie = URL(filePath: CommandLine.arguments[1])
let jeu = FileManager.default.temporaryDirectory.appending(path: "Jauge-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: jeu, withIntermediateDirectories: true)

// Les dix images qu'attend iconutil : chaque taille en 1x et en 2x.
MainActor.assumeIsolated {
  for base in [16, 32, 128, 256, 512] {
    for (facteur, suffixe) in [(1, ""), (2, "@2x")] {
      let r = ImageRenderer(content: Cadran())
      r.scale = CGFloat(base * facteur) / 1024
      guard let cg = r.cgImage else { print("rendu impossible"); exit(1) }
      let rep = NSBitmapImageRep(cgImage: cg)
      guard let png = rep.representation(using: .png, properties: [:]) else { print("PNG impossible"); exit(1) }
      try! png.write(to: jeu.appending(path: "icon_\(base)x\(base)\(suffixe).png"))
    }
  }
}
let p = Process()
p.executableURL = URL(filePath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", jeu.path, "-o", sortie.path]
try p.run()
p.waitUntilExit()
try? FileManager.default.removeItem(at: jeu)
guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: sortie.path) else {
  print("iconutil a échoué (\(p.terminationStatus)) : rien n'est écrit")
  exit(1)
}
print("icône écrite : \(sortie.path)")
