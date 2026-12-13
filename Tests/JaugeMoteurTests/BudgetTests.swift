import Testing
@testable import JaugeMoteur

@Suite("Budget du jour") struct BudgetTests {
  let tout = Famille.allCases
  let paris = calendrierParis()
  let p = ParametresBudget.proposes
  /// Lundi 2 novembre 2026, 4 h à Paris : le début d'une journée.
  let lundi = instant("2026-11-02T03:00:00Z")
  let plat = Profils(jours: Array(repeating: 1.0 / 7, count: 7), heures: Array(repeating: 1.0 / 24, count: 24), plat: true)

  func budget(_ niveau: Double, haut: Double? = nil, pph: Double? = nil, note: String? = nil) -> Budget {
    // Lundi 7 décembre 2026, 16 h à Paris ; remise mercredi 9, 4 h : 12 h aujourd'hui, 24 h demain.
    budgetDuJour(niveau: niveau, maintenant: instant("2026-12-07T15:00:00Z"), remise: instant("2026-12-09T03:00:00Z"),
                 profils: plat, scenarioHaut: haut, pointsParHeure: pph, noteHeures: note, calendrier: paris, parametres: p)
  }

  @Test("BU1 — profils : la part de chaque jour, en moyenne sur les semaines, et de chaque heure de la journée")
  func bu1() {
    // Quatre semaines : 6 unités le lundi à 10 h, 2 le mercredi à 22 h (heure de Paris).
    var reponses: [ReponseCoutee] = []
    for s in 0..<4 {
      let semaine: Double = lundi + Double(s) * dureeSemaine
      reponses.append(ReponseCoutee(t: semaine + 6 * 3600, famille: .opus, cout: 6))
      reponses.append(ReponseCoutee(t: semaine + 2 * 86_400 + 18 * 3600, famille: .opus, cout: 2))
    }
    let c = Consommation(reponses)
    let pr = profils(c, familles: tout, de: lundi, a: lundi + 4 * dureeSemaine, calendrier: paris, heureDebutJour: 4)
    #expect(pr.plat == false)
    #expect(pr.jours == [0, 0.75, 0, 0.25, 0, 0, 0])
    #expect(pr.heures[6] == 0.75)
    #expect(pr.heures[18] == 0.25)
    #expect(pr.heures.reduce(0, +) == 1)
  }

  @Test("BU2 — sans consommation locale, des profils plats, et c'est dit")
  func bu2() {
    let pr = profils(Consommation([]), familles: tout, de: lundi, a: lundi + dureeSemaine, calendrier: paris, heureDebutJour: 4)
    #expect(pr.plat)
    #expect(pr.jours == Array(repeating: 1.0 / 7, count: 7))
  }

  @Test("BU3 — le disponible se partage sur le temps qui reste, au poids des jours et des heures")
  func bu3() {
    let b = budget(35)
    #expect(b.disponible == 60)
    #expect(abs(b.resteAujourdhui - 20) < 1e-9)
  }

  @Test("BU4 — au-delà de la marge, plus rien n'est disponible, jamais moins que rien")
  func bu4() {
    let b = budget(98)
    #expect(b.disponible == 0)
    #expect(b.resteAujourdhui == 0)
  }

  @Test("BU5 — le reste en heures d'usage actif, ou la raison de ne pas le dire")
  func bu5() {
    #expect(abs((budget(35, pph: 4).heures ?? 0) - 5) < 1e-9)
    let sans = budget(35, note: "heures inconnues : jauge non étalonnée")
    #expect(sans.heures == nil)
    #expect(sans.noteHeures == "heures inconnues : jauge non étalonnée")
  }

  @Test("BU6 — « aucune contrainte » quand le scénario haut finit sous 80 %")
  func bu6() {
    #expect(budget(35, haut: 79).sansContrainte)
    #expect(budget(35, haut: 80).sansContrainte == false)
    #expect(budget(35).sansContrainte == false)
  }

  @Test("BU7 — points par heure active : la médiane des heures où ce Mac a consommé, ou la raison de l'ignorer")
  func bu7() {
    let e = Etalonnage(taux: [.opus: .etalonne(tau: 0.5, bas: 0.4, haut: 0.6, blocs: 9),
                              .haiku: .nonEtalonne(raison: "0 bloc(s) où haiku domine, il en faut 5")],
                       blocs: 9, blocsSansConsommationLocale: 0)
    let c = Consommation([ReponseCoutee(t: lundi + 100, famille: .opus, cout: 4), ReponseCoutee(t: lundi + 3700, famille: .opus, cout: 8),
                          ReponseCoutee(t: lundi + 7300, famille: .opus, cout: 1), ReponseCoutee(t: lundi + 7400, famille: .opus, cout: 1)])
    #expect(pointsParHeureActive(c, familles: tout, de: lundi, a: lundi + 86_400, etalonnage: e) == .points(2))
    let h = Consommation([ReponseCoutee(t: lundi + 100, famille: .haiku, cout: 4)])
    #expect(pointsParHeureActive(h, familles: tout, de: lundi, a: lundi + 86_400, etalonnage: e)
      == .inconnue(raison: "haiku non étalonnée : 0 bloc(s) où haiku domine, il en faut 5"))
  }

  @Test("BU8 — la journée commence à 4 h : mardi 3 h compte pour lundi")
  func bu8() {
    let c = Consommation([ReponseCoutee(t: instant("2026-11-03T02:00:00Z"), famille: .opus, cout: 5)])
    let pr = profils(c, familles: tout, de: lundi, a: lundi + dureeSemaine, calendrier: paris, heureDebutJour: 4)
    #expect(pr.jours[1] == 1)
    #expect(pr.heures[23] == 1)
  }
}
