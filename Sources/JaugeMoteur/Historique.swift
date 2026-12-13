import Foundation

/// Une fenêtre de la limite de 5 h, en secondes.
public let dureeCinqHeures = 18_000.0

/// Le consommé d'une semaine ou d'une fenêtre de 5 h, et d'où il vient (conception 2.7).
public enum Consomme: Equatable, Sendable {
  /// Lu dans les mesures, jusqu'à la fin.
  case mesure(Double)
  /// Lu dans les mesures, puis prolongé au rythme de la semaine jusqu'à sa fin.
  case estime(Double)
  /// Coût de ce Mac × τ : ce qui se fait hors de ce Mac y manque.
  case reconstitue(Double)
  /// Rien ne permet de le dire, et la raison est donnée.
  case inconnu(raison: String)

  public var estReconstitue: Bool { if case .reconstitue = self { true } else { false } }

  public var points: Double? {
    switch self {
    case .mesure(let p), .estime(let p), .reconstitue(let p): p
    case .inconnu: nil
    }
  }
}

/// Une semaine terminée, telle que le forfait la compare.
public struct SemaineForfait: Equatable, Sendable {
  public let debut: Double
  public let fin: Double
  public let semaine: Consomme
  /// La jauge Fable ; nil quand elle n'a jamais été mesurée.
  public let fable: Consomme?
  /// Le coût Fable de ce Mac sur la semaine : Fable a servi, même là où aucune jauge ne le dit.
  public let coutFable: Double
}

/// Le consommé d'une semaine terminée : ses mesures, sinon sa reconstitution.
func consommeSemaine(_ s: Semaine?, debut: Double, fin: Double, consommation: Consommation, familles: [Famille],
                     etalonnage: Etalonnage?) -> Consomme {
  if let s {
    // Des mesures qui ne disent pas la fin ne se remplacent pas par une reconstitution qui les ignorerait.
    guard s.exploitable, let c = s.consomme(a: fin, consommation: consommation, familles: familles) else {
      return .inconnu(raison: "fin de semaine inconnue : sa dernière mesure est loin de la remise, et ce Mac n'a rien consommé pour la prolonger")
    }
    return s.finConnue == .mesuree ? .mesure(c) : .estime(c)
  }
  guard let etalonnage else { return .inconnu(raison: "jauge sans étalonnage") }
  let couts = consommation.couts(de: debut, a: fin)
  // Choix de conception, 07/12/2026 : ce que ce Mac n'a pas vu ne se reconstitue pas, même étalonné ;
  // 0 × τ y dirait 0 % là où l'usage d'ailleurs n'est pas su.
  guard familles.contains(where: { (couts[$0] ?? 0) > 0 }) else {
    return .inconnu(raison: "aucune réponse de ce Mac sur cette jauge : rien ne dit ce qui s'est fait ailleurs")
  }
  switch hausseLocale(couts: couts, familles: familles, etalonnage: etalonnage) {
  case .points(let p): return .reconstitue(p)
  case .inconnue(let r): return .inconnu(raison: r)
  }
}

/// Conception 2.7 : les semaines terminées, alignées sur la remise à zéro actuelle, de celle qui
/// contient `depuis` (la première réponse des transcriptions) à la dernière avant la semaine en
/// cours, la plus ancienne d'abord. La semaine en cours n'est pas comptée : elle n'est pas finie.
public func historiqueSemaines(semaine: [PointJauge], fable: [PointJauge], remise: Double, depuis: Double,
                               consommation: Consommation, etalonnageSemaine: Etalonnage?, etalonnageFable: Etalonnage?,
                               toleranceFin: Double) -> [SemaineForfait] {
  let premier = ([depuis] + semaine.map(\.t) + fable.map(\.t)).min()!
  guard premier < remise - dureeSemaine else { return [] }
  let plusAncienne = Int(((remise - premier) / dureeSemaine).rounded(.up)) - 1
  let passees = semainesPassees(semaine, remise: remise, consommation: consommation, familles: familles(pourJauge: "semaine"),
                                toleranceFin: toleranceFin)
  let passeesFable = semainesPassees(fable, remise: remise, consommation: consommation, familles: [.fable],
                                     toleranceFin: toleranceFin)
  return (1...plusAncienne).reversed().map { n in
    let fin = remise - Double(n) * dureeSemaine, debut = fin - dureeSemaine
    let s = consommeSemaine(passees.first { $0.fin == fin }, debut: debut, fin: fin, consommation: consommation,
                            familles: familles(pourJauge: "semaine"), etalonnage: etalonnageSemaine)
    let f = fable.isEmpty ? nil : consommeSemaine(passeesFable.first { $0.fin == fin }, debut: debut, fin: fin,
                                                  consommation: consommation, familles: [.fable], etalonnage: etalonnageFable)
    return SemaineForfait(debut: debut, fin: fin, semaine: s, fable: f,
                          coutFable: consommation.couts(de: debut, a: fin)[.fable] ?? 0)
  }
}

/// Une fenêtre de la limite de 5 h, telle que le forfait la compare.
public struct FenetreForfait: Equatable, Sendable {
  public let debut: Double
  public let fin: Double
  public let consomme: Consomme
}

/// Les fenêtres mesurées par le module : une par remise annoncée (deux remises à moins de
/// `toleranceRemise` sont la même), terminées à `maintenant`. Le consommé est la somme des
/// hausses depuis le début de la fenêtre : un reset gratuit n'en retire rien.
public func fenetresMesurees(_ points: [PointJauge], maintenant: Double, toleranceRemise: Double) -> [FenetreForfait] {
  var groupes: [[PointJauge]] = []
  for p in points.filter({ $0.remise != nil }).sorted(by: { ($0.remise!, $0.t) < ($1.remise!, $1.t) }) {
    if let g = groupes.last, p.remise! - g[0].remise! <= toleranceRemise {
      groupes[groupes.count - 1].append(p)
    } else {
      groupes.append([p])
    }
  }
  return groupes.compactMap { g in
    let fin = g.map { $0.remise! }.max()!, debut = fin - dureeCinqHeures
    guard fin <= maintenant, let c = consommeCumule(g, depuis: debut).last?.consomme else { return nil }
    return FenetreForfait(debut: debut, fin: fin, consomme: .mesure(c))
  }
}

/// Les fenêtres reconstituées d'après les réponses de ce Mac, de `debut` à `fin` (la première
/// fenêtre mesurée) : une fenêtre s'ouvre à la première réponse qui n'est pas dans la précédente
/// et dure 5 h ; son consommé est le coût × τ de la jauge 5 h, compté jusqu'à `fin` au plus pour
/// ne rien compter deux fois.
public func fenetresReconstituees(_ consommation: Consommation, de debut: Double, a fin: Double,
                                  etalonnage: Etalonnage?) -> [FenetreForfait] {
  var resultat: [FenetreForfait] = []
  var t = debut
  while let r = consommation.premiereReponse(aPartirDe: t), r < fin {
    let couts = consommation.couts(de: r, a: min(r + dureeCinqHeures, fin))
    let c: Consomme
    if let etalonnage {
      switch hausseLocale(couts: couts, familles: familles(pourJauge: "cinq_heures"), etalonnage: etalonnage) {
      case .points(let p): c = .reconstitue(p)
      case .inconnue(let raison): c = .inconnu(raison: raison)
      }
    } else {
      c = .inconnu(raison: "jauge sans étalonnage")
    }
    resultat.append(FenetreForfait(debut: r, fin: r + dureeCinqHeures, consomme: c))
    t = r + dureeCinqHeures
  }
  return resultat
}
