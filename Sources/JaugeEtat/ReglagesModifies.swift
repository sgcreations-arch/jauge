import Foundation

/// Les réglages de l'onglet Réglages (conception 3.2, 5e), tels que l'éditeur les saisit : la marge
/// et la période en texte, comme on les tape ; l'heure par un choix, qui ne peut pas être illisible.
public struct SaisieReglages: Equatable, Sendable {
  public var marge: String
  public var heureDebutJour: Int
  public var moisForfait: String

  public init(marge: String, heureDebutJour: Int, moisForfait: String) {
    self.marge = marge
    self.heureDebutJour = heureDebutJour
    self.moisForfait = moisForfait
  }
}

/// Ce que l'éditeur part de modifier : les réglages enregistrés.
public func saisie(de r: Reglages) -> SaisieReglages {
  SaisieReglages(marge: nombreCourt(r.marge), heureDebutJour: r.heureDebutJour, moisForfait: String(r.moisForfait))
}

/// Les trois valeurs d'une saisie. Un nombre illisible est refusé et nommé ; les bornes sont celles
/// de `reglages.json`, vérifiées à l'enregistrement par `modifierReglages`.
public func reglagesSaisis(_ s: SaisieReglages) throws -> (marge: Double, heureDebutJour: Int, moisForfait: Int) {
  let m = s.marge.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
  guard let marge = Double(m), marge.isFinite else {
    throw ErreurReglages(description: "marge illisible (« \(s.marge) ») : rien n'est enregistré")
  }
  guard let mois = Int(s.moisForfait.trimmingCharacters(in: .whitespaces)) else {
    throw ErreurReglages(description: "période du forfait illisible (« \(s.moisForfait) ») : un nombre entier de mois ; rien n'est enregistré")
  }
  return (marge, s.heureDebutJour, mois)
}

/// Conception 3.2 (5e) : la marge, le début de la journée et la période du verdict du forfait,
/// modifiés dans l'onglet Réglages. Vérifiés comme au chargement : écrits puis relus par
/// `lireReglages`, qui seul porte les bornes. Refusé, et rien n'est changé : une valeur hors
/// bornes, ou des réglages identiques.
public func modifierReglages(_ r: Reglages, marge: Double, heureDebutJour: Int, moisForfait: Int) throws -> Reglages {
  var s = r
  s.marge = marge
  s.heureDebutJour = heureDebutJour
  s.moisForfait = moisForfait
  do {
    s = try lireReglages(ecrireReglages(s))
  } catch let e as ErreurReglages {
    let faute = e.description.hasPrefix("reglages.json : ") ? String(e.description.dropFirst(16)) : e.description
    throw ErreurReglages(description: "réglages refusés — \(faute) : rien n'est enregistré")
  }
  guard s != r else { throw ErreurReglages(description: "les réglages n'ont pas changé : rien n'est enregistré") }
  return s
}

/// La ligne du journal : seuls les réglages changés, avant puis après.
/// « Réglages modifiés : marge 5 → 8 points, début de journée 4 h → 5 h ».
public func texteReglagesModifies(avant: Reglages, apres: Reglages) -> String {
  var changes: [String] = []
  if avant.marge != apres.marge { changes.append("marge \(nombreCourt(avant.marge)) → \(nombreCourt(apres.marge)) points") }
  if avant.heureDebutJour != apres.heureDebutJour {
    changes.append("début de journée \(avant.heureDebutJour) h → \(apres.heureDebutJour) h")
  }
  if avant.moisForfait != apres.moisForfait {
    changes.append("période du forfait \(avant.moisForfait) → \(apres.moisForfait) mois")
  }
  return "Réglages modifiés : " + changes.joined(separator: ", ")
}
