import Foundation
import JaugeMoteur

/// La teinte d'un chiffre du menu (conception 3.1).
public enum Teinte: String, Equatable, Sendable {
  case normale
  /// Plus de 30 % de risque d'atteindre 100 % avant la remise à zéro.
  case orange
  /// Plus de 50 % de risque, ou une jauge à 90 % ou plus.
  case rouge
  /// La dernière mesure a plus de 30 min, ou il n'y en a pas : en gris, « estimé ».
  case estimee
}

/// Une jauge telle que le menu la montre.
public struct JaugeMenu: Equatable, Sendable {
  public let cle: String
  public let titre: String
  /// « 14 % → 31 % » ; « 14 % » sans prévision ; « — » sans mesure.
  public let valeur: String
  /// Pour la barre de la jauge : le niveau de maintenant et la prévision médiane, en %.
  public let niveau: Double?
  public let prevision: Double?
  /// La fourchette de la prévision, en % : la bande de la barre ; nil sans prévision.
  public let fourchette: ClosedRange<Double>?
  /// La fourchette et le risque, ou ce qui manque, en clair.
  public let detail: String
  /// « reset mer. 1 h », « repart à 20 h » ; nil si la remise à zéro est inconnue.
  public let remise: String?
  public let teinte: Teinte
}

/// Ce que montre le menu de la barre (conception 3.1).
public struct Menu: Equatable, Sendable {
  /// Le texte de la barre des menus : la semaine et sa prévision médiane.
  public let barre: String
  public let teinteBarre: Teinte
  /// D'où viennent les chiffres : « mesuré il y a 3 min », ou estimé, ou aucune mesure.
  public let source: String
  public let estime: Bool
  /// La semaine, les autres jauges hebdomadaires par nom, puis la jauge 5 h.
  public let jauges: [JaugeMenu]
  /// Le budget du jour de la semaine (2.4), ou ce qui l'empêche.
  public let aujourdhui: String
  /// Les resets gratuits déclarés (2.5) : une ligne de compte, puis un conseil par jauge.
  public let resets: [String]
  /// Le verdict du forfait (2.7), ou ce qui l'empêche.
  public let forfait: String
  /// Qui consomme ces 15 min (2.6), en points de la limite de 5 h : trois sessions au plus, puis hors de ce Mac.
  public let enCeMoment: [LigneMoment]
  /// Ce que montre la fenêtre (3.2), calculé au même cycle ; nil tant qu'il n'a pas été posé.
  public var fenetre: VueFenetre? = nil
  /// Les notifications que ce cycle a à envoyer, déjà filtrées par la mémoire de ce qui est parti (6a).
  public var notifications: [NotificationJauge] = []
}

/// Au-delà, un chiffre est estimé : le même seuil que le point de départ (conception 2.2, 3.1).
let ageEstime = ParametresPrevision.proposes.ageMaxMesure

/// Dates et heures du menu, à l'heure de `fuseau`, en français.
struct Formats {
  let maintenant: Double
  let calendrier: Calendar

  init(maintenant: Double, fuseau: TimeZone) {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = fuseau
    c.locale = Locale(identifier: "fr_FR")
    self.maintenant = maintenant
    self.calendrier = c
  }

  func date(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }

  /// Une mesure de plus de 30 min ne dit plus maintenant : ce qui en vient est estimé.
  func estime(_ mesureLe: Double) -> Bool { maintenant - mesureLe > ageEstime }

  /// « 14 % » : le pourcentage arrondi à l'unité.
  func pct(_ x: Double) -> String { "\(Int(x.rounded())) %" }

  /// « 20 h », « 14 h 30 ».
  func heure(_ t: Double) -> String {
    let h = calendrier.component(.hour, from: date(t)), m = calendrier.component(.minute, from: date(t))
    return m == 0 ? "\(h) h" : "\(h) h \(String(format: "%02d", m))"
  }

  func jourSemaine(_ t: Double) -> String {
    let f = DateFormatter()
    f.calendar = calendrier
    f.locale = calendrier.locale
    f.timeZone = calendrier.timeZone
    f.dateFormat = "EEE"
    return f.string(from: date(t))
  }

