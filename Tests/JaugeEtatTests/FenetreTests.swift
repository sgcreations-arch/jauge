import Foundation
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.2, onglet Semaine (5a). La panne d'origine : la fenêtre n'existait pas, et rien de
/// ce qu'elle montre n'était calculé — ni les mesures de la semaine, ni la consommation par jour.
@Suite("Fenêtre, onglet Semaine") struct FenetreTests {
  /// Lundi 07/12/2026, 13 h à Paris ; remise mercredi 09/12, 1 h.
  let maintenant = instant("2026-12-07T12:00:00Z")
  let remise = instant("2026-12-09T00:00:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!
  let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)

  func prevue(_ median: Double, bas: Double = 22, haut: Double = 45, risque: Double = 0.04, estimees: Int = 2) -> ResultatPrevision {
    .prevue(Prevision(bas: bas, median: median, haut: haut, probabilite100: risque, franchissement: nil,
                      semaines: 6, semainesFinEstimee: estimees, peuDHistorique: false))
  }

  func hebdo(_ cle: String, niveau: Double, prevision: ResultatPrevision, remise: Double? = nil, jours: [JourSemaine] = []) -> JaugeHebdo {
    let r = remise ?? self.remise
    let depart = Depart(niveau: niveau, mesure: PointJauge(t: maintenant - 60, pct: niveau, remise: r), estime: false, note: nil)
    var h = JaugeHebdo(cle: cle, perimetre: [], mesures: 1,
                       etat: EtatHebdo(depart: depart, remise: r, consomme: niveau, passees: [], prevision: prevision),
                       passees: [], rejeux: [], conseils: [], budget: nil)
    h.pointsSemaine = [PointJauge(t: maintenant - 3600, pct: niveau - 2, remise: r), depart.mesure]
    h.jours = jours
    return h
  }

