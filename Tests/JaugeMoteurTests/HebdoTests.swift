import Testing
@testable import JaugeMoteur

@Suite("Prévision d'une jauge hebdomadaire, de bout en bout") struct HebdoTests {
  let remise = instant("2026-12-08T23:59:59Z")
  let jour = 86_400.0
  let tout = Famille.allCases
  let vide = Consommation([])
  var debut: Double { remise - dureeSemaine }

  @Test("HE1 — module et relevés ensemble : la remise vient de la mesure qui l'annonce, le consommé survit au reset gratuit")
  func he1() {
    // Semaine passée relevée par l'app ; cette semaine : 8, puis 0 (reset gratuit), puis 2, et
    // enfin un relevé de l'app, sans remise, qui est la mesure la plus récente.
    let points = mesures(semaine: 1, [(2, 10), (6.95, 40)], remise: remise) + [
      PointJauge(t: debut + 2 * jour - 600, pct: 8, remise: remise), PointJauge(t: debut + 2 * jour - 300, pct: 0, remise: remise),
      PointJauge(t: debut + 2 * jour - 120, pct: 2, remise: remise), PointJauge(t: debut + 2 * jour - 60, pct: 2, remise: nil),
    ]
    guard let e = etatHebdo(points, maintenant: debut + 2 * jour, consommation: vide, familles: tout,
                            etalonnage: nil, parametres: .proposes) else { Issue.record("aucun état"); return }
    #expect(e.remise == remise)
    #expect(e.depart.niveau == 2)
    #expect(e.consomme == 10)
    #expect(e.passees.count == 1)
    guard case .prevue(let p) = e.prevision else { Issue.record("\(e.prevision)"); return }
    #expect(p.median == 32)
  }

  @Test("HE2 — aucune mesure n'annonce de remise : pas de prévision, et c'est dit")
  func he2() {
    let e = etatHebdo([PointJauge(t: 1000, pct: 5, remise: nil)], maintenant: 1060, consommation: vide, familles: tout,
                      etalonnage: nil, parametres: .proposes)
    #expect(e?.remise == nil)
    #expect(e?.prevision == .impossible(raison: "remise à zéro inconnue : aucune date n'est inventée"))
  }

  @Test("HE3 — le rejeu ne prévoit une semaine qu'avec les semaines qui la précèdent")
  func he3() {
    let s = semainesPassees(mesures(semaine: 1, [(3, 30), (6.95, 50)], remise: remise) + mesures(semaine: 2, [(3, 10), (6.95, 20)], remise: remise),
                            remise: remise, consommation: vide, familles: tout, toleranceFin: 6 * 3600)
    let r = rejouer(s, consommation: vide, familles: tout, parametres: .proposes)
    #expect(r.count == 6)
    #expect(Set(r.map(\.semaine)) == [remise - 2 * dureeSemaine])
    #expect(r.allSatisfy { $0.reel == 50 })
    // Au jour 3 : 30 consommés, contre 10 la semaine d'avant, dont le reste (10) passe au rythme √(31/11).
    let jour3 = r.first { $0.jour == 3 }
    #expect(abs((jour3?.prevue.median ?? 0) - (30 + 10 * (31.0 / 11).squareRoot())) < 1e-9)
  }
}
