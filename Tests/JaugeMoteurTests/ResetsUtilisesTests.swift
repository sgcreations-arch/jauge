import Testing
@testable import JaugeMoteur

@Suite("Reset gratuit : complet ou Fable") struct ResetsUtilisesTests {
  let p = ParametresReset.proposes
  /// Mercredi 9 décembre 2026, 01:00 à Paris : la remise annoncée des jauges hebdomadaires.
  let remise = instant("2026-12-09T00:00:00Z")
  let jour = 86_400.0
  var t: Double { remise - 3 * jour }
  /// La remise annoncée de la jauge 5 h, trois heures plus tard.
  var remise5h: Double { t + 3 * 3600 }

  /// Une mesure du module : les trois jauges au même instant.
  struct Mesure {
    let t: Double
    let semaine: Double
    let fable: Double
    let cinq: Double
  }

  func points(_ m: [Mesure], _ niveau: (Mesure) -> Double, remise r: Double) -> [PointJauge] {
    m.map { PointJauge(t: $0.t, pct: niveau($0), remise: r) }
  }

  func resets(_ m: [Mesure]) -> [ResetUtilise] {
    let s = points(m, \.semaine, remise: remise), f = points(m, \.fable, remise: remise), c = points(m, \.cinq, remise: remise5h)
    let baisses = detecterBaisses(s, cle: "semaine", ancre: remise, parametres: p).baisses
      + detecterBaisses(f, cle: "semaine_fable", ancre: remise, parametres: p).baisses
      + detecterBaisses(c, cle: "cinq_heures", ancre: nil, parametres: p).baisses
    return resetsUtilises(baisses, semaine: s, fable: f, parametres: p)
  }

  @Test("RF1 — un reset Fable fait baisser la jauge semaine sans la remettre à zéro : il retire un reset Fable, jamais le complet")
  func rf1() {
    let r = resets([Mesure(t: t, semaine: 60, fable: 40, cinq: 80), Mesure(t: t + 300, semaine: 45, fable: 0, cinq: 0)])
    #expect(r.count == 1)
    #expect(r.first?.attribution == .sorte(.fable))
    #expect(r.first?.baisses.map(\.cle).sorted() == ["cinq_heures", "semaine", "semaine_fable"])
    let complet = ResetDeclare(sorte: .complet, expiration: t + jour), fable = ResetDeclare(sorte: .fable, expiration: t + 5 * jour)
    let (reste, retraits) = retirerDeLaReserve(r, reserve: [complet, fable])
    #expect(retraits.map(\.retire) == [fable])
    #expect(reste == [complet])
  }

  @Test("RF2 — la jauge semaine retombe à zéro et Fable était à zéro : reset complet")
  func rf2() {
    let r = resets([Mesure(t: t, semaine: 60, fable: 0, cinq: 80), Mesure(t: t + 300, semaine: 0, fable: 0, cinq: 80)])
    #expect(r.map(\.attribution) == [.sorte(.complet)])
    #expect(r.first?.baisses.map(\.cle) == ["semaine"])
    #expect(r.first?.debut == t && r.first?.fin == t + 300)
  }

  @Test("RF3 — la limite de 5 h rechargée avant sa remise, la jauge semaine intacte : reset Fable, son seul effet visible sans Fable")
  func rf3() {
    let r = resets([Mesure(t: t, semaine: 25, fable: 0, cinq: 95), Mesure(t: t + 300, semaine: 25, fable: 0, cinq: 0)])
    #expect(r.map(\.attribution) == [.sorte(.fable)])
    #expect(r.first?.baisses.map(\.cle) == ["cinq_heures"])
  }

