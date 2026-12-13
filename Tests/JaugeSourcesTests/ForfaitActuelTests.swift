import Foundation
import Testing
@testable import JaugeSources

@Suite("Forfait actuel") struct ForfaitActuelTests {
  func mesure(_ t: String, forfait: String?) -> String {
    let f = forfait.map { #","forfait":""# + $0 + #"""# } ?? ""
    return #"{"t":""# + t + #"","etat":"ok","jauges":[{"libelle":"Weekly · all models","pct":10,"remise":"2026-12-09T00:00:00Z"}]"# + f + "}"
  }

  @Test("FO1 — le forfait actuel est celui de la mesure la plus récente qui en nomme un ; aucune ⇒ inconnu")
  func fo1() throws {
    let d = try dossierTemporaire()
    let cache = try cacheNeuf(d)
    #expect(try cache.forfaitActuel() == nil)
    // Valeurs inventées ; une mesure sans forfait, plus récente, ne l'efface pas.
    for (t, f) in [("2026-12-06T10:00:00Z", "Petit"), ("2026-12-06T12:00:00Z", "Grand"), ("2026-12-06T13:00:00Z", nil)] {
      try cache.enregistrer(try #require(lireLigneMesure(Data(mesure(t, forfait: f).utf8))))
    }
    #expect(try cache.forfaitActuel() == "Grand")
  }
}
