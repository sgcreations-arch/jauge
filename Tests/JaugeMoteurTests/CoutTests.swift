import Testing
@testable import JaugeMoteur

@Suite("Familles et coût") struct CoutTests {
  @Test("FA1 — le coût suit les poids de la conception, la lecture en cache au dixième")
  func fa1() {
    let j = Jetons(entree: 1000, sortie: 100, lectureCache: 10_000, ecritureCache: 300, ecriture5m: 100, ecriture1h: 200)
    // 1000 × 1 + 100 × 5 + 10 000 × 0,1 + 100 × 1,25 + 200 × 2
    #expect(j.cout == 3025)
    #expect(j.ecritureNonRepartie == false)
  }

  @Test("FA2 — la famille se lit dans le nom du modèle, majuscules comprises ; l'inconnu est « autre »")
  func fa2() {
    #expect(famille(deModele: "claude-opus-5-5") == .opus)
    #expect(famille(deModele: "claude-opus-4-8") == .opus)
    #expect(famille(deModele: "claude-sonnet-5") == .sonnet)
    #expect(famille(deModele: "claude-haiku-4-5-20251001") == .haiku)
    #expect(famille(deModele: "claude-fable-5-2") == .fable)
    #expect(famille(deModele: "Claude-OPUS-6") == .opus)
    #expect(famille(deModele: "modele-futur") == .autre)
  }

  @Test("FA3 — une écriture en cache non répartie compte au poids 5 min, et se signale")
  func fa3() {
    let j = Jetons(entree: 0, sortie: 0, lectureCache: 0, ecritureCache: 400, ecriture5m: nil, ecriture1h: nil)
    #expect(j.cout == 500)
    #expect(j.ecritureNonRepartie)
    let vide = Jetons(entree: 1, sortie: 0, lectureCache: 0, ecritureCache: 0, ecriture5m: nil, ecriture1h: nil)
    #expect(vide.ecritureNonRepartie == false)
    #expect(vide.cout == 1)
  }

  @Test("FA4 — les familles ont un ordre fixe, celui de la conception")
  func fa4() {
    #expect(Famille.allCases == [.opus, .sonnet, .haiku, .fable, .autre])
    #expect([Famille.autre, .haiku, .opus].sorted() == [.opus, .haiku, .autre])
  }
}
