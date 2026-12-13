import Foundation
import JaugeMoteur
import JaugeSources

/// Une valeur JSON quelconque, gardée telle qu'elle a été lue. `JSONEncoder` écrit chaque nombre
/// sous sa forme la plus courte (21.6), là où `JSONSerialization` en écrit 17 chiffres
/// (21.600000000000001) : mesuré le 07/12/2026, c'est pourquoi les réglages passent par elle.
public indirect enum ValeurJSON: Codable, Equatable, Sendable {
  case nul
  case booleen(Bool)
  case nombre(Double)
  case texte(String)
  case liste([ValeurJSON])
  case objet([String: ValeurJSON])

  public init(from decoder: any Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .nul
    } else if let b = try? c.decode(Bool.self) {
      self = .booleen(b)
    } else if let n = try? c.decode(Double.self) {
      self = .nombre(n)
    } else if let t = try? c.decode(String.self) {
      self = .texte(t)
    } else if let l = try? c.decode([ValeurJSON].self) {
      self = .liste(l)
    } else {
      self = .objet(try c.decode([String: ValeurJSON].self))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .nul: try c.encodeNil()
    case .booleen(let b): try c.encode(b)
    case .nombre(let n): try c.encode(n)
    case .texte(let t): try c.encode(t)
    case .liste(let l): try c.encode(l)
    case .objet(let o): try c.encode(o)
    }
  }
}

/// `reglages.json` (conception 1.4) : ce qui a été choisi. Il ne se reconstruit pas : un
/// fichier illisible est refusé et nommé, jamais remplacé par des valeurs proposées (4.1).
public struct Reglages: Equatable, Sendable {
  /// Points gardés sous 100 % par le budget du jour (2.4).
  public var marge: Double
  /// L'heure où commence une journée (2.4, 2.6), de 0 à 23.
  public var heureDebutJour: Int
  /// Seuils d'alerte de la semaine et de la limite de 5 h, en % (3.3, lus à l'étape 6).
  public var seuilsSemaine: [Double]
  public var seuilCinqHeures: Double
  /// La période du verdict du forfait, en mois (2.7).
  public var moisForfait: Int
  /// Les resets gratuits déclarés (2.5).
  public var resets: [ResetDeclare]
  /// Jusqu'où les resets utilisés détectés ont été appliqués à la réserve (2.5) : un reset utilisé
  /// qui finit avant ne retire plus rien. À la création, l'instant de création.
  public var resetsDetectesJusqua: Double
  public let catalogue: Catalogue
  /// Le catalogue tel qu'il a été lu : réécrit tel quel, jamais reconstruit.
  let catalogueLu: ValeurJSON
  /// Les types de notification activés (3.3, 6b) ; tous, dans un fichier en version 2.
  public var notificationsActives: Set<TypeNotification>

  /// Les entrées des calculs : les paramètres proposés, et ce que les réglages décident.
  public func entrees() -> Entrees {
    var e = Entrees(resets: resets, catalogue: catalogue)
    e.budget.marge = marge
    e.budget.heureDebutJour = heureDebutJour
    e.forfait.mois = moisForfait
    e.detecteJusqua = resetsDetectesJusqua
    return e
  }
}

public struct ErreurReglages: Error, Equatable, CustomStringConvertible {
  public let description: String
}

/// `complet:<date ISO 8601>` ou `fable:<date ISO 8601>` : un reset déclaré, nil si illisible.
public func resetDeclare(_ texte: String) -> ResetDeclare? {
  guard let deux = texte.firstIndex(of: ":"), let sorte = SorteReset(rawValue: String(texte[..<deux])),
        let d = dateISO(String(texte[texte.index(after: deux)...])) else { return nil }
  return ResetDeclare(sorte: sorte, expiration: d.timeIntervalSince1970)
}

let champsReglages: Set<String> = ["version", "marge", "heure_debut_jour", "seuils_semaine", "seuil_cinq_heures", "mois_forfait",
                                   "resets", "resets_detectes_jusqua", "catalogue", "notifications"]

