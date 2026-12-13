import Testing
@testable import JaugeMoteur

@Suite("Étalonnage") struct EtalonnageTests {
  @Test("ET1 — un bloc gonflé par l'usage hors de ce Mac ne déplace pas le taux")
  func et1() {
    // Six blocs à 0,2 point par unité de coût, un septième à 2 (usage hors de ce Mac).
    // Les moindres carrés donneraient (6 × 3 × 15 + 30 × 15) / (7 × 15²) ≈ 0,457.
    let b = Array(repeating: bloc(3, [.opus: 15]), count: 6) + [bloc(30, [.opus: 15])]
    let e = etalonner(b, familles: Famille.allCases, parametres: .proposes)
    guard case .etalonne(let tau, _, _, let n)? = e.taux[.opus] else {
      Issue.record("opus non étalonné : \(String(describing: e.taux[.opus]))")
      return
    }
    #expect(abs(tau - 0.2) < 1e-12)
    #expect(n == 7)
  }

  @Test("ET2 — trop peu de blocs : famille non étalonnée, et la raison est dite")
  func et2() {
    let e = etalonner(Array(repeating: bloc(3, [.opus: 15]), count: 4), familles: Famille.allCases, parametres: .proposes)
    #expect(e.taux[.opus] == .nonEtalonne(raison: "4 bloc(s) où opus domine, il en faut 5"))
    #expect(e.taux[.sonnet] == .nonEtalonne(raison: "0 bloc(s) où sonnet domine, il en faut 5"))
  }

  @Test("ET3 — un bloc mixte ne sert à aucune famille ; à 95 %, il sert à la famille dominante")
  func et3() {
    let mixtes = Array(repeating: bloc(3, [.opus: 5, .sonnet: 5]), count: 6)
    let dominants = Array(repeating: bloc(19, [.opus: 95, .sonnet: 5]), count: 5)
    let e = etalonner(mixtes + dominants, familles: Famille.allCases, parametres: .proposes)
    guard case .etalonne(let tau, _, _, let n)? = e.taux[.opus] else {
      Issue.record("opus non étalonné : \(String(describing: e.taux[.opus]))")
      return
    }
    #expect(n == 5)
    #expect(abs(tau - 0.19) < 1e-12)
    #expect(e.taux[.sonnet] == .nonEtalonne(raison: "0 bloc(s) où sonnet domine, il en faut 5"))
  }

  @Test("ET4 — le périmètre d'une jauge : toutes les familles, la sienne seule, ou inconnu")
  func et4() {
    #expect(familles(pourJauge: "semaine") == Famille.allCases)
    #expect(familles(pourJauge: "cinq_heures") == Famille.allCases)
    #expect(familles(pourJauge: "semaine_fable") == [.fable])
    #expect(familles(pourJauge: "semaine_opus") == [.opus])
    #expect(familles(pourJauge: "semaine_nouveau") == [])
    #expect(familles(pourJauge: "semaine_autre") == [])
    #expect(familles(pourJauge: "Monthly · all models") == [])
  }

  @Test("ET5 — un bloc sans consommation locale est compté à part et n'entre pas dans le taux")
  func et5() {
    let b = Array(repeating: bloc(3, [.opus: 15]), count: 5) + [bloc(3, [:]), bloc(4, [:])]
    let e = etalonner(b, familles: Famille.allCases, parametres: .proposes)
    #expect(e.blocs == 7)
    #expect(e.blocsSansConsommationLocale == 2)
    guard case .etalonne(_, _, _, let n)? = e.taux[.opus] else {
      Issue.record("opus non étalonné")
      return
    }
    #expect(n == 5)
  }

  @Test("ET6 — quantile pondéré : la plus petite valeur dont le poids cumulé atteint la part")
  func et6() {
    let egaux: [(valeur: Double, poids: Double)] = [(1, 1), (4, 1), (2, 1), (3, 1)]
    #expect(quantilePondere(egaux, 0.5) == 2)
    #expect(quantilePondere(egaux, 0.25) == 1)
    #expect(quantilePondere(egaux, 0.75) == 3)
    #expect(quantilePondere([(1, 1), (10, 3)], 0.5) == 10)
    #expect(quantilePondere([], 0.5) == nil)
    #expect(quantilePondere([(1, 0)], 0.5) == nil)
  }

  @Test("ET7 — un bloc se ferme dès 3 points gagnés, sans jamais enjamber deux fenêtres")
  func et7() {
    let tr = [
      Transition(t: 100, pct: 10, fenetre: 0), Transition(t: 200, pct: 11, fenetre: 0),
      Transition(t: 300, pct: 12, fenetre: 0), Transition(t: 400, pct: 13, fenetre: 0),
      Transition(t: 500, pct: 14, fenetre: 0), Transition(t: 600, pct: 1, fenetre: 1),
      Transition(t: 700, pct: 5, fenetre: 1),
    ]
    let c = Consommation([ReponseCoutee(t: 150, famille: .opus, cout: 2), ReponseCoutee(t: 650, famille: .opus, cout: 1)])
    #expect(blocs(tr, consommation: c, seuilPoints: 3) == [
      Bloc(debut: 100, fin: 400, hausse: 3, couts: [.opus: 2]),
      Bloc(debut: 600, fin: 700, hausse: 4, couts: [.opus: 1]),
    ])
  }

  @Test("ET8 — la fourchette va du 1er au 3e quartile des rapports")
  func et8() {
    let b = (1...5).map { bloc(Double($0), [.opus: 10]) }
    let e = etalonner(b, familles: [.opus], parametres: .proposes)
    guard case .etalonne(let tau, let bas, let haut, _)? = e.taux[.opus] else {
      Issue.record("opus non étalonné")
      return
    }
    #expect(abs(tau - 0.3) < 1e-12)
    #expect(abs(bas - 0.2) < 1e-12)
    #expect(abs(haut - 0.4) < 1e-12)
  }
}
