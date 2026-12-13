import Foundation
import JaugeMoteur

/// La couleur du verdict (conception 3.2, 5d) : vert pour garder, orange pour monter ou quand
/// aucun ne passe, neutre pour descendre, pas assez de recul, et ce qui empêche de comparer.
public enum TonVerdict: Equatable, Sendable {
  case favorable, alerte, neutre
}

/// Un forfait du catalogue, rapporté à la période du verdict.
public struct CarteForfait: Equatable, Sendable {
  public let nom: String
  /// « 21,60 € par mois ».
  public let prix: String
  public let actuel: Bool
  /// « aucun blocage », « bloqué : 3 semaines, 18 fenêtres de 5 h », « non comparé : … ».
  public let etat: String
  public let bloque: Bool
  /// Son niveau maximal, l'écart de prix avec l'actuel, sa réserve sur Fable.
  public let details: [String]
  /// Le détail des blocages, une ligne chacun, replié sous la carte.
  public let blocages: [String]
}

/// Une case du tableau par mois : niveau maximal, semaines et fenêtres bloquées.
public struct CaseMois: Equatable, Sendable {
  public let texte: String
  public let bloque: Bool
}

/// Une ligne du tableau par mois.
public struct LigneMoisForfait: Equatable, Sendable {
  /// « octobre 2026 ».
  public let mois: String
  /// « 4 · 3 reconstituées · 1 inconnue ».
  public let semaines: String
  /// « 31 · 1 inconnue ».
  public let fenetres: String
  /// Par nom de forfait comparé.
  public let cases: [String: CaseMois]
}

/// Un forfait tel que le catalogue le dit.
public struct LigneCatalogue: Equatable, Sendable {
  public let nom: String
  public let prix: String
  public let cinqHeures: String
  public let semaine: String
  public let fable: String
}

/// Ce que dit une capacité, pour la saisie.
public enum SorteCapacite: String, CaseIterable, Equatable, Sendable {
  case fois, sansLimite, inconnue
}

/// Ce qu'un forfait fait de Fable, pour la saisie.
public enum SorteFable: String, CaseIterable, Equatable, Sendable {
  case inclus, credits, absent, inconnu
}

/// Un forfait du catalogue en cours de modification : des textes, lus par `forfaitsSaisis`. Le nom
/// ne se modifie pas : c'est par lui que la mesure du module désigne le forfait actuel.
public struct SaisieForfait: Equatable, Sendable {
  public let nom: String
  /// En euros, la virgule ou le point.
  public var prix: String
  public var cinqHeures: SorteCapacite
  /// Tant de fois la limite de Pro, quand `cinqHeures` vaut `.fois`.
  public var cinqHeuresFois: String
  public var semaine: SorteCapacite
  public var semaineFois: String
  public var fable: SorteFable
  /// En % de la limite hebdomadaire, quand `fable` vaut `.inclus`.
  public var fablePart: String
}

/// L'onglet Forfait.
public struct VueForfait: Equatable, Sendable {
  public let verdict: String
  public let ton: TonVerdict
  /// La période et ce qu'elle contient, puis « le reconstitué sous-estime ».
  public let preuves: [String]
  public let cartes: [CarteForfait]
  /// Les forfaits comparés : les colonnes du tableau par mois.
  public let colonnes: [String]
  public let mois: [LigneMoisForfait]
  /// Le tableau couvre tout l'historique, le verdict sa seule période : « Sur tout l'historique ; le
  /// verdict ne lit que les 3 derniers mois. ». Vide sans tableau.
  public let porteeMois: String
  public let catalogue: [LigneCatalogue]
  /// « relevé le 07/12/2026 » ; nil sans catalogue.
  public let releve: String?
  public let source: String?
  /// Le catalogue diffère de celui relevé et livré avec l'appli.
  public let modifie: Bool
  /// Le catalogue en saisie : ce que l'éditeur part de modifier.
  public let saisies: [SaisieForfait]
}

