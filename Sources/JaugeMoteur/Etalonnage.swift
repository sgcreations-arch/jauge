import Foundation

/// Réglages de l'étalonnage (conception 2.2). Les valeurs proposées sont déclarées ici, une
/// seule fois ; l'appli les rendra réglables (étape 4).
public struct ParametresEtalonnage: Equatable, Sendable {
  public var seuilPoints: Double
  public var minBlocs: Int
  public var dominance: Double
  public var toleranceRemise: Double

  public init(seuilPoints: Double, minBlocs: Int, dominance: Double, toleranceRemise: Double) {
    self.seuilPoints = seuilPoints
    self.minBlocs = minBlocs
    self.dominance = dominance
    self.toleranceRemise = toleranceRemise
  }

  public static let proposes = ParametresEtalonnage(seuilPoints: 3, minBlocs: 5, dominance: 0.9, toleranceRemise: 120)
}

/// Un bloc : la jauge a gagné au moins `seuilPoints` entre deux transitions d'une même fenêtre.
public struct Bloc: Equatable, Sendable {
  public let debut: Double
  public let fin: Double
  public let hausse: Double
  public let couts: [Famille: Double]
}

/// Les blocs d'une suite de transitions : un bloc se ferme à la première transition qui a
/// gagné au moins `seuilPoints` depuis la précédente fermeture, et jamais à cheval sur deux
/// fenêtres.
public func blocs(_ transitions: [Transition], consommation: Consommation, seuilPoints: Double) -> [Bloc] {
  var resultat: [Bloc] = []
  var depart: Transition?
  for tr in transitions {
    guard let d = depart, d.fenetre == tr.fenetre else {
      depart = tr
      continue
    }
    if tr.pct - d.pct >= seuilPoints {
      resultat.append(Bloc(debut: d.t, fin: tr.t, hausse: tr.pct - d.pct, couts: consommation.couts(de: d.t, a: tr.t)))
      depart = tr
    }
  }
  return resultat
}

/// La plus petite valeur dont le poids cumulé atteint la part `q` du poids total ; nil sans poids.
public func quantilePondere(_ valeurs: [(valeur: Double, poids: Double)], _ q: Double) -> Double? {
  let tries = valeurs.filter { $0.poids > 0 }.sorted { $0.valeur < $1.valeur }
  let total = tries.reduce(0.0) { $0 + $1.poids }
  guard total > 0 else { return nil }
  var cumul = 0.0
  for v in tries {
    cumul += v.poids
    if cumul >= q * total - 1e-12 * total { return v.valeur }
  }
  return tries.last?.valeur
}

public enum Taux: Equatable, Sendable {
  /// Points de jauge par unité de coût : médiane pondérée, et fourchette du 1er au 3e quartile.
  case etalonne(tau: Double, bas: Double, haut: Double, blocs: Int)
  case nonEtalonne(raison: String)
}

public struct Etalonnage: Equatable, Sendable {
  public let taux: [Famille: Taux]
  public let blocs: Int
  /// Blocs où la jauge a monté sans aucune consommation locale : tout y vient d'ailleurs.
  public let blocsSansConsommationLocale: Int
}

/// Conception 2.2 : pour chaque famille, médiane pondérée (par le coût) des rapports hausse /
/// coût, sur les blocs où elle fait au moins `dominance` du coût local. La médiane et non les
/// moindres carrés : l'usage hors de ce Mac ne fait qu'ajouter des points, et sur les relevés
/// du 06/11 au 06/12/2026 le rapport variait d'un facteur 7 d'un intervalle à l'autre.
public func etalonner(_ blocs: [Bloc], familles: [Famille], parametres: ParametresEtalonnage) -> Etalonnage {
  var rapports: [Famille: [(valeur: Double, poids: Double)]] = [:]
  var sansLocal = 0
  for b in blocs {
    let total = familles.reduce(0.0) { $0 + (b.couts[$1] ?? 0) }
    guard total > 0 else { sansLocal += 1; continue }
    for f in familles where (b.couts[f] ?? 0) / total >= parametres.dominance {
      rapports[f, default: []].append((valeur: b.hausse / total, poids: total))
    }
  }
  var taux: [Famille: Taux] = [:]
  for f in familles {
    let r = rapports[f] ?? []
    if r.count < parametres.minBlocs {
      taux[f] = .nonEtalonne(raison: "\(r.count) bloc(s) où \(f.rawValue) domine, il en faut \(parametres.minBlocs)")
    } else if let m = quantilePondere(r, 0.5), let bas = quantilePondere(r, 0.25), let haut = quantilePondere(r, 0.75) {
      taux[f] = .etalonne(tau: m, bas: bas, haut: haut, blocs: r.count)
    }
  }
  return Etalonnage(taux: taux, blocs: blocs.count, blocsSansConsommationLocale: sansLocal)
}

/// Conception 2.2 : `semaine` et `cinq_heures` comptent toutes les familles ; `semaine_<famille>`
/// ne compte que la sienne. Un autre nom a un périmètre inconnu : rien n'est étalonné.
public func familles(pourJauge cle: String) -> [Famille] {
  if cle == "semaine" || cle == "cinq_heures" { return Famille.allCases }
  let prefixe = "semaine_"
  if cle.hasPrefix(prefixe), let f = Famille(rawValue: String(cle.dropFirst(prefixe.count))), f != .autre { return [f] }
  return []
}