  /// « 09/03 », et « 09/03/2027 » quand ce n'est pas l'année en cours : sans elle, une date d'une
  /// autre année se lit comme une date de celle-ci.
  func jourMois(_ t: Double) -> String {
    let c = calendrier.dateComponents([.day, .month, .year], from: date(t))
    let jm = String(format: "%02d/%02d", c.day ?? 0, c.month ?? 0)
    return c.year == calendrier.component(.year, from: date(maintenant)) ? jm : "\(jm)/\(c.year ?? 0)"
  }

  /// Le nombre de jours de calendrier entre maintenant et `t`.
  func jours(_ t: Double) -> Int {
    calendrier.dateComponents([.day], from: calendrier.startOfDay(for: date(maintenant)),
                              to: calendrier.startOfDay(for: date(t))).day ?? 0
  }

  /// « 20 h » le jour même ; « mer. 1 h » dans la semaine ; « mer. 16/12 à 1 h » au-delà.
  func quand(_ t: Double) -> String {
    let j = jours(t)
    if j == 0 { return heure(t) }
    if (1...6).contains(j) { return "\(jourSemaine(t)) \(heure(t))" }
    return "\(jourSemaine(t)) \(jourMois(t)) à \(heure(t))"
  }

  /// « à 20 h » le jour même, sinon `quand` : pour une remise à zéro.
  func aQuand(_ t: Double) -> String { jours(t) == 0 ? "à \(heure(t))" : quand(t) }

  /// L'âge d'une mesure : « à l'instant », « il y a 3 min », « il y a 2 h 5 min », « le dim. 06/12 à 12 h ».
  func age(_ t: Double) -> String {
    let s = maintenant - t
    if s < 60 { return "à l'instant" }
    let minutes = Int((s / 60).rounded(.down))
    if minutes < 60 { return "il y a \(minutes) min" }
    if minutes < 24 * 60 { return minutes % 60 == 0 ? "il y a \(minutes / 60) h" : "il y a \(minutes / 60) h \(minutes % 60) min" }
    return "le \(jourSemaine(t)) \(jourMois(t)) à \(heure(t))"
  }
}

/// Le titre d'une jauge : `semaine` → « Semaine · tous modèles », `semaine_fable` → « Semaine · Fable »,
/// `cinq_heures` → « 5 heures ». Un nom inconnu est gardé tel quel (conception 1.4).
func titreJauge(_ cle: String) -> String {
  if cle == "semaine" { return "Semaine · tous modèles" }
  if cle == "cinq_heures" { return "5 heures" }
  if cle.hasPrefix("semaine_"), cle.count > 8 {
    let nom = cle.dropFirst(8)
    return "Semaine · \(nom.prefix(1).uppercased())\(nom.dropFirst())"
  }
  return cle
}

/// Rouge au-delà de 50 % de risque ou à 90 %, orange au-delà de 30 % ; sinon gris si la mesure a
/// plus de 30 min. Une alerte l'emporte sur le gris : un chiffre estimé reste un danger.
func teinte(niveau: Double, risque: Double?, mesureLe: Double, _ f: Formats) -> Teinte {
  if niveau >= 90 { return .rouge }
  if let risque, risque > 0.5 { return .rouge }
  if let risque, risque > 0.3 { return .orange }
  return f.estime(mesureLe) ? .estimee : .normale
}

