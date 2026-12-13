import Testing
@testable import JaugeMoteur

@Suite("Historique du forfait") struct HistoriqueTests {
  let remise = instant("2026-12-09T00:00:00Z")
  let jour = 86_400.0, heure = 3_600.0

  func debut(_ n: Int) -> Double { remise - Double(n + 1) * dureeSemaine }

  /// τ = 2 points par unité de coût pour Opus ; Sonnet non étalonnée.
  let etalonnage = Etalonnage(taux: [.opus: .etalonne(tau: 2, bas: 2, haut: 2, blocs: 5), .sonnet: .nonEtalonne(raison: "peu de blocs"),
                                     .fable: .etalonne(tau: 1, bas: 1, haut: 1, blocs: 5)],
                              blocs: 5, blocsSansConsommationLocale: 0)

  func historique(_ points: [PointJauge], fable: [PointJauge] = [], _ c: Consommation, depuis: Double,
                  etalonnage e: Etalonnage?) -> [SemaineForfait] {
    historiqueSemaines(semaine: points, fable: fable, remise: remise, depuis: depuis, consommation: c, etalonnageSemaine: e,
                       etalonnageFable: e, toleranceFin: 6 * heure)
  }

  @Test("HI1 — chaque semaine terminée depuis la première réponse : mesurée, estimée, reconstituée ou inconnue, la plus ancienne d'abord")
  func hi1() {
    let points = [
      PointJauge(t: debut(1) + jour, pct: 5, remise: nil), PointJauge(t: debut(1) + 7 * jour - heure, pct: 30, remise: nil),
      PointJauge(t: debut(2) + 2 * jour, pct: 20, remise: nil),
      PointJauge(t: remise - jour, pct: 50, remise: remise),
    ]
    let c = Consommation([
      ReponseCoutee(t: debut(2) + jour, famille: .opus, cout: 10), ReponseCoutee(t: debut(2) + 4 * jour, famille: .opus, cout: 10),
      ReponseCoutee(t: debut(3) + jour, famille: .opus, cout: 5),
      ReponseCoutee(t: debut(4) + jour, famille: .sonnet, cout: 5),
    ])
    let h = historique(points, c, depuis: debut(4) + jour, etalonnage: etalonnage)
    #expect(h.map(\.debut) == [debut(4), debut(3), debut(2), debut(1)])
    #expect(h.map(\.fin) == [debut(3), debut(2), debut(1), debut(0)])
    #expect(h.map(\.semaine) == [.inconnu(raison: "sonnet non étalonnée : peu de blocs"), .reconstitue(10), .estime(40), .mesure(30)])
    #expect(h.allSatisfy { $0.fable == nil && $0.coutFable == 0 })
  }

