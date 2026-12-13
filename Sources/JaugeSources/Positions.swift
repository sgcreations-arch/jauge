import Foundation

extension Cache {
  func position(de chemin: String) throws -> Position? {
    var p: Position?
    try base.requete("SELECT octets, longueur_empreinte, empreinte FROM positions WHERE chemin = ?", [.texte(chemin)]) { l in
      guard let o = l.entier(0), let n = l.entier(1), let e = l.entier(2) else {
        throw ErreurBase(description: "position illisible pour \(chemin)")
      }
      p = Position(octets: o, longueurEmpreinte: n, empreinte: UInt64(bitPattern: Int64(e)))
    }
    return p
  }

  func enregistrer(_ p: Position, pour chemin: String) throws {
    try base.requete("""
      INSERT INTO positions (chemin, octets, longueur_empreinte, empreinte) VALUES (?, ?, ?, ?)
      ON CONFLICT (chemin) DO UPDATE SET octets = excluded.octets,
        longueur_empreinte = excluded.longueur_empreinte, empreinte = excluded.empreinte
      """, [.texte(chemin), .entier(p.octets), .entier(p.longueurEmpreinte), .entier(Int(Int64(bitPattern: p.empreinte)))])
  }

  /// Lit les lignes nouvelles de `url` et les passe à `traiter`, qui rend `false` pour une
  /// ligne illisible ; écritures et position vont ensemble, dans une transaction. Une erreur
  /// annule le tout pour ce fichier, et elle est nommée dans le bilan.
  func lireNouvellesLignes(_ url: URL, bilan: inout BilanSource, traiter: (Data) throws -> Bool) {
    do {
      let (r, illisibles) = try base.transaction { () throws -> (ResultatLecture, Int) in
        var illisibles = 0
        let r = try LecteurLignes.lire(url, depuis: try position(de: url.path)) { d in
          if try !traiter(d) { illisibles += 1 }
        }
        try enregistrer(r.position, pour: url.path)
        return (r, illisibles)
      }
      bilan.fichiers += 1
      bilan.lignes += r.lignes
      bilan.illisibles += illisibles
      if r.reluEnEntier { bilan.relusEnEntier += 1 }
    } catch {
      bilan.erreurs.append("\(url.lastPathComponent) : \(error)")
    }
  }
}
