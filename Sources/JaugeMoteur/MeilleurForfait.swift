import Foundation

/// Réglages du meilleur forfait (conception 2.7). Les valeurs proposées sont déclarées ici, une
/// seule fois ; l'appli les rendra réglables (étape 4).
public struct ParametresForfait: Equatable, Sendable {
  /// Le verdict lit les semaines et les fenêtres commencées dans ces derniers mois.
  public var mois: Int
  /// Blocages tolérés sur cette période.
  public var tolerance: Int
  /// En deçà de ce nombre de semaines exploitables sur la période : pas assez de recul.
  public var minSemaines: Int

  public init(mois: Int, tolerance: Int, minSemaines: Int) {
    self.mois = mois
    self.tolerance = tolerance
    self.minSemaines = minSemaines
  }

  public static let proposes = ParametresForfait(mois: 3, tolerance: 0, minSemaines: 6)
}

/// Une semaine ou une fenêtre qui, rapportée à un forfait, y atteint 100 %.
public struct Blocage: Equatable, Sendable {
  public let debut: Double
  /// `semaine`, `semaine_fable` ou `cinq_heures`.
  public let jauge: String
  public let niveau: Double
  /// Coût de ce Mac × τ : ce qui se fait hors de ce Mac y manque, le niveau est sous-estimé.
  public let reconstitue: Bool
}

/// Un forfait du catalogue, rapporté à la période du verdict.
public struct Comparaison: Equatable, Sendable {
  public let forfait: Forfait
  /// nil quand il est comparé ; sinon, pourquoi il ne l'est pas.
  public let nonCompare: String?
  public let blocages: [Blocage]
  /// Le plus haut niveau de la semaine qu'il aurait eu sur la période ; nil sans limite ou sans semaine connue.
  public let niveauMax: Double?
  /// Ce que le forfait ferait de Fable, quand Fable a servi et qu'il ne l'inclut pas.
  public let reserve: String?
}

/// Une ligne du tableau par mois.
public struct LigneForfait: Equatable, Sendable {
  public let nom: String
  public let prix: Double
  public let niveauMax: Double?
  public let semainesBloquees: Int
  public let fenetresBloquees: Int
}

/// Un mois du tableau : ce qu'on en sait, et chaque forfait comparé.
public struct MoisForfait: Equatable, Sendable {
  /// Le 1er du mois, à minuit dans le calendrier donné.
  public let debut: Double
  public let semaines: Int
  public let reconstituees: Int
  public let inconnues: Int
  public let fenetres: Int
  public let fenetresInconnues: Int
  public let lignes: [LigneForfait]
}

public enum Verdict: Equatable, Sendable {
  case pasAssezDeRecul(exploitables: Int, requises: Int)
  case garder
  case descendre(vers: String, economie: Double)
  case monter(vers: String, surcout: Double)
  /// Aucun forfait comparé ne passe la période sans dépasser la tolérance.
  case aucun
}

public struct BilanForfait: Equatable, Sendable {
  public let actuel: Forfait
  public let debutPeriode: Double
  public let semaines: Int
  public let exploitables: Int
  /// Parmi les semaines exploitables de la période, celles qui sont reconstituées.
  public let reconstituees: Int
  public let fenetres: Int
  public let fenetresInconnues: Int
  public let fenetresReconstituees: Int
  public let comparaisons: [Comparaison]
  public let mois: [MoisForfait]
  public let verdict: Verdict
}

public enum ResultatForfait: Equatable, Sendable {
  case impossible(raison: String)
  case bilan(BilanForfait)
}

/// Un consommé du forfait actuel, rapporté à un autre : q × c0 / c. nil quand l'autre n'a pas de limite.
func rapporter(_ q: Double, de c0: Double, a c: Capacite) -> Double? {
  switch c {
  case .fois(let x): q * c0 / x
  case .sansLimite, .inconnue: nil
  }
}

