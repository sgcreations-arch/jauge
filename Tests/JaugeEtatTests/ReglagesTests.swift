import Foundation
import Testing
@testable import JaugeEtat
@testable import JaugeMoteur

@Suite("Réglages") struct ReglagesTests {
  let catalogue = Data(#"""
    {"releve_le":"2026-12-07","source":"essai","forfaits":[
     {"nom":"Pro","prix_mensuel":20,"cinq_heures":1,"semaine":1,"fable":"credits"},
     {"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}
    """#.utf8)

  /// Un reglages.json valide, dont un champ est remplacé (ou retiré si `valeur` est nil).
  func texte(_ cle: String? = nil, _ valeur: String? = nil) -> String {
    var champs: [(String, String)] = [("version", "2"), ("marge", "5"), ("heure_debut_jour", "4"), ("seuils_semaine", "[80, 90]"),
                                      ("seuil_cinq_heures", "90"), ("mois_forfait", "3"),
                                      ("resets", #"[{"sorte": "fable", "expiration": "2027-03-09T08:00:00Z"}]"#),
                                      ("resets_detectes_jusqua", #""2026-12-07T12:00:00Z""#),
                                      ("catalogue", String(decoding: catalogue, as: UTF8.self))]
    if let cle {
      if let i = champs.firstIndex(where: { $0.0 == cle }) {
        if let valeur { champs[i].1 = valeur } else { champs.remove(at: i) }
      } else if let valeur {
        champs.append((cle, valeur))
      }
    }
    return "{" + champs.map { #""\#($0.0)": \#($0.1)"# }.joined(separator: ", ") + "}"
  }

  @Test("RG1 — un reglages.json illisible est refusé et nommé, jamais remplacé par les valeurs proposées")
  func rg1() throws {
    let d = try dossierTemporaire()
    let fichier = d.appending(path: "reglages.json")
    try ecrire("{\"version\": 1, \"marge\": ", dans: fichier)
    #expect(throws: ErreurReglages(description: "reglages.json illisible : ce n'est pas un objet JSON")) {
      try chargerReglages(dossier: d, catalogueInitial: catalogue, maintenant: instant("2026-12-07T12:00:00Z"))
    }
    #expect(String(decoding: try Data(contentsOf: fichier), as: UTF8.self) == "{\"version\": 1, \"marge\": ")
    #expect(!FileManager.default.fileExists(atPath: d.appending(path: "reglages.json.bak").path))
  }

  @Test("RG2 — absent, il est créé avec les valeurs proposées et le catalogue donné, puis se relit à l'identique")
  func rg2() throws {
    let d = try dossierTemporaire().appending(path: "Jauge")
    let (r, cree) = try chargerReglages(dossier: d, catalogueInitial: catalogue, maintenant: instant("2026-12-07T12:00:00Z"))
    #expect(cree)
    #expect(r.marge == 5 && r.heureDebutJour == 4 && r.seuilsSemaine == [80, 90] && r.seuilCinqHeures == 90 && r.moisForfait == 3)
    #expect(r.resets.isEmpty)
    #expect(r.catalogue.forfaits.map(\.nom) == ["Pro", "Max"])
    let (relu, recree) = try chargerReglages(dossier: d, catalogueInitial: nil, maintenant: instant("2026-12-07T12:00:00Z"))
    #expect(!recree)
    #expect(relu == r)
    let autre = try dossierTemporaire()
    #expect(throws: ErreurReglages(description: "reglages.json absent de \(autre.path), et aucun catalogue pour le créer")) {
      try chargerReglages(dossier: autre, catalogueInitial: nil, maintenant: instant("2026-12-07T12:00:00Z"))
    }
    #expect(!FileManager.default.fileExists(atPath: autre.appending(path: "reglages.json").path))
  }

  @Test("RG3 — chaque champ faux est refusé en le nommant", arguments: [
    ("version", "1", "version 1 inconnue, seules les versions 2 et 3 se lisent"),
    ("resets_detectes_jusqua", nil, "« resets_detectes_jusqua » manque"),
    ("resets_detectes_jusqua", #""hier""#, "« resets_detectes_jusqua » manque ou n'est pas une date ISO 8601"),
    ("marge", nil, "« marge » manque"),
    ("marge", #""5""#, "« marge » manque ou n'est pas un nombre"),
    ("marge", "true", "« marge » manque ou n'est pas un nombre"),
    ("heure_debut_jour", "24", "« heure_debut_jour » hors de 0 à 23"),
    ("heure_debut_jour", "4.5", "« heure_debut_jour » n'est pas un entier"),
    ("seuils_semaine", "[90, 80]", "« seuils_semaine »"),
    ("mois_forfait", "0", "« mois_forfait » doit valoir au moins 1"),
    ("resets", #"[{"sorte": "hebdo", "expiration": "2027-03-09T08:00:00Z"}]"#, "reset n° 1 illisible"),
    ("resets", #"[{"sorte": "fable", "expiration": "demain"}]"#, "reset n° 1 illisible"),
    ("marges", "5", "champ inconnu « marges »"),
    ("catalogue", #"{"releve_le": "2026-12-07", "source": "essai", "forfaits": []}"#, "catalogue refusé"),
  ] as [(String, String?, String)])
  func rg3(cle: String, valeur: String?, attendu: String) throws {
    do {
      _ = try lireReglages(Data(texte(cle, valeur).utf8))
      Issue.record("accepté : \(cle) = \(valeur ?? "absent")")
    } catch let e as ErreurReglages {
      #expect(e.description.contains(attendu), "\(e.description)")
    }
  }

  @Test("RG4 — enregistrer garde la version d'avant dans reglages.json.bak")
  func rg4() throws {
    let d = try dossierTemporaire()
    var (r, _) = try chargerReglages(dossier: d, catalogueInitial: catalogue, maintenant: instant("2026-12-07T12:00:00Z"))
    let avant = try Data(contentsOf: d.appending(path: "reglages.json"))
    r.resets.append(ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z")))
    try enregistrerReglages(r, dossier: d)
    #expect(try Data(contentsOf: d.appending(path: "reglages.json.bak")) == avant)
    #expect(try chargerReglages(dossier: d, catalogueInitial: catalogue, maintenant: instant("2026-12-07T12:00:00Z")).reglages == r)
    #expect(String(decoding: try Data(contentsOf: d.appending(path: "reglages.json")), as: UTF8.self)
              .contains(#""expiration" : "2026-12-10T22:00:00Z""#))
  }

  @Test("RG5 — les réglages font les entrées des calculs : marge, début de journée, mois, resets, catalogue")
  func rg5() throws {
    // Des valeurs autres que les proposées : une valeur qui n'atteindrait pas les entrées s'y lirait quand même.
    var r = try lireReglages(Data(texte("marge", "12").utf8))
    r.heureDebutJour = 7
    r.moisForfait = 6
    let e = r.entrees()
    #expect(e.budget.marge == 12 && e.budget.heureDebutJour == 7 && e.forfait.mois == 6)
    #expect(e.resets == [ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T08:00:00Z"))])
    #expect(e.catalogue == r.catalogue)
    #expect(resetDeclare("complet:2026-12-10T22:00:00Z") == ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z")))
    #expect(resetDeclare("hebdo:2026-12-10T22:00:00Z") == nil)
  }

  @Test("RG6 — le catalogue se réécrit tel qu'il a été lu : 21.6 reste 21.6, à la création comme à l'enregistrement")
  func rg6() throws {
    let d = try dossierTemporaire()
    let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Pro","prix_mensuel":21.6,"cinq_heures":1,"semaine":1,"fable":"credits"}]}"#.utf8)
    var (r, _) = try chargerReglages(dossier: d, catalogueInitial: catalogue, maintenant: instant("2026-12-07T12:00:00Z"))
    let cree = String(decoding: try Data(contentsOf: d.appending(path: "reglages.json")), as: UTF8.self)
    #expect(cree.contains(#""prix_mensuel" : 21.6,"#), "\(cree)")
    r.resets.append(ResetDeclare(sorte: .fable, expiration: instant("2027-03-09T08:00:00Z")))
    try enregistrerReglages(r, dossier: d)
    let enregistre = String(decoding: try Data(contentsOf: d.appending(path: "reglages.json")), as: UTF8.self)
    #expect(enregistre.contains(#""prix_mensuel" : 21.6,"#), "\(enregistre)")
    #expect(try chargerReglages(dossier: d, catalogueInitial: nil, maintenant: instant("2026-12-07T12:00:00Z")).reglages.catalogue.forfaits[0].prixMensuel == 21.6)
  }
}
