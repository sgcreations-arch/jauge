import Testing
@testable import JaugeMoteur

@Suite("Reset gratuit : baisses hors remise") struct ResetTests {
  let p = ParametresReset.proposes
  /// Mercredi 9 décembre 2026, 01:00 à Paris : la remise annoncée.
  let remise = instant("2026-12-09T00:00:00Z")
  let jour = 86_400.0

  func point(_ t: Double, _ pct: Double, remise r: Double?) -> PointJauge { PointJauge(t: t, pct: pct, remise: r) }

  @Test("RS1 — une baisse de 10 points avant la remise annoncée est une baisse hors remise, la remise n'a pas bougé")
  func rs1() {
    let a = point(remise - 3 * jour, 60, remise: remise), b = point(remise - 3 * jour + 300, 50, remise: remise)
    let d = detecterBaisses([b, a], cle: "semaine", ancre: remise, parametres: p)
    #expect(d.baisses == [BaisseHorsRemise(cle: "semaine", avant: a, apres: b, hypothese: .confirmee)])
    #expect(d.baissesNormales == 0)
  }

  @Test("RS2 — une baisse qui enjambe la remise annoncée est la remise normale")
  func rs2() {
    let d = detecterBaisses([point(remise - 600, 70, remise: remise), point(remise + 600, 0, remise: remise + dureeSemaine)],
                           cle: "semaine", ancre: remise, parametres: p)
    #expect(d.baisses.isEmpty)
    #expect(d.baissesNormales == 1)
  }

  @Test("RS3 — 9 points de baisse ne sont rien, 10 en sont une")
  func rs3() {
    let t = remise - 2 * jour
    #expect(detecterBaisses([point(t, 40, remise: remise), point(t + 60, 31, remise: remise)], cle: "semaine", ancre: remise, parametres: p)
      == Detection(baisses: [], baissesNormales: 0, nonJugees: 0))
    #expect(detecterBaisses([point(t, 40, remise: remise), point(t + 60, 30, remise: remise)], cle: "semaine", ancre: remise, parametres: p)
      .baisses.count == 1)
  }

  @Test("RS4 — relevés sans remise : la remise normale est l'ancre à un nombre entier de semaines près")
  func rs4() {
    // Remise normale du mercredi 2 décembre : enjambée, donc normale.
    let normale = [point(remise - dureeSemaine - jour, 30, remise: nil), point(remise - dureeSemaine + jour, 2, remise: nil)]
    #expect(detecterBaisses(normale, cle: "semaine", ancre: remise, parametres: p) == Detection(baisses: [], baissesNormales: 1, nonJugees: 0))
    // Entre jeudi et samedi de la semaine d'avant : aucune remise normale entre les deux relevés.
    let a = point(remise - dureeSemaine + jour, 40, remise: nil), b = point(remise - dureeSemaine + 3 * jour, 5, remise: nil)
    #expect(detecterBaisses([a, b], cle: "semaine", ancre: remise, parametres: p).baisses
      == [BaisseHorsRemise(cle: "semaine", avant: a, apres: b, hypothese: .nonVerifiable(raison: "remise à zéro inconnue sur la mesure d'avant"))])
  }

  @Test("RS5 — une remise déplacée est nommée ; une seconde d'écart n'en est pas une")
  func rs5() {
    let t = remise - 4 * jour
    let deplacee = detecterBaisses([point(t, 80, remise: remise), point(t + 60, 0, remise: t + dureeSemaine)],
                                  cle: "semaine", ancre: remise, parametres: p)
    #expect(deplacee.baisses.map(\.hypothese) == [.infirmee(avant: remise, apres: t + dureeSemaine)])
    let tremblee = detecterBaisses([point(t, 80, remise: remise), point(t + 60, 0, remise: remise - 1)],
                                  cle: "semaine", ancre: remise, parametres: p)
    #expect(tremblee.baisses.map(\.hypothese) == [.confirmee])
    let apres = detecterBaisses([point(t, 80, remise: remise), point(t + 60, 0, remise: nil)], cle: "semaine", ancre: remise, parametres: p)
    #expect(apres.baisses.map(\.hypothese) == [.nonVerifiable(raison: "remise à zéro inconnue sur la mesure d'après")])
  }

  func utilise(_ sorte: SorteReset?, _ t: Double) -> ResetUtilise {
    let b = BaisseHorsRemise(cle: "semaine", avant: point(t, 50, remise: remise), apres: point(t + 60, 0, remise: remise), hypothese: .confirmee)
    return ResetUtilise(debut: t, fin: t + 60, baisses: [b],
                        attribution: sorte.map { .sorte($0) } ?? .indeterminee(raison: "pour le test"))
  }

  @Test("RS6 — un reset utilisé retire celui de la même sorte qui expire le premier, encore valable à cet instant")
  func rs6() {
    let t = remise - 3 * jour
    let expire = ResetDeclare(sorte: .complet, expiration: t - jour)
    let premier = ResetDeclare(sorte: .complet, expiration: t + jour)
    let second = ResetDeclare(sorte: .complet, expiration: t + 5 * jour)
    let fable = ResetDeclare(sorte: .fable, expiration: t)
    let (reste, retraits) = retirerDeLaReserve([utilise(.complet, t)], reserve: [second, fable, expire, premier])
    #expect(retraits == [Retrait(reset: utilise(.complet, t), retire: premier)])
    #expect(reste == [second, fable, expire])
  }

  @Test("RS7 — sans reset déclaré qui corresponde, ou de sorte indéterminée, c'est dit et rien n'est retiré ; deux resets en retirent deux")
  func rs7() {
    let t = remise - 3 * jour
    let fable = ResetDeclare(sorte: .fable, expiration: t + jour)
    let (reste, retraits) = retirerDeLaReserve([utilise(.complet, t)], reserve: [fable])
    #expect(retraits == [Retrait(reset: utilise(.complet, t), retire: nil)])
    #expect(reste == [fable])
    let complet = ResetDeclare(sorte: .complet, expiration: t + jour)
    let flou = retirerDeLaReserve([utilise(nil, t)], reserve: [complet, fable])
    #expect(flou.retraits == [Retrait(reset: utilise(nil, t), retire: nil)])
    #expect(flou.reste == [complet, fable])
    // a expire entre les deux resets : seul le premier peut l'avoir consommé.
    let a = ResetDeclare(sorte: .complet, expiration: t + 1800), b = ResetDeclare(sorte: .complet, expiration: t + 2 * jour)
    let deux = retirerDeLaReserve([utilise(.complet, t + 3600), utilise(.complet, t)], reserve: [b, a])
    #expect(deux.retraits.map(\.retire) == [a, b])
    #expect(deux.reste.isEmpty)
  }
}
