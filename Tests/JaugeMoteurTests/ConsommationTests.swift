import Testing
@testable import JaugeMoteur

@Suite("Consommation") struct ConsommationTests {
  let reponses = [
    ReponseCoutee(t: 10, famille: .opus, cout: 5), ReponseCoutee(t: 20, famille: .opus, cout: 7),
    ReponseCoutee(t: 20, famille: .haiku, cout: 1), ReponseCoutee(t: 30, famille: .opus, cout: 11),
  ]

  @Test("CO1 — un intervalle ne compte que ses réponses : début compris, fin exclue")
  func co1() {
    let c = Consommation(reponses)
    #expect(c.couts(de: 10, a: 30) == [.opus: 12, .haiku: 1])
    #expect(c.couts(de: 10, a: 30.5) == [.opus: 23, .haiku: 1])
    #expect(c.couts(de: 0, a: 10) == [:])
    #expect(c.couts(de: 20, a: 20) == [:])
  }

  @Test("CO2 — les réponses peuvent arriver dans le désordre")
  func co2() {
    let c = Consommation(Array(reponses.reversed()))
    #expect(c.couts(de: 10, a: 30) == [.opus: 12, .haiku: 1])
    #expect(c.couts(de: 10, a: 30.5) == [.opus: 23, .haiku: 1])
  }

  @Test("CO3 — une famille sans coût dans l'intervalle n'y figure pas")
  func co3() {
    let c = Consommation(reponses)
    #expect(c.couts(de: 25, a: 35) == [.opus: 11])
    #expect(c.couts(de: 31, a: 40) == [:])
  }

  @Test("CO4 — sur 10 000 réponses, la lecture cumulée égale la somme directe")
  func co4() {
    var graine: UInt64 = 42
    func hasard() -> Double {
      graine = graine &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(graine >> 11) / Double(UInt64(1) << 53)
    }
    let familles = Famille.allCases
    var tirees: [ReponseCoutee] = []
    for _ in 0..<10_000 {
      let t = (hasard() * 1_000_000).rounded()
      let f = familles[Int(hasard() * 5) % 5]
      tirees.append(ReponseCoutee(t: t, famille: f, cout: hasard() * 1000))
    }
    let c = Consommation(tirees)
    for _ in 0..<50 {
      let a = hasard() * 1_000_000, b = hasard() * 1_000_000
      let (de, fin) = (min(a, b), max(a, b))
      let obtenu = c.couts(de: de, a: fin)
      for f in familles {
        let attendu = tirees.filter { $0.famille == f && $0.t >= de && $0.t < fin }.reduce(0.0) { $0 + $1.cout }
        #expect(abs((obtenu[f] ?? 0) - attendu) <= 1e-6 * max(1, attendu))
      }
    }
  }
}
