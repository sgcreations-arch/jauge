import Foundation

/// Réglages de la prévision (conception 2.3). Les valeurs proposées sont déclarées ici, une seule
/// fois ; l'appli les rendra réglables (étape 4).
public struct ParametresPrevision: Equatable, Sendable {
  /// Une mesure à moins de ce délai de la remise à zéro donne la fin de la semaine.
  public var toleranceFin: Double
  /// En deçà, la prévision est montrée avec « peu d'historique ».
  public var minSemaines: Int
  /// Une mesure plus vieille fait du point de départ une estimation.
  public var ageMaxMesure: Double
  public var rythmeMin: Double
  public var rythmeMax: Double

  public init(toleranceFin: Double, minSemaines: Int, ageMaxMesure: Double, rythmeMin: Double, rythmeMax: Double) {
    self.toleranceFin = toleranceFin
    self.minSemaines = minSemaines
    self.ageMaxMesure = ageMaxMesure
    self.rythmeMin = rythmeMin
    self.rythmeMax = rythmeMax
  }

  public static let proposes = ParametresPrevision(toleranceFin: 6 * 3600, minSemaines: 3, ageMaxMesure: 1800,
                                                   rythmeMin: 0.5, rythmeMax: 2)
}

public struct Prevision: Equatable, Sendable {
  /// Niveau de fin de semaine : scénarios à 10, 50 et 90 %.
  public let bas: Double
  public let median: Double
  public let haut: Double
  public let probabilite100: Double
  /// Instant médian où la jauge atteindrait 100 %, donné seulement si la probabilité dépasse 50 %.
  public let franchissement: Double?
  /// Semaines passées qui ont servi, et parmi elles celles dont la fin est estimée. « Peu
  /// d'historique » ne compte que les semaines dont la fin est mesurée.
  public let semaines: Int
  public let semainesFinEstimee: Int
  public let peuDHistorique: Bool
}

public enum ResultatPrevision: Equatable, Sendable {
  case prevue(Prevision)
  case impossible(raison: String)
}

/// Une semaine passée rejouée sur la semaine en cours (conception 2.3) : son reste, au rythme
/// relatif `k`, à partir du niveau de maintenant.
struct Scenario {
  let semaine: Semaine
  let poids: Double
  let k: Double
  /// Le consommé de cette semaine passée au même moment de sa semaine.
  let aw: Double
  let issue: Double
}

/// Les scénarios de la semaine en cours : ce que la prévision et le conseil de reset lisent.
struct Faisceau {
  let niveau: Double
  let maintenant: Double
  /// Début de la semaine en cours : la remise à zéro moins 7 jours.
  let debut: Double
  let scenarios: [Scenario]
  let consommation: Consommation
  let familles: [Famille]

  var remise: Double { debut + dureeSemaine }

  /// La part du poids des scénarios qui finissent la semaine à `seuil` ou au-delà.
  func probabilite(_ seuil: Double) -> Double {
    let total = scenarios.reduce(0.0) { $0 + $1.poids }
    return scenarios.filter { $0.issue >= seuil }.reduce(0.0) { $0 + $1.poids } / total
  }

  /// Le niveau qu'un scénario donne à l'instant t de la semaine en cours.
  func niveau(_ s: Scenario, a t: Double) -> Double {
    guard t > maintenant else { return niveau }
    let c = s.semaine.consomme(a: s.semaine.debut + (t - debut), consommation: consommation, familles: familles) ?? s.aw
    return niveau + max(0, c - s.aw) * s.k
  }

  /// Le premier instant, à la minute près, où un scénario porte la jauge à `seuil` ; +∞ s'il
  /// n'y arrive pas avant la remise.
  func instant(_ s: Scenario, seuil: Double) -> Double {
    if niveau >= seuil { return maintenant }
    guard s.issue >= seuil else { return .infinity }
    let besoin = (seuil - niveau) / s.k
    var bas = maintenant - debut, haut = dureeSemaine
    while haut - bas > 60 {
      let milieu = (bas + haut) / 2
      let c = s.semaine.consomme(a: s.semaine.debut + milieu, consommation: consommation, familles: familles) ?? s.aw
      if c - s.aw >= besoin { haut = milieu } else { bas = milieu }
    }
    return debut + haut
  }

