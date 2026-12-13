import Testing
import JaugeMoteur
@testable import JaugeSources

@Suite("Relevés de l'app comme points de jauge") struct RelevesJaugeTests {
  @Test("EX5 — les relevés de l'app sont des points sans remise ; une valeur absente n'en est pas un")
  func ex5() throws {
    let cache = try cacheNeuf(try dossierTemporaire())
    try cache.base.requete("INSERT INTO releves (t, cinq_heures, semaine) VALUES (?, ?, ?)", [.reel(1000), .reel(5), .reel(8)])
    try cache.base.requete("INSERT INTO releves (t, cinq_heures, semaine) VALUES (?, ?, ?)", [.reel(2000), .nul, .reel(21)])
    #expect(try cache.relevesJauge(cle: "semaine") == [PointJauge(t: 1000, pct: 8, remise: nil), PointJauge(t: 2000, pct: 21, remise: nil)])
    #expect(try cache.relevesJauge(cle: "cinq_heures") == [PointJauge(t: 1000, pct: 5, remise: nil)])
    #expect(try cache.relevesJauge(cle: "semaine_fable") == [])
  }
}
