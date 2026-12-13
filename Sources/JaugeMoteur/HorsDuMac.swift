import Foundation

/// Une estimation en points de jauge, ou la raison pour laquelle on ne peut pas la donner.
public enum Estimation: Equatable, Sendable {
  case points(Double)
  case inconnue(raison: String)
}

/// La hausse que la consommation locale explique : Σ τ × coût, sur les familles de la jauge.
/// Une famille consommée mais non étalonnée rend l'estimation inconnue : on ne convertit pas
/// à l'aveugle (conception 2.2).
public func hausseLocale(couts: [Famille: Double], familles: [Famille], etalonnage: Etalonnage) -> Estimation {
  var total = 0.0
  for f in familles {
    let c = couts[f] ?? 0
    guard c > 0 else { continue }
    switch etalonnage.taux[f] {
    case .etalonne(let tau, _, _, _)?: total += tau * c
    case .nonEtalonne(let raison)?: return .inconnue(raison: "\(f.rawValue) non étalonnée : \(raison)")
    case nil: return .inconnue(raison: "\(f.rawValue) sans étalonnage")
    }
  }
  return .points(total)
}

/// Conception 2.6 : la hausse mesurée moins la hausse locale. Négative, elle est rendue telle
/// quelle : c'est le signe que τ surestime le local, et ce signe ne se cache pas.
public func horsDeCeMac(hausseMesuree: Double, couts: [Famille: Double], familles: [Famille], etalonnage: Etalonnage) -> Estimation {
  switch hausseLocale(couts: couts, familles: familles, etalonnage: etalonnage) {
  case .points(let p): return .points(hausseMesuree - p)
  case .inconnue(let r): return .inconnue(raison: r)
  }
}

public struct Verification: Equatable, Sendable {
  public let apprentissage: Etalonnage
  public let blocsVerifies: Int
  /// (prévu − mesuré) / mesuré, bloc par bloc, dans l'ordre du temps.
  public let ecarts: [Double]
  /// Blocs de vérification qu'on ne peut pas prédire (famille non étalonnée).
  public let nonPredits: Int
}

/// Étalonne sur la part la plus ancienne des blocs, puis prédit la hausse des suivants. Un
/// bloc sans consommation locale est prédit à 0 : c'est un raté (−100 %), il reste compté.
public func verifierEtalonnage(_ blocs: [Bloc], familles: [Famille], parametres: ParametresEtalonnage,
                               partApprentissage: Double) -> Verification {
  let tries = blocs.sorted { $0.debut < $1.debut }
  let n = Int((Double(tries.count) * partApprentissage).rounded(.down))
  let e = etalonner(Array(tries.prefix(n)), familles: familles, parametres: parametres)
  var ecarts: [Double] = []
  var nonPredits = 0
  for b in tries.dropFirst(n) {
    switch hausseLocale(couts: b.couts, familles: familles, etalonnage: e) {
    case .points(let prevu): ecarts.append((prevu - b.hausse) / b.hausse)
    case .inconnue: nonPredits += 1
    }
  }
  return Verification(apprentissage: e, blocsVerifies: tries.count - n, ecarts: ecarts, nonPredits: nonPredits)
}
