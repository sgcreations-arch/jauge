import Foundation

/// Une semaine de jauge, en secondes.
public let dureeSemaine = 604_800.0

/// Le coût local des familles d'une jauge entre deux instants, [debut, fin[.
public func coutLocal(_ consommation: Consommation, familles: [Famille], de debut: Double, a fin: Double) -> Double {
  let couts = consommation.couts(de: debut, a: fin)
  return familles.reduce(0.0) { $0 + (couts[$1] ?? 0) }
}

/// Le consommé cumulé depuis `debut`, mesure par mesure : la somme des hausses, la jauge partant
/// de 0 à `debut`. Une baisse (reset gratuit) ne retire rien de ce qui a été consommé.
public func consommeCumule(_ points: [PointJauge], depuis debut: Double) -> [(t: Double, consomme: Double)] {
  var precedent = 0.0, cumul = 0.0
  var resultat: [(t: Double, consomme: Double)] = []
  for p in points.filter({ $0.t >= debut }).sorted(by: { ($0.t, $0.pct) < ($1.t, $1.pct) }) {
    cumul += max(0, p.pct - precedent)
    precedent = p.pct
    resultat.append((t: p.t, consomme: cumul))
  }
  return resultat
}

/// Ce que l'on sait de la fin d'une semaine passée.
public enum FinSemaine: String, Equatable, Sendable {
  /// Une mesure tombe assez près de la remise à zéro.
  case mesuree
  /// La fin est prolongée au rythme de la semaine.
  case estimee
  /// Rien ne permet de la dire : la semaine ne sert pas à la prévision.
  case inconnue

  public var libelle: String {
    switch self {
    case .mesuree: "mesurée"
    case .estimee: "estimée"
    case .inconnue: "inconnue"
    }
  }
}

public struct Repere: Equatable, Sendable {
  public let t: Double
  public let consomme: Double
}

/// Une semaine passée telle que les mesures la décrivent (conception 2.3).
public struct Semaine: Equatable, Sendable {
  public let debut: Double
  public let fin: Double
  /// (debut, 0), puis le consommé cumulé à chaque mesure.
  public let reperes: [Repere]
  /// Points de jauge par unité de coût local sur la partie mesurée : il compte aussi ce que ce
  /// Mac ne voit pas. nil quand ce Mac n'a rien consommé sur cette partie.
  public let rythme: Double?
  public let finConnue: FinSemaine

  public var exploitable: Bool { finConnue != .inconnue }

  /// Le consommé cumulé à l'instant t. Entre deux repères, la hausse se répartit comme le coût
  /// local, et en ligne droite si ce Mac n'a rien consommé entre eux. Après le dernier repère,
  /// elle suit le rythme de la semaine. nil quand rien ne permet de le dire.
  public func consomme(a instant: Double, consommation: Consommation, familles: [Famille]) -> Double? {
    let t = min(max(instant, debut), fin)
    guard let dernier = reperes.last else { return nil }
    if t >= dernier.t {
      let apres = coutLocal(consommation, familles: familles, de: dernier.t, a: t)
      guard let r = rythme else { return apres == 0 || finConnue == .mesuree ? dernier.consomme : nil }
      return dernier.consomme + r * apres
    }
    var i = 0
    while i + 1 < reperes.count && reperes[i + 1].t <= t { i += 1 }
    let a = reperes[i], b = reperes[i + 1]
    let total = coutLocal(consommation, familles: familles, de: a.t, a: b.t)
    let part = total > 0
      ? coutLocal(consommation, familles: familles, de: a.t, a: t) / total
      : (t - a.t) / (b.t - a.t)
    return a.consomme + (b.consomme - a.consomme) * part
  }
}

/// Les semaines passées qui portent au moins une mesure, alignées sur la remise à zéro actuelle :
/// la n-ième finit à `remise` − n × 7 jours. La plus récente d'abord.
public func semainesPassees(_ points: [PointJauge], remise: Double, consommation: Consommation,
                            familles: [Famille], toleranceFin: Double) -> [Semaine] {
  var groupes: [Int: [PointJauge]] = [:]
  for p in points where p.t < remise - dureeSemaine {
    groupes[Int(((remise - p.t) / dureeSemaine).rounded(.up)) - 1, default: []].append(p)
  }
  return groupes.keys.sorted().map { n in
    let fin = remise - Double(n) * dureeSemaine, debut = fin - dureeSemaine
    let cumul = consommeCumule(groupes[n]!, depuis: debut)
    let dernier = cumul[cumul.count - 1]
    let local = coutLocal(consommation, familles: familles, de: debut, a: dernier.t)
    let rythme = local > 0 ? dernier.consomme / local : nil
    let finConnue: FinSemaine = fin - dernier.t <= toleranceFin ? .mesuree : (rythme != nil ? .estimee : .inconnue)
    return Semaine(debut: debut, fin: fin, reperes: [Repere(t: debut, consomme: 0)] + cumul.map { Repere(t: $0.t, consomme: $0.consomme) },
                   rythme: rythme, finConnue: finConnue)
  }
}
