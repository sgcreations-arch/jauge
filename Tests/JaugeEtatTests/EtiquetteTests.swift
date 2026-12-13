import AppKit
import Testing
@testable import JaugeAppli
@testable import JaugeEtat

/// Conception 3.1 : la barre dit la semaine, orange au-delà de 30 % de risque, rouge au-delà de 50 %
/// ou à 90 %, grise quand c'est estimé. La panne d'origine : macOS reteinte une image « modèle » à la
/// couleur de la barre — une alerte dessinée ainsi y serait noire ou blanche, comme un jour calme.
@MainActor @Suite("Étiquette de la barre") struct EtiquetteTests {
  struct Pixel {
    let r, g, b, a: Double
  }

  func pixels(_ i: NSImage) -> [Pixel] {
    guard let rep = i.representations.first as? NSBitmapImageRep else { return [] }
    var p: [Pixel] = []
    for x in 0..<rep.pixelsWide {
      for y in 0..<rep.pixelsHigh {
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
        p.append(Pixel(r: c.redComponent, g: c.greenComponent, b: c.blueComponent, a: c.alphaComponent))
      }
    }
    return p
  }

  @Test("BA1 — une alerte orange reste orange dans la barre : l'image n'est pas un modèle (la panne d'origine)")
  func ba1() {
    let i = imageBarre(texte: "52 % → 81 %", teinte: .orange)
    #expect(!i.isTemplate)
    #expect(pixels(i).contains { $0.a > 0.9 && $0.r > 0.85 && (0.4...0.75).contains($0.g) && $0.b < 0.3 })
  }

  @Test("BA2 — le rouge est rouge, pas orange")
  func ba2() {
    let i = imageBarre(texte: "91 %", teinte: .rouge)
    #expect(!i.isTemplate)
    #expect(pixels(i).contains { $0.a > 0.9 && $0.r > 0.85 && $0.g < 0.4 && $0.b < 0.4 })
    #expect(!pixels(i).contains { $0.a > 0.9 && (0.45...0.75).contains($0.g) && $0.b < 0.3 })
  }

  @Test("BA3 — normale : un modèle opaque, que macOS teinte comme la barre ; estimée : le même, à demi transparent, donc gris")
  func ba3() {
    let n = imageBarre(texte: "14 % → 31 %", teinte: .normale)
    #expect(n.isTemplate)
    #expect((pixels(n).map(\.a).max() ?? 0) > 0.9)
    let e = imageBarre(texte: "14 % → 31 %", teinte: .estimee)
    #expect(e.isTemplate)
    #expect((0.4...0.6).contains(pixels(e).map(\.a).max() ?? 0))
  }

  @Test("BA4 — la hauteur de la barre des menus, le symbole puis le texte, qui s'allonge avec lui")
  func ba4() {
    let court = imageBarre(texte: "!", teinte: .orange)
    let long = imageBarre(texte: "14 % → 31 %", teinte: .normale)
    #expect(long.size.height == NSStatusBar.system.thickness)
    #expect(long.size.width > court.size.width + 30)
    // Le texte est dessiné : de l'encre dans la moitié droite, où le symbole n'est pas.
    let rep = try! #require(long.representations.first as? NSBitmapImageRep)
    let encre = (rep.pixelsWide / 2..<rep.pixelsWide).contains { x in
      (0..<rep.pixelsHigh).contains { y in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
    }
    #expect(encre)
  }
}
