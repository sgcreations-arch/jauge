import Foundation
import os
import Testing
@testable import JaugeAppli
@testable import JaugeEtat

/// Conception 1.2 et 3.1 : ce que la barre et le panneau montrent d'un cycle à l'autre. La panne
/// d'origine : rien dans la barre — le menu n'existait que dans la sortie de `jauge-calcul`.
@MainActor @Suite("Modèle de l'appli") struct ModeleTests {
  func menu(_ barre: String, _ teinte: Teinte = .normale) -> Menu {
    Menu(barre: barre, teinteBarre: teinte, source: "mesuré à l'instant", estime: false, jauges: [], aujourdhui: "",
         resets: [], forfait: "", enCeMoment: [])
  }

  /// Un modèle dont les cycles rendent, dans l'ordre, ces résultats.
  func modele(_ resultats: [ResultatCycle]) -> Modele {
    let reste = OSAllocatedUnfairLock(initialState: resultats)
    return Modele {
      reste.withLock { r in r.isEmpty ? .refus("plus de résultat") : r.removeFirst() }
    }
  }

  @Test("MO1 — avant le premier cycle, « … » en gris ; après, la barre dit la semaine et sa teinte (la panne d'origine)")
  func mo1() async {
    let m = modele([.menu(menu("52 % → 81 %", .orange), alertes: [], evenements: [])])
    #expect(m.barre == ("…", .estimee))
    await m.rafraichir()
    #expect(m.barre == ("52 % → 81 %", .orange))
    #expect(m.menu?.barre == "52 % → 81 %" && m.refus == nil && m.cycles == 1)
  }

  @Test("MO2 — un refus efface les chiffres d'avant, dit sa raison, et la barre passe à « ! » ; le cycle suivant les rend")
  func mo2() async {
    let m = modele([.menu(menu("38 %"), alertes: ["relevé incomplet"], evenements: []), .refus("réglages refusés — x"),
                    .menu(menu("39 %"), alertes: [], evenements: [])])
    await m.rafraichir()
    #expect(m.alertes == ["relevé incomplet"])
    await m.rafraichir()
    #expect(m.menu == nil && m.refus == "réglages refusés — x" && m.alertes.isEmpty)
    #expect(m.barre == ("!", .orange))
    await m.rafraichir()
    #expect(m.menu?.barre == "39 %" && m.refus == nil)
    #expect(m.barre == ("39 %", .normale))
  }

  @Test("MO3 — les événements de la session : le plus récent d'abord, cinq au plus, gardés par les cycles sans événement")
  func mo3() async {
    let m = modele([.menu(menu("1 %"), alertes: [], evenements: ["a", "b"]),
                    .menu(menu("1 %"), alertes: [], evenements: []),
                    .menu(menu("1 %"), alertes: [], evenements: ["c", "d", "e", "f"])])
    await m.rafraichir()
    #expect(m.evenements == ["b", "a"])
    await m.rafraichir()
    #expect(m.evenements == ["b", "a"])
    await m.rafraichir()
    #expect(m.evenements == ["f", "e", "d", "c", "b"])
  }

  @Test("MO4 — demandé pendant un cycle, un rafraîchissement n'en lance pas un second en parallèle : un seul suit")
  func mo4() async throws {
    let compte = OSAllocatedUnfairLock(initialState: 0)
    let enMemeTemps = OSAllocatedUnfairLock(initialState: (courant: 0, max: 0))
    let m = Modele {
      compte.withLock { $0 += 1 }
      enMemeTemps.withLock { $0.courant += 1; $0.max = max($0.max, $0.courant) }
      try? await Task.sleep(for: .milliseconds(300))
      enMemeTemps.withLock { $0.courant -= 1 }
      return .refus("x")
    }
    let premier = Task { await m.rafraichir() }
    try await Task.sleep(for: .milliseconds(100))
    await m.rafraichir()
    await m.rafraichir()
    await m.rafraichir()
    await premier.value
    #expect(compte.withLock { $0 } == 2)
    #expect(enMemeTemps.withLock { $0.max } == 1)
    #expect(m.cycles == 2)
  }
}
