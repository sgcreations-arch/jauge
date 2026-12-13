import Foundation
@testable import JaugeSources

/// Un dossier temporaire neuf par test.
func dossierTemporaire() throws -> URL {
  let d = FileManager.default.temporaryDirectory.appending(path: "jauge-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
  return d
}

/// Écrit `texte` dans `url`, dossiers compris, en remplaçant tout.
func ecrire(_ texte: String, dans url: URL) throws {
  try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data(texte.utf8).write(to: url)
}

/// Un instant ISO 8601, en secondes.
func instant(_ texte: String) -> Double { dateISO(texte)!.timeIntervalSince1970 }

/// Une ligne de mesure du module (conception 1.4) ; chaque jauge : libellé, %, remise ou nil.
func ligneMesure(_ t: String, jauges: [(String, Double, String?)]) -> String {
  let js = jauges.map { j in
    #"{"libelle":"\#(j.0)","pct":\#(j.1),"remise":\#(j.2.map { #""\#($0)""# } ?? "null")}"#
  }.joined(separator: ",")
  return #"{"t":"\#(t)","etat":"ok","forfait":"Max","jauges":[\#(js)]}"#
}

/// Une réponse de transcription, réduite à ce que le relevé lit.
func ligneReponse(id: String, t: String) -> String {
  #"{"type":"assistant","requestId":"req-\#(id)","timestamp":"\#(t)","sessionId":"sess-1","cwd":"/Users/essai/projet","message":{"id":"\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":1000,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
}

/// Un Mac inventé — mesures du module, transcriptions, relevés de l'app —, relevé par le vrai
/// releveur dans un cache neuf.
func macInvente(mesures: [String], reponses: [String], releves: [(t: String, cinqHeures: Double, semaine: Double)]) throws -> Cache {
  let d = try dossierTemporaire()
  let chemins = Chemins(donnees: d.appending(path: "Jauge"), transcriptions: d.appending(path: "projects"),
                        appClaude: d.appending(path: "Claude"))
  try ecrire(mesures.joined(separator: "\n") + "\n", dans: chemins.mesures.appending(path: "2026-12-07.jsonl"))
  try ecrire(reponses.joined(separator: "\n") + "\n", dans: chemins.transcriptions.appending(path: "-Users-essai-projet/sess-1.jsonl"))
  let samples = releves.map { #"{"t":\#(Int(instant($0.t) * 1000)),"u":{"fh":\#($0.cinqHeures),"sd":\#($0.semaine)}}"# }
  try ecrire(#"{"version":1,"samples":[\#(samples.joined(separator: ","))]}"#, dans: chemins.historique)
  let cache = try Cache.ouvrir(d.appending(path: "cache.sqlite").path)
  _ = releverTout(chemins, cache: cache)
  return cache
}
