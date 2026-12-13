import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 2.3 : pendant les 30 premières minutes d'une fenêtre de 5 h, aucune projection
/// (choix de conception, 07/12/2026). La panne d'origine, mesurée le 07/12 : quatre minutes après
/// l'ouverture de la fenêtre, à 3 %, le calcul annonçait 100 % vers 15 h 05 et mettait la jauge
/// en rouge ; mesuré, 14 % à 15 h 05, au plus 18 % sur toute la fenêtre.
@Suite("Projection de la limite de 5 h") struct ProjectionTests {
  /// La fenêtre du 07/12 : ouverte à 12 h 30 à Paris, remise à 17 h 30.
  let ouverture = instant("2026-12-07T11:30:00Z")
  let remise = instant("2026-12-07T16:30:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!
  let fable = ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T07:59:00Z"))

  func depart(_ pct: Double, a t: Double) -> Depart {
    Depart(niveau: pct, mesure: PointJauge(t: t, pct: pct, remise: remise), estime: false, note: nil)
  }

  /// Un Mac inventé : la semaine à 38 %, la jauge 5 h à `cinq` % à `t`, dans la fenêtre du 07/12.
  func etatA(_ t: String, cinq: Double) throws -> Etat {
    let mesure = ligneMesure(t, jauges: [("Weekly · all models", 38, "2026-12-09T00:00:00Z"),
                                         ("5-hour limit", cinq, "2026-12-07T16:30:00Z")])
    let cache = try macInvente(mesures: [mesure], reponses: [], releves: [])
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    return try calculerEtat(cache, entrees: Entrees(resets: [fable], catalogue: nil), maintenant: instant(t), calendrier: utc)
  }

  @Test("PJ1 — quatre minutes après l'ouverture, à 3 % : trop tôt, aucune limite annoncée (la panne d'origine)")
  func pj1() {
    let t = ouverture + 240
    let points = [PointJauge(t: t, pct: 3, remise: remise)]
    // Le rythme brut de ces quatre minutes annonce bien la limite avant la remise : la cause est vivante.
    #expect(franchissementCinqHeures(points, depart: depart(3, a: t), maintenant: t) != nil)
    #expect(projectionCinqHeures(points, depart: depart(3, a: t), maintenant: t) == .tropTot(jusqua: ouverture + 1800))
  }

  @Test("PJ2 — passé les 30 minutes, la projection reprend, au rythme de la dernière demi-heure")
  func pj2() {
    let t = ouverture + 3600
    let vite = [PointJauge(t: ouverture + 1800, pct: 20, remise: remise), PointJauge(t: t, pct: 40, remise: remise)]
    // 20 points en 30 min : 100 % une heure et demie plus tard.
    #expect(projectionCinqHeures(vite, depart: depart(40, a: t), maintenant: t) == .limite(t + 5400))
    let calme = [PointJauge(t: ouverture + 1800, pct: 5, remise: remise), PointJauge(t: t, pct: 6, remise: remise)]
    #expect(projectionCinqHeures(calme, depart: depart(6, a: t), maintenant: t) == .aucune)
  }

  @Test("PJ3 — la borne : à 29 min 59 s, trop tôt ; à 30 min pile, la projection")
  func pj3() {
    let points = [PointJauge(t: ouverture + 1200, pct: 30, remise: remise)]
    let d = depart(30, a: ouverture + 1200)
    #expect(projectionCinqHeures(points, depart: d, maintenant: ouverture + 1799) == .tropTot(jusqua: ouverture + 1800))
    // 30 points depuis l'ouverture, en 30 min : 100 % 70 min plus tard.
    #expect(projectionCinqHeures(points, depart: d, maintenant: ouverture + 1800) == .limite(ouverture + 6000))
  }

  @Test("PJ4 — une limite déjà atteinte se dit, même tout de suite ; une remise inconnue ne fait rien attendre")
  func pj4() {
    let t = ouverture + 600
    #expect(projectionCinqHeures([PointJauge(t: t, pct: 100, remise: remise)], depart: depart(100, a: t), maintenant: t) == .limite(t))
    let sansRemise = Depart(niveau: 3, mesure: PointJauge(t: t, pct: 3, remise: nil), estime: false, note: nil)
    #expect(projectionCinqHeures([PointJauge(t: t, pct: 3, remise: nil)], depart: sansRemise, maintenant: t) == .aucune)
  }

  @Test("PJ5 — le conseil de la limite de 5 h attend aussi : trop tôt, jamais « à utiliser vers »")
  func pj5() {
    let t = ouverture + 240
    #expect(conseillerCinqHeures([fable], depart: depart(3, a: t), projection: .tropTot(jusqua: ouverture + 1800), maintenant: t)
      == [ConseilReset(reset: fable, conseil: .tropTot(jusqua: ouverture + 1800))])
    #expect(conseillerCinqHeures([fable], depart: depart(3, a: t), projection: .limite(t + 3600), maintenant: t)
      == [ConseilReset(reset: fable, conseil: .recharger(vers: t + 3600, remise: remise))])
  }

  @Test("PJ6 — de bout en bout, à 12 h 34 : le menu dit « trop tôt », sans rouge, et le conseil Fable aussi")
  func pj6() throws {
    let m = menu(de: try etatA("2026-12-07T11:34:00Z", cinq: 3), fuseau: paris)
    let cinq = try #require(m.jauges.last)
    #expect(cinq.titre == "5 heures" && cinq.valeur == "3 %")
    #expect(cinq.detail == "trop tôt pour projeter avant 13 h")
    #expect(cinq.teinte == .normale)
    #expect(m.resets.contains("Fable, 5 h : trop tôt pour conseiller avant 13 h"))
  }

  @Test("PJ7 — le rouge dès 90 % mesurés demeure, même dans les 30 premières minutes")
  func pj7() throws {
    let cinq = try #require(menu(de: try etatA("2026-12-07T11:50:00Z", cinq: 92), fuseau: paris).jauges.last)
    #expect(cinq.detail == "trop tôt pour projeter avant 13 h")
    #expect(cinq.teinte == .rouge)
  }

  @Test("PJ8 — passé les 30 minutes, de bout en bout, la projection et son conseil reviennent")
  func pj8() throws {
    let e = try etatA("2026-12-07T12:30:00Z", cinq: 60)
    guard case .limite(let x)? = e.cinqHeures?.projection else {
      Issue.record("pas de limite projetée : \(String(describing: e.cinqHeures?.projection))")
      return
    }
    #expect(x < remise)
    #expect(e.cinqHeures?.conseils.first?.conseil == .recharger(vers: x, remise: remise))
  }
}
