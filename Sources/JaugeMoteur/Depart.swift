import Foundation

/// Où en est une jauge maintenant (conception 2.3, point de départ).
public struct Depart: Equatable, Sendable {
  public let niveau: Double
  /// La dernière mesure, et la remise à zéro qu'elle annonce.
  public let mesure: PointJauge
  /// Vrai quand une hausse locale a été ajoutée à une mesure trop vieille.
  public let estime: Bool
  /// Ce qui manque ou a été ajouté, en clair ; nil pour une mesure récente.
  public let note: String?
}

/// La dernière mesure ; plus vieille que `ageMax`, on y ajoute la hausse locale depuis (2.2) si
/// l'étalonnage le permet, et c'est dit. Sinon la mesure reste telle quelle, son âge dit. nil
/// sans aucune mesure.
public func pointDeDepart(_ points: [PointJauge], maintenant: Double, consommation: Consommation,
                          familles: [Famille], etalonnage: Etalonnage?, ageMax: Double) -> Depart? {
  guard let m = points.max(by: { ($0.t, $0.pct) < ($1.t, $1.pct) }) else { return nil }
  let age = maintenant - m.t
  guard age > ageMax else { return Depart(niveau: m.pct, mesure: m, estime: false, note: nil) }
  let minutes = Int((age / 60).rounded())
  guard let e = etalonnage else {
    return Depart(niveau: m.pct, mesure: m, estime: false,
                  note: "mesure d'il y a \(minutes) min ; jauge non étalonnée, la hausse depuis est inconnue")
  }
  switch hausseLocale(couts: consommation.couts(de: m.t, a: maintenant), familles: familles, etalonnage: e) {
  case .points(let h):
    return Depart(niveau: m.pct + h, mesure: m, estime: true,
                  note: "estimé : mesure d'il y a \(minutes) min, plus la consommation de ce Mac depuis")
  case .inconnue(let raison):
    return Depart(niveau: m.pct, mesure: m, estime: false,
                  note: "mesure d'il y a \(minutes) min ; la hausse depuis est inconnue (\(raison))")
  }
}

/// Conception 2.3 : au rythme de la dernière demi-heure, l'instant où la jauge 5 h atteindrait
/// 100 %, s'il tombe avant sa remise à zéro ; nil sinon. Le niveau d'il y a une demi-heure se lit
/// entre les mesures de la fenêtre, qui part de 0 cinq heures avant sa remise.
public func franchissementCinqHeures(_ points: [PointJauge], depart: Depart, maintenant: Double,
                                     duree: Double = 1800, fenetre: Double = 18_000,
                                     toleranceRemise: Double = 120) -> Double? {
  guard let remise = depart.mesure.remise, maintenant < remise else { return nil }
  if depart.niveau >= 100 { return maintenant }
  let debut = remise - fenetre
  var avant = PointJauge(t: debut, pct: 0, remise: remise)
  var apres: PointJauge?
  let reference = maintenant - duree
  for p in points.sorted(by: { ($0.t, $0.pct) < ($1.t, $1.pct) }) {
    guard p.t >= debut, let r = p.remise, abs(r - remise) <= toleranceRemise else { continue }
    if p.t <= reference { avant = p } else if apres == nil { apres = p }
  }
  var niveauReference = avant.pct
  if reference > debut, let b = apres, b.t > avant.t {
    niveauReference = avant.pct + (b.pct - avant.pct) * (reference - avant.t) / (b.t - avant.t)
  }
  let debutRythme = max(reference, debut)
  guard maintenant > debutRythme else { return nil }
  let rythme = (depart.niveau - niveauReference) / (maintenant - debutRythme)
  guard rythme > 0 else { return nil }
  let instant = maintenant + (100 - depart.niveau) / rythme
  return instant < remise ? instant : nil
}

/// Ce que la jauge 5 h dit de sa limite (conception 2.3).
public enum ProjectionCinqHeures: Equatable, Sendable {
  /// Atteinte à cet instant, avant sa remise ; maintenant si elle l'est déjà.
  case limite(Double)
  /// Pas de 100 % avant la remise au rythme de la dernière demi-heure, ou remise inconnue.
  case aucune
  /// Les premières minutes de la fenêtre : le rythme n'y porterait que sur quelques minutes, rien
  /// n'est projeté avant `jusqua` (choix de conception, 07/12/2026).
  case tropTot(jusqua: Double)
}

/// La projection de la jauge 5 h : `franchissementCinqHeures`, sauf pendant les `attente`
/// premières secondes de sa fenêtre, où elle se tait. Une limite déjà atteinte se dit toujours.
public func projectionCinqHeures(_ points: [PointJauge], depart: Depart, maintenant: Double,
                                 attente: Double = 1800, fenetre: Double = 18_000) -> ProjectionCinqHeures {
  if depart.niveau < 100, let remise = depart.mesure.remise, maintenant < remise, maintenant < remise - fenetre + attente {
    return .tropTot(jusqua: remise - fenetre + attente)
  }
  return franchissementCinqHeures(points, depart: depart, maintenant: maintenant, fenetre: fenetre).map { .limite($0) } ?? .aucune
}
