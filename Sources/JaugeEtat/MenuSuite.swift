import Foundation
import JaugeMoteur

/// Une ligne de « en ce moment » : une session et ce qu'elle a coûté, ou ce qui s'est passé hors de ce Mac.
public struct LigneMoment: Equatable, Sendable {
  public let libelle: String
  public let valeur: String
}

/// La jauge de « en ce moment » : 15 min pèsent sur la limite de 5 h, à peine sur la semaine.
let jaugeEnCeMoment = "cinq_heures"

/// Le titre de « en ce moment », pour l'appli comme pour l'outil.
public let titreEnCeMoment = "En ce moment (15 min, estimé, limite de 5 h)"

extension Formats {
  /// « 1,4 » sous 10, « 12 » au-delà, avec la virgule.
  func points(_ x: Double) -> String {
    let s = abs(x) < 10 ? String(format: "%.1f", x) : String(format: "%.0f", x)
    // Un nombre qui s'arrondit à zéro ne porte pas de signe : « -0,0 » se lisait comme une baisse.
    let nul = s.hasPrefix("-") && s.dropFirst().allSatisfy { $0 == "0" || $0 == "." }
    return (nul ? String(s.dropFirst()) : s).replacingOccurrences(of: ".", with: ",")
  }

  /// « 1,4 point », « 12 points ».
  func enPoints(_ x: Double) -> String { "\(points(x)) point" + (abs(x) >= 2 ? "s" : "") }

  /// « 86,40 € ».
  func euros(_ x: Double) -> String { String(format: "%.2f €", x).replacingOccurrences(of: ".", with: ",") }

  /// Une durée d'usage : « 40 min » sous l'heure, puis à 10 min près : « 3 h », « 5 h 20 ».
  func usage(_ heures: Double) -> String {
    let m = Int((heures * 60).rounded())
    if m < 60 { return "\(m) min" }
    let d = Int((Double(m) / 10).rounded()) * 10
    return d % 60 == 0 ? "\(d / 60) h" : "\(d / 60) h \(d % 60)"
  }
}

/// Le budget du jour de la semaine (conception 2.4), ou ce qui l'empêche.
func ligneAujourdhui(_ etat: Etat, _ f: Formats) -> String {
  guard let s = etat.semaine("semaine"), s.etat != nil else { return "pas de budget : la semaine n'est pas encore mesurée" }
  guard let b = s.budget?.budget else { return "pas de budget : aucune remise à zéro à venir" }
  var t = "Reste \(f.enPoints(b.resteAujourdhui))"
  if let h = b.heures {
    t += " ≈ \(f.usage(h)) à ton rythme habituel"
  } else {
    // La note dit pourquoi les heures manquent ; le calcul la donne toujours avec des heures absentes.
    t += " — " + (b.noteHeures ?? "heures inconnues")
  }
  if b.sansContrainte { t += " · aucune contrainte cette semaine" }
  return t
}

func nomSorte(_ s: SorteReset) -> String { s == .complet ? "complet" : "Fable" }

/// Le conseil d'un reset en une phrase ; nil pour un reset en réserve ou expiré, que la ligne de
/// compte dit déjà.
func texteConseil(_ c: Conseil, _ f: Formats) -> String? {
  switch c {
  case .impossible(let raison): return "pas de conseil : \(raison)"
  case .garder: return "garde-le : il ne rapporterait rien cette semaine"
  case .expireraSansServir: return "il expirera sans servir : la jauge n'atteint pas 100 % avant"
  case .utiliser(let vers, let gain, let avant):
    return "à utiliser vers \(f.quand(vers)), jusqu'à +\(f.enPoints(gain))" + (avant ? ", son dernier moment utile" : "")
  case .recharger(let vers, let remise):
    return "à utiliser vers \(f.quand(vers)), quand la limite sera atteinte : il évite d'attendre jusqu'à \(f.quand(remise))"
  case .limiteNonAtteinte: return "rien à faire, la limite n'est pas atteinte avant sa remise"
  case .tropTot(let jusqua): return "trop tôt pour conseiller avant \(f.quand(jusqua))"
  case .enReserve, .expire: return nil
  }
}

/// Ce que dit l'appli d'un reset utilisé qu'elle vient d'appliquer à la réserve (conception 2.5),
/// dates et heures à l'heure de `fuseau`.
public func texteRetrait(_ r: Retrait, maintenant: Double, fuseau: TimeZone) -> String {
  let f = Formats(maintenant: maintenant, fuseau: fuseau)
  let quand = "entre \(f.quand(r.reset.debut)) et \(f.quand(r.reset.fin))"
  switch r.reset.attribution {
  case .indeterminee(let raison):
    return "Reset utilisé \(quand), de sorte indéterminée (\(raison)) : rien n'est retiré, vérifie ta réserve"
  case .sorte(let s):
    guard let retire = r.retire else {
      return "Reset \(nomSorte(s)) utilisé \(quand) : aucun reset \(nomSorte(s)) valable dans ta réserve, rien n'est retiré"
    }
    return "Reset \(nomSorte(s)) utilisé \(quand) : retiré de ta réserve (il expirait le \(f.jourMois(retire.expiration)))"
  }
}

/// Ce que dit l'appli d'un reset déclaré qu'elle retire de la réserve parce qu'il a expiré.
public func texteExpire(_ r: ResetDeclare, maintenant: Double, fuseau: TimeZone) -> String {
  let f = Formats(maintenant: maintenant, fuseau: fuseau)
  return "Reset \(nomSorte(r.sorte)) expiré \(f.aQuand(r.expiration)), sans usage détecté : retiré de ta réserve"
}

