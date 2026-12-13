import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur

/// Un budget du jour sur 61 points disponibles.
func budgetJour(_ reste: Double, heures: Double?, note: String? = nil, sansContrainte: Bool = false) -> BudgetJour {
  BudgetJour(budget: Budget(disponible: 61, resteAujourdhui: reste, heures: heures, noteHeures: note, sansContrainte: sansContrainte),
             profilsPlats: false)
}

@Suite("Menu de la barre, suite") struct MenuSuiteTests {
  /// Lundi 07/12/2026, 13 h à Paris.
  let maintenant = instant("2026-12-07T12:00:00Z")
  let remise = instant("2026-12-09T00:00:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!
  /// Jeudi 10/12, 23 h à Paris ; mardi 09/03/2027, 8 h 59.
  let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z"))
  let fable = ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T07:59:00Z"))
  let garder = Conseil.garder(DebutDeSemaine(duree: 46 * 3600, semaines: 0, atteintes: 0, auPlus: nil))

  func hebdo(_ cle: String, conseils: [ConseilReset] = [], budget: BudgetJour? = nil) -> JaugeHebdo {
    let depart = Depart(niveau: 14, mesure: PointJauge(t: maintenant - 180, pct: 14, remise: remise), estime: false, note: nil)
    return JaugeHebdo(cle: cle, perimetre: [], mesures: 1,
                      etat: EtatHebdo(depart: depart, remise: remise, consomme: 14, passees: [],
                                      prevision: .impossible(raison: "essai")),
                      passees: [], rejeux: [], conseils: conseils, budget: budget)
  }

  func cinq(conseils: [ConseilReset]) -> CinqHeures {
    CinqHeures(depart: Depart(niveau: 13, mesure: PointJauge(t: maintenant - 180, pct: 13, remise: instant("2026-12-07T19:00:00Z")),
                              estime: false, note: nil),
               projection: .aucune, conseils: conseils)
  }

  func bilan(_ verdict: Verdict) -> EtatForfait {
    .compare(.bilan(BilanForfait(actuel: Forfait(nom: "Max", prixMensuel: 108, cinqHeures: .fois(5), semaine: .fois(5),
                                                 fable: .inclus(part: 0.5)),
                                 debutPeriode: maintenant - 90 * 86400, semaines: 12, exploitables: 10, reconstituees: 7,
                                 fenetres: 81, fenetresInconnues: 0, fenetresReconstituees: 77, comparaisons: [], mois: [],
                                 verdict: verdict)))
  }

  /// Une session : sa part du coût local, et ses points sur la jauge 5 h s'ils sont connus. Les points d'une autre
  /// jauge viennent d'abord : « en ce moment » doit lire ceux de la limite de 5 h.
  func session(_ libelle: String, part: Double, points: Double?) -> PartEstimee {
    PartEstimee(part: Part(cle: libelle, libelle: libelle, cout: part * 1e6, part: part, couts: [:]),
                points: [PointsJauge(cle: "semaine", estimation: .points(9))]
                  + (points.map { [PointsJauge(cle: "cinq_heures", estimation: .points($0))] } ?? []))
  }

  /// Une fenêtre de qui consomme : l'axe des projets et l'écart d'une autre jauge viennent d'abord.
  func fenetre(_ nom: String, _ sessions: [PartEstimee], hors: Ecart?) -> ConsommationFenetre {
    ConsommationFenetre(fenetre: Fenetre(nom: nom, debut: maintenant - 900, fin: maintenant), coutLocal: 1e6, points: [],
                        axes: [PartsAxe(axe: .projet, parts: [session("Projet P", part: 1, points: 7)]),
                               PartsAxe(axe: .session, parts: sessions)],
                        horsDeCeMac: [EcartJauge(cle: "semaine", ecart: .horsDeCeMac(points: 9, couvert: 900))]
                          + (hors.map { [EcartJauge(cle: "cinq_heures", ecart: $0)] } ?? []))
  }

  /// La fenêtre de 15 min, la première de qui consomme, suivie de celle d'aujourd'hui.
  func quinze(_ sessions: [PartEstimee], hors: Ecart?) -> [ConsommationFenetre] {
    [fenetre("15 min", sessions, hors: hors), fenetre("aujourd'hui", [session("Session Z", part: 1, points: 5)], hors: nil)]
  }

  func etat(_ semaines: [JaugeHebdo], resetsSansJauge: [SorteReset] = [], cinqHeures: CinqHeures? = nil,
            forfait: EtatForfait = .sansCatalogue, quiConsomme: [ConsommationFenetre] = []) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: semaines,
         resetsSansJauge: resetsSansJauge, cinqHeures: cinqHeures, detections: [], resetsUtilises: [], retraits: [], catalogue: nil,
         forfait: forfait, quiConsomme: quiConsomme)
  }

  @Test("MN1 — le menu dit aussi le budget du jour, le reset gratuit, le forfait et qui consomme en ce moment")
  func mn1() {
    let m = menu(de: etat([hebdo("semaine", conseils: [ConseilReset(reset: complet, conseil: garder)], budget: budgetJour(12.3, heures: 3.04))],
                          cinqHeures: cinq(conseils: []), forfait: bilan(.garder),
                          quiConsomme: quinze([session("Session A", part: 0.6, points: 1.24), session("Session B", part: 0.4, points: 0.8)],
                                              hors: .horsDeCeMac(points: 0.14, couvert: 900))),
                 fuseau: paris)
    #expect(m.aujourdhui == "Reste 12 points ≈ 3 h à ton rythme habituel")
    #expect(m.resets == ["Reset gratuit · 1 complet, expire le 10/12", "Complet : garde-le : il ne rapporterait rien cette semaine"])
    #expect(m.forfait == "Forfait Max : le garder")
    #expect(m.enCeMoment == [LigneMoment(libelle: "Session A", valeur: "1,2 pt"), LigneMoment(libelle: "Session B", valeur: "0,8 pt"),
                             LigneMoment(libelle: "Hors de ce Mac", valeur: "+0,1 pt")])
  }

  @Test("MN2 — le budget du jour : heures inconnues nommées, aucune contrainte dite, et ce qui l'empêche", arguments: [
    (budgetJour(1.4, heures: nil, note: "heures inconnues : aucune heure active sur la période"),
     "Reste 1,4 point — heures inconnues : aucune heure active sur la période"),
    (budgetJour(1.4, heures: 5.3, sansContrainte: true), "Reste 1,4 point ≈ 5 h 20 à ton rythme habituel · aucune contrainte cette semaine"),
    (budgetJour(0.5, heures: 0.5), "Reste 0,5 point ≈ 30 min à ton rythme habituel"),
    (budgetJour(2, heures: 1.98), "Reste 2,0 points ≈ 2 h à ton rythme habituel"),
  ] as [(BudgetJour, String)])
  func mn2(b: BudgetJour, attendue: String) {
    #expect(menu(de: etat([hebdo("semaine", budget: b)]), fuseau: paris).aujourdhui == attendue)
  }

  @Test("MN3 — sans remise à venir ou sans mesure de la semaine, pas de budget, et la raison")
  func mn3() {
    #expect(menu(de: etat([hebdo("semaine")]), fuseau: paris).aujourdhui == "pas de budget : aucune remise à zéro à venir")
    #expect(menu(de: etat([]), fuseau: paris).aujourdhui == "pas de budget : la semaine n'est pas encore mesurée")
    #expect(menu(de: etat([hebdo("semaine_fable", budget: budgetJour(5, heures: 1))]), fuseau: paris).aujourdhui
              == "pas de budget : la semaine n'est pas encore mesurée")
  }

  @Test("MN4 — chaque conseil de reset en une phrase", arguments: [
    (Conseil.impossible(raison: "aucune semaine passée exploitable"), "pas de conseil : aucune semaine passée exploitable"),
    (.expireraSansServir, "il expirera sans servir : la jauge n'atteint pas 100 % avant"),
    (.utiliser(vers: instant("2026-12-08T13:00:00Z"), gainJusqua: 12, avantExpiration: false), "à utiliser vers mar. 14 h, jusqu'à +12 points"),
    (.utiliser(vers: instant("2026-12-07T16:30:00Z"), gainJusqua: 1.5, avantExpiration: true),
     "à utiliser vers 17 h 30, jusqu'à +1,5 point, son dernier moment utile"),
  ] as [(Conseil, String)])
  func mn4(conseil: Conseil, attendue: String) {
    let m = menu(de: etat([hebdo("semaine", conseils: [ConseilReset(reset: complet, conseil: conseil)])]), fuseau: paris)
    #expect(m.resets == ["Reset gratuit · 1 complet, expire le 10/12", "Complet : " + attendue])
  }

  @Test("MN5 — les resets se comptent par sorte ; un expiré part à la prochaine mesure ; Fable se conseille sur sa semaine et sur la limite de 5 h")
  func mn5() {
    let vieux = ResetDeclare(sorte: .complet, expiration: instant("2026-12-01T00:00:00Z"))
    let fable2 = ResetDeclare(sorte: .fable, expiration: instant("2027-04-01T00:00:00Z"))
    let cinqConseils = [ConseilReset(reset: fable, conseil: .limiteNonAtteinte(remise: instant("2026-12-07T19:00:00Z"))),
                        ConseilReset(reset: fable2, conseil: .enReserve)]
    let m = menu(de: etat([hebdo("semaine", conseils: [ConseilReset(reset: vieux, conseil: .expire)])], resetsSansJauge: [.fable],
                          cinqHeures: cinq(conseils: cinqConseils)), fuseau: paris)
    #expect(m.resets == ["Reset gratuit · 1 complet expiré, retiré à la prochaine mesure ; 2 Fable, le premier expire le 09/03/2027",
                         "Fable, semaine : jauge jamais mesurée, pas de conseil",
                         "Fable, 5 h : rien à faire, la limite n'est pas atteinte avant sa remise"])
    let recharge = Conseil.recharger(vers: instant("2026-12-07T17:40:00Z"), remise: instant("2026-12-07T19:00:00Z"))
    let deux = menu(de: etat([hebdo("semaine_fable", conseils: [ConseilReset(reset: fable, conseil: garder)])],
                             cinqHeures: cinq(conseils: [ConseilReset(reset: fable, conseil: recharge)])), fuseau: paris)
    #expect(deux.resets == ["Reset gratuit · 1 Fable, expire le 09/03/2027", "Fable, semaine : garde-le : il ne rapporterait rien cette semaine",
                            "Fable, 5 h : à utiliser vers 18 h 40, quand la limite sera atteinte : il évite d'attendre jusqu'à 20 h"])
  }

  @Test("MN6 — aucun reset déclaré, ou une sorte dont aucune jauge n'est mesurée : c'est dit")
  func mn6() {
    #expect(menu(de: etat([hebdo("semaine")]), fuseau: paris).resets == ["Reset gratuit · aucun déclaré"])
    #expect(menu(de: etat([], resetsSansJauge: [.fable]), fuseau: paris).resets == ["Reset gratuit · Fable déclaré, jauge jamais mesurée"])
  }

  @Test("MN7 — la ligne du forfait : le verdict, ou ce qui l'empêche", arguments: [
    (EtatForfait.sansCatalogue, "Forfait : pas de catalogue, pas de comparaison"),
    (.sansRemise, "Forfait : remise de la semaine inconnue, pas de comparaison"),
    (.compare(.impossible(raison: "aucune mesure ne nomme le forfait actuel")),
     "Forfait : pas de comparaison, aucune mesure ne nomme le forfait actuel"),
  ] as [(EtatForfait, String)])
  func mn7(forfait: EtatForfait, attendue: String) {
    #expect(menu(de: etat([], forfait: forfait), fuseau: paris).forfait == attendue)
  }

  @Test("MN8 — chaque verdict en clair, les euros à la française", arguments: [
    (Verdict.descendre(vers: "Pro", economie: 86.4), "Forfait Max : descendre vers Pro, −86,40 € par mois"),
    (.monter(vers: "Ultra", surcout: 108), "Forfait Max : monter vers Ultra, +108,00 € par mois"),
    (.pasAssezDeRecul(exploitables: 2, requises: 4), "Forfait Max : pas assez de recul, 2 semaine(s) exploitable(s) sur 4"),
    (.aucun, "Forfait Max : aucun forfait du catalogue ne passe sans blocage"),
  ] as [(Verdict, String)])
  func mn8(verdict: Verdict, attendue: String) {
    #expect(menu(de: etat([], forfait: bilan(verdict)), fuseau: paris).forfait == attendue)
  }

  @Test("MN9 — en ce moment : trois sessions au plus ; sans points connus, la part du local, nommée ; aucune réponse, dit")
  func mn9() {
    let quatre = quinze([session("A", part: 0.4, points: 1), session("B", part: 0.3, points: nil), session("C", part: 0.2, points: 0.4),
                         session("D", part: 0.1, points: 0.2)], hors: .dansLaResolution(points: 0.05, couvert: 900))
    #expect(menu(de: etat([], quiConsomme: quatre), fuseau: paris).enCeMoment
              == [LigneMoment(libelle: "A", valeur: "1,0 pt"), LigneMoment(libelle: "B", valeur: "30 % du local"),
                  LigneMoment(libelle: "C", valeur: "0,4 pt"), LigneMoment(libelle: "Hors de ce Mac", valeur: "dans la résolution de la jauge")])
    #expect(menu(de: etat([], quiConsomme: quinze([], hors: .inconnu(raison: "aucune mesure dans la fenêtre"))), fuseau: paris).enCeMoment
              == [LigneMoment(libelle: "Aucune réponse de ce Mac", valeur: ""),
                  LigneMoment(libelle: "Hors de ce Mac", valeur: "inconnu : aucune mesure dans la fenêtre")])
  }
}
