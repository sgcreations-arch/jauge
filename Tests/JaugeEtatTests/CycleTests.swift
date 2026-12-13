import Foundation
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 1.2 et 1.4 : le cycle de l'appli relit les sources, charge les réglages, calcule,
/// applique les resets utilisés, écrit le résumé et tient le journal. La panne d'origine : rien ne
/// tournait — le résumé n'était écrit que par l'outil, à la main.
@Suite("Cycle de l'appli") struct CycleTests {
  let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)
  let paris = TimeZone(identifier: "Europe/Paris")!
  let remise = "2026-12-09T00:00:00Z"
  var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  /// Un Mac inventé dont le dossier de Jauge porte ces mesures ; rien d'autre n'y est écrit.
  func fauxMac(_ mesures: [String], catalogue: Data?) throws -> Emplacements {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(mesures.map { $0 + "\n" }.joined(), dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    return Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                        dossier: jauge, catalogue: catalogue)
  }

  func semaine(_ t: String, _ pct: Double, fable: Double? = nil) -> String {
    ligneMesure("2026-12-08T\(t)Z", jauges: [("Weekly · all models", pct, remise)] + (fable.map { [("Weekly · Fable", $0, remise)] } ?? []))
  }

  func ajouter(_ lignes: [String], _ e: Emplacements) throws {
    let f = e.dossier.appending(path: "mesures/2026-12-08.jsonl")
    let h = try FileHandle(forWritingTo: f)
    try h.seekToEnd()
    try h.write(contentsOf: Data(lignes.map { $0 + "\n" }.joined().utf8))
    try h.close()
  }

  func executer(_ c: Cycle, _ t: String) -> ResultatCycle {
    c.executer(maintenant: Date(timeIntervalSince1970: instant("2026-12-08T\(t)Z")), calendrier: utc, fuseau: paris)
  }

  func lire(_ e: Emplacements, _ nom: String) -> String? {
    (try? Data(contentsOf: e.dossier.appending(path: nom))).map { String(decoding: $0, as: UTF8.self) }
  }

  @Test("CY1 — un cycle relève, crée les réglages, calcule, écrit le résumé et le journal (la panne d'origine)")
  func cy1() throws {
    let e = try fauxMac([semaine("10:58:00", 38)], catalogue: catalogue)
    guard case .menu(let m, let alertes, let evenements) = executer(Cycle(e), "11:00:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(m.barre == "38 %")
    #expect(alertes.isEmpty && evenements.isEmpty, "\(alertes) \(evenements)")
    let resume = try #require(lire(e, "resume.json"))
    #expect(resume.contains(#""genere_le":"2026-12-08T11:00:00Z""#) && resume.contains(#""semaine_pct":38"#), "\(resume)")
    let reglages = try lireReglages(Data(try #require(lire(e, "reglages.json")).utf8))
    #expect(reglages.resetsDetectesJusqua == instant("2026-12-08T11:00:00Z"))
    #expect(try #require(lire(e, "jauge.log")).contains("2026-12-08T11:00:00Z cycle en "))
    #expect(try #require(lire(e, "jauge.log")).contains(" : 38 % ; résumé écrit\n"))
  }

  @Test("CY2 — le cycle suivant lit la mesure arrivée entre-temps, sans réécrire les réglages")
  func cy2() throws {
    let e = try fauxMac([semaine("10:58:00", 38)], catalogue: catalogue)
    let c = Cycle(e)
    _ = executer(c, "11:00:00")
    let reglages = lire(e, "reglages.json")
    try ajouter([semaine("11:00:30", 40)], e)
    guard case .menu(let m, _, _) = executer(c, "11:01:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(m.barre == "40 %")
    #expect(try #require(lire(e, "resume.json")).contains(#""semaine_pct":40"#))
    #expect(lire(e, "reglages.json") == reglages)
    #expect(try #require(lire(e, "jauge.log")).components(separatedBy: " cycle en ").count == 3)
  }

  @Test("CY3 — des réglages illisibles : refus nommé, rien n'est écrit à la place, ni réglages ni résumé")
  func cy3() throws {
    let e = try fauxMac([semaine("10:58:00", 38)], catalogue: catalogue)
    try ecrire("{", dans: e.dossier.appending(path: "reglages.json"))
    guard case .refus(let raison) = executer(Cycle(e), "11:00:00") else {
      Issue.record("pas de refus")
      return
    }
    #expect(raison == "réglages refusés — reglages.json illisible : ce n'est pas un objet JSON")
    #expect(lire(e, "reglages.json") == "{")
    #expect(lire(e, "resume.json") == nil)
    #expect(try #require(lire(e, "jauge.log")).contains("cycle refusé en "))
  }

  @Test("CY4 — premier lancement sans catalogue à copier : refus nommé, aucun réglage créé")
  func cy4() throws {
    let e = try fauxMac([semaine("10:58:00", 38)], catalogue: nil)
    guard case .refus(let raison) = executer(Cycle(e), "11:00:00") else {
      Issue.record("pas de refus")
      return
    }
    #expect(raison.hasPrefix("réglages refusés — reglages.json absent de ") && raison.hasSuffix(", et aucun catalogue pour le créer"))
    #expect(lire(e, "reglages.json") == nil)
  }

  @Test("CY5 — la semaine jamais mesurée : le menu, et aucun résumé")
  func cy5() throws {
    let e = try fauxMac([ligneMesure("2026-12-08T10:58:00Z", jauges: [("5-hour limit", 12, "2026-12-08T14:00:00Z")])], catalogue: catalogue)
    guard case .menu(let m, _, _) = executer(Cycle(e), "11:00:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(m.barre == "— %")
    #expect(lire(e, "resume.json") == nil)
    #expect(try #require(lire(e, "jauge.log")).contains("résumé non écrit, la semaine n'a jamais été mesurée"))
  }

  @Test("CY6 — un cache abîmé est refait depuis les sources, et c'est dit")
  func cy6() throws {
    let e = try fauxMac([semaine("10:58:00", 38)], catalogue: catalogue)
    try ecrire("pas une base", dans: e.dossier.appending(path: "jauge.sqlite"))
    guard case .menu(let m, let alertes, _) = executer(Cycle(e), "11:00:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(m.barre == "38 %")
    #expect(alertes.count == 1 && alertes[0].hasPrefix("cache refait depuis les sources : "), "\(alertes)")
  }

  @Test("CY7 — un reset utilisé est retiré des réglages, la version d'avant gardée, c'est dit une fois")
  func cy7() throws {
    let e = try fauxMac([semaine("08:30:00", 28, fable: 0)], catalogue: catalogue)
    let c = Cycle(e)
    _ = executer(c, "09:00:00")
    var (r, _) = try chargerReglages(dossier: e.dossier, catalogueInitial: nil, maintenant: 0)
    r.resets = [ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z"))]
    try enregistrerReglages(r, dossier: e.dossier)
    let avant = lire(e, "reglages.json")
    try ajouter([semaine("10:00:00", 30, fable: 0), semaine("10:05:00", 0, fable: 0), semaine("10:30:00", 1, fable: 0)], e)
    guard case .menu(let m, _, let evenements) = executer(c, "11:00:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(evenements == ["Reset complet utilisé entre 11 h et 11 h 05 : retiré de ta réserve (il expirait le 10/12)"])
    // Le menu de ce cycle suit déjà la réserve d'après.
    #expect(m.resets == ["Reset gratuit · aucun déclaré"])
    let apres = try lireReglages(Data(try #require(lire(e, "reglages.json")).utf8))
    #expect(apres.resets.isEmpty && apres.resetsDetectesJusqua == instant("2026-12-08T10:05:00Z"))
    #expect(lire(e, "reglages.json.bak") == avant)
    #expect(try #require(lire(e, "jauge.log")).contains("2026-12-08T11:00:00Z Reset complet utilisé entre 11 h et 11 h 05"))
    let encore = lire(e, "reglages.json")
    guard case .menu(_, _, let ensuite) = executer(c, "11:01:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(ensuite.isEmpty)
    #expect(lire(e, "reglages.json") == encore)
  }

  @Test("CY8 — une source illisible : le calcul a lieu, et le relevé incomplet est dit")
  func cy8() throws {
    let e = try fauxMac([semaine("10:58:00", 38)], catalogue: catalogue)
    try ecrire("pas un dossier", dans: e.sources.transcriptions)
    guard case .menu(let m, let alertes, _) = executer(Cycle(e), "11:00:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(m.barre == "38 %")
    #expect(alertes == ["relevé incomplet, 1 erreur(s), dont : pas un dossier : \(e.sources.transcriptions.path)"])
  }
}

@Suite("Journal de l'appli") struct JournalTests {
  let instantA = Date(timeIntervalSince1970: instant("2026-12-08T11:00:00Z"))

  @Test("JO1 — une ligne datée par événement, ajoutée à la suite, sans saut de ligne intérieur")
  func jo1() throws {
    let f = try dossierTemporaire().appending(path: "jauge.log")
    let j = Journal(fichier: f)
    try j.ecrire("premier", a: instantA)
    try j.ecrire("deux\nlignes", a: instantA.addingTimeInterval(60))
    #expect(String(decoding: try Data(contentsOf: f), as: UTF8.self)
              == "2026-12-08T11:00:00Z premier\n2026-12-08T11:01:00Z deux lignes\n")
  }

  @Test("JO2 — au-delà de sa taille, il tourne : jauge.log.1 garde le précédent, l'ancien .1 disparaît")
  func jo2() throws {
    let f = try dossierTemporaire().appending(path: "jauge.log")
    let j = Journal(fichier: f, tailleMax: 100)
    // 21 + 19 + 1 = 41 octets par ligne : deux tiennent dans 100, la troisième fait tourner.
    for i in 1...5 { try j.ecrire("ligne \(i) de vingt ca", a: instantA) }
    let ancien = String(decoding: try Data(contentsOf: f.appendingPathExtension("1")), as: UTF8.self)
    #expect(ancien == "2026-12-08T11:00:00Z ligne 3 de vingt ca\n2026-12-08T11:00:00Z ligne 4 de vingt ca\n")
    #expect(String(decoding: try Data(contentsOf: f), as: UTF8.self) == "2026-12-08T11:00:00Z ligne 5 de vingt ca\n")
  }

  @Test("JO3 — un journal qui ne s'écrit pas le dit")
  func jo3() throws {
    let j = Journal(fichier: try dossierTemporaire().appending(path: "absent/jauge.log"))
    #expect(throws: (any Error).self) { try j.ecrire("perdu", a: instantA) }
  }
}
