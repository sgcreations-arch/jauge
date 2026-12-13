import Foundation
import Testing
@testable import JaugeMoteur

@Suite("Catalogue des forfaits") struct CatalogueTests {
  func lire(_ json: String) throws -> Catalogue { try lireCatalogue(Data(json.utf8)) }

  func refus(_ json: String) -> String? {
    do { _ = try lire(json); return nil } catch let e as ErreurCatalogue { return e.description } catch { return "\(error)" }
  }

  // Valeurs inventées : seule la forme est celle de la page des tarifs.
  let exemple = #"""
    {"releve_le": "2026-01-02", "source": "page inventée", "forfaits": [
      {"nom": "Petit", "prix_mensuel": 10, "cinq_heures": 1, "semaine": 1, "fable": "credits"},
      {"nom": "Moyen", "prix_mensuel": 50, "cinq_heures": 4, "semaine": 4, "fable": 0.5},
      {"nom": "Grand", "prix_mensuel": 90, "cinq_heures": "sans_limite", "semaine": 8, "fable": 0.5},
      {"nom": "Gratuit", "prix_mensuel": 0, "cinq_heures": null, "semaine": null, "fable": "absent"}]}
    """#

  @Test("CT1 — chaque limite a sa capacité : un forfait sans limite de 5 h, et Fable payé en crédits, se lisent")
  func ct1() throws {
    let c = try lire(exemple)
    #expect(c.releveLe == "2026-01-02")
    #expect(c.source == "page inventée")
    #expect(c.forfaits.map(\.nom) == ["Petit", "Moyen", "Grand", "Gratuit"])
    #expect(c.forfaits[0] == Forfait(nom: "Petit", prixMensuel: 10, cinqHeures: .fois(1), semaine: .fois(1), fable: .enCredits))
    #expect(c.forfaits[1].fable == .inclus(part: 0.5))
    #expect(c.forfaits[2].cinqHeures == .sansLimite)
    #expect(c.forfaits[2].semaine == .fois(8))
  }

  @Test("CT2 — une valeur que la page ne chiffre pas est inconnue, jamais remplacée")
  func ct2() throws {
    let g = try lire(exemple).forfaits[3]
    #expect(g.cinqHeures == .inconnue)
    #expect(g.semaine == .inconnue)
    #expect(g.fable == .absent)
    let f = try lire(#"{"releve_le": "x", "source": "y", "forfaits": [{"nom": "A", "prix_mensuel": 1, "cinq_heures": 1, "semaine": 1, "fable": null}]}"#)
    #expect(f.forfaits[0].fable == .inconnu)
  }

  @Test("CT3 — le forfait se retrouve par son nom, la casse ignorée ; un nom absent ne rend rien")
  func ct3() throws {
    let c = try lire(exemple)
    #expect(c.forfait(nomme: "moyen")?.prixMensuel == 50)
    #expect(c.forfait(nomme: "MOYEN")?.nom == "Moyen")
    #expect(c.forfait(nomme: "Énorme") == nil)
  }

  @Test("CT4 — un catalogue fautif est refusé, et la faute est nommée")
  func ct4() {
    let f = { (champs: String) in #"{"releve_le": "x", "source": "y", "forfaits": [{"nom": "A", "# + champs + "}]}" }
    #expect(refus("pas du json") == "catalogue illisible : ce n'est pas le JSON attendu")
    #expect(refus(#"{"source": "y", "forfaits": []}"#) == "catalogue sans date de relevé (« releve_le »)")
    #expect(refus(#"{"releve_le": "x", "forfaits": []}"#) == "catalogue sans source (« source »)")
    #expect(refus(#"{"releve_le": "x", "source": "y", "forfaits": []}"#) == "catalogue sans aucun forfait")
    #expect(refus(f(#""prix_mensuel": -1, "cinq_heures": 1, "semaine": 1, "fable": null"#))
      == "forfait « A » : prix mensuel absent ou négatif")
    #expect(refus(f(#""prix_mensuel": 1, "cinq_heures": 0, "semaine": 1, "fable": null"#))
      == "forfait « A » : « cinq_heures » attend un nombre positif, « sans_limite » ou null")
    #expect(refus(f(#""prix_mensuel": 1, "cinq_heures": 1, "fable": null"#))
      == "forfait « A » : « semaine » manque (null si la capacité est inconnue)")
    #expect(refus(f(#""prix_mensuel": 1, "cinq_heures": 1, "semaine": 1, "fable": 1.5"#))
      == "forfait « A » : « fable » attend une part dans ]0, 1], « credits », « absent » ou null")
    #expect(refus(f(#""prix_mensuel": 1, "cinq_heures": 1, "semaine": 1"#))
      == "forfait « A » : « fable » manque (null s'il est inconnu)")
    #expect(refus(#"{"releve_le": "x", "source": "y", "forfaits": [{"prix_mensuel": 1, "cinq_heures": 1, "semaine": 1, "fable": null}]}"#)
      == "forfait n° 1 sans nom")
  }

  @Test("CT5 — deux forfaits du même nom, la casse ignorée, sont refusés")
  func ct5() {
    let a = #"{"nom": "Max", "prix_mensuel": 1, "cinq_heures": 1, "semaine": 1, "fable": null}"#
    let b = #"{"nom": "max", "prix_mensuel": 2, "cinq_heures": 2, "semaine": 2, "fable": null}"#
    #expect(refus(#"{"releve_le": "x", "source": "y", "forfaits": ["# + a + "," + b + "]}") == "forfait « max » en double")
  }

  @Test("CT6 — le catalogue livré dans le dépôt se lit, et dit d'où il vient")
  func ct6() throws {
    let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Donnees/catalogue-forfaits.json")
    let c = try lireCatalogue(Data(contentsOf: url))
    #expect(!c.releveLe.isEmpty)
    #expect(c.source.hasPrefix("https://"))
    #expect(!c.forfaits.isEmpty)
  }
}
