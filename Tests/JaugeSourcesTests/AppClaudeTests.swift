import Foundation
import Testing
@testable import JaugeSources

@Suite("App Claude") struct AppClaudeTests {
  // Forme constatée le 06/12/2026 ; valeurs inventées.
  let historique = #"{"version":1,"samples":[{"t":1765000000000,"org":"ORG-SECRET-1234","u":{"fh":12,"sd":30}},{"t":1765003600000,"org":"ORG-SECRET-1234","u":{"fh":0,"sd":31}}]}"#
  let sessionApp = #"{"sessionId":"local_abc","cliSessionId":"cli-1","title":"Réglage de la jauge","cwd":"/Users/essai","items":[{"prompt":"PROMPT-SECRET","title":"x"}],"sessionPermissionUpdates":[{"rules":[{"ruleContent":"REGLE-SECRETE"}]}]}"#

  @Test("RL1 — les relevés sont lus ; l'identifiant d'organisation n'entre jamais dans la base")
  func rl1() throws {
    let d = try dossierTemporaire()
    let f = d.appending(path: "plan-usage-history.json")
    try ecrire(historique, dans: f)
    let cache = try cacheNeuf(d)
    let b = releverReleves(fichier: f, cache: cache)
    #expect(b.lignes == 2)
    #expect(try compte(cache, "releves") == 2)
    var lignes: [String] = []
    try cache.base.requete("SELECT t, cinq_heures, semaine FROM releves ORDER BY t") { l in
      lignes.append("\(Int(l.reel(0)!)) \(l.reel(1)!) \(l.reel(2)!)")
    }
    #expect(lignes == ["1765000000 12.0 30.0", "1765003600 0.0 31.0"])
    #expect(try contient(d, "ORG-SECRET") == false)
  }

  @Test("RL2 — sans fichier, une note ; illisible, une erreur nommée ; relu, rien n'est doublé")
  func rl2() throws {
    let d = try dossierTemporaire()
    let f = d.appending(path: "plan-usage-history.json")
    let cache = try cacheNeuf(d)
    #expect(releverReleves(fichier: f, cache: cache).notes == ["fichier absent : \(f.path)"])
    try ecrire("pas du json", dans: f)
    let b = releverReleves(fichier: f, cache: cache)
    #expect(b.illisibles == 1)
    #expect(b.erreurs == ["illisible : \(f.path)"])
    try ecrire(historique, dans: f)
    _ = releverReleves(fichier: f, cache: cache)
    let relu = releverReleves(fichier: f, cache: cache)
    #expect(relu.erreurs == [])
    #expect(relu.lignes == 2)
    #expect(try compte(cache, "releves") == 2)
  }

  @Test("TI1 — le titre est lu par session ; prompts et règles n'entrent jamais dans la base")
  func ti1() throws {
    let d = try dossierTemporaire()
    let sessions = d.appending(path: "claude-code-sessions")
    try ecrire(sessionApp, dans: sessions.appending(path: "u1/u2/local_abc.json"))
    let cache = try cacheNeuf(d)
    let b = releverTitres(dossier: sessions, cache: cache)
    #expect(b.fichiers == 1)
    #expect(b.lignes == 1)
    var lignes: [String] = []
    try cache.base.requete("SELECT session_id, titre FROM titres") { l in lignes.append("\(l.texte(0)!) \(l.texte(1)!)") }
    #expect(lignes == ["cli-1 Réglage de la jauge"])
    #expect(try contient(d, "SECRET") == false)
  }

  @Test("TI2 — seuls les fichiers local_*.json sont lus ; sans titre, ignoré ; illisible, compté")
  func ti2() throws {
    let d = try dossierTemporaire()
    let sessions = d.appending(path: "claude-code-sessions/u1/u2")
    try ecrire(#"{"cliSessionId":"cli-2"}"#, dans: sessions.appending(path: "local_sans_titre.json"))
    try ecrire("{tronqué", dans: sessions.appending(path: "local_abime.json"))
    try ecrire(#"{"cliSessionId":"cli-3","title":"x"}"#, dans: sessions.appending(path: "account-plugins-sent.json"))
    try ecrire("x", dans: sessions.appending(path: "deleted_1"))
    let cache = try cacheNeuf(d)
    let b = releverTitres(dossier: d.appending(path: "claude-code-sessions"), cache: cache)
    #expect(b.fichiers == 2)
    #expect(b.lignes == 0)
    #expect(b.illisibles == 1)
    #expect(try compte(cache, "titres") == 0)
  }

  @Test("TI3 — un titre changé est mis à jour")
  func ti3() throws {
    let d = try dossierTemporaire()
    let f = d.appending(path: "claude-code-sessions/u1/u2/local_abc.json")
    try ecrire(#"{"cliSessionId":"cli-1","title":"Avant"}"#, dans: f)
    let cache = try cacheNeuf(d)
    _ = releverTitres(dossier: d.appending(path: "claude-code-sessions"), cache: cache)
    try ecrire(#"{"cliSessionId":"cli-1","title":"Après"}"#, dans: f)
    _ = releverTitres(dossier: d.appending(path: "claude-code-sessions"), cache: cache)
    var titres: [String] = []
    try cache.base.requete("SELECT titre FROM titres") { l in titres.append(l.texte(0)!) }
    #expect(titres == ["Après"])
  }
}
