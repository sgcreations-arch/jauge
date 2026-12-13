import Foundation

/// Réglages du budget du jour (conception 2.4).
public struct ParametresBudget: Equatable, Sendable {
  /// Heure locale où la journée commence.
  public var heureDebutJour: Int
  /// Points gardés en réserve avant 100 %.
  public var marge: Double
  /// Semaines complètes qui donnent les profils.
  public var semainesProfil: Int
  /// Sous ce niveau au scénario haut, « aucune contrainte cette semaine ».
  public var seuilSansContrainte: Double

  public init(heureDebutJour: Int, marge: Double, semainesProfil: Int, seuilSansContrainte: Double) {
    self.heureDebutJour = heureDebutJour
    self.marge = marge
    self.semainesProfil = semainesProfil
    self.seuilSansContrainte = seuilSansContrainte
  }

  public static let proposes = ParametresBudget(heureDebutJour: 4, marge: 5, semainesProfil: 4, seuilSansContrainte: 80)
}

/// Comment la consommation se répartit dans la semaine et dans la journée.
public struct Profils: Equatable, Sendable {
  /// Part moyenne de la semaine par jour, indexée par `Calendar.weekday` − 1 (0 = dimanche).
  public let jours: [Double]
  /// Part de la journée par heure, 0 étant l'heure où la journée commence.
  public let heures: [Double]
  /// Vrai sans aucune consommation locale sur la période : profils plats, et c'est dit.
  public let plat: Bool
}

/// Les journées (début à `heureDebutJour`, heure locale) qui recouvrent [debut, fin[.
func journees(de debut: Double, a fin: Double, calendrier: Calendar, heureDebutJour: Int) -> [(debut: Double, fin: Double, jourSemaine: Int)] {
  let instant = Date(timeIntervalSince1970: debut)
  var jour = calendrier.date(bySettingHour: heureDebutJour, minute: 0, second: 0, of: instant)!
  if jour > instant { jour = calendrier.date(byAdding: .day, value: -1, to: jour)! }
  var resultat: [(debut: Double, fin: Double, jourSemaine: Int)] = []
  while jour.timeIntervalSince1970 < fin {
    let suivant = calendrier.date(byAdding: .day, value: 1, to: jour)!
    resultat.append((debut: jour.timeIntervalSince1970, fin: suivant.timeIntervalSince1970,
                     jourSemaine: calendrier.component(.weekday, from: jour) - 1))
    jour = suivant
  }
  return resultat
}

/// Conception 2.4, profils tirés de la consommation de ce Mac — la seule source continue. Ce que
/// ce Mac ne voit pas est supposé suivre le même rythme ; c'est une hypothèse, dite comme telle.
/// Jours : moyenne, sur les semaines complètes [debut, fin[ qui ont consommé, de la part de chaque
/// jour. Heures : part de chaque heure de la journée, sur toute la période.
public func profils(_ consommation: Consommation, familles: [Famille], de debut: Double, a fin: Double,
                    calendrier: Calendar, heureDebutJour: Int) -> Profils {
  var jours = Array(repeating: 0.0, count: 7), heures = Array(repeating: 0.0, count: 24)
  var semainesComptees = 0
  var semaine = debut
  while semaine + dureeSemaine <= fin + 1 {
    let total = coutLocal(consommation, familles: familles, de: semaine, a: semaine + dureeSemaine)
    if total > 0 {
      semainesComptees += 1
      for j in journees(de: semaine, a: semaine + dureeSemaine, calendrier: calendrier, heureDebutJour: heureDebutJour) {
        jours[j.jourSemaine] += coutLocal(consommation, familles: familles, de: max(j.debut, semaine),
                                          a: min(j.fin, semaine + dureeSemaine)) / total
      }
    }
    semaine += dureeSemaine
  }
  for j in journees(de: debut, a: fin, calendrier: calendrier, heureDebutJour: heureDebutJour) {
    for h in 0..<24 {
      let a = j.debut + Double(h) * 3600, b = h == 23 ? j.fin : j.debut + Double(h + 1) * 3600
      heures[h] += coutLocal(consommation, familles: familles, de: max(a, debut), a: min(b, fin))
    }
  }
  let totalHeures = heures.reduce(0, +)
  guard semainesComptees > 0, totalHeures > 0 else {
    return Profils(jours: Array(repeating: 1.0 / 7, count: 7), heures: Array(repeating: 1.0 / 24, count: 24), plat: true)
  }
  return Profils(jours: jours.map { $0 / Double(semainesComptees) }, heures: heures.map { $0 / totalHeures }, plat: false)
}

