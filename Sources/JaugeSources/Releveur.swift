import Foundation

/// Où vivent les sources. Rien n'est hérité du shell (règle 5) : tout part du dossier
/// personnel de l'utilisatrice, tel que macOS le donne — mesuré le 06/12/2026, un `HOME`
/// faux ou absent ne le change pas.
public struct Chemins: Sendable {
  public let donnees: URL
  public let transcriptions: URL
  public let appClaude: URL

  public init(donnees: URL, transcriptions: URL, appClaude: URL) {
    self.donnees = donnees
    self.transcriptions = transcriptions
    self.appClaude = appClaude
  }

  public static func reels() -> Chemins {
    let maison = FileManager.default.homeDirectoryForCurrentUser
    let support = maison.appending(path: "Library/Application Support")
    return Chemins(donnees: support.appending(path: "Jauge"), transcriptions: maison.appending(path: ".claude/projects"),
                   appClaude: support.appending(path: "Claude"))
  }

  public var mesures: URL { donnees.appending(path: "mesures") }
  public var historique: URL { appClaude.appending(path: "plan-usage-history.json") }
  public var sessionsApp: URL { appClaude.appending(path: "claude-code-sessions") }
}

public struct Bilan: Equatable, Sendable {
  public var mesures: BilanSource
  public var transcriptions: BilanSource
  public var releves: BilanSource
  public var titres: BilanSource
}

/// Un cycle de lecture de toutes les sources. Chacune a son bilan : une source en panne
/// est nommée dans le sien et n'arrête pas les autres.
public func releverTout(_ chemins: Chemins, cache: Cache) -> Bilan {
  Bilan(mesures: releverMesures(dossier: chemins.mesures, cache: cache),
        transcriptions: releverTranscriptions(dossier: chemins.transcriptions, cache: cache),
        releves: releverReleves(fichier: chemins.historique, cache: cache),
        titres: releverTitres(dossier: chemins.sessionsApp, cache: cache))
}
