import Testing
@testable import JaugeMoteur

@Suite("Jours de la semaine") struct JoursTests {
  let tout = Famille.allCases
  let paris = calendrierParis()
  /// Remise mercredi 16 décembre 2026, 1 h à Paris ; la semaine a commencé le 9 à 1 h.
  let remise = instant("2026-12-16T00:00:00Z")
  var debut: Double { remise - dureeSemaine }

  func jours(_ points: [PointJauge], maintenant: Double, passees: [Semaine] = [], consommation: Consommation = Consommation([])) -> [JourSemaine] {
    joursDeLaSemaine(points, remise: remise, maintenant: maintenant, passees: passees, consommation: consommation,
                     familles: tout, calendrier: paris, heureDebutJour: 4)
  }

  @Test("JO1 — une journée par jour, de 4 h à 4 h, la première entamée à la remise")
  func jo1() {
    let j = jours([], maintenant: debut + 3600)
    #expect(j.count == 8)
    #expect(j[0].debut == debut)
    #expect(j[0].fin == instant("2026-12-09T03:00:00Z"))
    #expect(j[7].fin == remise)
    #expect(j.map(\.jourSemaine) == [2, 3, 4, 5, 6, 0, 1, 2])
  }

  @Test("JO2 — le consommé d'un jour entre deux mesures, le jour en cours jusqu'à maintenant, les jours à venir sans chiffre")
  func jo2() {
    // Mesures : 10 % jeudi 10 à 4 h, 25 % vendredi 11 à 4 h ; aucune consommation locale : en ligne droite.
    let p = [PointJauge(t: instant("2026-12-10T03:00:00Z"), pct: 10, remise: remise),
             PointJauge(t: instant("2026-12-11T03:00:00Z"), pct: 25, remise: remise)]
    let j = jours(p, maintenant: instant("2026-12-11T03:00:00Z"))
    #expect(j[2].points == 15)
    #expect(j[2].enCours == false && j[2].aVenir == false)
    #expect(j[3].aVenir && j[3].points == nil)
    // Vendredi 11 à 15 h : la journée du vendredi est en cours, celle du jeudi est close.
    let midi = jours(p, maintenant: instant("2026-12-11T14:00:00Z"))
    #expect(midi[3].enCours && !midi[3].aVenir && midi[3].points == 0)
    #expect(!midi[2].enCours)
  }

  @Test("JO3 — un reset gratuit ne retire rien de ce qui a été consommé")
  func jo3() {
    let p = [PointJauge(t: instant("2026-12-10T03:00:00Z"), pct: 0, remise: remise),
             PointJauge(t: instant("2026-12-10T09:00:00Z"), pct: 40, remise: remise),
             PointJauge(t: instant("2026-12-10T10:00:00Z"), pct: 0, remise: remise),
             PointJauge(t: instant("2026-12-11T03:00:00Z"), pct: 5, remise: remise)]
    let j = jours(p, maintenant: instant("2026-12-11T03:00:00Z"))
    #expect(j[2].points == 45)
  }

  @Test("JO4 — le jour habituel : la moyenne du même créneau sur les semaines dont la fin est connue")
  func jo4() {
    let s1 = Semaine(debut: debut - dureeSemaine, fin: debut,
                     reperes: [Repere(t: debut - dureeSemaine, consomme: 0), Repere(t: debut, consomme: 70)],
                     rythme: nil, finConnue: .mesuree)
    let s2 = Semaine(debut: debut - 2 * dureeSemaine, fin: debut - dureeSemaine,
                     reperes: [Repere(t: debut - 2 * dureeSemaine, consomme: 0), Repere(t: debut - dureeSemaine, consomme: 140)],
                     rythme: nil, finConnue: .mesuree)
    let inconnue = Semaine(debut: debut - 3 * dureeSemaine, fin: debut - 2 * dureeSemaine,
                           reperes: [Repere(t: debut - 3 * dureeSemaine, consomme: 0)], rythme: nil, finConnue: .inconnue)
    let j = jours([], maintenant: debut + 3600, passees: [s1, s2, inconnue])
    // En ligne droite : 10 puis 20 points par jour de 24 h ; la moyenne vaut 15.
    #expect(abs(j[2].habituel! - 15) < 1e-9)
  }

  @Test("JO5 — sans aucune mesure ni consommation locale : zéro ; avec une consommation que rien ne mesure : rien n'est dit")
  func jo5() {
    let maintenant = instant("2026-12-10T12:00:00Z")
    #expect(jours([], maintenant: maintenant)[1].points == 0)
    let c = Consommation([ReponseCoutee(t: instant("2026-12-10T08:00:00Z"), famille: .opus, cout: 5)])
    #expect(jours([], maintenant: maintenant, consommation: c)[2].points == nil)
  }
}
