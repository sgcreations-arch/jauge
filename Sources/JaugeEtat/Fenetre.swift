import Foundation
import JaugeMoteur

/// Un chiffre clé de l'onglet Semaine : « Maintenant », « 31 % ».
public struct Chiffre: Equatable, Sendable {
  public let libelle: String
  public let valeur: String
}

/// Un point de la courbe : un instant et un niveau en %.
public struct PointCourbe: Equatable, Sendable {
  public let t: Double
  public let pct: Double
}

/// La prévision de fin de semaine pour la courbe : ses trois scénarios, au moment de la remise.
public struct Eventail: Equatable, Sendable {
  public let bas: Double
  public let median: Double
  public let haut: Double
}

/// Une barre de la consommation par jour.
public struct BarreJour: Equatable, Sendable {
  /// « mer. 9 ».
  public let libelle: String
  /// Points de jauge ; nil pour un jour à venir ou que rien ne permet de dire.
  public let points: Double?
  public let enCours: Bool
  public let aVenir: Bool
  public let habituel: Double?
}

/// L'onglet Semaine pour une jauge hebdomadaire (conception 3.2).
public struct OngletSemaine: Equatable, Sendable {
  public let cle: String
  /// « Tous modèles », « Fable ».
  public let titre: String
  public let chiffres: [Chiffre]
  /// La remise et les semaines passées qui servent, ou ce qui empêche la prévision.
  public let ligne: String
  public let teinte: Teinte
  /// Le début de la semaine et sa remise à zéro ; nil quand la remise est inconnue ou passée.
  public let debut: Double?
  public let remise: Double?
  public let mesures: [PointCourbe]
  /// Le niveau de maintenant, mesuré ou estimé ; nil sans aucune mesure.
  public let maintenant: PointCourbe?
  public let eventail: Eventail?
  public let jours: [BarreJour]
  /// Ce qui manque aux barres, en clair ; nil quand rien ne manque.
  public let noteJours: String?
}

/// Ce que montre la fenêtre (conception 3.2) ; 5a : l'onglet Semaine.
public struct VueFenetre: Equatable, Sendable {
  /// D'où viennent les chiffres, comme dans le panneau.
  public let source: String
  public let estime: Bool
  public let semaines: [OngletSemaine]
  /// L'onglet Resets (5b), calculé au même cycle avec la réserve des réglages ; nil tant qu'il n'a
  /// pas été posé.
  public var resets: VueResets? = nil
  /// L'onglet Qui consomme (5c), calculé au même cycle ; nil tant qu'il n'a pas été posé.
  public var quiConsomme: VueQuiConsomme? = nil
  /// L'onglet Forfait (5d), calculé au même cycle avec le catalogue relevé ; nil tant qu'il n'a pas été posé.
  public var forfait: VueForfait? = nil
  /// L'onglet Réglages et diagnostic (5e), calculé au même cycle ; nil tant qu'il n'a pas été posé.
  public var reglages: VueReglages? = nil
}

/// « Tous modèles », « Fable » : le titre d'une jauge hebdomadaire sans « Semaine · ».
func titreOnglet(_ cle: String) -> String {
  let t = titreJauge(cle)
  guard t.hasPrefix("Semaine · ") else { return t }
  let reste = t.dropFirst("Semaine · ".count)
  return reste.prefix(1).uppercased() + reste.dropFirst()
}

func ongletSemaine(_ j: JaugeHebdo, _ f: Formats) -> OngletSemaine {
  let titre = titreOnglet(j.cle)
  guard let h = j.etat else {
    return OngletSemaine(cle: j.cle, titre: titre, chiffres: [Chiffre(libelle: "Maintenant", valeur: "—")],
                         ligne: "Pas encore mesurée.", teinte: .estimee, debut: nil, remise: nil, mesures: [], maintenant: nil,
                         eventail: nil, jours: [], noteJours: nil)
  }
  let niveau = h.depart.niveau
  let remise = h.remise.flatMap { $0 > f.maintenant ? $0 : nil }
  var chiffres = [Chiffre(libelle: "Maintenant", valeur: f.pct(niveau))]
  var ligne: String, eventail: Eventail?, risque: Double?
  switch h.prevision {
  case .prevue(let p):
    chiffres += [Chiffre(libelle: "Fin de semaine", valeur: f.pct(p.median)),
                 Chiffre(libelle: "Fourchette", valeur: "\(Int(p.bas.rounded()))–\(f.pct(p.haut))"),
                 Chiffre(libelle: "Risque de 100 %", valeur: f.pct(p.probabilite100 * 100))]
    ligne = "\(p.semaines) semaine\(p.semaines > 1 ? "s" : "") passée\(p.semaines > 1 ? "s" : "")"
    if p.semainesFinEstimee > 0 { ligne += ", dont \(p.semainesFinEstimee) à fin estimée" }
    if p.peuDHistorique { ligne += " · peu d'historique" }
    if let x = p.franchissement { ligne += " · 100 % vers \(f.quand(x))" }
    eventail = remise == nil ? nil : Eventail(bas: p.bas, median: p.median, haut: p.haut)
    risque = p.probabilite100
  case .impossible(let raison):
    ligne = "Pas de prévision : \(raison)"
  }
  if let r = h.remise { ligne = "Reset \(f.aQuand(r)) · " + ligne }
  let jours = j.jours.map {
    BarreJour(libelle: "\(f.jourSemaine($0.debut)) \(f.calendrier.component(.day, from: f.date($0.debut)))",
              points: $0.points, enCours: $0.enCours, aVenir: $0.aVenir, habituel: $0.habituel)
  }
  var notes: [String] = []
  if jours.contains(where: { !$0.aVenir && $0.points == nil }) {
    notes.append("un jour sans chiffre : ce Mac a consommé sans mesure pour dire combien")
  }
  if !jours.isEmpty && jours.allSatisfy({ $0.habituel == nil }) {
    notes.append("pas de jour habituel : aucune semaine passée dont la fin est connue")
  }
  return OngletSemaine(cle: j.cle, titre: titre, chiffres: chiffres, ligne: ligne,
                       teinte: teinte(niveau: niveau, risque: risque, mesureLe: h.depart.mesure.t, f),
                       debut: remise.map { $0 - dureeSemaine }, remise: remise,
                       mesures: j.pointsSemaine.map { PointCourbe(t: $0.t, pct: $0.pct) },
                       maintenant: PointCourbe(t: f.maintenant, pct: niveau), eventail: eventail, jours: jours,
                       noteJours: notes.isEmpty ? nil : notes.joined(separator: " ; ").capitalisee + ".")
}

extension String {
  var capitalisee: String { prefix(1).uppercased() + dropFirst() }
}

/// La fenêtre à `etat.maintenant`, dates et heures à l'heure de `fuseau`.
public func vueFenetre(de etat: Etat, fuseau: TimeZone) -> VueFenetre {
  let f = Formats(maintenant: etat.maintenant, fuseau: fuseau)
  let (source, estime) = sourceDe(etat, f)
  let hebdos = etat.semaines.sorted { ($0.cle == "semaine" ? 0 : 1, $0.cle) < ($1.cle == "semaine" ? 0 : 1, $1.cle) }
  return VueFenetre(source: source, estime: estime, semaines: hebdos.map { ongletSemaine($0, f) })
}