/// Le catalogue d'une valeur JSON, validé par `lireCatalogue`.
func catalogueDe(_ v: ValeurJSON) throws -> Catalogue {
  let e = JSONEncoder()
  e.outputFormatting = [.sortedKeys]
  return try lireCatalogue(try e.encode(v))
}

/// Lit `reglages.json` ; chaque refus nomme le champ en cause.
public func lireReglages(_ donnees: Data) throws -> Reglages {
  guard case .objet(let o)? = try? JSONDecoder().decode(ValeurJSON.self, from: donnees) else {
    throw ErreurReglages(description: "reglages.json illisible : ce n'est pas un objet JSON")
  }
  if let inconnu = o.keys.filter({ !champsReglages.contains($0) }).sorted().first {
    throw ErreurReglages(description: "reglages.json : champ inconnu « \(inconnu) »")
  }
  func nombre(_ cle: String) throws -> Double {
    guard case .nombre(let n)? = o[cle] else {
      throw ErreurReglages(description: "reglages.json : « \(cle) » manque ou n'est pas un nombre")
    }
    return n
  }
  func entier(_ cle: String) throws -> Int {
    let v = try nombre(cle)
    guard v == v.rounded(), abs(v) < 1e9 else { throw ErreurReglages(description: "reglages.json : « \(cle) » n'est pas un entier") }
    return Int(v)
  }
  let version = try entier("version")
  guard version == 2 || version == 3 else {
    throw ErreurReglages(description: "reglages.json : version \(version) inconnue, seules les versions 2 et 3 se lisent")
  }
  var actives = Set(TypeNotification.allCases)
  if version == 3 {
    guard case .objet(let n)? = o["notifications"] else {
      throw ErreurReglages(description: "reglages.json : « notifications » manque ou n'est pas un objet")
    }
    if let inconnu = n.keys.filter({ TypeNotification(rawValue: $0) == nil }).sorted().first {
      throw ErreurReglages(description: "reglages.json : type de notification inconnu « \(inconnu) »")
    }
    actives = []
    for t in TypeNotification.allCases {
      guard case .booleen(let b)? = n[t.rawValue] else {
        throw ErreurReglages(description: "reglages.json : « notifications.\(t.rawValue) » manque ou n'est pas vrai ou faux")
      }
      if b { actives.insert(t) }
    }
  } else if o["notifications"] != nil {
    throw ErreurReglages(description: "reglages.json : « notifications » n'existe qu'en version 3")
  }
  let marge = try nombre("marge")
  guard marge >= 0, marge < 100 else { throw ErreurReglages(description: "reglages.json : « marge » hors de 0 à 100") }
  let heure = try entier("heure_debut_jour")
  guard (0...23).contains(heure) else { throw ErreurReglages(description: "reglages.json : « heure_debut_jour » hors de 0 à 23") }
  var seuils: [Double] = []
  if case .liste(let l)? = o["seuils_semaine"] {
    for v in l {
      guard case .nombre(let n) = v else { break }
      seuils.append(n)
    }
    if seuils.count != l.count { seuils = [] }
  }
  guard !seuils.isEmpty, seuils.allSatisfy({ $0 > 0 && $0 <= 100 }), seuils == seuils.sorted() else {
    throw ErreurReglages(description: "reglages.json : « seuils_semaine » doit être une liste croissante de % entre 0 et 100")
  }
  let seuil5h = try nombre("seuil_cinq_heures")
  guard seuil5h > 0, seuil5h <= 100 else { throw ErreurReglages(description: "reglages.json : « seuil_cinq_heures » hors de 0 à 100") }
  let mois = try entier("mois_forfait")
  guard mois >= 1 else { throw ErreurReglages(description: "reglages.json : « mois_forfait » doit valoir au moins 1") }
  guard case .liste(let bruts)? = o["resets"] else {
    throw ErreurReglages(description: "reglages.json : « resets » manque ou n'est pas une liste")
  }
  var resets: [ResetDeclare] = []
  for (i, r) in bruts.enumerated() {
    guard case .objet(let x) = r, Set(x.keys) == ["sorte", "expiration"], case .texte(let s)? = x["sorte"],
          let sorte = SorteReset(rawValue: s), case .texte(let texte)? = x["expiration"], let d = dateISO(texte) else {
      throw ErreurReglages(description: "reglages.json : reset n° \(i + 1) illisible, attendu {\"sorte\": \"complet\" ou \"fable\", \"expiration\": date ISO 8601}")
    }
    resets.append(ResetDeclare(sorte: sorte, expiration: d.timeIntervalSince1970))
  }
  guard case .texte(let texteMarque)? = o["resets_detectes_jusqua"], let marque = dateISO(texteMarque) else {
    throw ErreurReglages(description: "reglages.json : « resets_detectes_jusqua » manque ou n'est pas une date ISO 8601")
  }
  guard let lu = o["catalogue"], case .objet = lu else {
    throw ErreurReglages(description: "reglages.json : « catalogue » manque ou n'est pas un objet")
  }
  let catalogue: Catalogue
  do {
    catalogue = try catalogueDe(lu)
  } catch let e as ErreurCatalogue {
    throw ErreurReglages(description: "reglages.json : catalogue refusé — \(e.description)")
  }
  return Reglages(marge: marge, heureDebutJour: heure, seuilsSemaine: seuils, seuilCinqHeures: seuil5h, moisForfait: mois,
                  resets: resets, resetsDetectesJusqua: marque.timeIntervalSince1970, catalogue: catalogue, catalogueLu: lu,
                  notificationsActives: actives)
}

