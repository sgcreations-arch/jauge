import Foundation
import Testing
@testable import JaugeSources

@Suite("Releveur") struct ReleveurTests {
  @Test("RT1 — un cycle lit les quatre sources ; une source en panne n'arrête pas les autres")
  func rt1() throws {
    let d = try dossierTemporaire()
    let chemins = Chemins(donnees: d.appending(path: "Jauge"), transcriptions: d.appending(path: "projects"),
                          appClaude: d.appending(path: "Claude"))
    try ecrire(#"{"t":"2026-12-06T15:04:12Z","etat":"indisponible","raison":"x"}"# + "\n",
               dans: chemins.mesures.appending(path: "2026-12-06.jsonl"))
    try ecrire("ceci est un fichier, pas un dossier", dans: chemins.transcriptions)
    try ecrire(#"{"version":1,"samples":[{"t":1765000000000,"u":{"fh":1,"sd":2}}]}"#, dans: chemins.historique)
    try ecrire(#"{"cliSessionId":"cli-1","title":"Essai"}"#, dans: chemins.sessionsApp.appending(path: "u/v/local_a.json"))
    let cache = try cacheNeuf(d)
    let b = releverTout(chemins, cache: cache)
    #expect(b.transcriptions.erreurs == ["pas un dossier : \(chemins.transcriptions.path)"])
    #expect(b.mesures.lignes == 1)
    #expect(b.releves.lignes == 1)
    #expect(b.titres.lignes == 1)
  }

  @Test("RT2 — les vrais chemins partent du dossier personnel")
  func rt2() {
    let maison = FileManager.default.homeDirectoryForCurrentUser
    let c = Chemins.reels()
    #expect(c.mesures.path == maison.appending(path: "Library/Application Support/Jauge/mesures").path)
    #expect(c.transcriptions.path == maison.appending(path: ".claude/projects").path)
    #expect(c.historique.path == maison.appending(path: "Library/Application Support/Claude/plan-usage-history.json").path)
    #expect(c.sessionsApp.path == maison.appending(path: "Library/Application Support/Claude/claude-code-sessions").path)
  }
}