/// Conception 2.4 : médiane des points de jauge par heure active, sur [debut, fin[ en heures
/// pleines. Une heure active est une heure où ce Mac a consommé ; ses points viennent de
/// l'étalonnage (2.2). Inconnue si une famille consommée n'est pas étalonnée, et la raison est dite.
public func pointsParHeureActive(_ consommation: Consommation, familles: [Famille], de debut: Double, a fin: Double,
                                 etalonnage: Etalonnage) -> Estimation {
  var points: [Double] = []
  var h = (debut / 3600).rounded(.down) * 3600
  while h < fin {
    let couts = consommation.couts(de: max(h, debut), a: min(h + 3600, fin))
    if familles.contains(where: { (couts[$0] ?? 0) > 0 }) {
      switch hausseLocale(couts: couts, familles: familles, etalonnage: etalonnage) {
      case .points(let p): points.append(p)
      case .inconnue(let raison): return .inconnue(raison: raison)
      }
    }
    h += 3600
  }
  guard !points.isEmpty else { return .inconnue(raison: "aucune heure active sur la période") }
  points.sort()
  let n = points.count
  return .points(n % 2 == 1 ? points[n / 2] : (points[n / 2 - 1] + points[n / 2]) / 2)
}

public struct Budget: Equatable, Sendable {
  /// 100 − marge − niveau, jamais sous 0.
  public let disponible: Double
  public let resteAujourdhui: Double
  /// Le reste du jour en heures d'usage actif de ce Mac ; nil sans taux, et la note le dit.
  public let heures: Double?
  public let noteHeures: String?
  public let sansContrainte: Bool
}

/// Conception 2.4 : le disponible se répartit sur le temps qui reste jusqu'à la remise à zéro,
/// au poids de chaque jour et de chaque heure ; aujourd'hui reçoit sa part.
public func budgetDuJour(niveau: Double, maintenant: Double, remise: Double, profils p: Profils,
                         scenarioHaut: Double?, pointsParHeure: Double?, noteHeures: String?,
                         calendrier: Calendar, parametres: ParametresBudget) -> Budget {
  let disponible = max(0, 100 - parametres.marge - niveau)
  var poids: [Double] = []
  for j in journees(de: maintenant, a: remise, calendrier: calendrier, heureDebutJour: parametres.heureDebutJour) {
    let a = max(j.debut, maintenant), b = min(j.fin, remise)
    var part = 0.0
    for h in 0..<24 {
      let ha = j.debut + Double(h) * 3600, hb = h == 23 ? j.fin : j.debut + Double(h + 1) * 3600
      let recouvre = min(b, hb) - max(a, ha)
      if recouvre > 0 { part += p.heures[h] * recouvre / (hb - ha) }
    }
    poids.append(p.jours[j.jourSemaine] * part)
  }
  let total = poids.reduce(0, +)
  // Sans poids devant soi (profil nul jusqu'à la remise), tout le disponible reste à aujourd'hui.
  let reste = total > 0 ? disponible * (poids.first ?? 0) / total : disponible
  let heures = pointsParHeure.map { $0 > 0 ? reste / $0 : 0 }
  return Budget(disponible: disponible, resteAujourdhui: reste, heures: heures,
                noteHeures: heures == nil ? noteHeures : nil,
                sansContrainte: (scenarioHaut ?? .infinity) < parametres.seuilSansContrainte)
}
