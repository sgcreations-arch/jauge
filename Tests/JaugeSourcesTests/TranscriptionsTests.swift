import Foundation
import Testing
@testable import JaugeSources

/// Une ligne de réponse de modèle, forme constatée le 06/12/2026 ; valeurs inventées.
func ligneReponse(id: String, requete: String? = "req_1", modele: String = "claude-opus-5-5",
                  t: String = "2026-12-06T10:00:00.000Z", session: String = "sess-1", agent: String? = nil,
                  sortie: Int = 10, ecriture5m: Int? = 3, ecriture1h: Int? = 0, contenu: String = "bonjour") -> String {
  var usage: [String: Any] = ["input_tokens": 5, "output_tokens": sortie, "cache_read_input_tokens": 100,
                              "cache_creation_input_tokens": (ecriture5m ?? 0) + (ecriture1h ?? 0)]
  if ecriture5m != nil || ecriture1h != nil {
    var detail: [String: Any] = [:]
    if let v = ecriture5m { detail["ephemeral_5m_input_tokens"] = v }
    if let v = ecriture1h { detail["ephemeral_1h_input_tokens"] = v }
    usage["cache_creation"] = detail
  }
  let message: [String: Any] = ["id": id, "model": modele, "role": "assistant", "type": "message",
                                "content": [["type": "text", "text": contenu]], "usage": usage]
  var ligne: [String: Any] = ["type": "assistant", "timestamp": t, "sessionId": session, "cwd": "/Users/essai/projet",
                              "entrypoint": "claude-desktop", "uuid": UUID().uuidString, "message": message]
  if let r = requete { ligne["requestId"] = r }
  if let a = agent { ligne["agentId"] = a; ligne["isSidechain"] = true }
  return String(decoding: try! JSONSerialization.data(withJSONObject: ligne, options: [.sortedKeys]), as: UTF8.self)
}

@Suite("Transcriptions") struct TranscriptionsTests {
  func projets(_ d: URL) -> URL { d.appending(path: "projects") }
  func session(_ d: URL, _ nom: String = "sess-1") -> URL { projets(d).appending(path: "-Users-essai-projet/\(nom).jsonl") }

  @Test("TR1 — une réponse écrite trois fois est comptée une fois")
  func tr1() throws {
    let d = try dossierTemporaire()
    let l = ligneReponse(id: "msg_1")
    try ecrire([l, l, l].joined(separator: "\n") + "\n", dans: session(d))
    let cache = try cacheNeuf(d)
    let b = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(b.lignes == 3)
    #expect(try compte(cache, "reponses") == 1)
    #expect(try cache.base.entier("SELECT sum(sortie) FROM reponses") == 10)
  }

  @Test("TR2 — des copies à la sortie croissante gardent la plus grande, quel que soit l'ordre ou le fichier")
  func tr2() throws {
    let d = try dossierTemporaire()
    try ecrire(ligneReponse(id: "msg_1", sortie: 201) + "\n" + ligneReponse(id: "msg_1", sortie: 4) + "\n", dans: session(d))
    try ecrire(ligneReponse(id: "msg_1", sortie: 150) + "\n" + ligneReponse(id: "msg_1", requete: "req_2", sortie: 7) + "\n",
               dans: session(d, "sess-2"))
    let cache = try cacheNeuf(d)
    _ = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(try compte(cache, "reponses") == 2)
    #expect(try cache.base.entier("SELECT sortie FROM reponses WHERE request_id = 'req_1'") == 201)
    #expect(try cache.base.entier("SELECT sortie FROM reponses WHERE request_id = 'req_2'") == 7)
  }

  @Test("TR3 — <synthetic>, lignes d'autres types et réponses sans usage sont ignorées, pas illisibles")
  func tr3() throws {
    let d = try dossierTemporaire()
    let lignes = [
      ligneReponse(id: "msg_s", requete: nil, modele: "<synthetic>"),
      #"{"type":"cost-state","usage":{"x":1}}"#,
      #"{"type":"system","message":"un texte","usage":1}"#,
      #"{"type":"assistant","message":{"id":"msg_x","model":"claude-opus-5-5","content":[]},"timestamp":"2026-12-06T10:00:00Z","sessionId":"sess-1"}"#,
      #"{"type":"user","message":{"role":"user","content":"une question"},"sessionId":"sess-1"}"#,
      ligneReponse(id: "msg_ok"),
    ]
    try ecrire(lignes.joined(separator: "\n") + "\n", dans: session(d))
    let cache = try cacheNeuf(d)
    let b = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(b.lignes == 6)
    #expect(b.illisibles == 0)
    #expect(try compte(cache, "reponses") == 1)
  }

