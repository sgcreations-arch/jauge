import Foundation

/// Réglages de « qui consomme » (conception 2.6). Les valeurs proposées sont déclarées ici, une
/// seule fois ; l'appli les rendra réglables (étape 4).
public struct ParametresQuiConsomme: Equatable, Sendable {
  /// La jauge se lit au point près : un écart plus petit tient dans sa résolution.
  public var seuilEcart: Double
  /// Deux remises annoncées à moins de cet écart sont la même.
  public var toleranceRemise: Double
  /// En secondes : sous cette durée de mesures couvertes, l'écart ne se juge pas (vu le 11/12/2026 :
  /// quatre mesures en 15 s à la relance donnaient « dans la résolution »).
  public var couvertMinimal: Double

  public init(seuilEcart: Double, toleranceRemise: Double, couvertMinimal: Double) {
    self.seuilEcart = seuilEcart
    self.toleranceRemise = toleranceRemise
    self.couvertMinimal = couvertMinimal
  }

  public static let proposes = ParametresQuiConsomme(seuilEcart: 2, toleranceRemise: 120, couvertMinimal: 600)
}

/// Une réponse de modèle avec ce qui la situe : sa session, son dossier, son modèle.
public struct ReponseSituee: Equatable, Sendable {
  public let t: Double
  public let modele: String
  public let session: String
  public let cwd: String?
  public let cout: Double

  public init(t: Double, modele: String, session: String, cwd: String?, cout: Double) {
    self.t = t
    self.modele = modele
    self.session = session
    self.cwd = cwd
    self.cout = cout
  }

  public var coutee: ReponseCoutee { ReponseCoutee(t: t, famille: famille(deModele: modele), cout: cout) }
}

public enum Axe: String, CaseIterable, Sendable {
  case session, projet, modele
}

/// Le dossier où chaque session a été lancée : le `cwd` de sa première réponse qui en porte un.
/// Une session sans aucun `cwd` n'y figure pas.
public func projetsDesSessions(_ reponses: [ReponseSituee]) -> [String: String] {
  var projets: [String: (t: Double, cwd: String)] = [:]
  for r in reponses {
    guard let cwd = r.cwd else { continue }
    if let p = projets[r.session], p.t <= r.t { continue }
    projets[r.session] = (r.t, cwd)
  }
  return projets.mapValues(\.cwd)
}

public struct Part: Equatable, Sendable {
  /// Ce qui identifie le groupe : la session, le chemin du projet ("" s'il est inconnu), le modèle.
  public let cle: String
  public let libelle: String
  public let cout: Double
  /// La part du coût local de la fenêtre, entre 0 et 1.
  public let part: Double
  public let couts: [Famille: Double]
}

func nomDeDossier(_ chemin: String) -> String { (chemin as NSString).lastPathComponent }

/// Conception 2.6 : le coût local de [debut, fin[, groupé selon l'axe, du plus gros au plus
/// petit. Une session porte son titre, à défaut le nom du dossier de son projet.
public func ventiler(_ reponses: [ReponseSituee], axe: Axe, de debut: Double, a fin: Double,
                     projets: [String: String], titres: [String: String]) -> [Part] {
  var groupes: [String: [Famille: Double]] = [:]
  var libelles: [String: String] = [:]
  for r in reponses where r.t >= debut && r.t < fin {
    let cle: String
    switch axe {
    case .session:
      cle = r.session
      if libelles[cle] == nil {
        let titre = titres[r.session]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        libelles[cle] = !titre.isEmpty ? titre : projets[r.session].map(nomDeDossier) ?? "session sans titre ni projet"
      }
    case .projet:
      cle = projets[r.session] ?? ""
      libelles[cle] = cle.isEmpty ? "projet inconnu" : nomDeDossier(cle)
    case .modele:
      cle = r.modele
      libelles[cle] = r.modele
    }
    groupes[cle, default: [:]][famille(deModele: r.modele), default: 0] += r.cout
  }
  let total = groupes.values.reduce(0.0) { $0 + $1.values.reduce(0, +) }
  return groupes.map { cle, couts in
    let cout = couts.values.reduce(0, +)
    return Part(cle: cle, libelle: libelles[cle]!, cout: cout, part: cout / total, couts: couts)
  }.sorted { ($1.cout, $0.libelle, $0.cle) < ($0.cout, $1.libelle, $1.cle) }
}

