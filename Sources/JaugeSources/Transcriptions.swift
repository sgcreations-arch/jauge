import Foundation

public struct Reponse: Equatable, Sendable {
  public let messageId: String
  public let requestId: String
  public let modele: String
  public let horodatage: Date
  public let sessionId: String
  public let cwd: String?
  public let entrypoint: String?
  public let agentId: String?
  public let entree: Int
  public let sortie: Int
  public let lectureCache: Int
  public let ecritureCache: Int
  public let ecriture5m: Int?
  public let ecriture1h: Int?
}

public enum LectureTranscription: Equatable, Sendable {
  case reponse(Reponse)
  case ignoree
  case illisible
}

private struct TypeSeul: Decodable { let type: String? }

// Seuls ces champs sont décodés : ni `content`, ni prompt, ni outil n'ont de place ici (1.3).
private struct LigneBrute: Decodable {
  let message: MessageBrut?
  let requestId: String?
  let timestamp: String?
  let sessionId: String?
  let cwd: String?
  let entrypoint: String?
  let agentId: String?
}

private struct MessageBrut: Decodable {
  let id: String?
  let model: String?
  let usage: UsageBrut?
}

private struct UsageBrut: Decodable {
  let input_tokens: Int?
  let output_tokens: Int?
  let cache_read_input_tokens: Int?
  let cache_creation_input_tokens: Int?
  let cache_creation: EcritureBrute?
}

private struct EcritureBrute: Decodable {
  let ephemeral_5m_input_tokens: Int?
  let ephemeral_1h_input_tokens: Int?
}

private let marqueUsage = Data("\"usage\"".utf8)

/// Une ligne de transcription. Compte seulement une réponse de modèle portant un usage ;
/// `<synthetic>` est écarté. Un champ obligatoire absent rend la ligne illisible, jamais 0.
public func lireLigneTranscription(_ donnees: Data) -> LectureTranscription {
  guard donnees.range(of: marqueUsage) != nil else { return .ignoree }
  let decodeur = JSONDecoder()
  guard let genre = try? decodeur.decode(TypeSeul.self, from: donnees) else { return .illisible }
  guard genre.type == "assistant" else { return .ignoree }
  guard let b = try? decodeur.decode(LigneBrute.self, from: donnees) else { return .illisible }
  guard let m = b.message, let u = m.usage else { return .ignoree }
  if m.model == "<synthetic>" { return .ignoree }
  guard let id = m.id, let modele = m.model, let texte = b.timestamp, let horodatage = dateISO(texte),
        let session = b.sessionId, let entree = u.input_tokens, let sortie = u.output_tokens,
        let lecture = u.cache_read_input_tokens, let ecriture = u.cache_creation_input_tokens else { return .illisible }
  // Sans `requestId` (seules des lignes <synthetic> en sont dépourvues, constaté le 06/12/2026),
  // la réponse se reconnaît à son seul `message.id`.
  return .reponse(Reponse(messageId: id, requestId: b.requestId ?? "", modele: modele, horodatage: horodatage,
                          sessionId: session, cwd: b.cwd, entrypoint: b.entrypoint, agentId: b.agentId,
                          entree: entree, sortie: sortie, lectureCache: lecture, ecritureCache: ecriture,
                          ecriture5m: u.cache_creation?.ephemeral_5m_input_tokens,
                          ecriture1h: u.cache_creation?.ephemeral_1h_input_tokens))
}

extension Cache {
  /// Une réponse déjà vue garde, pour chaque champ, la plus grande valeur, et sa première date.
  func enregistrer(_ r: Reponse) throws {
    try base.requete("""
      INSERT INTO reponses (message_id, request_id, modele, horodatage, session_id, cwd, entrypoint, agent_id,
        entree, sortie, lecture_cache, ecriture_cache, ecriture_5m, ecriture_1h)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (message_id, request_id) DO UPDATE SET
        horodatage = min(horodatage, excluded.horodatage),
        entree = max(entree, excluded.entree),
        sortie = max(sortie, excluded.sortie),
        lecture_cache = max(lecture_cache, excluded.lecture_cache),
        ecriture_cache = max(ecriture_cache, excluded.ecriture_cache),
        ecriture_5m = CASE WHEN ecriture_5m IS NULL THEN excluded.ecriture_5m
          WHEN excluded.ecriture_5m IS NULL THEN ecriture_5m ELSE max(ecriture_5m, excluded.ecriture_5m) END,
        ecriture_1h = CASE WHEN ecriture_1h IS NULL THEN excluded.ecriture_1h
          WHEN excluded.ecriture_1h IS NULL THEN ecriture_1h ELSE max(ecriture_1h, excluded.ecriture_1h) END
      """, [.texte(r.messageId), .texte(r.requestId), .texte(r.modele), .reel(r.horodatage.timeIntervalSince1970),
            .texte(r.sessionId), r.cwd.map(Valeur.texte) ?? .nul, r.entrypoint.map(Valeur.texte) ?? .nul,
            r.agentId.map(Valeur.texte) ?? .nul, .entier(r.entree), .entier(r.sortie), .entier(r.lectureCache),
            .entier(r.ecritureCache), r.ecriture5m.map(Valeur.entier) ?? .nul, r.ecriture1h.map(Valeur.entier) ?? .nul])
  }
}

/// Lit les transcriptions sous `dossier` (sessions et sous-agents), par morceaux.
public func releverTranscriptions(dossier: URL, cache: Cache) -> BilanSource {
  var bilan = BilanSource()
  guard let liste = fichiers(sous: dossier, garder: { $0.pathExtension == "jsonl" }, bilan: &bilan) else { return bilan }
  for url in liste {
    cache.lireNouvellesLignes(url, bilan: &bilan) { d in
      switch lireLigneTranscription(d) {
      case .reponse(let r): try cache.enregistrer(r); return true
      case .ignoree: return true
      case .illisible: return false
      }
    }
  }
  return bilan
}
