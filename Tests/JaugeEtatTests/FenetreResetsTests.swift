import Foundation
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.2, onglet Resets (5b). La panne d'origine : la réserve ne se voyait que résumée
/// dans le panneau — un compte et un conseil court —, sans rien pour la tenir.
@Suite("Fenêtre, onglet Resets") struct FenetreResetsTests {
  /// Lundi 07/12/2026, 13 h à Paris.
  let maintenant = instant("2026-12-07T12:00:00Z")
  let remise = instant("2026-12-09T00:00:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!
  /// Jeudi 10/12, 23 h ; mardi 09/03/2027, 8 h 59.
  let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z"))
  let fable = ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T07:59:00Z"))

  func hebdo(_ cle: String, conseils: [ConseilReset]) -> JaugeHebdo {
    let depart = Depart(niveau: 14, mesure: PointJauge(t: maintenant - 180, pct: 14, remise: remise), estime: false, note: nil)
    return JaugeHebdo(cle: cle, perimetre: [], mesures: 1,
                      etat: EtatHebdo(depart: depart, remise: remise, consomme: 14, passees: [], prevision: .impossible(raison: "essai")),
                      passees: [], rejeux: [], conseils: conseils, budget: nil)
  }

  func cinq(conseils: [ConseilReset]) -> CinqHeures {
    CinqHeures(depart: Depart(niveau: 13, mesure: PointJauge(t: maintenant - 180, pct: 13, remise: instant("2026-12-07T19:00:00Z")),
                              estime: false, note: nil),
               projection: .aucune, conseils: conseils)
  }

  func etat(_ semaines: [JaugeHebdo], cinqHeures: CinqHeures? = nil, utilises: [ResetUtilise] = []) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: semaines,
         resetsSansJauge: [], cinqHeures: cinqHeures, detections: [], resetsUtilises: utilises, retraits: [], catalogue: nil,
         forfait: .sansCatalogue, quiConsomme: [])
  }

  func baisse(_ cle: String, _ avant: Double, _ apres: Double, _ t: Double) -> BaisseHorsRemise {
    BaisseHorsRemise(cle: cle, avant: PointJauge(t: t - 300, pct: avant, remise: nil), apres: PointJauge(t: t, pct: apres, remise: nil),
                     hypothese: .confirmee)
  }

  @Test("FR1 — un cycle donne la réserve des réglages, chaque reset avec son conseil (la panne d'origine)")
  func fr1() throws {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(ligneMesure("2026-12-08T08:30:00Z", jauges: [("Weekly · all models", 28, "2026-12-09T00:00:00Z")]) + "\n",
               dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: catalogue)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let c = Cycle(e)
    let t = Date(timeIntervalSince1970: instant("2026-12-08T09:00:00Z"))
    _ = c.executer(maintenant: t, calendrier: utc, fuseau: paris)
    #expect(c.modifier(.declarer(.complet, expiration: complet.expiration, nombre: 1), maintenant: t, fuseau: paris) == nil)
    guard case .menu(let m, _, _) = c.executer(maintenant: t, calendrier: utc, fuseau: paris) else {
      Issue.record("cycle refusé")
      return
    }
    let v = try #require(m.fenetre?.resets)
    #expect(v.reserve.map(\.reset) == [complet])
    #expect(v.reserve[0].titre == "Complet" && v.reserve[0].expiration == "expire jeu. 23 h" && v.reserve[0].etat == nil)
    #expect(v.reserve[0].conseils.count == 1 && v.reserve[0].conseils[0].hasPrefix("Semaine : pas de conseil"))
    #expect(v.noteReserve == nil)
  }

  @Test("FR2 — deux Fable : le premier porte ses deux conseils en entier, le second est en réserve")
  func fr2() {
    let garder = Conseil.garder(DebutDeSemaine(duree: 166 * 3600, semaines: 6, atteintes: 0, auPlus: 41))
    let v = vueResets(de: etat([hebdo("semaine_fable", conseils: [ConseilReset(reset: fable, conseil: garder),
                                                                    ConseilReset(reset: fable, conseil: .enReserve)])],
                               cinqHeures: cinq(conseils: [ConseilReset(reset: fable, conseil: .limiteNonAtteinte(remise: maintenant + 3600)),
                                                           ConseilReset(reset: fable, conseil: .enReserve)])),
                      reserve: [fable, fable], fuseau: paris)
    #expect(v.reserve.count == 2)
    #expect(v.reserve[0].conseils == [
      "Semaine Fable : garde-le : il ne rapporterait rien cette semaine, et restera valable 6 j 22 h après la remise ; à ce stade de leur début, aucune des 6 semaines passées n'en était au niveau visé, au plus 41 %",
      "5 heures : rien à faire, la limite n'est pas atteinte avant sa remise"])
    #expect(v.reserve[0].aSurveiller == false)
    #expect(v.reserve[1].etat == "en réserve" && v.reserve[1].conseils.isEmpty)
    #expect(v.reserve[0].expiration == "expire mar. 09/03/2027 à 8 h 59")
  }

  @Test("FR3 — un expiré dit qu'il part à la prochaine mesure ; un conseil d'agir se signale")
  func fr3() {
    let vieux = ResetDeclare(sorte: .complet, expiration: maintenant - 3600)
    let v = vueResets(de: etat([hebdo("semaine", conseils: [ConseilReset(reset: vieux, conseil: .expire),
                                                            ConseilReset(reset: complet, conseil: .expireraSansServir)])]),
                      reserve: [complet, vieux], fuseau: paris)
    #expect(v.reserve.map(\.reset) == [vieux, complet])
    #expect(v.reserve[0].etat == "expiré, retiré à la prochaine mesure")
    #expect(v.reserve[1].aSurveiller && v.reserve[1].conseils == ["Semaine : il expirera sans servir : la jauge n'atteint pas 100 % avant"])
  }

  @Test("FR4 — une jauge jamais mesurée : le reset reste là, retirable, et l'absence de conseil est dite")
  func fr4() {
    let seul = vueResets(de: etat([]), reserve: [complet], fuseau: paris)
    #expect(seul.reserve.map(\.reset) == [complet] && seul.reserve[0].conseils == ["pas de conseil : jauge jamais mesurée"])
    let fableSansSemaine = vueResets(de: etat([], cinqHeures: cinq(conseils: [ConseilReset(reset: fable, conseil: .limiteNonAtteinte(remise: maintenant + 3600))])),
                                     reserve: [fable], fuseau: paris)
    #expect(fableSansSemaine.reserve[0].conseils == ["Semaine Fable : pas de conseil, jauge jamais mesurée",
                                                     "5 heures : rien à faire, la limite n'est pas atteinte avant sa remise"])
  }

  @Test("FR5 — l'historique : les 4 dernières semaines seulement, le plus récent d'abord, une sorte indéterminée expliquée")
  func fr5() {
    let hier = instant("2026-12-06T15:05:00Z"), recent = instant("2026-11-17T15:05:00Z"), vieux = instant("2026-11-02T15:05:00Z")
    let utilises = [
      ResetUtilise(debut: recent - 300, fin: recent, baisses: [baisse("semaine_fable", 88, 0, recent), baisse("cinq_heures", 100, 0, recent)],
                   attribution: .sorte(.fable)),
      ResetUtilise(debut: vieux - 300, fin: vieux, baisses: [baisse("semaine", 60, 0, vieux)], attribution: .sorte(.complet)),
      ResetUtilise(debut: hier - 300, fin: hier, baisses: [baisse("semaine", 71, 0, hier)],
                   attribution: .indeterminee(raison: "Fable n'était pas à zéro avant")),
    ]
    let v = vueResets(de: etat([], utilises: utilises), reserve: [], fuseau: paris)
    #expect(v.titreHistorique == "Resets utilisés ces 4 dernières semaines")
    #expect(v.historique == [
      LigneHistorique(quand: "dim. 06/12, entre 16 h et 16 h 05", sorte: "Indéterminée", baisses: "Semaine 71 → 0",
                      note: "Fable n'était pas à zéro avant : rien n'a été retiré de la réserve"),
      LigneHistorique(quand: "mar. 17/11, entre 16 h et 16 h 05", sorte: "Fable", baisses: "Semaine Fable 88 → 0, 5 heures 100 → 0", note: nil),
    ])
    #expect(v.noteHistorique == nil)
  }

  @Test("FR6 — rien de déclaré, rien d'utilisé : c'est dit")
  func fr6() {
    let v = vueResets(de: etat([]), reserve: [], fuseau: paris)
    #expect(v.reserve.isEmpty && v.noteReserve == "Aucun reset déclaré.")
    #expect(v.historique.isEmpty && v.noteHistorique == "Aucun reset utilisé ces 4 dernières semaines.")
  }

  @Test("FR7 — une seule semaine passée : la phrase est au singulier (écart vu le 09/12/2026, « 0 des 1 semaines »)")
  func fr7() {
    func conseil(_ d: DebutDeSemaine) -> [String] {
      vueResets(de: etat([hebdo("semaine", conseils: [ConseilReset(reset: complet, conseil: .garder(d))])]), reserve: [complet],
                fuseau: paris).reserve[0].conseils
    }
    let debut = "Semaine : garde-le : il ne rapporterait rien cette semaine, et restera valable 7 j après la remise ; à ce stade de son début, "
    #expect(conseil(DebutDeSemaine(duree: 7 * 86_400, semaines: 1, atteintes: 0, auPlus: 10))
              == [debut + "la seule semaine passée n'en était pas au niveau visé (10 %)"])
    #expect(conseil(DebutDeSemaine(duree: 7 * 86_400, semaines: 1, atteintes: 1, auPlus: 96))
              == [debut + "la seule semaine passée en était au niveau visé (96 %)"])
    #expect(conseil(DebutDeSemaine(duree: 7 * 86_400, semaines: 2, atteintes: 1, auPlus: 96))
              == ["Semaine : garde-le : il ne rapporterait rien cette semaine, et restera valable 7 j après la remise ; à ce stade de leur début, 1 des 2 semaines passées en était au niveau visé, au plus 96 %"])
  }

  @Test("FR8 — une date d'une autre année porte son année ; une date de l'année en cours, non (écart vu le 09/12/2026, « ven. 31/12 » pour 2027)")
  func fr8() {
    let lointain = ResetDeclare(sorte: .fable, expiration: instant("2027-12-31T16:57:00Z"))
    let cetteAnnee = ResetDeclare(sorte: .complet, expiration: instant("2026-12-20T11:00:00Z"))
    let v = vueResets(de: etat([]), reserve: [cetteAnnee, lointain, fable], fuseau: paris)
    #expect(v.reserve.map(\.expiration) == ["expire dim. 20/12 à 12 h", "expire mar. 09/03/2027 à 8 h 59", "expire ven. 31/12/2027 à 17 h 57"])
  }
}