/// Le texte de `reglages.json`, clés triées, relisible par `lireReglages`.
public func ecrireReglages(_ r: Reglages) throws -> Data {
  let format = ISO8601DateFormatter()
  let o: ValeurJSON = .objet([
    "version": .nombre(3), "marge": .nombre(r.marge), "heure_debut_jour": .nombre(Double(r.heureDebutJour)),
    "seuils_semaine": .liste(r.seuilsSemaine.map { .nombre($0) }), "seuil_cinq_heures": .nombre(r.seuilCinqHeures),
    "mois_forfait": .nombre(Double(r.moisForfait)),
    "resets": .liste(r.resets.map {
      .objet(["sorte": .texte($0.sorte.rawValue), "expiration": .texte(format.string(from: Date(timeIntervalSince1970: $0.expiration)))])
    }),
    "resets_detectes_jusqua": .texte(format.string(from: Date(timeIntervalSince1970: r.resetsDetectesJusqua))),
    "catalogue": r.catalogueLu,
    "notifications": .objet(Dictionary(uniqueKeysWithValues: TypeNotification.allCases.map {
      ($0.rawValue, ValeurJSON.booleen(r.notificationsActives.contains($0)))
    })),
  ])
  let e = JSONEncoder()
  e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
  return try e.encode(o) + Data("\n".utf8)
}

/// Les valeurs proposées (conception 4.1) et le catalogue donné ; la marque de détection est
/// `maintenant` : un reset utilisé avant la création ne retire rien.
public func reglagesProposes(catalogue: Data, maintenant: Double) throws -> Reglages {
  guard let lu = try? JSONDecoder().decode(ValeurJSON.self, from: catalogue), case .objet = lu else {
    throw ErreurReglages(description: "catalogue initial illisible : ce n'est pas un objet JSON")
  }
  let c: Catalogue
  do {
    c = try catalogueDe(lu)
  } catch let e as ErreurCatalogue {
    throw ErreurReglages(description: "catalogue initial refusé — \(e.description)")
  }
  return Reglages(marge: 5, heureDebutJour: 4, seuilsSemaine: [80, 90], seuilCinqHeures: 90, moisForfait: 3, resets: [],
                  resetsDetectesJusqua: maintenant, catalogue: c, catalogueLu: lu, notificationsActives: Set(TypeNotification.allCases))
}

