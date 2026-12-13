import Foundation
import JaugeMoteur

/// Un reset déclaré, tel que l'onglet Resets le montre (conception 3.2, 5b).
public struct LigneReserve: Equatable, Sendable {
  /// Le reset lui-même : c'est lui que « Retirer » retire.
  public let reset: ResetDeclare
  /// « Complet », « Fable ».
  public let titre: String
  /// « expire jeu. 10/12 à 23 h ».
  public let expiration: String
  /// « en réserve », « expiré, retiré à la prochaine mesure » ; nil pour celui qui est conseillé.
  public let etat: String?
  /// Son conseil en entier, une ligne par jauge : « Semaine : … », « 5 heures : … ».
  public let conseils: [String]
  /// Un conseil qui demande d'agir ou prévient d'une perte : à utiliser, il expirera sans servir.
  public let aSurveiller: Bool
}

/// Un reset utilisé, tel que l'historique le montre.
public struct LigneHistorique: Equatable, Sendable {
  /// « mer. 25/11, entre 16 h et 16 h 05 ».
  public let quand: String
  /// « Complet », « Fable », « Indéterminée ».
  public let sorte: String
  /// « Semaine 71 → 0, 5 heures 100 → 0 ».
  public let baisses: String
  /// Pour une sorte indéterminée : pourquoi, et que rien n'a été retiré de la réserve.
  public let note: String?
}

/// L'onglet Resets.
public struct VueResets: Equatable, Sendable {
  public let reserve: [LigneReserve]
  /// « Aucun reset déclaré. » ; nil quand la réserve n'est pas vide.
  public let noteReserve: String?
  public let historique: [LigneHistorique]
  /// Le titre de l'historique : « Resets utilisés ces 4 dernières semaines ».
  public let titreHistorique: String
  /// « Aucun reset utilisé ces 4 dernières semaines. » ; nil quand l'historique n'est pas vide.
  public let noteHistorique: String?
}

/// L'historique ne remonte pas plus loin (choix de conception, 09/12/2026 : les dernières semaines).
public let semainesHistoriqueResets = 4

/// « Semaine », « Semaine Fable », « 5 heures » : le nom d'une jauge dans une ligne de baisses.
func nomCourt(_ cle: String) -> String {
  switch cle {
  case "semaine": "Semaine"
  case "cinq_heures": "5 heures"
  default: titreJauge(cle).replacingOccurrences(of: " · ", with: " ")
  }
}

/// « 6 j 22 h », « 3 h », « 45 min ».
func duree(_ s: Double) -> String {
  let minutes = Int((s / 60).rounded())
  if minutes < 60 { return "\(minutes) min" }
  let heures = minutes / 60, jours = heures / 24
  if jours == 0 { return "\(heures) h" }
  return heures % 24 == 0 ? "\(jours) j" : "\(jours) j \(heures % 24) h"
}

/// Le conseil d'un reset en entier : celui du panneau, et pour « garde-le », ce qui en dépend (2.5).
func texteConseilDetaille(_ c: Conseil, _ f: Formats) -> String? {
  guard case .garder(let d) = c else { return texteConseil(c, f) }
  var t = "garde-le : il ne rapporterait rien cette semaine, et restera valable \(duree(d.duree)) après la remise"
  if d.semaines == 0 {
    t += " ; aucune semaine passée ne dit s'il servira ensuite"
  } else if d.semaines == 1 {
    t += " ; à ce stade de son début, la seule semaine passée \(d.atteintes == 1 ? "en était" : "n'en était pas") au niveau visé"
    if let x = d.auPlus { t += " (\(f.pct(x)))" }
  } else {
    let combien = switch d.atteintes {
    case 0: "aucune des \(d.semaines) semaines passées n'en était"
    case 1: "1 des \(d.semaines) semaines passées en était"
    default: "\(d.atteintes) des \(d.semaines) semaines passées en étaient"
    }
    t += " ; à ce stade de leur début, \(combien) au niveau visé"
    if let x = d.auPlus { t += ", au plus \(f.pct(x))" }
  }
  return t
}

