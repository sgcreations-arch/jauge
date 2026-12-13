import Foundation
@testable import JaugeSources

/// Un dossier temporaire neuf par test.
func dossierTemporaire() throws -> URL {
  let d = FileManager.default.temporaryDirectory.appending(path: "jauge-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
  return d
}

/// Écrit `texte` dans `url`, dossiers compris, en remplaçant tout.
func ecrire(_ texte: String, dans url: URL) throws {
  try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data(texte.utf8).write(to: url)
}

/// Ajoute `texte` à la fin de `url`.
func ajouter(_ texte: String, a url: URL) throws {
  let fh = try FileHandle(forWritingTo: url)
  defer { try? fh.close() }
  try fh.seekToEnd()
  try fh.write(contentsOf: Data(texte.utf8))
}

/// Le cache `cache.sqlite` du dossier : ouvert neuf, ou rouvert s'il existe.
func cacheNeuf(_ dossier: URL) throws -> Cache {
  try Cache.ouvrir(dossier.appending(path: "cache.sqlite").path)
}

func compte(_ cache: Cache, _ table: String) throws -> Int? {
  try cache.base.entier("SELECT count(*) FROM \(table)")
}

/// Le fichier de la base contient-il ces octets ? Garde de la confidentialité (conception 1.3).
func contient(_ dossier: URL, _ texte: String) throws -> Bool {
  let octets = try Data(contentsOf: dossier.appending(path: "cache.sqlite"))
  return octets.range(of: Data(texte.utf8)) != nil
}
