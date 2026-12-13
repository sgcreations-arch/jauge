import Testing
@testable import JaugeMoteur

@Suite("Transitions") struct TransitionsTests {
  /// Une remise à zéro inventée, avec les millisecondes que donne get_usage.
  let r = 1_765_238_399.358

  func p(_ t: Double, _ pct: Double, _ remise: Double?) -> PointJauge { PointJauge(t: t, pct: pct, remise: remise) }

  @Test("TS1 — plusieurs sessions mesurent : un point gagné fait une transition, une seule")
  func ts1() {
    let points = [p(100, 18, r), p(101, 18, r), p(200, 19, r), p(200.5, 19, r), p(300, 19, r), p(400, 20, r)]
    #expect(transitions(points, toleranceRemise: 120) == [
      Transition(t: 200, pct: 19, fenetre: 0), Transition(t: 400, pct: 20, fenetre: 0),
    ])
  }

  @Test("TS2 — une nouvelle remise ouvre une fenêtre, même plus haut que la précédente, et son premier point n'est pas une transition")
  func ts2() {
    // Fenêtre 5 h peu utilisée (2 → 3 %), puis la suivante vue pour la première fois à 5 % :
    // sans la remise, 3 → 5 passerait pour une transition de la même fenêtre.
    let points = [p(100, 2, r), p(200, 3, r), p(300, 5, r + 18_000), p(400, 6, r + 18_000)]
    #expect(transitions(points, toleranceRemise: 120) == [
      Transition(t: 200, pct: 3, fenetre: 0), Transition(t: 400, pct: 6, fenetre: 1),
    ])
  }

  @Test("TS3 — une baisse ouvre une fenêtre, même sans changement de remise (reset gratuit)")
  func ts3() {
    let points = [p(100, 60, r), p(200, 61, r), p(300, 0, r), p(400, 1, r)]
    #expect(transitions(points, toleranceRemise: 120) == [
      Transition(t: 200, pct: 61, fenetre: 0), Transition(t: 400, pct: 1, fenetre: 1),
    ])
  }

  @Test("TS4 — une remise qui flotte de quelques millisecondes ne coupe pas la fenêtre")
  func ts4() {
    let points = [p(100, 10, r), p(200, 11, r + 0.358), p(300, 12, r - 0.5)]
    #expect(transitions(points, toleranceRemise: 120) == [
      Transition(t: 200, pct: 11, fenetre: 0), Transition(t: 300, pct: 12, fenetre: 0),
    ])
  }

  @Test("TS5 — les points sont triés avant tout")
  func ts5() {
    let points = [p(400, 20, r), p(200.5, 19, r), p(100, 18, r), p(300, 19, r), p(200, 19, r), p(101, 18, r)]
    #expect(transitions(points, toleranceRemise: 120) == [
      Transition(t: 200, pct: 19, fenetre: 0), Transition(t: 400, pct: 20, fenetre: 0),
    ])
  }

  @Test("TS6 — plusieurs points gagnés d'un coup font une seule transition")
  func ts6() {
    #expect(transitions([p(100, 45, r), p(200, 47, r)], toleranceRemise: 120) == [Transition(t: 200, pct: 47, fenetre: 0)])
  }

  @Test("TS7 — une remise qui apparaît en cours de fenêtre devient celle de la fenêtre")
  func ts7() {
    let points = [p(100, 5, nil), p(200, 6, r), p(300, 7, r + 18_000)]
    #expect(transitions(points, toleranceRemise: 120) == [Transition(t: 200, pct: 6, fenetre: 0)])
  }
}
