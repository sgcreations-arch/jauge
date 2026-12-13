import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 2.5 : un reset utilisé retire de la réserve le reset déclaré de sa sorte qui expire
/// le premier ; l'appli retient jusqu'où elle a détecté, pour ne jamais retirer deux fois. La
/// panne d'origine : l'état savait quel reset retirer, et rien ne le retirait des réglages.
@Suite("Retrait des resets utilisés") struct RetraitsTests {
  let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)
  let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z"))
  let fable = ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T07:59:00Z"))
  var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  /// Le mardi 08/12 : la semaine passe de 30 % à 0 entre 10 h et 10 h 05, sans remise, Fable à 0
  /// (un reset complet) ; ou, avec `fableAvant`, Fable à ce niveau avant (sorte indéterminée).
  func mac(fableAvant: Double = 0) throws -> Cache {
    let remise = "2026-12-09T00:00:00Z"
    let mesures = [("09:00", 28.0, fableAvant), ("10:00", 30, fableAvant), ("10:05", 0, 0), ("10:30", 1, 0)].map { h, s, f in
      ligneMesure("2026-12-08T\(h):00Z", jauges: [("Weekly · all models", s, remise), ("Weekly · Fable", f, remise)])
    }
    return try macInvente(mesures: mesures, reponses: [], releves: [])
  }

  /// Des réglages au catalogue d'essai, avec cette réserve et cette marque.
  func reglages(_ resets: [ResetDeclare], jusqua: String) throws -> Reglages {
    var r = try reglagesProposes(catalogue: catalogue, maintenant: instant(jusqua))
    r.resets = resets
    return r
  }

  func etat(_ cache: Cache, _ r: Reglages) throws -> Etat {
    try calculerEtat(cache, entrees: r.entrees(), maintenant: instant("2026-12-08T11:00:00Z"), calendrier: utc)
  }

  @Test("AR1 — un reset complet utilisé après la marque est retiré de la réserve, et la marque avance (la panne d'origine)")
  func ar1() throws {
    let cache = try mac()
    let r = try reglages([fable, complet], jusqua: "2026-12-08T08:00:00Z")
    let e = try etat(cache, r)
    #expect(e.retraits.map(\.retire) == [complet])
    let apres = try #require(appliquerRetraits(r, etat: e))
    #expect(apres.resets == [fable])
    #expect(apres.resetsDetectesJusqua == instant("2026-12-08T10:05:00Z"))
  }

  @Test("AR2 — jamais deux fois : appliqué, le même reset utilisé ne retire plus rien")
  func ar2() throws {
    let cache = try mac()
    let r = try reglages([complet, ResetDeclare(sorte: .complet, expiration: instant("2026-12-20T22:00:00Z"))], jusqua: "2026-12-08T08:00:00Z")
    let apres = try #require(appliquerRetraits(r, etat: try etat(cache, r)))
    #expect(apres.resets.count == 1)
    let e2 = try etat(cache, apres)
    #expect(e2.retraits.isEmpty)
    #expect(appliquerRetraits(apres, etat: e2) == nil)
  }

  @Test("AR3 — un reset utilisé avant la marque n'est jamais retiré : la réserve déclarée dit déjà le présent")
  func ar3() throws {
    let cache = try mac()
    let r = try reglages([complet], jusqua: "2026-12-08T10:30:00Z")
    let e = try etat(cache, r)
    #expect(e.resetsUtilises.count == 1)
    #expect(e.retraits.isEmpty)
    #expect(appliquerRetraits(r, etat: e) == nil)
  }

  @Test("AR4 — sorte indéterminée : rien n'est retiré, c'est dit une fois, et la marque avance")
  func ar4() throws {
    let cache = try mac(fableAvant: 12)
    let r = try reglages([complet, fable], jusqua: "2026-12-08T08:00:00Z")
    let e = try etat(cache, r)
    #expect(e.retraits.count == 1 && e.retraits[0].retire == nil)
    guard case .indeterminee = e.retraits[0].reset.attribution else {
      Issue.record("attribution : \(e.retraits[0].reset.attribution)")
      return
    }
    let apres = try #require(appliquerRetraits(r, etat: e))
    #expect(apres.resets == [complet, fable])
    #expect(apres.resetsDetectesJusqua == instant("2026-12-08T10:05:00Z"))
    #expect(try etat(cache, apres).retraits.isEmpty)
  }

  @Test("AR5 — aucun reset de sa sorte dans la réserve : rien n'est retiré à la place")
  func ar5() throws {
    let cache = try mac()
    let r = try reglages([fable], jusqua: "2026-12-08T08:00:00Z")
    let apres = try #require(appliquerRetraits(r, etat: try etat(cache, r)))
    #expect(apres.resets == [fable])
  }

  @Test("AR6 — la marque voyage dans reglages.json : écrite, relue, et la version 1 est refusée en le disant")
  func ar6() throws {
    let d = try dossierTemporaire()
    var (r, cree) = try chargerReglages(dossier: d, catalogueInitial: catalogue, maintenant: instant("2026-12-08T09:00:00Z"))
    #expect(cree && r.resetsDetectesJusqua == instant("2026-12-08T09:00:00Z"))
    r.resetsDetectesJusqua = instant("2026-12-08T10:05:00Z")
    try enregistrerReglages(r, dossier: d)
    let texte = String(decoding: try Data(contentsOf: d.appending(path: "reglages.json")), as: UTF8.self)
    #expect(texte.contains(#""resets_detectes_jusqua" : "2026-12-08T10:05:00Z""#))
    #expect(texte.contains(#""version" : 3"#))
    #expect(try chargerReglages(dossier: d, catalogueInitial: nil, maintenant: 0).reglages == r)
    let v1 = texte.replacingOccurrences(of: #""version" : 3"#, with: #""version" : 1"#)
    #expect(throws: ErreurReglages(description: "reglages.json : version 1 inconnue, seules les versions 2 et 3 se lisent")) {
      try lireReglages(Data(v1.utf8))
    }
  }
}
