import Foundation

/// Ce que le cache sait de chaque source, pour le diagnostic (conception 3.2, 5e) : des nombres et
/// des dates, jamais un contenu. Une surface sans `entrypoint` est rendue nil.
public struct EtatCache: Equatable, Sendable {
  public struct Surface: Equatable, Sendable {
    public let nom: String?
    public let reponses: Int
  }
  public struct DerniereMesure: Equatable, Sendable {
    public let t: Double
    public let etat: String
    public let raison: String?
  }
  public var mesures = 0
  public var derniereMesure: DerniereMesure?
  public var reponses = 0
  /// Les surfaces vues, de la plus fréquente à la moins fréquente.
  public var surfaces: [Surface] = []
  /// Les fichiers de transcription dont une position est gardée.
  public var fichiersTranscriptions = 0
  public var releves = 0
  public var dernierReleve: Double?
  public var titres = 0
  public init() {}
}

/// Compte ce que le cache garde ; `transcriptions` est le dossier des transcriptions, pour ne
/// compter que leurs fichiers parmi les positions (les mesures du module en ont aussi).
public func etatDuCache(_ cache: Cache, transcriptions: URL) throws -> EtatCache {
  let b = cache.base
  var e = EtatCache()
  e.mesures = try b.entier("SELECT count(*) FROM mesures") ?? 0
  try b.requete("SELECT t, etat, raison FROM mesures ORDER BY t DESC LIMIT 1") { l in
    if let t = l.reel(0), let etat = l.texte(1) { e.derniereMesure = .init(t: t, etat: etat, raison: l.texte(2)) }
  }
  e.reponses = try b.entier("SELECT count(*) FROM reponses") ?? 0
  try b.requete("SELECT entrypoint, count(*) FROM reponses GROUP BY entrypoint ORDER BY count(*) DESC, entrypoint") { l in
    e.surfaces.append(.init(nom: l.texte(0), reponses: l.entier(1) ?? 0))
  }
  // Le relevé enregistre le chemin que rend le parcours du dossier, liens résolus : sous `/var`, il
  // devient `/private/var`. Le dossier se cherche donc sous ses deux écritures, telle quelle et résolue.
  var dossiers = [transcriptions.path]
  if let r = realpath(transcriptions.path, nil) {
    dossiers.append(String(cString: r))
    free(r)
  }
  let prefixes = Array(Set(dossiers.map { $0.hasSuffix("/") ? $0 : $0 + "/" })).sorted()
  // substr compte en caractères (points de code), pas en octets.
  let condition = prefixes.map { _ in "substr(chemin, 1, ?) = ?" }.joined(separator: " OR ")
  e.fichiersTranscriptions = try b.entier("SELECT count(*) FROM positions WHERE \(condition)",
                                          prefixes.flatMap { [.entier($0.unicodeScalars.count), .texte($0)] }) ?? 0
  e.releves = try b.entier("SELECT count(*) FROM releves") ?? 0
  try b.requete("SELECT max(t) FROM releves") { l in e.dernierReleve = l.reel(0) }
  e.titres = try b.entier("SELECT count(*) FROM titres") ?? 0
  return e
}
