import Foundation

public enum EtatMesure: String, Equatable, Sendable {
  case ok, indisponible, non_applicable
}

public struct JaugeMesuree: Equatable, Sendable {
  public let cle: String
  public let libelle: String
  public let pct: Double?
  public let remise: Date?
}

public struct Mesure: Equatable, Sendable {
  public let t: Date
  public let etat: EtatMesure
  public let forfait: String?
  public let jauges: [JaugeMesuree]
  public let raison: String?
}

/// Conception 1.4 : `5-hour limit` → `cinq_heures`, `Weekly · all models` → `semaine`,
/// `Weekly · <Nom>` → `semaine_<nom>` (minuscules, espaces en `_`). Un libellé inconnu est
/// gardé tel quel, jamais écarté.
public func cleDeLibelle(_ libelle: String) -> String {
  if libelle == "5-hour limit" { return "cinq_heures" }
  if libelle == "Weekly · all models" { return "semaine" }
  let prefixe = "Weekly · "
  if libelle.hasPrefix(prefixe) {
    let nom = libelle.dropFirst(prefixe.count).lowercased().replacingOccurrences(of: " ", with: "_")
    if !nom.isEmpty { return "semaine_\(nom)" }
  }
  return libelle
}

/// Une date ISO 8601, avec ou sans fraction de seconde ; nil si illisible.
public func dateISO(_ texte: String) -> Date? {
  if let d = try? Date(texte, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return d }
  return try? Date(texte, strategy: Date.ISO8601FormatStyle())
}

private struct LigneMesureBrute: Decodable {
  let t: String
  let etat: String
  let forfait: String?
  let jauges: [JaugeBrute]?
  let raison: String?
}

private struct JaugeBrute: Decodable {
  let libelle: String
  let pct: Double?
  let remise: String?
}

/// Une ligne de `mesures/*.jsonl` ; nil si elle est illisible ou hors du contrat de 1.4.
public func lireLigneMesure(_ donnees: Data) -> Mesure? {
  guard let b = try? JSONDecoder().decode(LigneMesureBrute.self, from: donnees),
        let t = dateISO(b.t), let etat = EtatMesure(rawValue: b.etat) else { return nil }
  guard etat == .ok else {
    return Mesure(t: t, etat: etat, forfait: b.forfait, jauges: [], raison: b.raison)
  }
  guard let brutes = b.jauges else { return nil }
  var jauges: [JaugeMesuree] = []
  for j in brutes {
    var remise: Date?
    if let texte = j.remise {
      guard let d = dateISO(texte) else { return nil }
      remise = d
    }
    jauges.append(JaugeMesuree(cle: cleDeLibelle(j.libelle), libelle: j.libelle, pct: j.pct, remise: remise))
  }
  return Mesure(t: t, etat: .ok, forfait: b.forfait, jauges: jauges, raison: nil)
}

extension Cache {
  func enregistrer(_ m: Mesure) throws {
    let t = m.t.timeIntervalSince1970
    try base.requete("INSERT OR IGNORE INTO mesures (t, etat, forfait, raison) VALUES (?, ?, ?, ?)",
                     [.reel(t), .texte(m.etat.rawValue), m.forfait.map(Valeur.texte) ?? .nul, m.raison.map(Valeur.texte) ?? .nul])
    for j in m.jauges {
      try base.requete("INSERT OR IGNORE INTO jauges (t, cle, libelle, pct, remise) VALUES (?, ?, ?, ?, ?)",
                       [.reel(t), .texte(j.cle), .texte(j.libelle), j.pct.map(Valeur.reel) ?? .nul,
                        j.remise.map { Valeur.reel($0.timeIntervalSince1970) } ?? .nul])
    }
  }
}

/// Lit `mesures/*.jsonl` depuis la dernière position connue de chaque fichier.
public func releverMesures(dossier: URL, cache: Cache) -> BilanSource {
  var bilan = BilanSource()
  guard let liste = fichiers(sous: dossier, garder: { $0.pathExtension == "jsonl" }, bilan: &bilan) else { return bilan }
  for url in liste {
    cache.lireNouvellesLignes(url, bilan: &bilan) { d in
      guard let m = lireLigneMesure(d) else { return false }
      try cache.enregistrer(m)
      return true
    }
  }
  return bilan
}
