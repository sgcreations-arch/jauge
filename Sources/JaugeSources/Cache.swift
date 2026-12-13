import Foundation

/// Le cache de Jauge. Il se reconstruit depuis les sources (conception 1.4) : une base
/// abîmée ou d'un autre schéma est effacée et refaite, et la raison est dite.
public final class Cache {
  public static let versionSchema = 1
  public let base: Base
  /// Pourquoi la base a été refaite à l'ouverture ; nil si elle était bonne, ou neuve.
  public let reconstruction: String?

  private init(base: Base, reconstruction: String?) {
    self.base = base
    self.reconstruction = reconstruction
  }

  public static func ouvrir(_ chemin: String) throws -> Cache {
    var raison: String?
    if FileManager.default.fileExists(atPath: chemin) {
      do {
        let base = try Base(chemin: chemin)
        let version = try base.entier("PRAGMA user_version")
        var controle: String?
        try base.requete("PRAGMA quick_check") { l in if controle == nil { controle = l.texte(0) } }
        if version == versionSchema && controle == "ok" { return Cache(base: base, reconstruction: nil) }
        raison = version != versionSchema
          ? "schéma \(version.map(String.init) ?? "illisible"), attendu \(versionSchema)"
          : "contrôle d'intégrité : \(controle ?? "sans réponse")"
      } catch {
        raison = "base illisible : \(error)"
      }
      for suffixe in ["", "-journal", "-wal", "-shm"] {
        try? FileManager.default.removeItem(atPath: chemin + suffixe)
      }
    }
    let base = try Base(chemin: chemin)
    try base.transaction {
      try base.executer(schema)
      try base.executer("PRAGMA user_version = \(versionSchema)")
    }
    return Cache(base: base, reconstruction: raison)
  }

  // Aucune colonne avec DEFAULT : une valeur absente s'écrit NULL (règle 7).
  static let schema = """
    CREATE TABLE positions (chemin TEXT PRIMARY KEY, octets INTEGER NOT NULL,
      longueur_empreinte INTEGER NOT NULL, empreinte INTEGER NOT NULL);
    CREATE TABLE mesures (t REAL PRIMARY KEY, etat TEXT NOT NULL, forfait TEXT, raison TEXT);
    CREATE TABLE jauges (t REAL NOT NULL, cle TEXT NOT NULL, libelle TEXT NOT NULL,
      pct REAL, remise REAL, PRIMARY KEY (t, cle));
    CREATE TABLE reponses (message_id TEXT NOT NULL, request_id TEXT NOT NULL, modele TEXT NOT NULL,
      horodatage REAL NOT NULL, session_id TEXT NOT NULL, cwd TEXT, entrypoint TEXT, agent_id TEXT,
      entree INTEGER NOT NULL, sortie INTEGER NOT NULL, lecture_cache INTEGER NOT NULL,
      ecriture_cache INTEGER NOT NULL, ecriture_5m INTEGER, ecriture_1h INTEGER,
      PRIMARY KEY (message_id, request_id));
    CREATE INDEX reponses_horodatage ON reponses (horodatage);
    CREATE TABLE releves (t REAL PRIMARY KEY, cinq_heures REAL, semaine REAL);
    CREATE TABLE titres (session_id TEXT PRIMARY KEY, titre TEXT NOT NULL);
    """
}
