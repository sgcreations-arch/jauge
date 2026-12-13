import Foundation
import JaugeMoteur

/// `resume.json` (conception 1.4) : ce qu'affiche le bouton du module, lu par `lireResume`
/// (module/hooks/mesure.ts). Le module le juge périmé au-delà de 10 min.
public struct Resume: Equatable, Sendable {
  public let genereLe: Double
  /// Le niveau de la semaine maintenant : la dernière mesure, ou son estimation si elle est vieille (2.2).
  public let semainePct: Double
  /// La prévision médiane de fin de semaine et la probabilité d'atteindre 100 % ; nil sans prévision.
  public let previsionP50: Double?
  public let risque: Double?
  /// Le reset que le bouton du module montre en violet (1.1) ; nil : aucun à faire.
  public let resetAFaire: ResetAFaire?
}

/// Un reset déclaré dont le conseil dit « à utiliser vers » ou « à recharger vers » une heure
/// dans moins d'1 h, ou passée (conception 2.5, étape 4c).
public struct ResetAFaire: Equatable, Sendable {
  public let sorte: SorteReset
  public let vers: Double
}

/// Combien de temps avant l'heure conseillée un reset devient « à faire » (choix de conception, 09/12/2026).
public let avanceResetAFaire: Double = 3600

/// Le reset à faire le plus tôt, parmi les conseils des jauges hebdomadaires et de la limite de 5 h.
func resetAFaire(de etat: Etat) -> ResetAFaire? {
  let conseils = etat.semaines.flatMap(\.conseils) + (etat.cinqHeures?.conseils ?? [])
  let aFaire = conseils.compactMap { c -> ResetAFaire? in
    let vers: Double
    switch c.conseil {
    case .utiliser(let v, _, _), .recharger(let v, _): vers = v
    default: return nil
    }
    return vers - etat.maintenant <= avanceResetAFaire ? ResetAFaire(sorte: c.reset.sorte, vers: vers) : nil
  }
  return aFaire.min { $0.vers < $1.vers }
}

/// Le résumé de l'état ; nil quand la jauge de la semaine n'a jamais été mesurée : rien à dire,
/// et le module garde alors ce qu'il sait lui-même.
public func resume(de etat: Etat) -> Resume? {
  guard let h = etat.semaine("semaine")?.etat else { return nil }
  let niveau = h.depart.niveau
  switch h.prevision {
  case .prevue(let p):
    return Resume(genereLe: etat.maintenant, semainePct: niveau, previsionP50: p.median, risque: p.probabilite100,
                  resetAFaire: resetAFaire(de: etat))
  case .impossible:
    return Resume(genereLe: etat.maintenant, semainePct: niveau, previsionP50: nil, risque: nil,
                  resetAFaire: resetAFaire(de: etat))
  }
}

/// Le texte de `resume.json` : une ligne, `null` écrit pour une prévision ou un reset à faire
/// absents (jamais omis).
public func ecrireResume(_ r: Resume) throws -> Data {
  let iso = { (t: Double) in ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: t)) }
  let o: ValeurJSON = .objet([
    "genere_le": .texte(iso(r.genereLe)),
    "semaine_pct": .nombre(r.semainePct),
    "prevision_p50": r.previsionP50.map { .nombre($0) } ?? .nul,
    "risque": r.risque.map { .nombre($0) } ?? .nul,
    "reset_a_faire": r.resetAFaire.map { .objet(["sorte": .texte($0.sorte.rawValue), "vers": .texte(iso($0.vers))]) } ?? .nul,
  ])
  let e = JSONEncoder()
  e.outputFormatting = [.sortedKeys]
  return try e.encode(o) + Data("\n".utf8)
}

/// Écrit `resume.json` dans `dossier`, d'un coup : le module ne lit jamais un fichier à moitié
/// écrit. Ce qui atteste l'effet n'est pas ici : c'est le module qui relit le fichier (lireResume),
/// et l'attestation de l'étape le confronte à sa vraie fonction.
public func enregistrerResume(_ r: Resume, dossier: URL) throws {
  try ecrireResume(r).write(to: dossier.appending(path: "resume.json"), options: .atomic)
}