/// Lit `reglages.json` dans `dossier` ; absent, le crée avec les valeurs proposées et le catalogue
/// donné, et refuse sans catalogue. Illisible, il est refusé et reste tel quel.
public func chargerReglages(dossier: URL, catalogueInitial: Data?, maintenant: Double) throws -> (reglages: Reglages, cree: Bool) {
  let fichier = dossier.appending(path: "reglages.json")
  guard FileManager.default.fileExists(atPath: fichier.path) else {
    guard let catalogueInitial else {
      throw ErreurReglages(description: "reglages.json absent de \(dossier.path), et aucun catalogue pour le créer")
    }
    let r = try reglagesProposes(catalogue: catalogueInitial, maintenant: maintenant)
    try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
    try ecrireReglages(r).write(to: fichier, options: .atomic)
    return (r, true)
  }
  let donnees: Data
  do {
    donnees = try Data(contentsOf: fichier)
  } catch {
    throw ErreurReglages(description: "reglages.json illisible : \(fichier.path) ne s'ouvre pas")
  }
  return (try lireReglages(donnees), false)
}

/// Conception 2.5 : les réglages après les resets utilisés que l'état a détectés depuis la
/// marque — retirés de la réserve par la même règle que `Etat.retraits`, et la marque avancée
/// jusqu'au dernier, pour ne jamais retirer deux fois. nil : rien de neuf.
public func appliquerRetraits(_ r: Reglages, etat: Etat) -> Reglages? {
  let nouveaux = resetsNonAppliques(etat.resetsUtilises, depuis: r.resetsDetectesJusqua)
  guard let fin = nouveaux.map(\.fin).max() else { return nil }
  var s = r
  s.resets = retirerDeLaReserve(nouveaux, reserve: r.resets).reste
  s.resetsDetectesJusqua = fin
  return s
}

/// Conception 3.2 (5b) : les resets déclarés dont l'expiration est passée, retirés de la réserve —
/// seulement quand une mesure de la jauge semaine est postérieure à leur expiration. Un reset
/// utilisé juste avant d'expirer est alors déjà détecté, et retiré comme utilisé : les retraits
/// passent d'abord. nil : rien à retirer, ou la jauge semaine n'a pas été mesurée depuis.
public func retirerExpires(_ r: Reglages, etat: Etat) -> (reglages: Reglages, retires: [ResetDeclare])? {
  guard let mesure = etat.semaine("semaine")?.etat?.depart.mesure.t else { return nil }
  let expire = { (x: ResetDeclare) in x.expiration <= etat.maintenant && x.expiration < mesure }
  let retires = r.resets.filter(expire)
  guard !retires.isEmpty else { return nil }
  var s = r
  s.resets = r.resets.filter { !expire($0) }
  return (s, retires)
}

/// Déclare `nombre` resets de cette sorte et de cette expiration (la page « Votre utilisation »
/// groupe ceux qui expirent ensemble). Refusé, et rien n'est changé : un nombre hors de 1 à 10, une
/// expiration déjà passée.
public func declarerResets(_ r: Reglages, sorte: SorteReset, expiration: Double, nombre: Int, maintenant: Double) throws -> Reglages {
  guard (1...10).contains(nombre) else {
    throw ErreurReglages(description: "nombre de resets hors de 1 à 10 (\(nombre)) : rien n'est déclaré")
  }
  guard expiration > maintenant else {
    throw ErreurReglages(description: "cette expiration est déjà passée : rien n'est déclaré")
  }
  var s = r
  s.resets += Array(repeating: ResetDeclare(sorte: sorte, expiration: expiration), count: nombre)
  return s
}

/// Retire un seul exemplaire de ce reset ; refusé, et rien n'est changé, s'il n'est plus dans la
/// réserve.
public func retirerReset(_ r: Reglages, _ reset: ResetDeclare) throws -> Reglages {
  guard let i = r.resets.firstIndex(of: reset) else {
    throw ErreurReglages(description: "ce reset n'est plus dans la réserve : rien n'est retiré")
  }
  var s = r
  s.resets.remove(at: i)
  return s
}

/// Enregistre les réglages ; la version d'avant est d'abord copiée dans `reglages.json.bak`.
public func enregistrerReglages(_ r: Reglages, dossier: URL) throws {
  let fichier = dossier.appending(path: "reglages.json"), copie = dossier.appending(path: "reglages.json.bak")
  let texte = try ecrireReglages(r)
  if FileManager.default.fileExists(atPath: fichier.path) {
    try Data(contentsOf: fichier).write(to: copie, options: .atomic)
  }
  try texte.write(to: fichier, options: .atomic)
}
