import Foundation

/// Familles de modèles (conception 2.1), dans l'ordre où elles s'affichent.
public enum Famille: String, CaseIterable, Comparable, Sendable {
  case opus, sonnet, haiku, fable, autre

  public static func < (a: Famille, b: Famille) -> Bool {
    allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
  }
}

/// `claude-opus-5-5` → opus. Un nom qui ne cite aucune famille connue est « autre » :
/// gardé et compté, jamais écarté.
public func famille(deModele modele: String) -> Famille {
  let nom = modele.lowercased()
  for f in [Famille.opus, .sonnet, .haiku, .fable] where nom.contains(f.rawValue) { return f }
  return .autre
}

/// Les jetons d'une réponse, tels que la lecture les garde (étape 2).
public struct Jetons: Equatable, Sendable {
  public let entree: Int
  public let sortie: Int
  public let lectureCache: Int
  public let ecritureCache: Int
  public let ecriture5m: Int?
  public let ecriture1h: Int?

  public init(entree: Int, sortie: Int, lectureCache: Int, ecritureCache: Int, ecriture5m: Int?, ecriture1h: Int?) {
    self.entree = entree
    self.sortie = sortie
    self.lectureCache = lectureCache
    self.ecritureCache = ecritureCache
    self.ecriture5m = ecriture5m
    self.ecriture1h = ecriture1h
  }

  /// Vrai quand l'écriture en cache n'est pas répartie entre 5 min et 1 h : elle compte alors
  /// au poids 5 min, et ce cas se compte à part (0 réponse sur 30 528 le 06/12/2026).
  public var ecritureNonRepartie: Bool { ecriture5m == nil && ecriture1h == nil && ecritureCache > 0 }

  /// Conception 2.1 : entrée × 1 + sortie × 5 + lecture cache × 0,1 + écriture 5 min × 1,25
  /// + écriture 1 h × 2. Seule la proportion compte : l'étalonnage absorbe l'échelle.
  public var cout: Double {
    let ecriture = (ecriture5m == nil && ecriture1h == nil)
      ? 1.25 * Double(ecritureCache)
      : 1.25 * Double(ecriture5m ?? 0) + 2.0 * Double(ecriture1h ?? 0)
    return Double(entree) + 5.0 * Double(sortie) + 0.1 * Double(lectureCache) + ecriture
  }
}
