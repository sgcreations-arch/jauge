import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur

@Suite("Menu de la barre") struct MenuTests {
  /// Lundi 07/12/2026, 13 h à Paris.
  let maintenant = instant("2026-12-07T12:00:00Z")
  /// Mercredi 09/12, 1 h à Paris.
  let remise = instant("2026-12-09T00:00:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!

  func prevue(_ median: Double, risque: Double, bas: Double = 22, haut: Double = 45, franchissement: Double? = nil,
              peu: Bool = false) -> ResultatPrevision {
    .prevue(Prevision(bas: bas, median: median, haut: haut, probabilite100: risque, franchissement: franchissement,
                      semaines: 4, semainesFinEstimee: 0, peuDHistorique: peu))
  }

  /// Une jauge hebdomadaire mesurée `age` secondes avant maintenant.
  func hebdo(_ cle: String, niveau: Double, prevision: ResultatPrevision, age: Double = 180, remise: Double? = nil) -> JaugeHebdo {
    let r = remise ?? self.remise
    let depart = Depart(niveau: niveau, mesure: PointJauge(t: maintenant - age, pct: niveau, remise: r), estime: false, note: nil)
    return JaugeHebdo(cle: cle, perimetre: [], mesures: 1,
                      etat: EtatHebdo(depart: depart, remise: r, consomme: niveau, passees: [], prevision: prevision),
                      passees: [], rejeux: [], conseils: [], budget: nil)
  }

  /// La jauge 5 h, qui repart à 20 h.
  func cinq(_ niveau: Double, projection: ProjectionCinqHeures = .aucune, age: Double = 180) -> CinqHeures {
    CinqHeures(depart: Depart(niveau: niveau, mesure: PointJauge(t: maintenant - age, pct: niveau, remise: instant("2026-12-07T19:00:00Z")),
                              estime: false, note: nil),
               projection: projection, conseils: [])
  }

  func etat(_ semaines: [JaugeHebdo], cinqHeures: CinqHeures? = nil) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: semaines,
         resetsSansJauge: [], cinqHeures: cinqHeures, detections: [], resetsUtilises: [], retraits: [], catalogue: nil,
         forfait: .sansCatalogue, quiConsomme: [])
  }

  @Test("ME1 — la barre et la jauge de la semaine disent le niveau, la prévision, la fourchette, le risque et la remise")
  func me1() {
    // La jauge 5 h, mesurée il y a 2 h, ne vieillit pas la source : c'est la mesure la plus récente qui compte.
    let m = menu(de: etat([hebdo("semaine", niveau: 14.2, prevision: prevue(31.5, risque: 0.02))], cinqHeures: cinq(13, age: 7200)),
                 fuseau: paris)
    #expect(m.barre == "14 % → 32 %")
    #expect(m.teinteBarre == .normale)
    #expect(m.source == "mesuré il y a 3 min")
    #expect(!m.estime)
    let s = m.jauges[0]
    #expect(s.titre == "Semaine · tous modèles" && s.valeur == "14 % → 32 %")
    #expect(s.niveau == 14.2 && s.prevision == 31.5)
    #expect(s.fourchette == 22...45)
    #expect(s.detail == "fourchette 22–45 % · 100 % : 2 % de risque")
    #expect(s.remise == "reset mer. 1 h")
    #expect(s.teinte == .normale)
  }

  @Test("ME2 — orange au-delà de 30 % de risque, rouge au-delà de 50 % ou à 90 % ; gris au-delà de 30 min, sauf alerte",
        arguments: [
          (14.0, 0.30, 180.0, Teinte.normale),
          (14.0, 0.31, 180.0, Teinte.orange),
          (14.0, 0.51, 180.0, Teinte.rouge),
          (90.0, 0.0, 180.0, Teinte.rouge),
          (89.6, 0.0, 180.0, Teinte.normale),
          (14.0, 0.0, 1800.0, Teinte.normale),
          (14.0, 0.0, 1860.0, Teinte.estimee),
          (14.0, 0.51, 1860.0, Teinte.rouge),
        ] as [(Double, Double, Double, Teinte)])
  func me2(niveau: Double, risque: Double, age: Double, attendue: Teinte) {
    let m = menu(de: etat([hebdo("semaine", niveau: niveau, prevision: prevue(50, risque: risque), age: age)]), fuseau: paris)
    #expect(m.teinteBarre == attendue)
    #expect(m.jauges[0].teinte == attendue)
  }

  @Test("ME3 — sans prévision, le niveau seul et la raison ; peu d'historique et franchissement sont dits")
  func me3() {
    let sans = hebdo("semaine", niveau: 34, prevision: .impossible(raison: "remise à zéro inconnue : aucune date n'est inventée"))
    let m = menu(de: etat([sans]), fuseau: paris)
    #expect(m.barre == "34 %")
    #expect(m.jauges[0].valeur == "34 %" && m.jauges[0].prevision == nil && m.jauges[0].fourchette == nil)
    #expect(m.jauges[0].detail == "pas de prévision : remise à zéro inconnue : aucune date n'est inventée")
    let haute = hebdo("semaine", niveau: 70, prevision: prevue(104, risque: 0.6, bas: 92, haut: 118,
                                                              franchissement: instant("2026-12-08T13:30:00Z"), peu: true))
    #expect(menu(de: etat([haute]), fuseau: paris).jauges[0].detail
              == "fourchette 92–118 % · 100 % : 60 % de risque · peu d'historique · 100 % vers mar. 14 h 30")
  }

  @Test("ME4 — la source dit l'âge de la dernière mesure, et « estimé » au-delà de 30 min", arguments: [
    (20.0, "mesuré à l'instant", false),
    (150.0, "mesuré il y a 2 min", false),
    (180.0, "mesuré il y a 3 min", false),
    (1800.0, "mesuré il y a 30 min", false),
    (1860.0, "estimé · dernière mesure il y a 31 min", true),
    (7500.0, "estimé · dernière mesure il y a 2 h 5 min", true),
    (7200.0, "estimé · dernière mesure il y a 2 h", true),
    (90000.0, "estimé · dernière mesure le dim. 06/12 à 12 h", true),
  ] as [(Double, String, Bool)])
  func me4(age: Double, attendue: String, estime: Bool) {
    let m = menu(de: etat([hebdo("semaine", niveau: 14, prevision: prevue(31, risque: 0), age: age)]), fuseau: paris)
    #expect(m.source == attendue)
    #expect(m.estime == estime)
  }

  @Test("ME5 — sans aucune mesure, rien n'est inventé : la barre et chaque jauge le disent")
  func me5() {
    let jamais = JaugeHebdo(cle: "semaine", perimetre: [], mesures: 0, etat: nil, passees: [], rejeux: [], conseils: [], budget: nil)
    let m = menu(de: etat([jamais]), fuseau: paris)
    #expect(m.barre == "— %")
    #expect(m.teinteBarre == .estimee)
    #expect(m.source == "aucune mesure du module")
    #expect(m.estime)
    #expect(m.jauges.map(\.valeur) == ["—", "—"])
    #expect(m.jauges.map(\.detail) == ["pas encore mesurée", "pas encore mesurée"])
    #expect(m.jauges[0].niveau == nil && m.jauges[0].remise == nil)
    #expect(menu(de: etat([]), fuseau: paris).barre == "— %")
  }

  @Test("ME6 — la jauge 5 h : son niveau, l'heure où elle repart, et la limite en vue ou non")
  func me6() {
    let calme = menu(de: etat([hebdo("semaine", niveau: 14, prevision: prevue(31, risque: 0))], cinqHeures: cinq(13)), fuseau: paris)
    let c = calme.jauges[1]
    #expect(c.titre == "5 heures" && c.valeur == "13 %" && c.niveau == 13 && c.prevision == nil)
    #expect(c.detail == "pas de limite en vue")
    #expect(c.remise == "repart à 20 h")
    #expect(c.teinte == .normale)
    let vite = menu(de: etat([], cinqHeures: cinq(80, projection: .limite(instant("2026-12-07T17:40:00Z")))), fuseau: paris).jauges[0]
    #expect(vite.detail == "100 % vers 18 h 40, au rythme de la dernière demi-heure")
    #expect(vite.teinte == .rouge)
    #expect(menu(de: etat([], cinqHeures: cinq(91)), fuseau: paris).jauges[0].teinte == .rouge)
    #expect(menu(de: etat([], cinqHeures: cinq(13, age: 1860)), fuseau: paris).jauges[0].teinte == .estimee)
  }

  @Test("ME7 — l'ordre : la semaine, les autres jauges hebdomadaires par nom, puis 5 heures ; un nom inconnu est gardé")
  func me7() {
    let m = menu(de: etat([hebdo("semaine_fable", niveau: 3, prevision: prevue(5, risque: 0)),
                           hebdo("semaine_opus", niveau: 4, prevision: prevue(6, risque: 0)),
                           hebdo("semaine", niveau: 14, prevision: prevue(31, risque: 0)),
                           hebdo("hebdo_mystere", niveau: 1, prevision: prevue(2, risque: 0))],
                          cinqHeures: cinq(13)), fuseau: paris)
    #expect(m.jauges.map(\.titre) == ["Semaine · tous modèles", "hebdo_mystere", "Semaine · Fable", "Semaine · Opus", "5 heures"])
    #expect(m.barre == "14 % → 31 %")
  }

  @Test("ME8 — une remise lointaine porte sa date ; une remise le jour même, son heure seule")
  func me8() {
    let loin = hebdo("semaine", niveau: 14, prevision: prevue(31, risque: 0), remise: instant("2026-12-16T00:30:00Z"))
    #expect(menu(de: etat([loin]), fuseau: paris).jauges[0].remise == "reset mer. 16/12 à 1 h 30")
    let ce = hebdo("semaine", niveau: 14, prevision: prevue(31, risque: 0), remise: instant("2026-12-07T22:00:00Z"))
    #expect(menu(de: etat([ce]), fuseau: paris).jauges[0].remise == "reset à 23 h")
  }
}