/// « 21,6 », « 5 », « 1,5 » : un nombre sans zéros inutiles, avec la virgule.
func nombreCourt(_ x: Double) -> String {
  (x == x.rounded() ? String(format: "%.0f", x) : String(format: "%g", x)).replacingOccurrences(of: ".", with: ",")
}

/// « 3 semaines », « 1 fenêtre de 5 h ».
func compte(_ n: Int, _ singulier: String, _ pluriel: String) -> String { "\(n) \(n > 1 ? pluriel : singulier)" }

extension Formats {
  /// « mar. 21/10 ».
  func jour(_ t: Double) -> String { "\(jourSemaine(t)) \(jourMois(t))" }

  /// « octobre 2026 ».
  func mois(_ t: Double) -> String {
    let f = DateFormatter()
    f.calendar = calendrier
    f.locale = calendrier.locale
    f.timeZone = calendrier.timeZone
    f.dateFormat = "LLLL yyyy"
    return f.string(from: date(t))
  }
}

/// La ligne d'un blocage : la semaine ou la fenêtre, le niveau rapporté, et s'il est reconstitué.
func ligneBlocage(_ b: Blocage, _ f: Formats) -> String {
  let quoi = switch b.jauge {
  case "cinq_heures": "fenêtre de 5 h du \(f.jour(b.debut)) à \(f.heure(b.debut))"
  case "semaine_fable": "Fable, semaine du \(f.jour(b.debut))"
  default: "semaine du \(f.jour(b.debut))"
  }
  return "\(quoi) : \(f.pct(b.niveau))" + (b.reconstitue ? ", reconstituée" : ", mesurée")
}

func carteForfait(_ c: Comparaison, actuel: Forfait, _ f: Formats) -> CarteForfait {
  let prix = "\(f.euros(c.forfait.prixMensuel)) par mois", estActuel = c.forfait == actuel
  if let raison = c.nonCompare {
    return CarteForfait(nom: c.forfait.nom, prix: prix, actuel: estActuel, etat: "non comparé : \(raison)", bloque: false,
                        details: [], blocages: [])
  }
  let semaines = Set(c.blocages.filter { $0.jauge != "cinq_heures" }.map(\.debut)).count
  let fenetres = c.blocages.filter { $0.jauge == "cinq_heures" }.count
  let parties = (semaines > 0 ? [compte(semaines, "semaine", "semaines")] : [])
    + (fenetres > 0 ? [compte(fenetres, "fenêtre de 5 h", "fenêtres de 5 h")] : [])
  var details: [String] = []
  if let n = c.niveauMax {
    details.append("au plus \(f.pct(n)) de sa limite hebdomadaire")
  } else if c.forfait.semaine == .sansLimite {
    details.append("sans limite hebdomadaire")
  } else {
    details.append("niveau inconnu : aucune semaine connue sur la période")
  }
  let ecart = c.forfait.prixMensuel - actuel.prixMensuel
  if !estActuel && ecart != 0 { details.append("\(ecart > 0 ? "+" : "−")\(f.euros(abs(ecart))) par mois") }
  if let r = c.reserve { details.append(r) }
  return CarteForfait(nom: c.forfait.nom, prix: prix, actuel: estActuel,
                      etat: parties.isEmpty ? "aucun blocage" : "bloqué : " + parties.joined(separator: ", "),
                      bloque: !parties.isEmpty, details: details, blocages: c.blocages.map { ligneBlocage($0, f) })
}