  func etat(_ semaines: [JaugeHebdo]) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: semaines,
         resetsSansJauge: [], cinqHeures: nil, detections: [], resetsUtilises: [], retraits: [], catalogue: nil,
         forfait: .sansCatalogue, quiConsomme: [])
  }

  func jour(_ debut: String, points: Double?, enCours: Bool = false, aVenir: Bool = false, habituel: Double? = 5) -> JourSemaine {
    let d = instant(debut)
    return JourSemaine(debut: d, fin: d + 86_400, jourSemaine: 0, points: points, enCours: enCours, aVenir: aVenir, habituel: habituel)
  }

  @Test("FE1 — un cycle donne la fenêtre : les mesures de la semaine et une barre par journée (la panne d'origine)")
  func fe1() throws {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    let ligne = { (t: String, pct: Double) in
      ligneMesure("2026-12-08T\(t)Z", jauges: [("Weekly · all models", pct, "2026-12-09T00:00:00Z")])
    }
    try ecrire([ligne("10:00:00", 30), ligne("11:00:00", 34)].map { $0 + "\n" }.joined(),
               dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: catalogue)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    guard case .menu(let m, _, _) = Cycle(e).executer(maintenant: Date(timeIntervalSince1970: instant("2026-12-08T11:00:00Z")),
                                                       calendrier: utc, fuseau: paris) else {
      Issue.record("cycle refusé")
      return
    }
    let o = try #require(m.fenetre?.semaines.first)
    #expect(o.titre == "Tous modèles")
    #expect(o.mesures.map(\.pct) == [30, 34])
    #expect(o.remise == instant("2026-12-09T00:00:00Z"))
    #expect(o.jours.count == 8)
    #expect(o.jours.contains { $0.enCours })
  }

  @Test("FE2 — une prévision : quatre chiffres, la remise et les semaines qui servent, l'éventail à la remise")
  func fe2() {
    let v = vueFenetre(de: etat([hebdo("semaine", niveau: 31, prevision: prevue(68, bas: 52, haut: 84))]), fuseau: paris)
    let o = v.semaines[0]
    #expect(o.chiffres == [Chiffre(libelle: "Maintenant", valeur: "31 %"), Chiffre(libelle: "Fin de semaine", valeur: "68 %"),
                           Chiffre(libelle: "Fourchette", valeur: "52–84 %"), Chiffre(libelle: "Risque de 100 %", valeur: "4 %")])
    #expect(o.ligne == "Reset mer. 1 h · 6 semaines passées, dont 2 à fin estimée")
    #expect(o.eventail == Eventail(bas: 52, median: 68, haut: 84))
    #expect(o.maintenant == PointCourbe(t: maintenant, pct: 31))
    #expect(o.debut == remise - dureeSemaine)
    #expect(v.source == "mesuré il y a 1 min")
  }

  @Test("FE3 — sans prévision : le niveau seul, la raison dite, aucun éventail")
  func fe3() {
    let o = vueFenetre(de: etat([hebdo("semaine", niveau: 12, prevision: .impossible(raison: "aucune semaine passée exploitable"))]),
                       fuseau: paris).semaines[0]
    #expect(o.chiffres == [Chiffre(libelle: "Maintenant", valeur: "12 %")])
    #expect(o.ligne == "Reset mer. 1 h · Pas de prévision : aucune semaine passée exploitable")
    #expect(o.eventail == nil)
  }

  @Test("FE4 — une jauge jamais mesurée le dit, sans chiffre inventé")
  func fe4() {
    let jamais = JaugeHebdo(cle: "semaine_fable", perimetre: [], mesures: 0, etat: nil, passees: [], rejeux: [], conseils: [], budget: nil)
    let o = vueFenetre(de: etat([jamais]), fuseau: paris).semaines[0]
    #expect(o.titre == "Fable")
    #expect(o.chiffres == [Chiffre(libelle: "Maintenant", valeur: "—")])
    #expect(o.ligne == "Pas encore mesurée.")
    #expect(o.maintenant == nil && o.eventail == nil && o.jours.isEmpty)
  }

  @Test("FE5 — une remise passée, pas encore remesurée : ni axe de semaine ni éventail inventés")
  func fe5() {
    let o = vueFenetre(de: etat([hebdo("semaine", niveau: 90, prevision: prevue(95), remise: maintenant - 3600)]), fuseau: paris).semaines[0]
    #expect(o.remise == nil && o.debut == nil && o.eventail == nil)
  }

  @Test("FE6 — ce qui manque aux barres est dit, et rien quand rien ne manque")
  func fe6() {
    let complet = [jour("2026-12-07T03:00:00Z", points: 4, enCours: true), jour("2026-12-08T03:00:00Z", points: nil, aVenir: true)]
    #expect(vueFenetre(de: etat([hebdo("semaine", niveau: 31, prevision: prevue(68), jours: complet)]), fuseau: paris)
      .semaines[0].noteJours == nil)
    let trous = [jour("2026-12-06T03:00:00Z", points: nil, habituel: nil), jour("2026-12-07T03:00:00Z", points: 4, enCours: true, habituel: nil)]
    #expect(vueFenetre(de: etat([hebdo("semaine", niveau: 31, prevision: prevue(68), jours: trous)]), fuseau: paris).semaines[0].noteJours
      == "Un jour sans chiffre : ce Mac a consommé sans mesure pour dire combien ; pas de jour habituel : aucune semaine passée dont la fin est connue.")
  }

  @Test("FE7 — les barres portent le jour et sa date à l'heure de Paris ; la semaine tous modèles d'abord")
  func fe7() {
    let v = vueFenetre(de: etat([hebdo("semaine_fable", niveau: 5, prevision: prevue(9)),
                                 hebdo("semaine", niveau: 31, prevision: prevue(68), jours: [jour("2026-12-07T03:00:00Z", points: 4)])]),
                       fuseau: paris)
    #expect(v.semaines.map(\.cle) == ["semaine", "semaine_fable"])
    #expect(v.semaines[0].jours.map(\.libelle) == ["lun. 7"])
  }
}