/// Les semaines et les fenêtres qui atteignent 100 % une fois rapportées à `f`.
func blocages(_ f: Forfait, c0Semaine: Double, c0Fable: Double?, c0CinqHeures: Double?,
              semaines: [SemaineForfait], fenetres: [FenetreForfait]) -> [Blocage] {
  var b: [Blocage] = []
  for s in semaines {
    if let q = s.semaine.points, let n = rapporter(q, de: c0Semaine, a: f.semaine), n >= 100 {
      b.append(Blocage(debut: s.debut, jauge: "semaine", niveau: n, reconstitue: s.semaine.estReconstitue))
    }
    if let c0Fable, case .inclus(let part) = f.fable, case .fois(let c) = f.semaine, let q = s.fable?.points {
      let n = q * c0Fable / (part * c)
      if n >= 100 { b.append(Blocage(debut: s.debut, jauge: "semaine_fable", niveau: n, reconstitue: s.fable?.estReconstitue ?? false)) }
    }
  }
  if let c0CinqHeures {
    for w in fenetres {
      if let q = w.consomme.points, let n = rapporter(q, de: c0CinqHeures, a: f.cinqHeures), n >= 100 {
        b.append(Blocage(debut: w.debut, jauge: "cinq_heures", niveau: n, reconstitue: w.consomme.estReconstitue))
      }
    }
  }
  return b.sorted { ($0.debut, $0.jauge) < ($1.debut, $1.jauge) }
}