func ligneMois(_ m: MoisForfait, _ f: Formats) -> LigneMoisForfait {
  let semaines = ["\(m.semaines)"] + (m.reconstituees > 0 ? [compte(m.reconstituees, "reconstituée", "reconstituées")] : [])
    + (m.inconnues > 0 ? [compte(m.inconnues, "inconnue", "inconnues")] : [])
  let fenetres = ["\(m.fenetres)"] + (m.fenetresInconnues > 0 ? [compte(m.fenetresInconnues, "inconnue", "inconnues")] : [])
  var cases: [String: CaseMois] = [:]
  for l in m.lignes {
    let parties = [l.niveauMax.map { f.pct($0) } ?? "—"] + (l.semainesBloquees > 0 ? ["\(l.semainesBloquees) sem."] : [])
      + (l.fenetresBloquees > 0 ? ["\(l.fenetresBloquees) fen."] : [])
    cases[l.nom] = CaseMois(texte: parties.joined(separator: " · "), bloque: l.semainesBloquees + l.fenetresBloquees > 0)
  }
  return LigneMoisForfait(mois: f.mois(m.debut), semaines: semaines.joined(separator: " · "),
                          fenetres: fenetres.joined(separator: " · "), cases: cases)
}

func texteCapacite(_ c: Capacite) -> String {
  switch c {
  case .fois(let x): "×\(nombreCourt(x))"
  case .sansLimite: "sans limite"
  case .inconnue: "non chiffrée"
  }
}

func texteFable(_ x: FableForfait) -> String {
  switch x {
  case .inclus(let p): "inclus, \(nombreCourt(p * 100)) % de l'hebdomadaire"
  case .enCredits: "payé en crédits d'utilisation"
  case .absent: "absent"
  case .inconnu: "inconnu"
  }
}

/// Le forfait tel que l'éditeur le montre.
public func saisie(de f: Forfait) -> SaisieForfait {
  func cap(_ c: Capacite) -> (SorteCapacite, String) {
    switch c {
    case .fois(let x): (.fois, nombreCourt(x))
    case .sansLimite: (.sansLimite, "")
    case .inconnue: (.inconnue, "")
    }
  }
  let (s5, f5) = cap(f.cinqHeures), (sS, fS) = cap(f.semaine)
  let (sF, part): (SorteFable, String) = switch f.fable {
  case .inclus(let p): (.inclus, nombreCourt(p * 100))
  case .enCredits: (.credits, "")
  case .absent: (.absent, "")
  case .inconnu: (.inconnu, "")
  }
  return SaisieForfait(nom: f.nom, prix: nombreCourt(f.prixMensuel), cinqHeures: s5, cinqHeuresFois: f5, semaine: sS,
                       semaineFois: fS, fable: sF, fablePart: part)
}

/// Les forfaits saisis. Un nombre illisible est refusé et nommé ; les bornes (prix négatif,
/// capacité nulle, part hors de ]0, 100 %]) sont celles du catalogue, vérifiées à l'enregistrement.
public func forfaitsSaisis(_ saisies: [SaisieForfait]) throws -> [Forfait] {
  try saisies.map { s in
    func nombre(_ texte: String, _ champ: String) throws -> Double {
      let t = texte.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
      guard let x = Double(t), x.isFinite else {
        throw ErreurReglages(description: "\(s.nom) : \(champ) illisible (« \(texte) ») : rien n'est enregistré")
      }
      return x
    }
    func cap(_ sorte: SorteCapacite, _ texte: String, _ champ: String) throws -> Capacite {
      switch sorte {
      case .fois: .fois(try nombre(texte, champ))
      case .sansLimite: .sansLimite
      case .inconnue: .inconnue
      }
    }
    let fable: FableForfait = switch s.fable {
    case .inclus: .inclus(part: try nombre(s.fablePart, "part de Fable") / 100)
    case .credits: .enCredits
    case .absent: .absent
    case .inconnu: .inconnu
    }
    return Forfait(nom: s.nom, prixMensuel: try nombre(s.prix, "prix"), cinqHeures: try cap(s.cinqHeures, s.cinqHeuresFois, "limite de 5 h"),
                   semaine: try cap(s.semaine, s.semaineFois, "limite hebdomadaire"), fable: fable)
  }
}

/// « 2026-12-07 » devient « 07/12/2026 » ; une date illisible est montrée telle quelle.
func dateReleve(_ texte: String) -> String {
  let p = texte.split(separator: "-")
  return p.count == 3 ? "\(p[2])/\(p[1])/\(p[0])" : texte
}