/// La ligne du journal d'une déclaration faite dans la fenêtre.
public func texteDeclaration(sorte: SorteReset, expiration: Double, nombre: Int, maintenant: Double, fuseau: TimeZone) -> String {
  let f = Formats(maintenant: maintenant, fuseau: fuseau)
  return "Déclaré : \(nombre) reset\(nombre > 1 ? "s" : "") \(nomSorte(sorte)), expiration \(f.quand(expiration))"
}

/// La ligne du journal d'un reset retiré à la main dans la fenêtre.
public func texteRetraitManuel(_ r: ResetDeclare, maintenant: Double, fuseau: TimeZone) -> String {
  let f = Formats(maintenant: maintenant, fuseau: fuseau)
  return "Retiré à la main : reset \(nomSorte(r.sorte)) qui expirait \(f.quand(r.expiration))"
}

/// Le conseil du premier reset valable d'une liste ; nil : la jauge n'a jamais été mesurée.
func conseilDe(_ conseils: [ConseilReset]?, _ f: Formats) -> String {
  guard let conseils else { return "jauge jamais mesurée, pas de conseil" }
  return conseils.lazy.compactMap { texteConseil($0.conseil, f) }.first ?? "aucun reset valable"
}

/// Les resets gratuits déclarés (conception 2.5) : une ligne de compte, puis un conseil par jauge.
func lignesResets(_ etat: Etat, _ f: Formats) -> [String] {
  var compte: [String] = [], conseils: [String] = []
  for sorte in SorteReset.allCases {
    // La liste complète des resets d'une sorte : chaque jauge qui la conseille la porte entière.
    let hebdo = etat.semaine(sorte.jauge).flatMap { $0.etat == nil ? nil : $0.conseils }
    let cinq = sorte == .fable ? etat.cinqHeures?.conseils : nil
    guard let tous = hebdo ?? cinq, !tous.isEmpty else {
      if etat.resetsSansJauge.contains(sorte) { compte.append("\(nomSorte(sorte)) déclaré, jauge jamais mesurée") }
      continue
    }
    let valables = tous.filter { $0.conseil != .expire }
    let expires = tous.count - valables.count
    if let premier = valables.first {
      let date = f.jourMois(premier.reset.expiration)
      compte.append(valables.count == 1 ? "1 \(nomSorte(sorte)), expire le \(date)"
                                        : "\(valables.count) \(nomSorte(sorte)), le premier expire le \(date)")
    }
    if expires > 0 { compte.append("\(expires) \(nomSorte(sorte)) expiré\(expires > 1 ? "s" : ""), retiré\(expires > 1 ? "s" : "") à la prochaine mesure") }
    guard !valables.isEmpty else { continue }
    if sorte == .complet {
      conseils.append("Complet : " + conseilDe(hebdo, f))
    } else {
      conseils.append("Fable, semaine : " + conseilDe(hebdo, f))
      conseils.append("Fable, 5 h : " + conseilDe(cinq, f))
    }
  }
  return ["Reset gratuit · " + (compte.isEmpty ? "aucun déclaré" : compte.joined(separator: " ; "))] + conseils
}

/// Le verdict du forfait (conception 2.7), ou ce qui l'empêche.
func ligneForfait(_ etat: Etat, _ f: Formats) -> String {
  switch etat.forfait {
  case .sansCatalogue: return "Forfait : pas de catalogue, pas de comparaison"
  case .sansRemise: return "Forfait : remise de la semaine inconnue, pas de comparaison"
  case .compare(.impossible(let raison)): return "Forfait : pas de comparaison, \(raison)"
  case .compare(.bilan(let b)):
    let verdict = switch b.verdict {
    case .garder: "le garder"
    case .descendre(let vers, let e): "descendre vers \(vers), −\(f.euros(e)) par mois"
    case .monter(let vers, let s): "monter vers \(vers), +\(f.euros(s)) par mois"
    case .pasAssezDeRecul(let n, let r): "pas assez de recul, \(n) semaine(s) exploitable(s) sur \(r)"
    case .aucun: "aucun forfait du catalogue ne passe sans blocage"
    }
    return "Forfait \(b.actuel.nom) : \(verdict)"
  }
}

/// « En ce moment » (conception 2.6) : les trois sessions qui ont le plus coûté ces 15 min, en points
/// de la limite de 5 h, puis ce que la jauge a pris hors de ce Mac.
func lignesEnCeMoment(_ etat: Etat, _ f: Formats) -> [LigneMoment] {
  // La première fenêtre de qui consomme est celle de 15 min.
  guard let q = etat.quiConsomme.first else { return [] }
  let sessions = q.axes.first { $0.axe == .session }?.parts ?? []
  var lignes = sessions.prefix(3).map { pe -> LigneMoment in
    if case .points(let x)? = pe.points.first(where: { $0.cle == jaugeEnCeMoment })?.estimation {
      return LigneMoment(libelle: pe.part.libelle, valeur: "\(f.points(x)) pt")
    }
    // Sans étalonnage, les points sont inconnus : la part du coût local, nommée comme telle.
    return LigneMoment(libelle: pe.part.libelle, valeur: "\(Int((pe.part.part * 100).rounded())) % du local")
  }
  if sessions.isEmpty { lignes.append(LigneMoment(libelle: "Aucune réponse de ce Mac", valeur: "")) }
  if let h = q.horsDeCeMac.first(where: { $0.cle == jaugeEnCeMoment }) {
    let valeur = switch h.ecart {
    case .horsDeCeMac(let x, _): "+\(f.points(x)) pt"
    case .dansLaResolution: "dans la résolution de la jauge"
    case .surestime(let x, _): "le local est surestimé de \(f.points(x)) pt"
    case .inconnu(let raison): "inconnu : \(raison)"
    }
    lignes.append(LigneMoment(libelle: "Hors de ce Mac", valeur: valeur))
  }
  return lignes
}
