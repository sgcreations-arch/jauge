import Foundation

/// Ce qu'une lecture a fait d'une source. Rien n'est tu : une ligne illisible est comptée,
/// une erreur nommée, un état normal mais notable (dossier absent) noté.
public struct BilanSource: Equatable, Sendable {
  public var fichiers = 0
  public var lignes = 0
  public var illisibles = 0
  public var relusEnEntier = 0
  public var erreurs: [String] = []
  public var notes: [String] = []
  public init() {}
}

/// Les fichiers sous `dossier`, récursivement, triés ; nil si le dossier manque (note) ou
/// n'en est pas un (erreur).
func fichiers(sous dossier: URL, garder: (URL) -> Bool, bilan: inout BilanSource) -> [URL]? {
  var estDossier: ObjCBool = false
  guard FileManager.default.fileExists(atPath: dossier.path, isDirectory: &estDossier) else {
    bilan.notes.append("dossier absent : \(dossier.path)")
    return nil
  }
  guard estDossier.boolValue else {
    bilan.erreurs.append("pas un dossier : \(dossier.path)")
    return nil
  }
  guard let parcours = FileManager.default.enumerator(at: dossier, includingPropertiesForKeys: nil) else {
    bilan.erreurs.append("dossier illisible : \(dossier.path)")
    return nil
  }
  var liste: [URL] = []
  for case let url as URL in parcours where garder(url) { liste.append(url) }
  return liste.sorted { $0.path < $1.path }
}
