import Foundation

public enum LectureTitre: Equatable, Sendable {
  case titre(session: String, titre: String)
  case sansTitre
  case illisible
}

// Ces fichiers portent aussi prompts, règles de permission et configurations : seuls ces deux
// champs sont déclarés, donc décodés (conception 1.3).
private struct SessionBrute: Decodable {
  let cliSessionId: String?
  let title: String?
}

public func lireTitre(_ donnees: Data) -> LectureTitre {
  guard let s = try? JSONDecoder().decode(SessionBrute.self, from: donnees) else { return .illisible }
  guard let session = s.cliSessionId, let titre = s.title, !titre.isEmpty else { return .sansTitre }
  return .titre(session: session, titre: titre)
}

/// Relit les `local_*.json` de l'app Claude ; un titre changé remplace l'ancien.
public func releverTitres(dossier: URL, cache: Cache) -> BilanSource {
  var bilan = BilanSource()
  let garder: (URL) -> Bool = { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }
  guard let liste = fichiers(sous: dossier, garder: garder, bilan: &bilan) else { return bilan }
  for url in liste {
    bilan.fichiers += 1
    guard let donnees = try? Data(contentsOf: url) else {
      bilan.illisibles += 1
      continue
    }
    switch lireTitre(donnees) {
    case .illisible:
      bilan.illisibles += 1
    case .sansTitre:
      continue
    case .titre(let session, let titre):
      do {
        try cache.base.requete("INSERT INTO titres (session_id, titre) VALUES (?, ?) ON CONFLICT (session_id) DO UPDATE SET titre = excluded.titre",
                               [.texte(session), .texte(titre)])
        bilan.lignes += 1
      } catch {
        bilan.erreurs.append("\(url.lastPathComponent) : \(error)")
      }
    }
  }
  return bilan
}
