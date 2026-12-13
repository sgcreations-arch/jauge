import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur

@Suite("Résumé pour le module") struct ResumeTests {
  let maintenant = instant("2026-12-07T12:00:00Z")
  let remise = instant("2026-12-09T00:00:00Z")

  /// Une jauge hebdomadaire réduite à ce que le résumé lit : son niveau, sa dernière mesure, sa prévision.
  func hebdo(_ cle: String, niveau: Double, mesure: Double, prevision: ResultatPrevision,
             conseils: [ConseilReset] = []) -> JaugeHebdo {
    let depart = Depart(niveau: niveau, mesure: PointJauge(t: maintenant - 3600, pct: mesure, remise: remise),
                        estime: niveau != mesure, note: nil)
    return JaugeHebdo(cle: cle, perimetre: [], mesures: 1,
                      etat: EtatHebdo(depart: depart, remise: remise, consomme: niveau, passees: [], prevision: prevision),
                      passees: [], rejeux: [], conseils: conseils, budget: nil)
  }

  func etat(_ semaines: [JaugeHebdo], cinqHeures: CinqHeures? = nil) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: semaines,
         resetsSansJauge: [], cinqHeures: cinqHeures, detections: [], resetsUtilises: [], retraits: [], catalogue: nil,
         forfait: .sansCatalogue, quiConsomme: [])
  }

  let prevue = ResultatPrevision.prevue(Prevision(bas: 22, median: 31.5, haut: 45, probabilite100: 0.02, franchissement: nil,
                                                 semaines: 4, semainesFinEstimee: 0, peuDHistorique: false))

  func texte(_ dossier: URL) throws -> String {
    String(decoding: try Data(contentsOf: dossier.appending(path: "resume.json")), as: UTF8.self)
  }

  @Test("RJ1 — la prévision de la semaine part dans resume.json, au contrat que lit le module")
  func rj1() throws {
    let d = try dossierTemporaire()
    let r = try #require(resume(de: etat([hebdo("semaine", niveau: 14.25, mesure: 14.25, prevision: prevue)])))
    try enregistrerResume(r, dossier: d)
    #expect(try texte(d) == #"{"genere_le":"2026-12-07T12:00:00Z","prevision_p50":31.5,"reset_a_faire":null,"risque":0.02,"semaine_pct":14.25}"# + "\n")
  }

  @Test("RJ2 — sans prévision, prevision_p50 et risque sont écrits null, jamais omis ni inventés")
  func rj2() throws {
    let d = try dossierTemporaire()
    let sans = hebdo("semaine", niveau: 30, mesure: 30, prevision: .impossible(raison: "remise à zéro inconnue"))
    try enregistrerResume(try #require(resume(de: etat([sans]))), dossier: d)
    #expect(try texte(d) == #"{"genere_le":"2026-12-07T12:00:00Z","prevision_p50":null,"reset_a_faire":null,"risque":null,"semaine_pct":30}"# + "\n")
  }

  @Test("RJ3 — le niveau est celui de maintenant : une mesure vieille, complétée par l'estimation, n'est pas montrée seule")
  func rj3() throws {
    let r = try #require(resume(de: etat([hebdo("semaine", niveau: 17, mesure: 12, prevision: prevue)])))
    #expect(r.semainePct == 17)
  }

  @Test("RJ4 — une semaine jamais mesurée ne donne aucun résumé ; une autre jauge hebdomadaire ne la remplace pas")
  func rj4() throws {
    #expect(resume(de: etat([])) == nil)
    #expect(resume(de: etat([hebdo("semaine_fable", niveau: 10, mesure: 10, prevision: prevue)])) == nil)
    let jamais = JaugeHebdo(cle: "semaine", perimetre: [], mesures: 0, etat: nil, passees: [], rejeux: [], conseils: [], budget: nil)
    #expect(resume(de: etat([jamais])) == nil)
  }

  @Test("RJ5 — un nouveau résumé remplace l'ancien en entier")
  func rj5() throws {
    let d = try dossierTemporaire()
    try ecrire(String(repeating: "x", count: 500), dans: d.appending(path: "resume.json"))
    try enregistrerResume(try #require(resume(de: etat([hebdo("semaine", niveau: 14.25, mesure: 14.25, prevision: prevue)]))),
                          dossier: d)
    #expect(try texte(d).hasPrefix(#"{"genere_le":"#))
    #expect(!(try texte(d)).contains("x"))
  }

  // Étape 4c : un reset à faire (conception 2.5), que le bouton du module montre en violet (1.1).
  let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z"))
  let fable = ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T07:59:00Z"))
  let garder = Conseil.garder(DebutDeSemaine(duree: 46 * 3600, semaines: 0, atteintes: 0, auPlus: nil))

  func utiliser(dans secondes: Double) -> Conseil {
    .utiliser(vers: maintenant + secondes, gainJusqua: 20, avantExpiration: false)
  }

  func avecConseils(semaine: [ConseilReset] = [], fable: [ConseilReset] = [], cinq: [ConseilReset] = []) -> Etat {
    etat([hebdo("semaine", niveau: 62, mesure: 62, prevision: prevue, conseils: semaine),
          hebdo("semaine_fable", niveau: 40, mesure: 40, prevision: prevue, conseils: fable)],
         cinqHeures: CinqHeures(depart: nil, projection: nil, conseils: cinq))
  }

  @Test("RJ6 — un reset conseillé dans moins d'1 h part dans resume.json, avec sa sorte et son heure")
  func rj6() throws {
    let d = try dossierTemporaire()
    let e = avecConseils(fable: [ConseilReset(reset: fable, conseil: utiliser(dans: 40 * 60))])
    try enregistrerResume(try #require(resume(de: e)), dossier: d)
    #expect(try texte(d).contains(#""reset_a_faire":{"sorte":"fable","vers":"2026-12-07T12:40:00Z"}"#))
  }

  @Test("RJ7 — la fenêtre : 1 h avant compris, 1 h et 1 s non ; une heure passée reste à faire")
  func rj7() throws {
    let a = { (s: Double) in resume(de: self.avecConseils(semaine: [ConseilReset(reset: self.complet, conseil: self.utiliser(dans: s))]))?.resetAFaire }
    #expect(a(3600) == ResetAFaire(sorte: .complet, vers: maintenant + 3600))
    #expect(a(3601) == nil)
    #expect(a(-600) == ResetAFaire(sorte: .complet, vers: maintenant - 600))
  }

  @Test("RJ8 — « à recharger vers » sur la limite de 5 h compte ; aucun autre conseil ne fait un reset à faire")
  func rj8() throws {
    let r = resume(de: avecConseils(cinq: [ConseilReset(reset: fable, conseil: .recharger(vers: maintenant + 900, remise: maintenant + 7200))]))
    #expect(r?.resetAFaire == ResetAFaire(sorte: .fable, vers: maintenant + 900))
    let autres: [Conseil] = [garder, .expireraSansServir, .tropTot(jusqua: maintenant + 60), .enReserve, .expire,
                             .limiteNonAtteinte(remise: maintenant + 60), .impossible(raison: "aucune semaine passée exploitable")]
    for c in autres {
      let e = avecConseils(semaine: [ConseilReset(reset: complet, conseil: c)], cinq: [ConseilReset(reset: fable, conseil: c)])
      #expect(resume(de: e)?.resetAFaire == nil, "\(c)")
    }
  }

  @Test("RJ9 — plusieurs resets à faire : le plus tôt, d'où qu'il vienne")
  func rj9() throws {
    let e = avecConseils(semaine: [ConseilReset(reset: complet, conseil: utiliser(dans: 50 * 60))],
                         fable: [ConseilReset(reset: fable, conseil: utiliser(dans: 30 * 60))],
                         cinq: [ConseilReset(reset: fable, conseil: .recharger(vers: maintenant + 45 * 60, remise: maintenant + 7200))])
    #expect(resume(de: e)?.resetAFaire == ResetAFaire(sorte: .fable, vers: maintenant + 30 * 60))
  }
}
