import Testing
import JaugeMoteur
@testable import JaugeSources

@Suite("Qui consomme : sources") struct QuiConsommeSourcesTests {
  func reponse(_ cache: Cache, id: String, t: Double, session: String, cwd: String?, sortie: Int) throws {
    try cache.base.requete("""
      INSERT INTO reponses (message_id, request_id, modele, horodatage, session_id, cwd, entrypoint, agent_id,
        entree, sortie, lecture_cache, ecriture_cache, ecriture_5m, ecriture_1h)
      VALUES (?, 'r', 'claude-opus-5-5', ?, ?, ?, NULL, NULL, 5, ?, 100, 3, 3, 0)
      """, [.texte(id), .reel(t), .texte(session), cwd.map(Valeur.texte) ?? .nul, .entier(sortie)])
  }

  @Test("EX6 — chaque réponse arrive avec sa session, son dossier (absent, il reste absent) et son coût")
  func ex6() throws {
    let cache = try cacheNeuf(try dossierTemporaire())
    try reponse(cache, id: "m1", t: 1000, session: "s1", cwd: "/u/x/etudes", sortie: 10)
    try reponse(cache, id: "m2", t: 2000, session: "s2", cwd: nil, sortie: 2)
    let (situees, nonReparties) = try cache.reponsesSituees()
    // Entrée 5, lecture 100, écriture 3 en 5 min ; sortie 10 puis 2 : 68,75 et 28,75.
    #expect(situees.sorted { $0.t < $1.t } == [ReponseSituee(t: 1000, modele: "claude-opus-5-5", session: "s1", cwd: "/u/x/etudes", cout: 68.75),
                                                ReponseSituee(t: 2000, modele: "claude-opus-5-5", session: "s2", cwd: nil, cout: 28.75)])
    #expect(nonReparties == 0)
    #expect(try cache.reponsesCoutees().reponses.map(\.cout).sorted() == [28.75, 68.75])
  }

  @Test("EX7 — les titres de session, par identifiant")
  func ex7() throws {
    let cache = try cacheNeuf(try dossierTemporaire())
    #expect(try cache.titres() == [:])
    try cache.base.requete("INSERT INTO titres (session_id, titre) VALUES ('s1', 'Réglage de la jauge'), ('s2', 'Agenda')")
    #expect(try cache.titres() == ["s1": "Réglage de la jauge", "s2": "Agenda"])
  }
}
