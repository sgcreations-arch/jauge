import AppKit
import JaugeEtat

/// L'étiquette de la barre des menus : le symbole de jauge, puis le texte de la semaine
/// (conception 3.1). macOS reteinte une image « modèle » à la couleur de la barre : c'est voulu
/// pour la teinte normale et pour l'estimé (en demi-transparence, donc gris), et ce serait faux
/// pour une alerte — l'orange et le rouge sont donc dessinés en couleur, dans une image qui n'est
/// pas un modèle. Dessinée une fois par cycle, à l'apparence du moment.
@MainActor
public func imageBarre(texte: String, teinte: Teinte, echelle: CGFloat = 2) -> NSImage {
  let police = NSFont.menuBarFont(ofSize: 0)
  let hauteur = NSStatusBar.system.thickness
  let couleur: NSColor = switch teinte {
  case .orange: .systemOrange
  case .rouge: .systemRed
  case .normale: .black
  case .estimee: .black.withAlphaComponent(0.5)
  }
  let configuration = NSImage.SymbolConfiguration(pointSize: police.pointSize, weight: .regular)
    .applying(NSImage.SymbolConfiguration(paletteColors: [couleur]))
  let symbole = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: nil)?
    .withSymbolConfiguration(configuration)
  let chaine = NSAttributedString(string: texte, attributes: [.font: police, .foregroundColor: couleur])
  let tailleSymbole = symbole?.size ?? .zero
  let tailleTexte = chaine.size()
  let espace: CGFloat = symbole == nil ? 0 : 4
  let largeur = ceil(tailleSymbole.width + espace + tailleTexte.width)
  guard largeur > 0,
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(largeur * echelle), pixelsHigh: Int(hauteur * echelle),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
  else { return NSImage(size: .zero) }
  rep.size = NSSize(width: largeur, height: hauteur)
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  symbole?.draw(in: NSRect(x: 0, y: (hauteur - tailleSymbole.height) / 2, width: tailleSymbole.width, height: tailleSymbole.height))
  chaine.draw(at: NSPoint(x: tailleSymbole.width + espace, y: (hauteur - tailleTexte.height) / 2))
  NSGraphicsContext.restoreGraphicsState()
  let image = NSImage(size: rep.size)
  image.addRepresentation(rep)
  image.isTemplate = teinte == .normale || teinte == .estimee
  return image
}