/// L'onglet Forfait (conception 3.2, 5d) : le bilan que 2.7 calcule déjà, en entier. `releve` est
/// le catalogue livré avec l'appli : celui des réglages qui en diffère est dit « modifié ». `mois`
/// est la période du verdict, réglée dans `reglages.json`.
public func vueForfait(de etat: Etat, releve: Catalogue?, mois: Int, fuseau: TimeZone) -> VueForfait {
  let f = Formats(maintenant: etat.maintenant, fuseau: fuseau)
  let lignes = etat.catalogue?.forfaits.map {
    LigneCatalogue(nom: $0.nom, prix: f.euros($0.prixMensuel), cinqHeures: texteCapacite($0.cinqHeures),
                   semaine: texteCapacite($0.semaine), fable: texteFable($0.fable))
  } ?? []
  func vue(_ verdict: String, _ ton: TonVerdict, preuves: [String] = [], cartes: [CarteForfait] = [], colonnes: [String] = [],
           mois lignesMois: [LigneMoisForfait] = [], portee: String = "") -> VueForfait {
    VueForfait(verdict: verdict, ton: ton, preuves: preuves, cartes: cartes, colonnes: colonnes, mois: lignesMois, porteeMois: portee,
               catalogue: lignes, releve: etat.catalogue.map { "relevé le \(dateReleve($0.releveLe))" }, source: etat.catalogue?.source,
               modifie: etat.catalogue != nil && releve != nil && etat.catalogue != releve,
               saisies: etat.catalogue?.forfaits.map(saisie(de:)) ?? [])
  }
  switch etat.forfait {
  case .sansCatalogue: return vue("Pas de catalogue : aucune comparaison", .neutre)
  case .sansRemise: return vue("La remise à zéro de la semaine est inconnue : aucune comparaison", .neutre)
  case .compare(.impossible(let raison)): return vue("Pas de comparaison : \(raison)", .neutre)
  case .compare(.bilan(let b)):
    let (texte, ton): (String, TonVerdict) = switch b.verdict {
    case .garder: ("Garder \(b.actuel.nom), \(f.euros(b.actuel.prixMensuel)) par mois", .favorable)
    case .descendre(let vers, let e): ("Descendre vers \(vers) : −\(f.euros(e)) par mois", .neutre)
    case .monter(let vers, let s): ("Monter vers \(vers) : +\(f.euros(s)) par mois", .alerte)
    case .aucun: ("Aucun forfait du catalogue ne passe sans blocage", .alerte)
    case .pasAssezDeRecul(let n, let r): ("Pas assez de recul : \(compte(n, "semaine exploitable", "semaines exploitables")) sur \(r) requises", .neutre)
    }
    let duree = mois == 1 ? "le dernier mois" : "les \(mois) derniers mois"
    let periode = "Sur \(duree), depuis le \(f.jourMois(b.debutPeriode)) : "
      + "\(compte(b.exploitables, "semaine exploitable", "semaines exploitables")) sur \(b.semaines), "
      + "dont \(compte(b.reconstituees, "reconstituée", "reconstituées")) ; "
      + "\(compte(b.fenetres, "fenêtre de 5 h", "fenêtres de 5 h")), dont \(compte(b.fenetresReconstituees, "reconstituée", "reconstituées")) "
      + "et \(compte(b.fenetresInconnues, "inconnue", "inconnues"))."
    let colonnes = b.comparaisons.filter { $0.nonCompare == nil }.map(\.forfait.nom)
    return vue(texte, ton, preuves: [periode, "Le reconstitué sous-estime : ce qui se fait hors de ce Mac n'y est pas."],
               cartes: b.comparaisons.map { carteForfait($0, actuel: b.actuel, f) }, colonnes: colonnes,
               mois: b.mois.map { ligneMois($0, f) }, portee: "Sur tout l'historique ; le verdict ne lit que \(duree).")
  }
}
