import Foundation

/// Une journée de la semaine en cours, pour l'onglet Semaine (conception 3.2).
public struct JourSemaine: Equatable, Sendable {
  /// Le début de la journée, ou de la semaine pour la première journée entamée par la remise.
  public let debut: Double
  public let fin: Double
  /// `Calendar.weekday` − 1 (0 = dimanche).
  public let jourSemaine: Int
  /// Points de jauge consommés ce jour-là, jusqu'à maintenant pour le jour en cours ; nil pour un
  /// jour à venir, et quand rien ne permet de le dire.
  public let points: Double?
  public let enCours: Bool
  public let aVenir: Bool
  /// Ce que ce jour consomme d'habitude : la moyenne, sur les semaines passées dont la fin est
  /// connue, du même créneau ; nil sans aucune.
  public let habituel: Double?
}

/// La semaine en cours comme une `Semaine` : ses mesures en consommé cumulé, et son rythme.
func semaineEnCours(_ points: [PointJauge], remise: Double, maintenant: Double, consommation: Consommation,
                    familles: [Famille]) -> Semaine {
  let debut = remise - dureeSemaine
  let cumul = consommeCumule(points.filter { $0.t <= maintenant }, depuis: debut)
  let dernier = cumul.last ?? (t: debut, consomme: 0)
  let local = coutLocal(consommation, familles: familles, de: debut, a: dernier.t)
  return Semaine(debut: debut, fin: remise,
                 reperes: [Repere(t: debut, consomme: 0)] + cumul.map { Repere(t: $0.t, consomme: $0.consomme) },
                 rythme: local > 0 ? dernier.consomme / local : nil, finConnue: .inconnue)
}

/// Les journées (début à `heureDebutJour`) de la semaine qui finit à `remise`, chacune avec ce
/// qu'elle a consommé et ce qu'elle consomme d'habitude. Le consommé se lit entre les mesures,
/// réparti comme le coût local (`Semaine.consomme`) : une baisse (reset gratuit) n'en retire rien.
public func joursDeLaSemaine(_ points: [PointJauge], remise: Double, maintenant: Double, passees: [Semaine],
                             consommation: Consommation, familles: [Famille], calendrier: Calendar,
                             heureDebutJour: Int) -> [JourSemaine] {
  let w = semaineEnCours(points, remise: remise, maintenant: maintenant, consommation: consommation, familles: familles)
  let anciennes = passees.filter(\.exploitable)
  func c(_ s: Semaine, _ t: Double) -> Double? { s.consomme(a: t, consommation: consommation, familles: familles) }
  return journees(de: w.debut, a: remise, calendrier: calendrier, heureDebutJour: heureDebutJour).map { j in
    let a = max(j.debut, w.debut), b = min(j.fin, remise)
    let aVenir = a >= maintenant, enCours = a < maintenant && maintenant < b
    var pts: Double?
    if !aVenir, let x = c(w, a), let y = c(w, min(b, maintenant)) { pts = y - x }
    let habitudes = anciennes.compactMap { s -> Double? in
      guard let x = c(s, s.debut + (a - w.debut)), let y = c(s, s.debut + (b - w.debut)) else { return nil }
      return y - x
    }
    return JourSemaine(debut: a, fin: b, jourSemaine: j.jourSemaine, points: pts, enCours: enCours, aVenir: aVenir,
                       habituel: habitudes.isEmpty ? nil : habitudes.reduce(0, +) / Double(habitudes.count))
  }
}
