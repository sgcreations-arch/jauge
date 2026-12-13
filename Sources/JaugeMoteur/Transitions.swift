import Foundation

/// Un point de jauge mesuré : instant et remise à zéro annoncée en secondes Unix, pourcentage.
public struct PointJauge: Equatable, Sendable {
  public let t: Double
  public let pct: Double
  public let remise: Double?

  public init(t: Double, pct: Double, remise: Double?) {
    self.t = t
    self.pct = pct
    self.remise = remise
  }
}

/// L'instant où une jauge a été vue pour la première fois à une nouvelle valeur, dans une
/// fenêtre (entre deux remises à zéro). Le module écrit une ligne à chaque point gagné : cet
/// instant est connu à une réponse près, là où une mesure toutes les 5 min ne le connaîtrait
/// qu'à 5 min près.
public struct Transition: Equatable, Sendable {
  public let t: Double
  public let pct: Double
  public let fenetre: Int
}

/// Les transitions d'une série de points. Une nouvelle fenêtre s'ouvre quand la remise annoncée
/// change de plus de `toleranceRemise` secondes, ou quand la jauge baisse. Le premier point
/// d'une fenêtre n'est pas une transition : on ne sait pas depuis quand la jauge avait cette
/// valeur. Plusieurs sessions mesurent en même temps : un point déjà vu n'apporte rien.
public func transitions(_ points: [PointJauge], toleranceRemise: Double) -> [Transition] {
  let tries = points.sorted { ($0.t, $0.pct) < ($1.t, $1.pct) }
  var resultat: [Transition] = []
  var fenetre = -1
  var valeur = 0.0
  var remise: Double?
  for p in tries {
    var autreRemise = false
    if let r = p.remise, let r0 = remise { autreRemise = abs(r - r0) > toleranceRemise }
    if fenetre < 0 || autreRemise || p.pct < valeur {
      fenetre += 1
      valeur = p.pct
      remise = p.remise
      continue
    }
    if remise == nil { remise = p.remise }
    if p.pct > valeur {
      resultat.append(Transition(t: p.t, pct: p.pct, fenetre: fenetre))
      valeur = p.pct
    }
  }
  return resultat
}
