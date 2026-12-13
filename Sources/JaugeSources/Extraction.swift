import Foundation
import JaugeMoteur

extension Cache {
  /// Les clés de jauge mesurées, triées.
  public func clesJauge() throws -> [String] {
    var cles: [String] = []
    try base.requete("SELECT DISTINCT cle FROM jauges ORDER BY cle") { l in
      if let c = l.texte(0) { cles.append(c) }
    }
    return cles
  }

  /// Les points d'une jauge, dans l'ordre du temps ; un % absent (null) n'est pas un point.
  public func pointsJauge(cle: String) throws -> [PointJauge] {
    var points: [PointJauge] = []
    try base.requete("SELECT t, pct, remise FROM jauges WHERE cle = ? AND pct IS NOT NULL ORDER BY t", [.texte(cle)]) { l in
      guard let t = l.reel(0), let pct = l.reel(1) else { throw ErreurBase(description: "point de jauge illisible (\(cle))") }
      points.append(PointJauge(t: t, pct: pct, remise: l.reel(2)))
    }
    return points
  }

  /// Toutes les réponses, avec leur coût (conception 2.1) et ce qui les situe : session, dossier,
  /// modèle (2.6) ; les écritures en cache non réparties sont comptées à part.
  public func reponsesSituees() throws -> (reponses: [ReponseSituee], ecrituresNonReparties: Int) {
    var reponses: [ReponseSituee] = []
    var nonReparties = 0
    try base.requete("""
      SELECT horodatage, modele, entree, sortie, lecture_cache, ecriture_cache, ecriture_5m, ecriture_1h, session_id, cwd
      FROM reponses
      """) { l in
      guard let t = l.reel(0), let modele = l.texte(1), let e = l.entier(2), let s = l.entier(3),
            let lc = l.entier(4), let ec = l.entier(5), let session = l.texte(8) else {
        throw ErreurBase(description: "réponse illisible dans le cache")
      }
      let j = Jetons(entree: e, sortie: s, lectureCache: lc, ecritureCache: ec, ecriture5m: l.entier(6), ecriture1h: l.entier(7))
      if j.ecritureNonRepartie { nonReparties += 1 }
      reponses.append(ReponseSituee(t: t, modele: modele, session: session, cwd: l.texte(9), cout: j.cout))
    }
    return (reponses, nonReparties)
  }

  /// Toutes les réponses, réduites à leur instant, leur famille et leur coût (conception 2.1).
  public func reponsesCoutees() throws -> (reponses: [ReponseCoutee], ecrituresNonReparties: Int) {
    let (reponses, nonReparties) = try reponsesSituees()
    return (reponses.map(\.coutee), nonReparties)
  }

  /// Le forfait que nomme la mesure la plus récente qui en nomme un (conception 2.7) ; nil si
  /// aucune mesure ne le dit.
  public func forfaitActuel() throws -> String? {
    var nom: String?
    try base.requete("SELECT forfait FROM mesures WHERE forfait IS NOT NULL ORDER BY t DESC LIMIT 1") { l in nom = l.texte(0) }
    return nom
  }

  /// Les titres de session de l'app Claude, par identifiant de session.
  public func titres() throws -> [String: String] {
    var titres: [String: String] = [:]
    try base.requete("SELECT session_id, titre FROM titres") { l in
      guard let session = l.texte(0), let titre = l.texte(1) else { throw ErreurBase(description: "titre illisible dans le cache") }
      titres[session] = titre
    }
    return titres
  }
}

extension Cache {
  /// Les relevés de l'app Claude pour une jauge (2.2 : un historique, pas un étalonnage). Ils ne
  /// portent pas de remise à zéro. Seules `semaine` et `cinq_heures` y figurent.
  public func relevesJauge(cle: String) throws -> [PointJauge] {
    let colonne: String
    switch cle {
    case "semaine": colonne = "semaine"
    case "cinq_heures": colonne = "cinq_heures"
    default: return []
    }
    var points: [PointJauge] = []
    try base.requete("SELECT t, \(colonne) FROM releves WHERE \(colonne) IS NOT NULL ORDER BY t") { l in
      guard let t = l.reel(0), let pct = l.reel(1) else { throw ErreurBase(description: "relevé illisible (\(cle))") }
      points.append(PointJauge(t: t, pct: pct, remise: nil))
    }
    return points
  }
}
