import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

@Suite("État calculé") struct EtatTests {
  let maintenant = instant("2026-12-07T12:00:00Z")
  let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()

  func catalogue() throws -> Catalogue {
    try lireCatalogue(Data(#"""
      {"releve_le":"2026-12-07","source":"essai","forfaits":[
       {"nom":"Pro","prix_mensuel":20,"cinq_heures":1,"semaine":1,"fable":"credits"},
       {"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}
      """#.utf8))
  }

  /// Le lundi 07/12 : deux fenêtres de 5 h (la première remise à 10 h, la seconde à 15 h), la
  /// semaine qui monte de 18 à 30 %, Fable à 0, et un relevé de l'app à 11 h 58 (45 % et 31 %).
  func mac(remises: Bool, fable: Bool) throws -> Cache {
    let semaine = remises ? "2026-12-09T00:00:00Z" : nil
    let lignes: [(String, Double, Double, String)] = [("08:00", 18, 5, "10:00"), ("09:00", 19, 15, "10:00"), ("09:50", 20, 25, "10:00"),
                                                      ("10:30", 22, 10, "15:00"), ("11:00", 24, 20, "15:00"), ("11:55", 30, 40, "15:00")]
    let mesures = lignes.map { h, s, c, r in
      ligneMesure("2026-12-07T\(h):00Z", jauges: [("Weekly · all models", s, semaine), ("5-hour limit", c, remises ? "2026-12-07T\(r):00Z" : nil)]
                    + (fable ? [("Weekly · Fable", 0, semaine)] : []))
    }
    let reponses = ["06:00", "06:10", "08:30", "11:50", "11:52"].enumerated().map { ligneReponse(id: "m\($0)", t: "2026-12-07T\($1):00Z") }
    return try macInvente(mesures: mesures, reponses: reponses, releves: [("2026-12-07T11:58:00Z", 45, 31)])
  }

  func etat(_ cache: Cache, _ entrees: Entrees) throws -> Etat {
    try calculerEtat(cache, entrees: entrees, maintenant: maintenant, calendrier: utc)
  }

  @Test("EC1 — un Mac inventé donne un état : chaque jauge, la semaine avec les relevés de l'app, la 5 h sans eux, le forfait et qui consomme")
  func ec1() throws {
    let e = try etat(try mac(remises: true, fable: true), Entrees(resets: [], catalogue: try catalogue()))
    #expect(e.reponses == 5)
    #expect(e.etalonnages.map(\.cle) == ["cinq_heures", "semaine", "semaine_fable"])
    #expect(e.semaines.map(\.cle) == ["semaine", "semaine_fable"])
    // La semaine compte les 6 mesures du module et le relevé de l'app, qui est le plus récent.
    #expect(e.semaine("semaine")?.mesures == 7)
    #expect(e.semaine("semaine")?.etat?.depart.niveau == 31)
    #expect(e.semaine("semaine")?.etat?.remise == instant("2026-12-09T00:00:00Z"))
    // La 5 h ne lit que le module : 40 %, pas les 45 % du relevé, qui n'annonce aucune remise.
    #expect(e.cinqHeures?.depart?.niveau == 40)
    #expect(e.quiConsomme.map(\.fenetre.nom) == ["15 min", "aujourd'hui", "cette semaine"])
    guard case .compare(.bilan(let b)) = e.forfait else {
      Issue.record("forfait non comparé : \(e.forfait)")
      return
    }
    #expect(b.actuel.nom == "Max")
  }

  @Test("EC2 — les entrées décident : la marge du budget, le début de la journée, les resets déclarés")
  func ec2() throws {
    let cache = try mac(remises: true, fable: true)
    var entrees = Entrees(resets: [ResetDeclare(sorte: .complet, expiration: instant("2026-12-08T12:00:00Z")),
                                   ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T08:00:00Z"))],
                          catalogue: nil)
    let propose = try etat(cache, entrees)
    #expect(propose.semaine("semaine")?.budget?.budget.disponible == 64) // 100 − marge 5 − niveau 31
    #expect(propose.quiConsomme[1].fenetre.debut == instant("2026-12-07T04:00:00Z"))
    #expect(propose.semaine("semaine")?.conseils.map(\.reset.sorte) == [.complet])
    #expect(propose.semaine("semaine_fable")?.conseils.map(\.reset.sorte) == [.fable])
    #expect(propose.cinqHeures?.conseils.map(\.reset.sorte) == [.fable])
    entrees.budget.marge = 20
    entrees.budget.heureDebutJour = 10
    let regle = try etat(cache, entrees)
    #expect(regle.semaine("semaine")?.budget?.budget.disponible == 49) // 100 − marge 20 − niveau 31
    #expect(regle.quiConsomme[1].fenetre.debut == instant("2026-12-07T10:00:00Z"))
  }

  @Test("EC3 — sans catalogue, sans remise, sans jauge Fable : chaque manque se dit")
  func ec3() throws {
    let complet = try etat(try mac(remises: true, fable: true), Entrees(resets: [], catalogue: nil))
    guard case .sansCatalogue = complet.forfait else {
      Issue.record("attendu : sans catalogue ; reçu : \(complet.forfait)")
      return
    }
    let e = try etat(try mac(remises: false, fable: false),
                     Entrees(resets: [ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T08:00:00Z"))], catalogue: try catalogue()))
    guard case .sansRemise = e.forfait else {
      Issue.record("attendu : sans remise ; reçu : \(e.forfait)")
      return
    }
    #expect(e.semaine("semaine")?.budget == nil)
    #expect(e.quiConsomme.map(\.fenetre.nom).last == "7 derniers jours")
    #expect(e.resetsSansJauge == [.fable])
  }

  @Test("EC4 — le forfait compte la fenêtre de 5 h terminée que le module a mesurée")
  func ec4() throws {
    let e = try etat(try mac(remises: true, fable: true), Entrees(resets: [], catalogue: try catalogue()))
    guard case .compare(.bilan(let b)) = e.forfait else {
      Issue.record("forfait non comparé : \(e.forfait)")
      return
    }
    #expect(b.fenetres - b.fenetresReconstituees - b.fenetresInconnues == 1)
  }
}