func jaugeHebdo(_ j: JaugeHebdo, _ f: Formats) -> JaugeMenu {
  guard let h = j.etat else {
    return JaugeMenu(cle: j.cle, titre: titreJauge(j.cle), valeur: "—", niveau: nil, prevision: nil, fourchette: nil,
                     detail: "pas encore mesurée", remise: nil, teinte: .estimee)
  }
  let niveau = h.depart.niveau
  let remise = h.remise.map { "reset \(f.aQuand($0))" }
  switch h.prevision {
  case .prevue(let p):
    var detail = "fourchette \(Int(p.bas.rounded()))–\(f.pct(p.haut)) · 100 % : \(f.pct(p.probabilite100 * 100)) de risque"
    if p.peuDHistorique { detail += " · peu d'historique" }
    if let x = p.franchissement { detail += " · 100 % vers \(f.quand(x))" }
    return JaugeMenu(cle: j.cle, titre: titreJauge(j.cle), valeur: "\(f.pct(niveau)) → \(f.pct(p.median))", niveau: niveau,
                     prevision: p.median, fourchette: p.bas <= p.haut ? p.bas...p.haut : nil, detail: detail, remise: remise,
                     teinte: teinte(niveau: niveau, risque: p.probabilite100, mesureLe: h.depart.mesure.t, f))
  case .impossible(let raison):
    return JaugeMenu(cle: j.cle, titre: titreJauge(j.cle), valeur: f.pct(niveau), niveau: niveau, prevision: nil, fourchette: nil,
                     detail: "pas de prévision : \(raison)", remise: remise,
                     teinte: teinte(niveau: niveau, risque: nil, mesureLe: h.depart.mesure.t, f))
  }
}

func jaugeCinqHeures(_ c: CinqHeures?, _ f: Formats) -> JaugeMenu {
  guard let c, let d = c.depart else {
    return JaugeMenu(cle: "cinq_heures", titre: titreJauge("cinq_heures"), valeur: "—", niveau: nil, prevision: nil, fourchette: nil,
                     detail: "pas encore mesurée", remise: nil, teinte: .estimee)
  }
  let detail: String
  var t = teinte(niveau: d.niveau, risque: nil, mesureLe: d.mesure.t, f)
  switch c.projection {
  case .limite(let x)?:
    detail = "100 % vers \(f.quand(x)), au rythme de la dernière demi-heure"
    // Une limite atteinte avant sa remise vaut un risque certain.
    t = .rouge
  case .tropTot(let jusqua)?: detail = "trop tôt pour projeter avant \(f.quand(jusqua))"
  case .aucune?, nil: detail = "pas de limite en vue"
  }
  return JaugeMenu(cle: "cinq_heures", titre: titreJauge("cinq_heures"), valeur: f.pct(d.niveau), niveau: d.niveau, prevision: nil, fourchette: nil,
                   detail: detail, remise: d.mesure.remise.map { "repart \(f.aQuand($0))" }, teinte: t)
}

/// D'où viennent les chiffres : « mesuré il y a 3 min », ou estimé, ou aucune mesure.
func sourceDe(_ etat: Etat, _ f: Formats) -> (source: String, estime: Bool) {
  let mesures = etat.semaines.compactMap { $0.etat?.depart.mesure.t } + [etat.cinqHeures?.depart?.mesure.t].compactMap { $0 }
  guard let derniere = mesures.max() else { return ("aucune mesure du module", true) }
  let estime = f.estime(derniere)
  return (estime ? "estimé · dernière mesure \(f.age(derniere))" : "mesuré \(f.age(derniere))", estime)
}

/// Le menu de la barre à `etat.maintenant`, dates et heures à l'heure de `fuseau`.
public func menu(de etat: Etat, fuseau: TimeZone) -> Menu {
  let f = Formats(maintenant: etat.maintenant, fuseau: fuseau)
  let hebdos = etat.semaines.sorted { ($0.cle == "semaine" ? 0 : 1, $0.cle) < ($1.cle == "semaine" ? 0 : 1, $1.cle) }
  let jauges = hebdos.map { jaugeHebdo($0, f) } + [jaugeCinqHeures(etat.cinqHeures, f)]
  let semaine = jauges.first { $0.cle == "semaine" && $0.niveau != nil }
  let (source, estime) = sourceDe(etat, f)
  return Menu(barre: semaine?.valeur ?? "— %", teinteBarre: semaine?.teinte ?? .estimee, source: source, estime: estime,
              jauges: jauges, aujourdhui: ligneAujourdhui(etat, f), resets: lignesResets(etat, f), forfait: ligneForfait(etat, f),
              enCeMoment: lignesEnCeMoment(etat, f))
}