  @Test("RF4 — quand la jauge semaine ne permet pas de trancher, la sorte est indéterminée et la raison dite")
  func rf4() {
    #expect(resets([Mesure(t: t, semaine: 60, fable: 30, cinq: 80), Mesure(t: t + 300, semaine: 0, fable: 0, cinq: 0)]).map(\.attribution)
      == [.indeterminee(raison: "la jauge semaine est retombée à zéro et Fable était à 30 % : reset complet, ou reset Fable si toute la semaine était du Fable")])
    #expect(resets([Mesure(t: t, semaine: 5, fable: 0, cinq: 80), Mesure(t: t + 300, semaine: 0, fable: 0, cinq: 0)]).map(\.attribution)
      == [.indeterminee(raison: "la jauge semaine était à 5 % : trop bas pour distinguer un reset complet d'un reset Fable")])
    // La jauge 5 h baisse entre deux mesures, mais la jauge semaine n'est mesurée qu'une heure avant et une heure après.
    let cinq = [PointJauge(t: t, pct: 80, remise: remise5h), PointJauge(t: t + 300, pct: 0, remise: remise5h)]
    let espacee = [PointJauge(t: t - 3600, pct: 25, remise: remise), PointJauge(t: t + 3600, pct: 0, remise: remise)]
    let baisse = detecterBaisses(cinq, cle: "cinq_heures", ancre: nil, parametres: p).baisses
    #expect(resetsUtilises(baisse, semaine: espacee, fable: [], parametres: p).map(\.attribution)
      == [.indeterminee(raison: "les mesures de la jauge semaine qui l'entourent sont à 120 min l'une de l'autre")])
    #expect(resetsUtilises(baisse, semaine: [espacee[0]], fable: [], parametres: p).map(\.attribution)
      == [.indeterminee(raison: "aucune mesure de la jauge semaine de part et d'autre")])
  }

  @Test("RF5 — des baisses au même moment font un seul reset ; à des moments différents, plusieurs")
  func rf5() {
    let m = [Mesure(t: t, semaine: 30, fable: 0, cinq: 90), Mesure(t: t + 300, semaine: 30, fable: 0, cinq: 0),
             Mesure(t: t + 600, semaine: 30, fable: 0, cinq: 50), Mesure(t: t + 900, semaine: 30, fable: 0, cinq: 0)]
    let r = resets(m)
    #expect(r.map(\.debut) == [t, t + 600])
    #expect(r.map(\.attribution) == [.sorte(.fable), .sorte(.fable)])
    // Données dans le désordre : le regroupement suit le temps.
    #expect(resetsUtilises(r.flatMap(\.baisses).reversed(), semaine: [], fable: [], parametres: p).map(\.debut) == [t, t + 600])
    // Une baisse de la jauge semaine entre deux mesures à une heure d'écart, et une de la jauge 5 h au
    // milieu : un seul reset, situé là où les deux intervalles se recouvrent.
    let large = BaisseHorsRemise(cle: "semaine", avant: PointJauge(t: t, pct: 40, remise: remise),
                                 apres: PointJauge(t: t + 3600, pct: 0, remise: remise), hypothese: .confirmee)
    let etroite = BaisseHorsRemise(cle: "cinq_heures", avant: PointJauge(t: t + 1200, pct: 90, remise: remise5h),
                                   apres: PointJauge(t: t + 1500, pct: 0, remise: remise5h), hypothese: .confirmee)
    let un = resetsUtilises([etroite, large], semaine: [large.avant, large.apres], fable: [], parametres: p)
    #expect(un.map(\.debut) == [t + 1200])
    #expect(un.map(\.fin) == [t + 1500])
    #expect(un.map(\.baisses.count) == [2])
  }

  @Test("RF6 — jauge 5 h : une baisse à sa remise est normale, une baisse sans remise connue n'est pas jugée")
  func rf6() {
    let normale = [PointJauge(t: t, pct: 80, remise: remise5h), PointJauge(t: remise5h + 60, pct: 0, remise: remise5h + 5 * 3600)]
    #expect(detecterBaisses(normale, cle: "cinq_heures", ancre: nil, parametres: p) == Detection(baisses: [], baissesNormales: 1, nonJugees: 0))
    let releves = [PointJauge(t: t, pct: 80, remise: nil), PointJauge(t: t + 300, pct: 0, remise: nil)]
    #expect(detecterBaisses(releves, cle: "cinq_heures", ancre: nil, parametres: p) == Detection(baisses: [], baissesNormales: 0, nonJugees: 1))
    // Rechargée : la remise annoncée peut changer, et c'est nommé.
    let rechargee = [PointJauge(t: t, pct: 80, remise: remise5h), PointJauge(t: t + 300, pct: 0, remise: t + 300 + 5 * 3600)]
    #expect(detecterBaisses(rechargee, cle: "cinq_heures", ancre: nil, parametres: p).baisses.map(\.hypothese)
      == [.infirmee(avant: remise5h, apres: t + 300 + 5 * 3600)])
  }
}
