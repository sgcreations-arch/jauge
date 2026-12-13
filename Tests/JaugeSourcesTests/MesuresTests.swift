import Foundation
import Testing
@testable import JaugeSources

@Suite("Mesures") struct MesuresTests {
  // Forme écrite par le module (étape 1, constatée le 06/12/2026) ; valeurs inventées.
  let ligneOk = #"{"t":"2026-12-06T15:04:12.000Z","etat":"ok","jauges":[{"libelle":"5-hour limit","pct":13,"remise":"2026-12-06T19:00:00.358Z"},{"libelle":"Weekly · all models","pct":14,"remise":"2026-12-09T00:00:00.358Z"},{"libelle":"Weekly · Fable","pct":0,"remise":"2026-12-09T00:00:00.000Z"}],"forfait":"Max"}"#

  @Test("MS1 — une ligne écrite par le module est lue, chaque jauge avec sa clé, son % et sa remise")
  func ms1() throws {
    let m = try #require(lireLigneMesure(Data(ligneOk.utf8)))
    #expect(m.t == dateISO("2026-12-06T15:04:12.000Z"))
    #expect(m.etat == .ok)
    #expect(m.forfait == "Max")
    #expect(m.jauges.map(\.cle) == ["cinq_heures", "semaine", "semaine_fable"])
    #expect(m.jauges.map(\.pct) == [13, 14, 0])
    #expect(m.jauges[1].remise == dateISO("2026-12-09T00:00:00.358Z"))
    #expect(m.raison == nil)
  }

  @Test("MS2 — les libellés connus ont leur clé ; un libellé inconnu est gardé tel quel")
  func ms2() {
    #expect(cleDeLibelle("5-hour limit") == "cinq_heures")
    #expect(cleDeLibelle("Weekly · all models") == "semaine")
    #expect(cleDeLibelle("Weekly · Fable") == "semaine_fable")
    #expect(cleDeLibelle("Weekly · Opus Max") == "semaine_opus_max")
    #expect(cleDeLibelle("Monthly · all models") == "Monthly · all models")
    #expect(cleDeLibelle("Weekly · ") == "Weekly · ")
  }

  @Test("MS3 — une mesure indisponible ou non applicable garde sa raison, sans jauge")
  func ms3() throws {
    let m = try #require(lireLigneMesure(Data(#"{"t":"2026-12-06T15:09:12.000Z","etat":"indisponible","raison":"get_usage a échoué : jauge: $.mcp.call: serveur absent"}"#.utf8)))
    #expect(m.etat == .indisponible)
    #expect(m.raison == "get_usage a échoué : jauge: $.mcp.call: serveur absent")
    #expect(m.jauges.isEmpty)
    let n = try #require(lireLigneMesure(Data(#"{"t":"2026-12-06T15:09:12Z","etat":"non_applicable","raison":"clé d’API"}"#.utf8)))
    #expect(n.etat == .non_applicable)
    #expect(n.t == dateISO("2026-12-06T15:09:12.000Z"))
  }

  @Test("MS4 — une ligne illisible ou hors contrat est refusée, jamais devinée")
  func ms4() {
    for ligne in [
      "pas du json",
      #"{"t":"2026-12-06T15:04:12Z","etat":"bizarre"}"#,
      #"{"t":"hier","etat":"ok","jauges":[]}"#,
      #"{"t":"2026-12-06T15:04:12Z","etat":"ok"}"#,
      #"{"t":"2026-12-06T15:04:12Z","etat":"ok","jauges":[{"libelle":"5-hour limit","pct":"13","remise":null}]}"#,
      #"{"t":"2026-12-06T15:04:12Z","etat":"ok","jauges":[{"libelle":"5-hour limit","pct":13,"remise":"jeudi"}]}"#,
    ] {
      #expect(lireLigneMesure(Data(ligne.utf8)) == nil, "\(ligne)")
    }
  }

  @Test("MS5 — un % ou une remise écrits null restent absents, jamais 0")
  func ms5() throws {
    let m = try #require(lireLigneMesure(Data(#"{"t":"2026-12-06T15:04:12Z","etat":"ok","jauges":[{"libelle":"Weekly · Nouveau","pct":null,"remise":null}]}"#.utf8)))
    #expect(m.jauges == [JaugeMesuree(cle: "semaine_nouveau", libelle: "Weekly · Nouveau", pct: nil, remise: nil)])
    #expect(m.forfait == nil)
  }

  @Test("MS6 — les fichiers du jour sont lus par morceaux, l'illisible compté, le dossier absent noté")
  func ms6() throws {
    let d = try dossierTemporaire()
    let mesures = d.appending(path: "mesures")
    let cache = try cacheNeuf(d)
    #expect(releverMesures(dossier: mesures, cache: cache).notes == ["dossier absent : \(mesures.path)"])

    try ecrire(ligneOk + "\npas du json\n", dans: mesures.appending(path: "2026-12-06.jsonl"))
    try ecrire(#"{"t":"2026-12-07T00:00:01Z","etat":"indisponible","raison":"x"}"# + "\n", dans: mesures.appending(path: "2026-12-07.jsonl"))
    try ecrire("ignoré\n", dans: mesures.appending(path: "notes.txt"))
    let un = releverMesures(dossier: mesures, cache: cache)
    #expect(un.fichiers == 2)
    #expect(un.lignes == 3)
    #expect(un.illisibles == 1)
    #expect(try compte(cache, "mesures") == 2)
    #expect(try compte(cache, "jauges") == 3)

    try ajouter(#"{"t":"2026-12-07T00:05:01Z","etat":"indisponible","raison":"y"}"# + "\n", a: mesures.appending(path: "2026-12-07.jsonl"))
    let deux = releverMesures(dossier: mesures, cache: cache)
    #expect(deux.lignes == 1)
    #expect(try compte(cache, "mesures") == 3)
    var pcts: [Double?] = []
    try cache.base.requete("SELECT pct FROM jauges ORDER BY cle") { l in pcts.append(l.reel(0)) }
    #expect(pcts == [13, 14, 0])
  }
}
