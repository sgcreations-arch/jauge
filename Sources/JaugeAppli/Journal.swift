import Foundation

/// Le journal de l'appli (conception 1.4) : `jauge.log`, une ligne datée par événement, jamais le
/// contenu d'un fichier. Au-delà de `tailleMax` octets, il devient `jauge.log.1` — l'ancien `.1`
/// disparaît — et repart vide.
public final class Journal {
  public let fichier: URL
  let tailleMax: Int

  public init(fichier: URL, tailleMax: Int = 1_000_000) {
    self.fichier = fichier
    self.tailleMax = tailleMax
  }

  /// Ajoute une ligne ; un journal qui ne s'écrit pas lève, pour que ce soit dit ailleurs.
  public func ecrire(_ texte: String, a instant: Date) throws {
    let ligne = Data((ISO8601DateFormatter().string(from: instant) + " " + texte.replacingOccurrences(of: "\n", with: " ") + "\n").utf8)
    let fm = FileManager.default
    if let taille = (try? fm.attributesOfItem(atPath: fichier.path))?[.size] as? Int, taille + ligne.count > tailleMax {
      let ancien = fichier.appendingPathExtension("1")
      if fm.fileExists(atPath: ancien.path) { try fm.removeItem(at: ancien) }
      try fm.moveItem(at: fichier, to: ancien)
    }
    if !fm.fileExists(atPath: fichier.path) {
      try Data().write(to: fichier)
    }
    let h = try FileHandle(forWritingTo: fichier)
    defer { try? h.close() }
    try h.seekToEnd()
    try h.write(contentsOf: ligne)
  }
}
