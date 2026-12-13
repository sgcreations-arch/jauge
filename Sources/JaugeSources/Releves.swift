import Foundation

public struct Releve: Equatable, Sendable {
  public let t: Date
  public let cinqHeures: Double?
  public let semaine: Double?
}

// `org` n'est pas déclaré : il n'est jamais décodé (conception 1.3).
private struct HistoriqueBrut: Decodable { let samples: [SampleBrut] }
private struct SampleBrut: Decodable { let t: Double; let u: UBrut? }
private struct UBrut: Decodable { let fh: Double?; let sd: Double? }

/// `plan-usage-history.json` de l'app Claude : `t` en millisecondes, `u.fh` = % 5 h,
/// `u.sd` = % semaine. nil si le fichier est illisible.
public func lireReleves(_ donnees: Data) -> [Releve]? {
  guard let h = try? JSONDecoder().decode(HistoriqueBrut.self, from: donnees) else { return nil }
  return h.samples.map { Releve(t: Date(timeIntervalSince1970: $0.t / 1000), cinqHeures: $0.u?.fh, semaine: $0.u?.sd) }
}

/// Relit tout le fichier (une poignée de relevés) ; un relevé déjà connu n'est pas doublé.
public func releverReleves(fichier: URL, cache: Cache) -> BilanSource {
  var bilan = BilanSource()
  guard FileManager.default.fileExists(atPath: fichier.path) else {
    bilan.notes.append("fichier absent : \(fichier.path)")
    return bilan
  }
  bilan.fichiers = 1
  guard let donnees = try? Data(contentsOf: fichier), let releves = lireReleves(donnees) else {
    bilan.illisibles = 1
    bilan.erreurs.append("illisible : \(fichier.path)")
    return bilan
  }
  do {
    try cache.base.transaction {
      for r in releves {
        try cache.base.requete("INSERT OR IGNORE INTO releves (t, cinq_heures, semaine) VALUES (?, ?, ?)",
                               [.reel(r.t.timeIntervalSince1970), r.cinqHeures.map(Valeur.reel) ?? .nul,
                                r.semaine.map(Valeur.reel) ?? .nul])
      }
    }
    bilan.lignes = releves.count
  } catch {
    bilan.erreurs.append("\(fichier.lastPathComponent) : \(error)")
  }
  return bilan
}