  /// L'instant médian où les scénarios atteignent `seuil` ; +∞ si la moitié n'y arrive pas.
  func instantMedian(_ seuil: Double) -> Double? {
    quantilePondere(scenarios.map { (valeur: instant($0, seuil: seuil), poids: $0.poids) }, 0.5)
  }
}

enum ResultatFaisceau {
  case faisceau(Faisceau)
  case impossible(raison: String)
}

/// Chaque semaine passée exploitable donne un scénario : niveau + reste de cette semaine ×
/// rythme relatif, pondéré par sa ressemblance. `consomme` : le consommé de la semaine en cours
/// (le niveau, sauf reset gratuit).
func faisceau(niveau: Double, consomme a: Double, maintenant: Double, remise: Double?, passees: [Semaine],
              consommation: Consommation, familles: [Famille], parametres: ParametresPrevision) -> ResultatFaisceau {
  guard let remise else { return .impossible(raison: "remise à zéro inconnue : aucune date n'est inventée") }
  guard maintenant < remise else { return .impossible(raison: "la remise à zéro est passée depuis la dernière mesure") }
  let debut = remise - dureeSemaine
  var scenarios: [Scenario] = []
  for w in passees where w.exploitable {
    guard let aw = w.consomme(a: w.debut + (maintenant - debut), consommation: consommation, familles: familles),
          let ew = w.consomme(a: w.fin, consommation: consommation, familles: familles) else { continue }
    let rapport = (a + 1) / (aw + 1)
    let k = min(max(rapport.squareRoot(), parametres.rythmeMin), parametres.rythmeMax)
    scenarios.append(Scenario(semaine: w, poids: exp(-abs(log(rapport))), k: k, aw: aw, issue: niveau + max(0, ew - aw) * k))
  }
  guard !scenarios.isEmpty else {
    return .impossible(raison: "aucune semaine passée exploitable : il en faut une dont la fin est mesurée ou estimable")
  }
  return .faisceau(Faisceau(niveau: niveau, maintenant: maintenant, debut: debut, scenarios: scenarios,
                            consommation: consommation, familles: familles))
}

/// Conception 2.3. `niveau` : la jauge maintenant ; `consomme` : le consommé de la semaine en
/// cours (le niveau, sauf reset gratuit).
public func prevoirSemaine(niveau: Double, consomme a: Double, maintenant: Double, remise: Double?,
                           passees: [Semaine], consommation: Consommation, familles: [Famille],
                           parametres: ParametresPrevision) -> ResultatPrevision {
  let f: Faisceau
  switch faisceau(niveau: niveau, consomme: a, maintenant: maintenant, remise: remise, passees: passees,
                  consommation: consommation, familles: familles, parametres: parametres) {
  case .impossible(let raison): return .impossible(raison: raison)
  case .faisceau(let x): f = x
  }
  let issues = f.scenarios.map { (valeur: $0.issue, poids: $0.poids) }
  guard let m = quantilePondere(issues, 0.5), let b = quantilePondere(issues, 0.1), let h = quantilePondere(issues, 0.9) else {
    return .impossible(raison: "aucune semaine passée exploitable : il en faut une dont la fin est mesurée ou estimable")
  }
  let p = f.probabilite(100)
  let finEstimee = f.scenarios.filter { $0.semaine.finConnue == .estimee }.count
  return .prevue(Prevision(bas: b, median: m, haut: h, probabilite100: p, franchissement: p > 0.5 ? f.instantMedian(100) : nil,
                           semaines: f.scenarios.count, semainesFinEstimee: finEstimee,
                           peuDHistorique: f.scenarios.count - finEstimee < parametres.minSemaines))
}