  @Test("TR4 — une réponse à qui manque un champ obligatoire est illisible et comptée, jamais mise à 0")
  func tr4() throws {
    let d = try dossierTemporaire()
    let sansSortie = #"{"type":"assistant","requestId":"r","timestamp":"2026-12-06T10:00:00Z","sessionId":"s","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":1,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
    let sansDate = #"{"type":"assistant","requestId":"r","sessionId":"s","message":{"id":"m2","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":2,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
    // Coupée après la marque "usage" : une ligne coupée avant n'aurait pu porter aucune réponse comptée.
    let tronquee = #"{"type":"assistant","requestId":"r","message":{"id":"m3","usage":{"input_tok"#
    try ecrire([sansSortie, sansDate, tronquee].joined(separator: "\n") + "\n", dans: session(d))
    let cache = try cacheNeuf(d)
    let b = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(b.illisibles == 3)
    #expect(try compte(cache, "reponses") == 0)
  }

  @Test("TR5 — sans détail 5 min / 1 h, l'écriture en cache est gardée sans être répartie")
  func tr5() throws {
    let d = try dossierTemporaire()
    try ecrire(ligneReponse(id: "m1", ecriture5m: nil, ecriture1h: nil) + "\n" + ligneReponse(id: "m2", ecriture5m: 4, ecriture1h: 6) + "\n",
               dans: session(d))
    let cache = try cacheNeuf(d)
    _ = releverTranscriptions(dossier: projets(d), cache: cache)
    var lignes: [String] = []
    try cache.base.requete("SELECT message_id, ecriture_cache, ecriture_5m, ecriture_1h FROM reponses ORDER BY message_id") { l in
      lignes.append("\(l.texte(0)!) \(l.entier(1)!) \(l.entier(2).map(String.init) ?? "NULL") \(l.entier(3).map(String.init) ?? "NULL")")
    }
    #expect(lignes == ["m1 0 NULL NULL", "m2 10 4 6"])
  }

  @Test("TR6 — les sous-agents sont lus, rattachés à leur session, avec leur agent")
  func tr6() throws {
    let d = try dossierTemporaire()
    let dossierSession = projets(d).appending(path: "-Users-essai-projet/sess-1")
    try ecrire(ligneReponse(id: "m_a", agent: "a1") + "\n", dans: dossierSession.appending(path: "subagents/agent-a1.jsonl"))
    try ecrire(ligneReponse(id: "m_w", agent: "w1") + "\n", dans: dossierSession.appending(path: "subagents/workflows/wf_1/agent-w1.jsonl"))
    let cache = try cacheNeuf(d)
    let b = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(b.fichiers == 2)
    var lignes: [String] = []
    try cache.base.requete("SELECT message_id, session_id, agent_id FROM reponses ORDER BY message_id") { l in
      lignes.append("\(l.texte(0)!) \(l.texte(1)!) \(l.texte(2)!)")
    }
    #expect(lignes == ["m_a sess-1 a1", "m_w sess-1 w1"])
  }

  @Test("TR7 — une seconde lecture ne prend que l'ajout ; un fichier réécrit est relu sans double compte")
  func tr7() throws {
    let d = try dossierTemporaire()
    try ecrire(ligneReponse(id: "m1") + "\n", dans: session(d))
    let cache = try cacheNeuf(d)
    _ = releverTranscriptions(dossier: projets(d), cache: cache)
    try ajouter(ligneReponse(id: "m2") + "\n", a: session(d))
    #expect(releverTranscriptions(dossier: projets(d), cache: cache).lignes == 1)
    try ecrire(ligneReponse(id: "m2") + "\n", dans: session(d))
    let b = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(b.relusEnEntier == 1)
    #expect(try compte(cache, "reponses") == 2)
  }

  @Test("TR8 — aucun texte de conversation n'entre dans la base")
  func tr8() throws {
    let d = try dossierTemporaire()
    let lignes = [
      ligneReponse(id: "m1", contenu: "SECRET-REPONSE"),
      #"{"type":"user","message":{"role":"user","content":"SECRET-PROMPT"},"sessionId":"sess-1","usage":1}"#,
      #"{"type":"assistant","requestId":"r9","timestamp":"2026-12-06T10:00:00Z","sessionId":"sess-1","message":{"id":"m9","model":"claude-opus-5-5","content":[{"type":"tool_use","input":{"commande":"SECRET-OUTIL"}}],"usage":{"input_tokens":1,"output_tokens":2,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#,
    ]
    try ecrire(lignes.joined(separator: "\n") + "\n", dans: session(d))
    let cache = try cacheNeuf(d)
    _ = releverTranscriptions(dossier: projets(d), cache: cache)
    #expect(try compte(cache, "reponses") == 2)
    #expect(try contient(d, "SECRET") == false)
  }
}
