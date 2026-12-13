import Foundation
import os
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.2, onglet Resets (5b) : la réserve se tient depuis l'appli — les resets expirés en
/// sortent d'eux-mêmes, on y déclare et on y retire. La panne d'origine : un reset expiré restait
/// dans la réserve jusqu'à ce qu'on le retire à la main, par l'outil en ligne de commande.
@Suite("Réserve des resets") struct ReserveTests {
  let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)
  let paris = TimeZone(identifier: "Europe/Paris")!
  let remise = "2026-12-09T00:00:00Z"
  /// Mardi 09/03/2027, 8 h 59 à Paris : loin dans l'avenir.
  let fable = ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T07:59:00Z"))
  var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  /// Un Mac inventé dont le dossier de Jauge porte ces mesures du mardi 08/12.
  func fauxMac(_ mesures: [String]) throws -> Emplacements {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(mesures.map { $0 + "\n" }.joined(), dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    return Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                        dossier: jauge, catalogue: catalogue)
  }

  func semaine(_ t: String, _ pct: Double) -> String {
    ligneMesure("2026-12-08T\(t)Z", jauges: [("Weekly · all models", pct, remise), ("Weekly · Fable", 0, remise)])
  }

  func executer(_ c: Cycle, _ t: String) -> ResultatCycle {
    c.executer(maintenant: Date(timeIntervalSince1970: instant("2026-12-08T\(t)Z")), calendrier: utc, fuseau: paris)
  }

  func lire(_ e: Emplacements, _ nom: String) -> String? {
    (try? Data(contentsOf: e.dossier.appending(path: nom))).map { String(decoding: $0, as: UTF8.self) }
  }

  /// Un cycle pour créer les réglages, puis cette réserve écrite.
  func avecReserve(_ e: Emplacements, _ c: Cycle, _ resets: [ResetDeclare]) throws {
    _ = executer(c, "08:31:00")
    var (r, _) = try chargerReglages(dossier: e.dossier, catalogueInitial: nil, maintenant: 0)
    r.resets = resets
    try enregistrerReglages(r, dossier: e.dossier)
  }

  func reserve(_ e: Emplacements) throws -> [ResetDeclare] {
    try lireReglages(Data(try #require(lire(e, "reglages.json")).utf8)).resets
  }

  @Test("RX1 — un reset expiré, une mesure de la semaine après lui : retiré des réglages, version d'avant gardée, dit une fois (la panne d'origine)")
  func rx1() throws {
    let e = try fauxMac([semaine("08:30:00", 28)])
    let c = Cycle(e)
    let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-08T09:30:00Z"))
    try avecReserve(e, c, [complet, fable])
    let avant = lire(e, "reglages.json")
    try FileHandle(forWritingTo: e.dossier.appending(path: "mesures/2026-12-08.jsonl")).ecrireAuBout(semaine("10:00:00", 29) + "\n")
    guard case .menu(_, _, let evenements) = executer(c, "10:30:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(evenements == ["Reset complet expiré à 10 h 30, sans usage détecté : retiré de ta réserve"])
    #expect(try reserve(e) == [fable])
    #expect(lire(e, "reglages.json.bak") == avant)
    #expect(try #require(lire(e, "jauge.log")).contains("Reset complet expiré à 10 h 30, sans usage détecté"))
    guard case .menu(_, _, let ensuite) = executer(c, "10:31:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(ensuite.isEmpty)
  }

  @Test("RX2 — expiré, mais aucune mesure de la semaine depuis : il reste, et le panneau dit qu'il partira à la prochaine mesure")
  func rx2() throws {
    let e = try fauxMac([semaine("08:30:00", 28)])
    let c = Cycle(e)
    let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-08T09:30:00Z"))
    try avecReserve(e, c, [complet])
    let avant = lire(e, "reglages.json")
    guard case .menu(let m, _, let evenements) = executer(c, "10:30:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(evenements.isEmpty)
    #expect(lire(e, "reglages.json") == avant)
    #expect(m.resets.first == "Reset gratuit · 1 complet expiré, retiré à la prochaine mesure")
  }

  @Test("RX3 — utilisé juste avant d'expirer : retiré comme utilisé, jamais comme expiré")
  func rx3() throws {
    let e = try fauxMac([semaine("08:30:00", 28)])
    let c = Cycle(e)
    let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-08T10:10:00Z"))
    try avecReserve(e, c, [complet])
    try FileHandle(forWritingTo: e.dossier.appending(path: "mesures/2026-12-08.jsonl"))
      .ecrireAuBout([semaine("10:00:00", 30), semaine("10:05:00", 0), semaine("10:30:00", 1)].map { $0 + "\n" }.joined())
    guard case .menu(_, _, let evenements) = executer(c, "11:00:00") else {
      Issue.record("pas de menu")
      return
    }
    #expect(evenements == ["Reset complet utilisé entre 11 h et 11 h 05 : retiré de ta réserve (il expirait le 08/12)"])
    #expect(try reserve(e).isEmpty)
  }

  @Test("RX4 — déclarer : autant d'exemplaires que le nombre ; hors de 1 à 10, ou déjà expiré, refusé sans rien changer")
  func rx4() throws {
    let r = try reglagesProposes(catalogue: catalogue, maintenant: instant("2026-12-08T09:00:00Z"))
    let t = instant("2026-12-08T09:00:00Z")
    let deux = try declarerResets(r, sorte: .fable, expiration: fable.expiration, nombre: 2, maintenant: t)
    #expect(deux.resets == [fable, fable])
    #expect(throws: ErreurReglages.self) { try declarerResets(r, sorte: .fable, expiration: fable.expiration, nombre: 0, maintenant: t) }
    #expect(throws: ErreurReglages.self) { try declarerResets(r, sorte: .fable, expiration: fable.expiration, nombre: 11, maintenant: t) }
    #expect(throws: ErreurReglages.self) { try declarerResets(r, sorte: .complet, expiration: t, nombre: 1, maintenant: t) }
  }

  @Test("RX5 — retirer : un seul exemplaire ; un reset qui n'est plus là, refusé")
  func rx5() throws {
    var r = try reglagesProposes(catalogue: catalogue, maintenant: instant("2026-12-08T09:00:00Z"))
    r.resets = [fable, fable]
    #expect(try retirerReset(r, fable).resets == [fable])
    #expect(throws: ErreurReglages.self) { try retirerReset(r, ResetDeclare(sorte: .complet, expiration: fable.expiration)) }
  }

  @Test("RX6 — la fenêtre déclare et retire dans les réglages, version d'avant gardée et journal tenu ; un refus n'écrit rien")
  func rx6() throws {
    let e = try fauxMac([semaine("08:30:00", 28)])
    let c = Cycle(e)
    try avecReserve(e, c, [])
    let maintenant = Date(timeIntervalSince1970: instant("2026-12-08T09:00:00Z"))
    #expect(c.modifier(.declarer(.fable, expiration: fable.expiration, nombre: 2), maintenant: maintenant, fuseau: paris) == nil)
    #expect(try reserve(e) == [fable, fable])
    #expect(try #require(lire(e, "jauge.log")).contains("Déclaré : 2 resets Fable, expiration mar. 09/03/2027 à 8 h 59"))
    #expect(c.modifier(.retirer(fable), maintenant: maintenant, fuseau: paris) == nil)
    #expect(try reserve(e) == [fable])
    #expect(try #require(lire(e, "jauge.log")).contains("Retiré à la main : reset Fable qui expirait mar. 09/03/2027 à 8 h 59"))
    let avant = lire(e, "reglages.json"), copie = lire(e, "reglages.json.bak")
    let refus = c.modifier(.retirer(ResetDeclare(sorte: .complet, expiration: fable.expiration)), maintenant: maintenant, fuseau: paris)
    #expect(refus == "ce reset n'est plus dans la réserve : rien n'est retiré")
    #expect(lire(e, "reglages.json") == avant && lire(e, "reglages.json.bak") == copie)
  }

  @MainActor @Test("RX7 — le modèle passe la modification au moteur, puis relance un cycle ; il rend le refus tel quel")
  func rx7() async {
    let cycles = OSAllocatedUnfairLock(initialState: 0), recues = OSAllocatedUnfairLock(initialState: [Modification]())
    let m = Modele(executer: {
      cycles.withLock { $0 += 1 }
      return .refus("essai")
    }, modifier: { x in
      recues.withLock { $0.append(x) }
      return x == .retirer(fable) ? "refusé" : nil
    })
    #expect(await m.modifier(.declarer(.fable, expiration: fable.expiration, nombre: 1)) == nil)
    #expect(await m.modifier(.retirer(fable)) == "refusé")
    #expect(recues.withLock { $0 } == [.declarer(.fable, expiration: fable.expiration, nombre: 1), .retirer(fable)])
    #expect(cycles.withLock { $0 } == 2)
  }
}

extension FileHandle {
  /// Ajoute ce texte au bout du fichier, puis le ferme.
  func ecrireAuBout(_ texte: String) throws {
    try seekToEnd()
    try write(contentsOf: Data(texte.utf8))
    try close()
  }
}
