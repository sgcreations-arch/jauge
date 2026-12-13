import Testing
@testable import JaugeMoteur

@Suite("Semaines passées") struct SemainesTests {
  let remise = instant("2026-12-08T23:59:59Z")
  let jour = 86_400.0
  let tout = Famille.allCases
  var debut1: Double { remise - 2 * dureeSemaine }
  var fin1: Double { remise - dureeSemaine }

  func semaine(_ points: [PointJauge], _ c: Consommation) -> Semaine? {
    semainesPassees(points, remise: remise, consommation: c, familles: tout, toleranceFin: 6 * 3600).first
  }

  @Test("SE1 — une semaine passée se lit dans ses mesures : ce que ce Mac ne voit pas y est compté")
  func se1() {
    // Mesurée de 5 à 20 %, quand ce Mac n'a consommé que 10 unités, toutes au jour 2.
    let p = mesures(semaine: 1, [(1, 5), (3, 15), (6.95, 20)], remise: remise)
    let c = Consommation([ReponseCoutee(t: debut1 + 2 * jour, famille: .opus, cout: 10)])
    let w = semaine(p, c)
    #expect(w?.finConnue == .mesuree)
    #expect(w?.consomme(a: debut1, consommation: c, familles: tout) == 0)
    #expect(w?.consomme(a: debut1 + 3 * jour, consommation: c, familles: tout) == 15)
    #expect(w?.consomme(a: fin1, consommation: c, familles: tout) == 20)
  }

  @Test("SE2 — entre deux mesures, la hausse suit la consommation de ce Mac ; sans elle, le temps")
  func se2() {
    let p = mesures(semaine: 1, [(1, 5), (3, 15), (6.95, 20)], remise: remise)
    let c = Consommation([ReponseCoutee(t: debut1 + 2 * jour, famille: .opus, cout: 10)])
    let w = semaine(p, c)
    #expect(w?.consomme(a: debut1 + 0.5 * jour, consommation: c, familles: tout) == 2.5)
    #expect(w?.consomme(a: debut1 + 1.5 * jour, consommation: c, familles: tout) == 5)
    #expect(w?.consomme(a: debut1 + 2.5 * jour, consommation: c, familles: tout) == 15)
  }

  @Test("SE3 — une baisse en cours de semaine (reset gratuit) ne retire rien du consommé")
  func se3() {
    let p = [10.0, 30, 0, 5].enumerated().map { PointJauge(t: 1000 + Double($0.offset), pct: $0.element, remise: nil) }
    #expect(consommeCumule(p, depuis: 1000).map(\.consomme) == [10, 30, 30, 35])
    #expect(consommeCumule(p, depuis: 1002).map(\.consomme) == [0, 5])
  }

  @Test("SE4 — la fin d'une semaine : mesurée près de la remise, estimée au rythme de la semaine, sinon inconnue")
  func se4() {
    let c = Consommation([ReponseCoutee(t: debut1 + jour, famille: .opus, cout: 10),
                          ReponseCoutee(t: debut1 + 5 * jour, famille: .opus, cout: 3)])
    // 20 points pour 10 unités avant la dernière mesure : 2 points par unité, prolongés sur les 3 d'après.
    let estimee = semaine(mesures(semaine: 1, [(2, 20)], remise: remise), c)
    #expect(estimee?.finConnue == .estimee)
    #expect(estimee?.rythme == 2)
    #expect(estimee?.consomme(a: fin1, consommation: c, familles: tout) == 26)
    // Rien consommé ici avant la mesure : aucun rythme ; la fin, loin, reste inconnue.
    let inconnue = semaine(mesures(semaine: 1, [(0.5, 4)], remise: remise), c)
    #expect(inconnue?.finConnue == .inconnue)
    #expect(inconnue?.exploitable == false)
    #expect(inconnue?.consomme(a: fin1, consommation: c, familles: tout) == nil)
  }

  @Test("SE5 — semaines alignées sur la remise actuelle : un point au début d'une semaine lui appartient ; la semaine en cours n'est pas passée")
  func se5() {
    let p = [PointJauge(t: debut1, pct: 1, remise: nil), PointJauge(t: fin1 - 1, pct: 2, remise: nil),
             PointJauge(t: fin1, pct: 3, remise: remise), PointJauge(t: debut1 - 1, pct: 9, remise: nil)]
    let s = semainesPassees(p, remise: remise, consommation: Consommation([]), familles: tout, toleranceFin: 6 * 3600)
    #expect(s.map(\.debut) == [debut1, debut1 - dureeSemaine])
    #expect(s.first?.reperes.map(\.consomme) == [0, 1, 2])
  }
}
