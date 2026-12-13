import Foundation
import Testing
@testable import JaugeSources

@Suite("Cache") struct CacheTests {
  @Test("CA1 — une base abîmée est refaite, et la raison est dite")
  func ca1() throws {
    let d = try dossierTemporaire()
    let chemin = d.appending(path: "cache.sqlite").path
    try ecrire("ceci n'est pas une base SQLite, mais un fichier abîmé", dans: URL(filePath: chemin))
    let cache = try Cache.ouvrir(chemin)
    let raison = try #require(cache.reconstruction)
    #expect(raison.hasPrefix("base illisible"))
    #expect(try compte(cache, "positions") == 0)
  }

  @Test("CA2 — une base d'un autre schéma est refaite")
  func ca2() throws {
    let d = try dossierTemporaire()
    let chemin = d.appending(path: "cache.sqlite").path
    do {
      let b = try Base(chemin: chemin)
      try b.executer("CREATE TABLE ancienne (x INTEGER); PRAGMA user_version = 99;")
    }
    let cache = try Cache.ouvrir(chemin)
    #expect(cache.reconstruction == "schéma 99, attendu 1")
    #expect(try compte(cache, "reponses") == 0)
  }

  @Test("CA3 — une bonne base est gardée, avec ce qu'elle contient")
  func ca3() throws {
    let d = try dossierTemporaire()
    do {
      let cache = try cacheNeuf(d)
      #expect(cache.reconstruction == nil)
      try cache.base.requete("INSERT INTO titres (session_id, titre) VALUES (?, ?)", [.texte("s1"), .texte("Essai")])
    }
    let rouverte = try cacheNeuf(d)
    #expect(rouverte.reconstruction == nil)
    #expect(try compte(rouverte, "titres") == 1)
  }

  @Test("CA4 — aucune colonne ne porte de valeur par défaut")
  func ca4() throws {
    let cache = try cacheNeuf(try dossierTemporaire())
    var defauts: [String] = []
    try cache.base.requete(
      "SELECT m.name, p.name FROM sqlite_master m JOIN pragma_table_info(m.name) p WHERE m.type = 'table' AND p.dflt_value IS NOT NULL"
    ) { l in defauts.append("\(l.texte(0) ?? "?").\(l.texte(1) ?? "?")") }
    #expect(defauts == [])
  }

  @Test("CA5 — une transaction est tout ou rien")
  func ca5() throws {
    let cache = try cacheNeuf(try dossierTemporaire())
    struct Panne: Error {}
    #expect(throws: Panne.self) {
      try cache.base.transaction {
        try cache.base.requete("INSERT INTO titres (session_id, titre) VALUES (?, ?)", [.texte("s1"), .texte("Essai")])
        throw Panne()
      }
    }
    #expect(try compte(cache, "titres") == 0)
  }
}
