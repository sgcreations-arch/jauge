import Foundation
import Testing
import JaugeMoteur
@testable import JaugeSources

@Suite("Extraction") struct ExtractionTests {
  @Test("EX1 — les points d'une jauge viennent des mesures ; un % absent n'est pas un point")
  func ex1() throws {
    let d = try dossierTemporaire()
    let mesures = d.appending(path: "mesures")
    try ecrire([
      #"{"t":"2026-12-06T16:00:00.000Z","etat":"ok","jauges":[{"libelle":"Weekly · all models","pct":18,"remise":"2026-12-08T23:59:59.358Z"},{"libelle":"5-hour limit","pct":null,"remise":null}]}"#,
      #"{"t":"2026-12-06T16:05:00.000Z","etat":"ok","jauges":[{"libelle":"Weekly · all models","pct":19,"remise":"2026-12-08T23:59:59.358Z"}]}"#,
    ].joined(separator: "\n") + "\n", dans: mesures.appending(path: "2026-12-06.jsonl"))
    let cache = try cacheNeuf(d)
    _ = releverMesures(dossier: mesures, cache: cache)
    #expect(try cache.clesJauge() == ["cinq_heures", "semaine"])
    let points = try cache.pointsJauge(cle: "semaine")
    #expect(points.map(\.pct) == [18, 19])
    #expect(points.first?.remise == dateISO("2026-12-08T23:59:59.358Z")?.timeIntervalSince1970)
    #expect(try cache.pointsJauge(cle: "cinq_heures") == [])
  }

  @Test("EX2 — chaque réponse arrive avec sa famille et son coût")
  func ex2() throws {
    let d = try dossierTemporaire()
    let projets = d.appending(path: "projects")
    try ecrire(ligneReponse(id: "m1") + "\n" + ligneReponse(id: "m2", modele: "claude-haiku-5-5", sortie: 2) + "\n",
               dans: projets.appending(path: "p/s.jsonl"))
    let cache = try cacheNeuf(d)
    _ = releverTranscriptions(dossier: projets, cache: cache)
    let (reponses, nonReparties) = try cache.reponsesCoutees()
    // ligneReponse : entrée 5, lecture 100, écriture 3 en 5 min ; sortie 10 puis 2.
    // m1 : 5 + 50 + 10 + 3,75 = 68,75 ; m2 : 5 + 10 + 10 + 3,75 = 28,75.
    #expect(reponses.sorted { $0.cout > $1.cout }.map(\.famille) == [.opus, .haiku])
    #expect(reponses.map(\.cout).sorted() == [28.75, 68.75])
    #expect(nonReparties == 0)
  }

  @Test("EX3 — une écriture en cache non répartie est comptée à part")
  func ex3() throws {
    let d = try dossierTemporaire()
    let projets = d.appending(path: "projects")
    let ligne = #"{"type":"assistant","requestId":"r","timestamp":"2026-12-06T10:00:00.000Z","sessionId":"s","message":{"id":"m3","model":"claude-opus-5-5","usage":{"input_tokens":5,"output_tokens":10,"cache_read_input_tokens":100,"cache_creation_input_tokens":400}}}"#
    try ecrire(ligne + "\n", dans: projets.appending(path: "p/s.jsonl"))
    let cache = try cacheNeuf(d)
    _ = releverTranscriptions(dossier: projets, cache: cache)
    let (reponses, nonReparties) = try cache.reponsesCoutees()
    #expect(nonReparties == 1)
    #expect(reponses.map(\.cout) == [565])
  }

  @Test("EX4 — du cache au taux : un bloc gonflé ne déplace pas τ, les unités de temps concordent")
  func ex4() throws {
    // Jauge 5 h de 10 % à 28 %, un point par minute de 10:00 à 10:18 ; une réponse au milieu
    // de chaque minute de 10:01 à 10:15, sauf de 10:08 à 10:09 : le troisième bloc
    // (10:07 → 10:10) n'a qu'une réponse pour 3 points, comme gonflé par un usage ailleurs.
    let d = try dossierTemporaire()
    func deuxChiffres(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    let lignesMesure = (0...18).map { m in
      #"{"t":"2026-12-06T10:"# + deuxChiffres(m) + #":00.000Z","etat":"ok","jauges":[{"libelle":"5-hour limit","pct":"# + "\(10 + m)" + #","remise":"2026-12-06T15:00:00.000Z"}]}"#
    }
    try ecrire(lignesMesure.joined(separator: "\n") + "\n", dans: d.appending(path: "mesures/2026-12-06.jsonl"))
    let minutes = (1...15).filter { $0 != 8 && $0 != 9 }
    let lignesReponse = minutes.map { ligneReponse(id: "m\($0)", t: "2026-12-06T10:\(deuxChiffres($0)):30.000Z") }
    try ecrire(lignesReponse.joined(separator: "\n") + "\n", dans: d.appending(path: "projects/p/s.jsonl"))
    let cache = try cacheNeuf(d)
    _ = releverMesures(dossier: d.appending(path: "mesures"), cache: cache)
    _ = releverTranscriptions(dossier: d.appending(path: "projects"), cache: cache)
    let parametres = ParametresEtalonnage(seuilPoints: 3, minBlocs: 5, dominance: 0.9, toleranceRemise: 120)
    let tr = transitions(try cache.pointsJauge(cle: "cinq_heures"), toleranceRemise: parametres.toleranceRemise)
    let bs = blocs(tr, consommation: Consommation(try cache.reponsesCoutees().reponses), seuilPoints: parametres.seuilPoints)
    #expect(tr.count == 18)
    #expect(bs.count == 5)
    let e = etalonner(bs, familles: familles(pourJauge: "cinq_heures"), parametres: parametres)
    guard case .etalonne(let tau, _, _, let n)? = e.taux[.opus] else {
      Issue.record("opus non étalonné : \(String(describing: e.taux[.opus]))")
      return
    }
    // Quatre blocs à 3 réponses (3 × 68,75) pour 3 points ; la médiane les retient.
    #expect(abs(tau - 3.0 / 206.25) < 1e-12)
    #expect(n == 5)
  }
}