  @Test("HI2 — des mesures qui ne disent pas la fin restent inconnues ; sans étalonnage, rien n'est reconstitué")
  func hi2() {
    let h = historique([PointJauge(t: debut(1) + jour, pct: 12, remise: nil)], Consommation([]), depuis: debut(2) + jour,
                       etalonnage: nil)
    #expect(h.map(\.semaine) == [.inconnu(raison: "jauge sans étalonnage"), .inconnu(raison:
      "fin de semaine inconnue : sa dernière mesure est loin de la remise, et ce Mac n'a rien consommé pour la prolonger")])
    // Sans aucune réponse ni mesure avant la semaine en cours : aucune semaine.
    #expect(historique([PointJauge(t: remise - jour, pct: 3, remise: remise)], Consommation([]), depuis: remise - jour,
                       etalonnage: nil).isEmpty)
  }

  @Test("HI3 — la jauge Fable a sa colonne dès qu'elle est mesurée, et le coût Fable de ce Mac se compte à part")
  func hi3() {
    let fable = [PointJauge(t: debut(1) + 7 * jour - heure, pct: 8, remise: nil)]
    // L'Opus de la semaine 1 ne compte ni dans la colonne Fable, ni dans le coût Fable.
    let c = Consommation([ReponseCoutee(t: debut(2) + jour, famille: .fable, cout: 3), ReponseCoutee(t: debut(1) + jour, famille: .fable, cout: 4),
                          ReponseCoutee(t: debut(1) + 2 * jour, famille: .opus, cout: 9)])
    let h = historique([], fable: fable, c, depuis: debut(2) + jour, etalonnage: etalonnage)
    #expect(h.map(\.fable) == [.reconstitue(3), .mesure(8)])
    #expect(h.map(\.coutFable) == [3, 4])
    #expect(historique([], c, depuis: debut(2) + jour, etalonnage: etalonnage).allSatisfy { $0.fable == nil })
  }

  @Test("HI4 — une fenêtre mesurée par remise annoncée, terminée ; son consommé ne perd rien à un reset")
  func hi4() {
    let r1 = instant("2026-12-06T19:00:00Z"), r2 = instant("2026-12-07T01:30:00Z")
    let points = [
      PointJauge(t: r1 - 3 * heure, pct: 40, remise: r1 - 1), PointJauge(t: r1 - 2 * heure, pct: 70, remise: r1),
      PointJauge(t: r1 - heure, pct: 10, remise: r1), PointJauge(t: r1 - 1800, pct: 25, remise: r1),
      PointJauge(t: r1 + 60, pct: 0, remise: nil),
      PointJauge(t: r2 - heure, pct: 30, remise: r2),
      PointJauge(t: r2 + 2 * heure, pct: 5, remise: r2 + 5 * heure),
    ]
    let f = fenetresMesurees(points, maintenant: r2 + 3 * heure, toleranceRemise: 120)
    #expect(f == [FenetreForfait(debut: r1 - dureeCinqHeures, fin: r1, consomme: .mesure(85)),
                  FenetreForfait(debut: r2 - dureeCinqHeures, fin: r2, consomme: .mesure(30))])
  }

  @Test("HI5 — une fenêtre reconstituée s'ouvre à la première réponse hors de la précédente et dure 5 h, sans rien compter deux fois")
  func hi5() {
    let t0 = instant("2026-07-21T08:00:00Z")
    let c = Consommation([
      ReponseCoutee(t: t0, famille: .opus, cout: 1), ReponseCoutee(t: t0 + 4 * heure, famille: .opus, cout: 2),
      ReponseCoutee(t: t0 + 6 * heure, famille: .opus, cout: 3), ReponseCoutee(t: t0 + 10 * heure, famille: .opus, cout: 4),
      ReponseCoutee(t: t0 + 10.5 * heure, famille: .opus, cout: 5), ReponseCoutee(t: t0 + 12 * heure, famille: .sonnet, cout: 1),
    ])
    // La seconde fenêtre est coupée à la première fenêtre mesurée : la réponse de 10 h 30 n'y compte pas.
    let f = fenetresReconstituees(c, de: t0 - jour, a: t0 + 10 * heure + 1, etalonnage: etalonnage)
    #expect(f == [FenetreForfait(debut: t0, fin: t0 + dureeCinqHeures, consomme: .reconstitue(6)),
                  FenetreForfait(debut: t0 + 6 * heure, fin: t0 + 6 * heure + dureeCinqHeures, consomme: .reconstitue(14))])
    let g = fenetresReconstituees(c, de: t0 + 11 * heure, a: t0 + jour, etalonnage: etalonnage)
    #expect(g.map(\.consomme) == [.inconnu(raison: "sonnet non étalonnée : peu de blocs")])
    #expect(fenetresReconstituees(c, de: t0, a: t0 + 1, etalonnage: nil).map(\.consomme) == [.inconnu(raison: "jauge sans étalonnage")])
  }

  @Test("HI6 — une semaine où ce Mac n'a rien consommé des familles d'une jauge y reste inconnue, même étalonnée")
  func hi6() {
    let fable = [PointJauge(t: remise - jour, pct: 2, remise: remise)]
    // Semaine 3 : de l'Opus seul ; semaine 2 : rien ; semaine 1 : de l'Opus et du Fable.
    let c = Consommation([ReponseCoutee(t: debut(3) + jour, famille: .opus, cout: 4), ReponseCoutee(t: debut(1) + jour, famille: .opus, cout: 3),
                          ReponseCoutee(t: debut(1) + 2 * jour, famille: .fable, cout: 5)])
    let h = historique([], fable: fable, c, depuis: debut(3) + jour, etalonnage: etalonnage)
    let rien = Consomme.inconnu(raison: "aucune réponse de ce Mac sur cette jauge : rien ne dit ce qui s'est fait ailleurs")
    #expect(h.map(\.semaine) == [.reconstitue(8), rien, .reconstitue(11)])
    #expect(h.map(\.fable) == [rien, rien, .reconstitue(5)])
    #expect(h.map(\.coutFable) == [0, 0, 5])
  }
}
