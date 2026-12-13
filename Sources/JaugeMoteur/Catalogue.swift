import Foundation

/// La capacité d'une limite, par rapport à celle de Pro (conception 2.7).
public enum Capacite: Equatable, Sendable {
  /// Tant de fois la limite de Pro.
  case fois(Double)
  /// Pas de limite : jamais bloquée.
  case sansLimite
  /// La page des tarifs ne la chiffre pas : le forfait n'est pas comparé.
  case inconnue
}

/// Ce que le forfait fait de Fable (conception 2.7).
public enum FableForfait: Equatable, Sendable {
  /// Inclus, jusqu'à cette part de la limite hebdomadaire.
  case inclus(part: Double)
  /// Payé en crédits d'utilisation, à un coût que Jauge ne chiffre pas.
  case enCredits
  /// Pas disponible.
  case absent
  /// La page des tarifs ne le dit pas.
  case inconnu
}

/// Un forfait du catalogue : nom, prix mensuel TTC, capacités par rapport à Pro.
public struct Forfait: Equatable, Sendable {
  public let nom: String
  public let prixMensuel: Double
  public let cinqHeures: Capacite
  public let semaine: Capacite
  public let fable: FableForfait

  public init(nom: String, prixMensuel: Double, cinqHeures: Capacite, semaine: Capacite, fable: FableForfait) {
    self.nom = nom
    self.prixMensuel = prixMensuel
    self.cinqHeures = cinqHeures
    self.semaine = semaine
    self.fable = fable
  }
}

/// Le catalogue des forfaits : un réglage, jamais une valeur écrite dans le code. Il dit d'où il
/// vient et quand il a été relevé.
public struct Catalogue: Equatable, Sendable {
  public let releveLe: String
  public let source: String
  public let forfaits: [Forfait]

  public init(releveLe: String, source: String, forfaits: [Forfait]) {
    self.releveLe = releveLe
    self.source = source
    self.forfaits = forfaits
  }

  /// Le forfait de ce nom, la casse ignorée (le module écrit « Max », le catalogue aussi).
  public func forfait(nomme nom: String) -> Forfait? {
    forfaits.first { $0.nom.lowercased() == nom.lowercased() }
  }
}

/// Un catalogue refusé : la raison est nommée, rien n'est remplacé.
public struct ErreurCatalogue: Error, Equatable, CustomStringConvertible {
  public let description: String
}

private struct CatalogueBrut: Decodable {
  let releve_le: String?
  let source: String?
  let forfaits: [ForfaitBrut]?
}

private struct ForfaitBrut: Decodable {
  let nom: String?
  let prix_mensuel: Double?
  let cinq_heures: CapaciteBrute
  let semaine: CapaciteBrute
  let fable: FableBrute

  enum CodingKeys: String, CodingKey { case nom, prix_mensuel, cinq_heures, semaine, fable }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    nom = try c.decodeIfPresent(String.self, forKey: .nom)
    prix_mensuel = try c.decodeIfPresent(Double.self, forKey: .prix_mensuel)
    // Une clé absente n'est pas une capacité inconnue : elle est refusée, comme une faute de frappe.
    cinq_heures = c.contains(.cinq_heures) ? try c.decode(CapaciteBrute.self, forKey: .cinq_heures) : .absente
    semaine = c.contains(.semaine) ? try c.decode(CapaciteBrute.self, forKey: .semaine) : .absente
    fable = c.contains(.fable) ? try c.decode(FableBrute.self, forKey: .fable) : .absente
  }
}

/// `null` : inconnue ; un nombre : tant de fois Pro ; « sans_limite ».
private enum CapaciteBrute: Decodable {
  case nul, nombre(Double), texte(String), absente

  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() { self = .nul } else if let n = try? c.decode(Double.self) { self = .nombre(n) } else { self = .texte(try c.decode(String.self)) }
  }
}

/// `null` : inconnu ; un nombre : la part incluse ; « credits » ; « absent ».
private enum FableBrute: Decodable {
  case nul, nombre(Double), texte(String), absente

  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() { self = .nul } else if let n = try? c.decode(Double.self) { self = .nombre(n) } else { self = .texte(try c.decode(String.self)) }
  }
}

/// Conception 2.7 : lit le catalogue, ou le refuse en nommant la première faute. Rien n'est
/// corrigé ni complété : une valeur que la page ne chiffre pas s'écrit `null`.
public func lireCatalogue(_ donnees: Data) throws -> Catalogue {
  let brut: CatalogueBrut
  do {
    brut = try JSONDecoder().decode(CatalogueBrut.self, from: donnees)
  } catch {
    throw ErreurCatalogue(description: "catalogue illisible : ce n'est pas le JSON attendu")
  }
  guard let releve = brut.releve_le, !releve.isEmpty else { throw ErreurCatalogue(description: "catalogue sans date de relevé (« releve_le »)") }
  guard let source = brut.source, !source.isEmpty else { throw ErreurCatalogue(description: "catalogue sans source (« source »)") }
  guard let bruts = brut.forfaits, !bruts.isEmpty else { throw ErreurCatalogue(description: "catalogue sans aucun forfait") }
  var forfaits: [Forfait] = []
  for (i, b) in bruts.enumerated() {
    guard let nom = b.nom?.trimmingCharacters(in: .whitespaces), !nom.isEmpty else {
      throw ErreurCatalogue(description: "forfait n° \(i + 1) sans nom")
    }
    guard forfaits.allSatisfy({ $0.nom.lowercased() != nom.lowercased() }) else {
      throw ErreurCatalogue(description: "forfait « \(nom) » en double")
    }
    guard let prix = b.prix_mensuel, prix >= 0 else {
      throw ErreurCatalogue(description: "forfait « \(nom) » : prix mensuel absent ou négatif")
    }
    let cinq = try capacite(b.cinq_heures, nom: nom, champ: "cinq_heures")
    let semaine = try capacite(b.semaine, nom: nom, champ: "semaine")
    let fable: FableForfait
    switch b.fable {
    case .nul: fable = .inconnu
    case .nombre(let p) where p > 0 && p <= 1: fable = .inclus(part: p)
    case .texte("credits"): fable = .enCredits
    case .texte("absent"): fable = .absent
    case .absente: throw ErreurCatalogue(description: "forfait « \(nom) » : « fable » manque (null s'il est inconnu)")
    default: throw ErreurCatalogue(description: "forfait « \(nom) » : « fable » attend une part dans ]0, 1], « credits », « absent » ou null")
    }
    forfaits.append(Forfait(nom: nom, prixMensuel: prix, cinqHeures: cinq, semaine: semaine, fable: fable))
  }
  return Catalogue(releveLe: releve, source: source, forfaits: forfaits)
}

private func capacite(_ b: CapaciteBrute, nom: String, champ: String) throws -> Capacite {
  switch b {
  case .nul: return .inconnue
  case .nombre(let n) where n > 0: return .fois(n)
  case .texte("sans_limite"): return .sansLimite
  case .absente: throw ErreurCatalogue(description: "forfait « \(nom) » : « \(champ) » manque (null si la capacité est inconnue)")
  default: throw ErreurCatalogue(description: "forfait « \(nom) » : « \(champ) » attend un nombre positif, « sans_limite » ou null")
  }
}