func aSurveiller(_ c: Conseil) -> Bool {
  switch c {
  case .utiliser, .recharger, .expireraSansServir: true
  default: false
  }
}

/// L'onglet Resets à `etat.maintenant` : la réserve des réglages, chaque reset avec l'état et le
/// conseil que l'état lui donne, puis les resets utilisés des dernières semaines.
public func vueResets(de etat: Etat, reserve: [ResetDeclare], fuseau: TimeZone) -> VueResets {
  let f = Formats(maintenant: etat.maintenant, fuseau: fuseau)
  var lignes: [LigneReserve] = []
  for sorte in SorteReset.allCases {
    let miens = reserve.filter { $0.sorte == sorte }.sorted { $0.expiration < $1.expiration }
    // Les conseils de chaque jauge portent toute la réserve de la sorte, dans cet ordre (2.5).
    let hebdo = etat.semaine(sorte.jauge).flatMap { $0.etat == nil ? nil : $0.conseils }
    let cinq = sorte == .fable ? etat.cinqHeures?.conseils : nil
    let jauges: [(nom: String, conseils: [ConseilReset]?)] =
      sorte == .complet ? [("Semaine", hebdo)] : [("Semaine Fable", hebdo), ("5 heures", cinq)]
    for (i, r) in miens.enumerated() {
      let premier = jauges.compactMap { $0.conseils.flatMap { $0.indices.contains(i) ? $0[i].conseil : nil } }.first
      var etatLigne: String?, textes: [String] = [], surveiller = false
      switch premier {
      case .expire?: etatLigne = "expiré, retiré à la prochaine mesure"
      case .enReserve?: etatLigne = "en réserve"
      case nil: textes = ["pas de conseil : jauge jamais mesurée"]
      default:
        for j in jauges {
          guard let c = j.conseils, c.indices.contains(i) else {
            textes.append("\(j.nom) : pas de conseil, jauge jamais mesurée")
            continue
          }
          if let t = texteConseilDetaille(c[i].conseil, f) { textes.append("\(j.nom) : \(t)") }
          surveiller = surveiller || aSurveiller(c[i].conseil)
        }
      }
      lignes.append(LigneReserve(reset: r, titre: sorte == .complet ? "Complet" : "Fable",
                                 expiration: "expire \(f.quand(r.expiration))", etat: etatLigne, conseils: textes,
                                 aSurveiller: surveiller))
    }
  }
  let depuis = etat.maintenant - Double(semainesHistoriqueResets) * dureeSemaine
  let historique = etat.resetsUtilises.filter { $0.fin >= depuis }.sorted { $0.fin > $1.fin }.map { u in
    let quand = f.jours(u.debut) == f.jours(u.fin)
      ? "\(f.jourSemaine(u.debut)) \(f.jourMois(u.debut)), entre \(f.heure(u.debut)) et \(f.heure(u.fin))"
      : "entre \(f.quand(u.debut)) et \(f.quand(u.fin))"
    let baisses = u.baisses.map { "\(nomCourt($0.cle)) \(Int($0.avant.pct.rounded())) → \(Int($0.apres.pct.rounded()))" }
      .joined(separator: ", ")
    switch u.attribution {
    case .sorte(let s):
      return LigneHistorique(quand: quand, sorte: s == .complet ? "Complet" : "Fable", baisses: baisses, note: nil)
    case .indeterminee(let raison):
      return LigneHistorique(quand: quand, sorte: "Indéterminée", baisses: baisses,
                             note: "\(raison) : rien n'a été retiré de la réserve")
    }
  }
  let periode = "ces \(semainesHistoriqueResets) dernières semaines"
  return VueResets(reserve: lignes, noteReserve: reserve.isEmpty ? "Aucun reset déclaré." : nil, historique: historique,
                   titreHistorique: "Resets utilisés \(periode)",
                   noteHistorique: historique.isEmpty ? "Aucun reset utilisé \(periode)." : nil)
}
