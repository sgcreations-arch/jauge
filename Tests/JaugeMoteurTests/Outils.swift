import Foundation
@testable import JaugeMoteur

/// Un bloc inventé : une hausse et ses coûts locaux par famille.
func bloc(_ hausse: Double, _ couts: [Famille: Double], debut: Double = 0) -> Bloc {
  Bloc(debut: debut, fin: debut + 60, hausse: hausse, couts: couts)
}

/// Un instant écrit en ISO 8601, en secondes Unix.
func instant(_ iso: String) -> Double {
  ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970
}

/// Le calendrier de Paris : des journées et des heures locales qui ne dépendent pas du Mac.
func calendrierParis() -> Calendar {
  var c = Calendar(identifier: .gregorian)
  c.timeZone = TimeZone(identifier: "Europe/Paris")!
  return c
}

/// Des mesures inventées dans la n-ième semaine passée avant la remise `remise`, au jour donné.
func mesures(semaine n: Int, _ valeurs: [(jour: Double, pct: Double)], remise: Double) -> [PointJauge] {
  let debut = remise - Double(n + 1) * dureeSemaine
  return valeurs.map { PointJauge(t: debut + $0.jour * 86_400, pct: $0.pct, remise: nil) }
}
