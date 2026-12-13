import Foundation
import JaugeMoteur

/// Une ligne de l'onglet Qui consomme (conception 3.2, 5c) : une session, un projet ou un modèle.
public struct LigneConso: Equatable, Sendable {
  public let libelle: String
  /// La part du coût local de la fenêtre, entre 0 et 1 : exacte.
  public let part: Double
  /// « 43 % ».
  public let partTexte: String
  /// Pour chaque jauge du sélecteur : « ≈ 50,6 », ou « — » quand ses points sont inconnus.
  public let points: [String: String]
}

/// La ligne « hors de ce Mac » d'une jauge, telle que l'onglet la montre.
public struct EcartAffiche: Equatable, Sendable {
  public let texte: String
  /// Au-delà de la résolution de la jauge, dans un sens ou dans l'autre : en orange.
  public let alerte: Bool
}

/// Une jauge du sélecteur de points.
public struct ChoixJauge: Equatable, Sendable {
  public let cle: String
  public let titre: String
}

/// Une fenêtre de l'onglet : 15 min, aujourd'hui, ou la semaine.
public struct OngletConso: Equatable, Sendable {
  /// « 15 min », « Aujourd'hui », « Cette semaine », « 7 derniers jours ».
  public let nom: String
  /// « Aujourd'hui, depuis 4 h ».
  public let periode: String
  /// « 98,3 M d'unités ».
  public let coutLocal: String
  public let sessions: Int
  public let projets: Int
  public let modeles: Int
  /// Dix lignes au plus par axe, puis « N autres ».
  public let axes: [Axe: [LigneConso]]
  /// Pour chaque jauge du sélecteur : « ≈ 117,6 pt », ou « inconnus ».
  public let totaux: [String: String]
  /// Pour chaque jauge : ce que valent ses points, ou pourquoi ils manquent.
  public let notes: [String: String]
  public let horsDeCeMac: [String: EcartAffiche]
  /// « Aucune réponse de ce Mac sur cette fenêtre. » ; nil dès qu'une réponse y compte.
  public let vide: String?
}

/// L'onglet Qui consomme.
public struct VueQuiConsomme: Equatable, Sendable {
  public let fenetres: [OngletConso]
  public let jauges: [ChoixJauge]
  /// La fenêtre montrée à l'ouverture : « Aujourd'hui » (choix de conception, 09/12/2026).
  public let ouverture: Int
}

/// Les jauges du sélecteur : la limite de 5 h et la semaine. Fable n'y est pas : rien de ce Mac
/// ne s'y étalonne (maquette 5c).
let jaugesQuiConsomme = [ChoixJauge(cle: "cinq_heures", titre: "5 heures"), ChoixJauge(cle: "semaine", titre: "Semaine")]

/// Dix lignes par axe, puis « N autres » (maquette 5c).
public let lignesParAxe = 10

/// « 98,3 M d'unités ».
func millions(_ x: Double) -> String {
  String(format: "%.1f M d'unités", x / 1e6).replacingOccurrences(of: ".", with: ",")
}

func pourcent(_ x: Double) -> String { "\(Int((x * 100).rounded())) %" }

/// La période d'une fenêtre, en clair.
func periode(_ fenetre: Fenetre, _ f: Formats) -> (nom: String, periode: String) {
  switch fenetre.nom {
  case "15 min": ("15 min", "Les 15 dernières minutes, depuis \(f.heure(fenetre.debut))")
  case "aujourd'hui": ("Aujourd'hui", "Aujourd'hui, depuis \(f.heure(fenetre.debut))")
  case "cette semaine": ("Cette semaine", "Cette semaine, depuis la remise du \(f.quand(fenetre.debut))")
  case "7 derniers jours":
    ("7 derniers jours", "Les 7 derniers jours, depuis le \(f.quand(fenetre.debut)) : la remise de la semaine n'est pas connue")
  default: (fenetre.nom, fenetre.nom)
  }
}

/// Les points d'une ligne pour une jauge : « ≈ 50,6 », ou « — ».
func pointsLigne(_ p: [PointsJauge], _ cle: String, _ f: Formats) -> String {
  if case .points(let x)? = p.first(where: { $0.cle == cle })?.estimation { return "≈ \(f.points(x))" }
  return "—"
}

