import Foundation

/// Ce que les semaines passées disent des premières heures d'une semaine : un reset gardé
/// au-delà de la remise ne sert qu'à elles (conception 2.5).
public struct DebutDeSemaine: Equatable, Sendable {
  /// Combien de temps le reset reste valable après la remise, au plus une semaine.
  public let duree: Double
  /// Les semaines passées de la prévision dont le niveau à `duree` de leur début se lit.
  public let semaines: Int
  /// Parmi elles, celles qui en étaient au niveau visé.
  public let atteintes: Int
  /// Leur plus haut niveau à ce stade ; nil sans aucune semaine.
  public let auPlus: Double?
}

/// Ce que l'appli conseille pour un reset déclaré (conception 2.5).
public enum Conseil: Equatable, Sendable {
  /// La prévision manque : le conseil aussi, et sa raison est dite.
  case impossible(raison: String)
  /// La semaine n'atteint pas 100 % et il expire après la remise : le garder, et dire ce que
  /// les semaines passées promettent du temps où il restera valable.
  case garder(DebutDeSemaine)
  /// Il expire avant que la jauge en ait besoin : il ne servira pas.
  case expireraSansServir
  /// L'utiliser vers cet instant, pour un gain d'au plus `gainJusqua` points. `avantExpiration` :
  /// c'est son dernier moment utile, la jauge n'ayant pas encore atteint le niveau visé.
  case utiliser(vers: Double, gainJusqua: Double, avantExpiration: Bool)
  /// La limite de 5 h serait atteinte à `vers` (maintenant si elle l'est), avant sa remise : un
  /// reset Fable la recharge, et évite d'attendre jusqu'à `remise`.
  case recharger(vers: Double, remise: Double)
  /// La limite de 5 h n'est pas atteinte avant sa remise.
  case limiteNonAtteinte(remise: Double)
  /// Les premières minutes de la fenêtre de 5 h : trop tôt pour projeter, donc pour conseiller,
  /// avant `jusqua`.
  case tropTot(jusqua: Double)
  /// Un autre reset de la même sorte expire avant lui.
  case enReserve
  /// Son expiration est passée.
  case expire
}

public struct ConseilReset: Equatable, Sendable {
  public let reset: ResetDeclare
  public let conseil: Conseil
}

/// Les resets d'une sorte, triés par expiration : le premier encore valable reçoit `conseil`,
/// les suivants sont en réserve, ceux dont l'expiration est passée sont expirés.
func parExpiration(_ reserve: [ResetDeclare], sorte: SorteReset, maintenant: Double,
                   conseil: (ResetDeclare) -> Conseil) -> [ConseilReset] {
  let miens = reserve.filter { $0.sorte == sorte }.sorted { $0.expiration < $1.expiration }
  let actif = miens.firstIndex { $0.expiration > maintenant }
  return miens.indices.map { i in
    let r = miens[i]
    if r.expiration <= maintenant { return ConseilReset(reset: r, conseil: .expire) }
    return ConseilReset(reset: r, conseil: i == actif ? conseil(r) : .enReserve)
  }
}

/// Conception 2.5, pour les resets déclarés d'une sorte, sur la jauge hebdomadaire qu'ils
/// remettent à zéro. Les arguments de la semaine en cours sont ceux de `prevoirSemaine`.
public func conseillerResets(_ reserve: [ResetDeclare], sorte: SorteReset, niveau: Double, consomme: Double, maintenant: Double,
                             remise: Double?, passees: [Semaine], consommation: Consommation, familles: [Famille],
                             prevision: ParametresPrevision, parametres: ParametresReset) -> [ConseilReset] {
  parExpiration(reserve, sorte: sorte, maintenant: maintenant) { r in
    switch faisceau(niveau: niveau, consomme: consomme, maintenant: maintenant, remise: remise, passees: passees,
                    consommation: consommation, familles: familles, parametres: prevision) {
    case .impossible(let raison):
      return .impossible(raison: raison)
    case .faisceau(let f):
      return conseil(r, f, niveauVise: parametres.niveauVise)
    }
  }
}

func conseil(_ r: ResetDeclare, _ f: Faisceau, niveauVise: Double) -> Conseil {
  guard f.probabilite(100) > 0.5 else {
    return r.expiration > f.remise ? .garder(debutDeSemaine(f, expiration: r.expiration, niveauVise: niveauVise)) : .expireraSansServir
  }
  // Le faisceau porte au moins un scénario, de poids non nul : ses quantiles existent. Plus de la
  // moitié du poids atteint 100 %, donc le niveau visé : son instant médian est fini.
  let vise = f.instantMedian(niveauVise)!
  let moment = min(vise, r.expiration)
  // Scénario par scénario, le reset rend ce que la jauge porte à ce moment, dans la limite de ce
  // qui reste à consommer d'ici la remise.
  let gains = f.scenarios.map { s -> (valeur: Double, poids: Double) in
    let l = f.niveau(s, a: moment)
    return (valeur: max(0, min(l, s.issue - l)), poids: s.poids)
  }
  return .utiliser(vers: moment, gainJusqua: quantilePondere(gains, 0.9)!, avantExpiration: r.expiration < vise)
}

/// Le niveau de chaque semaine passée de la prévision, au même délai après son début que
/// l'expiration après la remise.
func debutDeSemaine(_ f: Faisceau, expiration: Double, niveauVise: Double) -> DebutDeSemaine {
  let duree = min(expiration - f.remise, dureeSemaine)
  let niveaux = f.scenarios.compactMap {
    $0.semaine.consomme(a: $0.semaine.debut + duree, consommation: f.consommation, familles: f.familles)
  }
  return DebutDeSemaine(duree: duree, semaines: niveaux.count, atteintes: niveaux.filter { $0 >= niveauVise }.count,
                        auPlus: niveaux.max())
}

/// Conception 2.5 : un reset Fable recharge aussi la limite de 5 h. `depart` et `projection`
/// sont ceux de la jauge 5 h (`pointDeDepart`, `projectionCinqHeures`).
public func conseillerCinqHeures(_ reserve: [ResetDeclare], depart: Depart?, projection: ProjectionCinqHeures?,
                                 maintenant: Double) -> [ConseilReset] {
  parExpiration(reserve, sorte: .fable, maintenant: maintenant) { r in
    guard let depart else { return .impossible(raison: "aucune mesure de la jauge 5 h") }
    guard let remise = depart.mesure.remise else { return .impossible(raison: "remise de la jauge 5 h inconnue") }
    guard maintenant < remise else {
      return .impossible(raison: "la dernière mesure de la jauge 5 h date d'une fenêtre terminée")
    }
    switch projection {
    case .tropTot(let jusqua)?: return .tropTot(jusqua: jusqua)
    case .limite(let vers)?: return r.expiration <= vers ? .expireraSansServir : .recharger(vers: vers, remise: remise)
    case .aucune?, nil: return .limiteNonAtteinte(remise: remise)
    }
  }
}