public struct Fenetre: Equatable, Sendable {
  public let nom: String
  public let debut: Double
  public let fin: Double
}

/// Les trois fenêtres de 2.6 : 15 min ; aujourd'hui, depuis `heureDebutJour` ; la semaine, depuis
/// la dernière remise normale de la jauge hebdomadaire — sans remise connue, les 7 derniers
/// jours, nommés comme tels.
public func fenetresQuiConsomme(maintenant: Double, remiseHebdo: Double?, calendrier: Calendar,
                                heureDebutJour: Int) -> [Fenetre] {
  let jour = journees(de: maintenant, a: maintenant + 1, calendrier: calendrier, heureDebutJour: heureDebutJour)[0]
  let semaine: Fenetre
  if let r = remiseHebdo {
    let debut = r - ((r - maintenant) / dureeSemaine).rounded(.up) * dureeSemaine
    semaine = Fenetre(nom: "cette semaine", debut: debut, fin: maintenant)
  } else {
    semaine = Fenetre(nom: "7 derniers jours", debut: maintenant - dureeSemaine, fin: maintenant)
  }
  return [Fenetre(nom: "15 min", debut: maintenant - 900, fin: maintenant),
          Fenetre(nom: "aujourd'hui", debut: jour.debut, fin: maintenant), semaine]
}

/// La ligne « hors de ce Mac » d'une jauge, sur une fenêtre, et la durée qu'elle couvre vraiment.
public enum Ecart: Equatable, Sendable {
  /// À partir du seuil : ce que ce Mac ne voit pas, en points.
  case horsDeCeMac(points: Double, couvert: Double)
  /// Au-delà du seuil dans l'autre sens : τ surestime la consommation locale de tant de points.
  case surestime(points: Double, couvert: Double)
  /// Entre les deux : dans la résolution de la jauge.
  case dansLaResolution(points: Double, couvert: Double)
  case inconnu(raison: String)
}

/// Conception 2.6 : sur chaque paire de mesures successives de la fenêtre qui annoncent la même
/// remise, la hausse mesurée moins la consommation locale × τ entre elles, sommées. Une paire
/// qui enjambe une remise à zéro, ou dont la jauge baisse, ne dit pas ce qui a été consommé
/// entre ses deux mesures : elle est écartée. Une mesure sans remise (relevé de l'app) aussi.
public func ecartHorsDeCeMac(_ points: [PointJauge], de debut: Double, a fin: Double, consommation: Consommation,
                             familles: [Famille], etalonnage: Etalonnage?, parametres: ParametresQuiConsomme) -> Ecart {
  guard let etalonnage else { return .inconnu(raison: "jauge non étalonnée") }
  let dedans = points.filter { $0.t >= debut && $0.t <= fin }.sorted { ($0.t, $0.pct) < ($1.t, $1.pct) }
  var hausse = 0.0, couvert = 0.0
  var couts: [Famille: Double] = [:]
  for (p, q) in zip(dedans, dedans.dropFirst()) {
    guard let r0 = p.remise, let r1 = q.remise, abs(r1 - r0) <= parametres.toleranceRemise, q.pct >= p.pct, q.t > p.t else { continue }
    hausse += q.pct - p.pct
    couvert += q.t - p.t
    for (f, c) in consommation.couts(de: p.t, a: q.t) { couts[f, default: 0] += c }
  }
  guard couvert > 0 else { return .inconnu(raison: "aucune paire de mesures successives dans une même fenêtre de la jauge") }
  guard couvert >= parametres.couvertMinimal else {
    return .inconnu(raison: "moins de \(Int(parametres.couvertMinimal / 60)) min de mesures sur cette fenêtre")
  }
  switch horsDeCeMac(hausseMesuree: hausse, couts: couts, familles: familles, etalonnage: etalonnage) {
  case .inconnue(let raison):
    return .inconnu(raison: raison)
  case .points(let x):
    if x >= parametres.seuilEcart { return .horsDeCeMac(points: x, couvert: couvert) }
    if x <= -parametres.seuilEcart { return .surestime(points: -x, couvert: couvert) }
    return .dansLaResolution(points: x, couvert: couvert)
  }
}
