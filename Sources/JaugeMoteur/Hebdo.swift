import Foundation

/// Tout ce que la prévision d'une jauge hebdomadaire demande, tiré de ses mesures.
public struct EtatHebdo: Equatable, Sendable {
  public let depart: Depart
  /// La remise à zéro annoncée par la mesure la plus récente qui en porte une.
  public let remise: Double?
  /// Le consommé de la semaine en cours.
  public let consomme: Double
  public let passees: [Semaine]
  public let prevision: ResultatPrevision
}

/// Enchaîne 2.3 pour une jauge hebdomadaire : point de départ, consommé de la semaine, semaines
/// passées, prévision. nil sans aucune mesure.
public func etatHebdo(_ points: [PointJauge], maintenant: Double, consommation: Consommation, familles: [Famille],
                      etalonnage: Etalonnage?, parametres: ParametresPrevision) -> EtatHebdo? {
  guard let depart = pointDeDepart(points, maintenant: maintenant, consommation: consommation, familles: familles,
                                   etalonnage: etalonnage, ageMax: parametres.ageMaxMesure) else { return nil }
  let remise = points.filter { $0.remise != nil }.max(by: { $0.t < $1.t })?.remise
  guard let remise else {
    return EtatHebdo(depart: depart, remise: nil, consomme: depart.niveau, passees: [],
                     prevision: .impossible(raison: "remise à zéro inconnue : aucune date n'est inventée"))
  }
  let ajoute = depart.niveau - depart.mesure.pct
  let consomme = (consommeCumule(points, depuis: remise - dureeSemaine).last?.consomme ?? 0) + ajoute
  let passees = semainesPassees(points, remise: remise, consommation: consommation, familles: familles,
                                toleranceFin: parametres.toleranceFin)
  let prevision = prevoirSemaine(niveau: depart.niveau, consomme: consomme, maintenant: maintenant, remise: remise,
                                 passees: passees, consommation: consommation, familles: familles, parametres: parametres)
  return EtatHebdo(depart: depart, remise: remise, consomme: consomme, passees: passees, prevision: prevision)
}

/// Une prévision rejouée sur une semaine passée, à un jour donné, avec ce qui était connu alors.
public struct Rejeu: Equatable, Sendable {
  public let semaine: Double
  public let jour: Int
  public let prevue: Prevision
  public let reel: Double
}

/// Rejoue la prévision au jour 1 à 6 de chaque semaine exploitable, avec pour seul historique les
/// semaines qui la précèdent, et la confronte à la fin connue de la semaine. Le niveau rejoué est
/// le consommé (aucun reset gratuit supposé).
public func rejouer(_ passees: [Semaine], consommation: Consommation, familles: [Famille],
                    parametres: ParametresPrevision) -> [Rejeu] {
  let exploitables = passees.filter(\.exploitable).sorted { $0.debut < $1.debut }
  var resultat: [Rejeu] = []
  for w in exploitables {
    let avant = exploitables.filter { $0.fin <= w.debut }
    guard !avant.isEmpty, let reel = w.consomme(a: w.fin, consommation: consommation, familles: familles) else { continue }
    for jour in 1...6 {
      let t = w.debut + Double(jour) * 86_400
      guard let a = w.consomme(a: t, consommation: consommation, familles: familles),
            case .prevue(let p) = prevoirSemaine(niveau: a, consomme: a, maintenant: t, remise: w.fin, passees: avant,
                                                 consommation: consommation, familles: familles, parametres: parametres)
      else { continue }
      resultat.append(Rejeu(semaine: w.debut, jour: jour, prevue: p, reel: reel))
    }
  }
  return resultat
}
