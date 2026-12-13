import Testing
@testable import JaugeMoteur

@Suite("Point de départ et jauge 5 h") struct DepartTests {
  let tout = Famille.allCases
  let opus = Etalonnage(taux: [.opus: .etalonne(tau: 0.5, bas: 0.4, haut: 0.6, blocs: 9),
                               .haiku: .nonEtalonne(raison: "0 bloc(s) où haiku domine, il en faut 5")],
                        blocs: 9, blocsSansConsommationLocale: 0)

  func depart(_ points: [PointJauge], _ maintenant: Double, _ c: Consommation = Consommation([]), _ e: Etalonnage? = nil) -> Depart? {
    pointDeDepart(points, maintenant: maintenant, consommation: c, familles: tout, etalonnage: e, ageMax: 1800)
  }

  @Test("DE1 — une mesure récente est le point de départ, telle quelle")
  func de1() {
    let d = depart([PointJauge(t: 500, pct: 8, remise: 9000), PointJauge(t: 1000, pct: 10, remise: 9000)], 1060)
    #expect(d == Depart(niveau: 10, mesure: PointJauge(t: 1000, pct: 10, remise: 9000), estime: false, note: nil))
  }

  @Test("DE2 — une mesure trop vieille reçoit la consommation de ce Mac depuis, et le dit")
  func de2() {
    let c = Consommation([ReponseCoutee(t: 2000, famille: .opus, cout: 4)])
    let d = depart([PointJauge(t: 1000, pct: 10, remise: nil)], 4600, c, opus)
    #expect(d?.niveau == 12)
    #expect(d?.estime == true)
    #expect(d?.note == "estimé : mesure d'il y a 60 min, plus la consommation de ce Mac depuis")
  }

  @Test("DE3 — sans étalonnage, la vieille mesure reste telle quelle, et son âge est dit")
  func de3() {
    let c = Consommation([ReponseCoutee(t: 2000, famille: .opus, cout: 4)])
    let d = depart([PointJauge(t: 1000, pct: 10, remise: nil)], 4600, c)
    #expect(d?.niveau == 10)
    #expect(d?.estime == false)
    #expect(d?.note == "mesure d'il y a 60 min ; jauge non étalonnée, la hausse depuis est inconnue")
  }

  @Test("DE4 — une famille consommée mais non étalonnée : la hausse est inconnue, et la raison est dite")
  func de4() {
    let c = Consommation([ReponseCoutee(t: 2000, famille: .haiku, cout: 4)])
    let d = depart([PointJauge(t: 1000, pct: 10, remise: nil)], 4600, c, opus)
    #expect(d?.niveau == 10)
    #expect(d?.note == "mesure d'il y a 60 min ; la hausse depuis est inconnue (haiku non étalonnée : 0 bloc(s) où haiku domine, il en faut 5)")
  }

  @Test("DE5 — jauge 5 h : au rythme de la dernière demi-heure, 100 % avant la remise, sinon rien")
  func de5() {
    let points = [PointJauge(t: 48_200, pct: 60, remise: 60_000), PointJauge(t: 50_000, pct: 70, remise: 60_000)]
    let d = depart(points, 50_000)!
    #expect(franchissementCinqHeures(points, depart: d, maintenant: 50_000) == 55_400)
    let tot = points.map { PointJauge(t: $0.t, pct: $0.pct, remise: 54_000) }
    #expect(franchissementCinqHeures(tot, depart: depart(tot, 50_000)!, maintenant: 50_000) == nil)
  }

  @Test("DE6 — le niveau d'il y a une demi-heure se lit entre deux mesures de la même fenêtre")
  func de6() {
    let points = [PointJauge(t: 47_600, pct: 50, remise: 60_000), PointJauge(t: 48_000, pct: 90, remise: 30_000),
                  PointJauge(t: 48_800, pct: 60, remise: 60_000), PointJauge(t: 50_000, pct: 70, remise: 60_000)]
    let d = depart(points, 50_000)!
    #expect(franchissementCinqHeures(points, depart: d, maintenant: 50_000) == 53_600)
  }

  @Test("DE7 — une fenêtre ouverte depuis moins d'une demi-heure part de 0 à son ouverture")
  func de7() {
    let points = [PointJauge(t: 42_600, pct: 20, remise: 60_000)]
    let d = depart(points, 42_600)!
    #expect(franchissementCinqHeures(points, depart: d, maintenant: 42_600) == 45_000)
  }
}