func ecartAffiche(_ e: Ecart?, _ f: Formats) -> EcartAffiche {
  switch e {
  case nil: EcartAffiche(texte: "inconnu : la jauge n'est pas étalonnée", alerte: false)
  case .horsDeCeMac(let x, let c)?: EcartAffiche(texte: "+\(f.points(x)) pt sur \(f.usage(c / 3600)) de mesures", alerte: true)
  case .surestime(let x, let c)?:
    EcartAffiche(texte: "le local est surestimé de \(f.points(x)) pt, sur \(f.usage(c / 3600)) de mesures", alerte: true)
  case .dansLaResolution(let x, let c)?:
    EcartAffiche(texte: "dans la résolution de la jauge (\(f.points(x)) pt sur \(f.usage(c / 3600)) de mesures)", alerte: false)
  case .inconnu(let raison)?: EcartAffiche(texte: "inconnu : \(raison)", alerte: false)
  }
}

/// L'onglet Qui consomme à `etat.maintenant` : chaque fenêtre de 2.6, ses lignes par axe, ses points
/// pour chaque jauge du sélecteur, et ce qui s'est passé hors de ce Mac. Ne calcule rien de neuf.
public func vueQuiConsomme(de etat: Etat, fuseau: TimeZone) -> VueQuiConsomme {
  let f = Formats(maintenant: etat.maintenant, fuseau: fuseau)
  let fenetres = etat.quiConsomme.map { q -> OngletConso in
    let (nom, per) = periode(q.fenetre, f)
    var axes: [Axe: [LigneConso]] = [:]
    for a in q.axes {
      let ligne = { (pe: PartEstimee) in
        LigneConso(libelle: pe.part.libelle, part: pe.part.part, partTexte: pourcent(pe.part.part),
                   points: Dictionary(uniqueKeysWithValues: jaugesQuiConsomme.map { ($0.cle, pointsLigne(pe.points, $0.cle, f)) }))
      }
      var lignes = a.parts.prefix(lignesParAxe).map(ligne)
      let reste = a.parts.dropFirst(lignesParAxe)
      if !reste.isEmpty {
        let part = reste.reduce(0.0) { $0 + $1.part.part }
        var points: [String: String] = [:]
        for j in jaugesQuiConsomme {
          let xs = reste.map { pe -> Double? in
            if case .points(let x)? = pe.points.first(where: { $0.cle == j.cle })?.estimation { return x }
            return nil
          }
          points[j.cle] = xs.contains(nil) ? "—" : "≈ \(f.points(xs.compactMap { $0 }.reduce(0, +)))"
        }
        lignes.append(LigneConso(libelle: "\(reste.count) autre\(reste.count > 1 ? "s" : "")", part: part, partTexte: pourcent(part),
                                 points: points))
      }
      axes[a.axe] = lignes
    }
    var totaux: [String: String] = [:], notes: [String: String] = [:], hors: [String: EcartAffiche] = [:]
    for j in jaugesQuiConsomme {
      switch q.points.first(where: { $0.cle == j.cle })?.estimation {
      case .points(let x)?:
        totaux[j.cle] = "≈ \(f.points(x)) pt"
        notes[j.cle] = "Les points sont estimés par l'étalonnage ; la part du coût local est exacte."
      case .inconnue(let raison)?:
        totaux[j.cle] = "inconnus"
        notes[j.cle] = "Points inconnus : \(raison). La part du coût local, elle, reste exacte."
      case nil:
        totaux[j.cle] = "inconnus"
        notes[j.cle] = "Points inconnus : la jauge n'est pas étalonnée. La part du coût local, elle, reste exacte."
      }
      hors[j.cle] = ecartAffiche(q.horsDeCeMac.first { $0.cle == j.cle }?.ecart, f)
    }
    let nombre = { (axe: Axe) in q.axes.first { $0.axe == axe }?.parts.count ?? 0 }
    return OngletConso(nom: nom, periode: per, coutLocal: millions(q.coutLocal), sessions: nombre(.session),
                       projets: nombre(.projet), modeles: nombre(.modele), axes: axes, totaux: totaux, notes: notes,
                       horsDeCeMac: hors, vide: nombre(.session) == 0 ? "Aucune réponse de ce Mac sur cette fenêtre." : nil)
  }
  let ouverture = fenetres.firstIndex { $0.nom == "Aujourd'hui" } ?? 0
  return VueQuiConsomme(fenetres: fenetres, jauges: jaugesQuiConsomme, ouverture: ouverture)
}