/// Conception 2.7 : rapporte chaque semaine terminée et chaque fenêtre de 5 h à chaque forfait du
/// catalogue, compte les blocages, dresse le tableau par mois et rend le verdict sur les
/// `parametres.mois` derniers mois. Un reset gratuit ne compte pas comme capacité : le consommé
/// est la somme des hausses.
public func comparerForfaits(_ catalogue: Catalogue, actuel nom: String?, semaines: [SemaineForfait], fenetres: [FenetreForfait],
                             maintenant: Double, calendrier: Calendar, parametres: ParametresForfait) -> ResultatForfait {
  guard let nom else { return .impossible(raison: "aucune mesure ne nomme le forfait actuel") }
  guard let actuel = catalogue.forfait(nomme: nom) else {
    return .impossible(raison: "le forfait actuel « \(nom) » n'est pas dans le catalogue")
  }
  guard case .fois(let c0Semaine) = actuel.semaine else {
    return .impossible(raison: "la limite hebdomadaire du forfait actuel « \(actuel.nom) » n'est pas chiffrée : rien ne s'y rapporte")
  }
  let c0CinqHeures: Double? = if case .fois(let c) = actuel.cinqHeures { c } else { nil }
  let c0Fable: Double? = if case .inclus(let p) = actuel.fable { p * c0Semaine } else { nil }
  let maintenantDate = Date(timeIntervalSince1970: maintenant)
  let debutPeriode = calendrier.date(byAdding: .month, value: -parametres.mois, to: maintenantDate)!.timeIntervalSince1970
  let sPeriode = semaines.filter { $0.debut >= debutPeriode }, fPeriode = fenetres.filter { $0.debut >= debutPeriode }
  let fableServie = sPeriode.contains { ($0.fable?.points ?? 0) > 0 || $0.coutFable > 0 }

  let comparaisons = catalogue.forfaits.map { f -> Comparaison in
    let raison: String? = switch (f.semaine, f.cinqHeures) {
    case (.inconnue, _): "sa limite hebdomadaire n'est pas chiffrée"
    case (_, .inconnue): "sa limite de 5 h n'est pas chiffrée"
    case (_, .fois) where c0CinqHeures == nil: "la limite de 5 h du forfait actuel n'est pas chiffrée : ses fenêtres ne s'y rapportent pas"
    default: nil
    }
    guard raison == nil else { return Comparaison(forfait: f, nonCompare: raison, blocages: [], niveauMax: nil, reserve: nil) }
    let reserve: String? = switch f.fable {
    case .inclus: nil
    case .enCredits: fableServie ? "Fable y serait payé en crédits d'utilisation, coût non estimé" : nil
    case .absent: fableServie ? "Fable n'y est pas disponible" : nil
    case .inconnu: fableServie ? "ce qu'il fait de Fable n'est pas connu" : nil
    }
    let niveaux = sPeriode.compactMap { s in s.semaine.points.flatMap { rapporter($0, de: c0Semaine, a: f.semaine) } }
    return Comparaison(forfait: f, nonCompare: nil,
                       blocages: blocages(f, c0Semaine: c0Semaine, c0Fable: c0Fable, c0CinqHeures: c0CinqHeures,
                                          semaines: sPeriode, fenetres: fPeriode),
                       niveauMax: niveaux.max(), reserve: reserve)
  }

  // Le tableau par mois, sur tout l'historique : une semaine ou une fenêtre compte dans le mois de son début.
  func moisDe(_ t: Double) -> Double {
    calendrier.dateInterval(of: .month, for: Date(timeIntervalSince1970: t))!.start.timeIntervalSince1970
  }
  let debuts = Set(semaines.map { moisDe($0.debut) } + fenetres.map { moisDe($0.debut) }).sorted()
  let mois = debuts.map { m -> MoisForfait in
    let s = semaines.filter { moisDe($0.debut) == m }, w = fenetres.filter { moisDe($0.debut) == m }
    let lignes = catalogue.forfaits.filter { f in comparaisons.contains { $0.forfait == f && $0.nonCompare == nil } }.map { f in
      let b = blocages(f, c0Semaine: c0Semaine, c0Fable: c0Fable, c0CinqHeures: c0CinqHeures, semaines: s, fenetres: w)
      return LigneForfait(nom: f.nom, prix: f.prixMensuel,
                          niveauMax: s.compactMap { x in x.semaine.points.flatMap { rapporter($0, de: c0Semaine, a: f.semaine) } }.max(),
                          semainesBloquees: Set(b.filter { $0.jauge != "cinq_heures" }.map(\.debut)).count,
                          fenetresBloquees: b.filter { $0.jauge == "cinq_heures" }.count)
    }
    return MoisForfait(debut: m, semaines: s.count, reconstituees: s.filter { if case .reconstitue = $0.semaine { true } else { false } }.count,
                       inconnues: s.filter { $0.semaine.points == nil }.count, fenetres: w.count,
                       fenetresInconnues: w.filter { $0.consomme.points == nil }.count, lignes: lignes)
  }

  let exploitables = sPeriode.filter { $0.semaine.points != nil }
  let verdict: Verdict
  if exploitables.count < parametres.minSemaines {
    verdict = .pasAssezDeRecul(exploitables: exploitables.count, requises: parametres.minSemaines)
  } else {
    let sansBlocage = comparaisons.filter { $0.nonCompare == nil && $0.blocages.count <= parametres.tolerance }
      .sorted { ($0.forfait.prixMensuel, $0.forfait == actuel ? 0 : 1) < ($1.forfait.prixMensuel, $1.forfait == actuel ? 0 : 1) }
    if let meilleur = sansBlocage.first?.forfait {
      verdict = meilleur == actuel ? .garder
        : meilleur.prixMensuel < actuel.prixMensuel ? .descendre(vers: meilleur.nom, economie: actuel.prixMensuel - meilleur.prixMensuel)
        : .monter(vers: meilleur.nom, surcout: meilleur.prixMensuel - actuel.prixMensuel)
    } else {
      verdict = .aucun
    }
  }
  return .bilan(BilanForfait(
    actuel: actuel, debutPeriode: debutPeriode, semaines: sPeriode.count, exploitables: exploitables.count,
    reconstituees: exploitables.filter { if case .reconstitue = $0.semaine { true } else { false } }.count,
    fenetres: fPeriode.count, fenetresInconnues: fPeriode.filter { $0.consomme.points == nil }.count,
    fenetresReconstituees: fPeriode.filter { if case .reconstitue = $0.consomme { true } else { false } }.count,
    comparaisons: comparaisons, mois: mois, verdict: verdict))
}
