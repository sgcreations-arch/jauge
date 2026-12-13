import Foundation
import JaugeMoteur

/// Le catalogue en JSON, dans la forme que `lireCatalogue` lit : `null` pour l'inconnu.
func valeurCatalogue(_ c: Catalogue) -> ValeurJSON {
  func cap(_ x: Capacite) -> ValeurJSON {
    switch x {
    case .fois(let n): .nombre(n)
    case .sansLimite: .texte("sans_limite")
    case .inconnue: .nul
    }
  }
  return .objet([
    "releve_le": .texte(c.releveLe), "source": .texte(c.source),
    "forfaits": .liste(c.forfaits.map { f in
      let fable: ValeurJSON = switch f.fable {
      case .inclus(let p): .nombre(p)
      case .enCredits: .texte("credits")
      case .absent: .texte("absent")
      case .inconnu: .nul
      }
      return .objet(["nom": .texte(f.nom), "prix_mensuel": .nombre(f.prixMensuel), "cinq_heures": cap(f.cinqHeures),
                     "semaine": cap(f.semaine), "fable": fable])
    }),
  ])
}

/// Les réglages avec ce catalogue, validé comme au chargement : refusé, la faute nommée.
func avecCatalogue(_ r: Reglages, _ lu: ValeurJSON) throws -> Reglages {
  let c: Catalogue
  do {
    c = try catalogueDe(lu)
  } catch let e as ErreurCatalogue {
    throw ErreurReglages(description: "catalogue refusé — \(e.description) : rien n'est enregistré")
  }
  return Reglages(marge: r.marge, heureDebutJour: r.heureDebutJour, seuilsSemaine: r.seuilsSemaine, seuilCinqHeures: r.seuilCinqHeures,
                  moisForfait: r.moisForfait, resets: r.resets, resetsDetectesJusqua: r.resetsDetectesJusqua, catalogue: c,
                  catalogueLu: lu, notificationsActives: r.notificationsActives)
}

/// Conception 3.2 (5d) : les forfaits du catalogue, modifiés dans l'onglet Forfait. Les mêmes
/// forfaits, dans le même ordre : aucun ne s'ajoute, ne se retire ni ne se renomme. La date du
/// relevé et la source restent celles du relevé. Refusé, et rien n'est changé : un catalogue
/// fautif, ou identique.
public func modifierCatalogue(_ r: Reglages, forfaits: [Forfait]) throws -> Reglages {
  guard forfaits.map(\.nom) == r.catalogue.forfaits.map(\.nom) else {
    throw ErreurReglages(description: "les forfaits ne sont plus ceux du catalogue : rien n'est enregistré")
  }
  let s = try avecCatalogue(r, valeurCatalogue(Catalogue(releveLe: r.catalogue.releveLe, source: r.catalogue.source, forfaits: forfaits)))
  guard s.catalogue != r.catalogue else { throw ErreurReglages(description: "le catalogue n'a pas changé : rien n'est enregistré") }
  return s
}

/// « Revenir au catalogue relevé » : celui livré avec l'appli, tel quel. Refusé s'il est déjà
/// celui des réglages, absent ou illisible.
public func remettreCatalogue(_ r: Reglages, releve: Data?) throws -> Reglages {
  guard let releve else {
    throw ErreurReglages(description: "aucun catalogue relevé livré avec l'appli : rien n'est enregistré")
  }
  guard let lu = try? JSONDecoder().decode(ValeurJSON.self, from: releve), case .objet = lu else {
    throw ErreurReglages(description: "catalogue relevé illisible : rien n'est enregistré")
  }
  let s = try avecCatalogue(r, lu)
  guard s.catalogue != r.catalogue else {
    throw ErreurReglages(description: "le catalogue est déjà celui du relevé : rien n'est enregistré")
  }
  return s
}

/// La ligne du journal : les forfaits dont quelque chose a changé, nommés.
public func texteCatalogueModifie(avant: Catalogue, apres: Catalogue) -> String {
  let changes = zip(avant.forfaits, apres.forfaits).filter { $0 != $1 }.map(\.1.nom)
  return "Catalogue modifié : " + (changes.isEmpty ? "rien de changé" : changes.joined(separator: ", "))
}

/// La ligne du journal quand le catalogue relevé est remis.
public func texteCatalogueRemis(_ c: Catalogue) -> String { "Catalogue relevé du \(dateReleve(c.releveLe)) remis" }
