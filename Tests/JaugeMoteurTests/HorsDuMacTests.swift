import Testing
@testable import JaugeMoteur

@Suite("Hors de ce Mac") struct HorsDuMacTests {
  let e = Etalonnage(
    taux: [.opus: .etalonne(tau: 0.2, bas: 0.1, haut: 0.3, blocs: 9),
           .haiku: .nonEtalonne(raison: "2 bloc(s) où haiku domine, il en faut 5")],
    blocs: 11, blocsSansConsommationLocale: 0)

  @Test("HM1 — hors de ce Mac = hausse mesurée − hausse locale, rendue même négative")
  func hm1() {
    #expect(horsDeCeMac(hausseMesuree: 5, couts: [.opus: 10], familles: [.opus, .haiku], etalonnage: e) == .points(3))
    #expect(horsDeCeMac(hausseMesuree: 1, couts: [.opus: 10], familles: [.opus, .haiku], etalonnage: e) == .points(-1))
  }

  @Test("HM2 — une famille non étalonnée rend l'estimation inconnue, et la nomme")
  func hm2() {
    #expect(hausseLocale(couts: [.opus: 10, .haiku: 1], familles: [.opus, .haiku], etalonnage: e)
      == .inconnue(raison: "haiku non étalonnée : 2 bloc(s) où haiku domine, il en faut 5"))
  }

  @Test("HM3 — une jauge ne compte que son périmètre ; une famille absente de l'étalonnage est dite")
  func hm3() {
    #expect(horsDeCeMac(hausseMesuree: 4, couts: [.opus: 10], familles: [.fable], etalonnage: e) == .points(4))
    #expect(hausseLocale(couts: [.fable: 1], familles: [.fable], etalonnage: e) == .inconnue(raison: "fable sans étalonnage"))
  }

  @Test("VE1 — la vérification apprend sur les premiers blocs et juge les suivants")
  func ve1() {
    // Cinq premiers blocs à 0,4, cinq suivants à 0,2, donnés dans le désordre. Appris sur
    // les cinq premiers, τ = 0,4 : chaque bloc suivant est prédit à 4 pour 2 mesurés (+100 %).
    let premiers = (0..<5).map { bloc(4, [.opus: 10], debut: Double($0) * 100) }
    let suivants = (5..<10).map { bloc(2, [.opus: 10], debut: Double($0) * 100) }
    let v = verifierEtalonnage(Array((suivants + premiers).reversed()), familles: [.opus], parametres: .proposes, partApprentissage: 0.5)
    #expect(v.blocsVerifies == 5)
    #expect(v.ecarts.count == 5)
    #expect(v.ecarts.allSatisfy { abs($0 - 1) < 1e-12 })
    #expect(v.nonPredits == 0)
  }

  @Test("VE2 — un bloc sans local est un raté complet ; un bloc d'une famille non étalonnée n'est pas prédit")
  func ve2() {
    // 6 + 2 blocs et une part de 0,75 : 8 × 0,75 vaut 6 exactement, sans arrondi à surveiller.
    let premiers = (0..<6).map { bloc(2, [.opus: 10], debut: Double($0) * 100) }
    let suivants = [bloc(3, [:], debut: 600), bloc(3, [.haiku: 10], debut: 700)]
    let v = verifierEtalonnage(premiers + suivants, familles: [.opus, .haiku], parametres: .proposes, partApprentissage: 0.75)
    #expect(v.blocsVerifies == 2)
    #expect(v.ecarts == [-1])
    #expect(v.nonPredits == 1)
  }
}
