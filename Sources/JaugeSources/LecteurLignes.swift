import Foundation

/// Où en est la lecture d'un fichier : les octets déjà consommés, et l'empreinte de son début
/// pour reconnaître un fichier réécrit.
struct Position: Equatable {
  var octets: Int
  var longueurEmpreinte: Int
  var empreinte: UInt64
}

struct ResultatLecture: Equatable {
  var position: Position
  var reluEnEntier: Bool
  var lignes: Int
}

/// FNV-1a 64 bits : stable d'un lancement à l'autre (contrairement à `Hasher`).
func fnv1a(_ octets: Data) -> UInt64 {
  var h: UInt64 = 0xcbf2_9ce4_8422_2325
  for b in octets {
    h ^= UInt64(b)
    h &*= 0x0000_0100_0000_01b3
  }
  return h
}

enum LecteurLignes {
  static let tailleEmpreinte = 4096

  /// Passe à `ligne` chaque ligne complète ajoutée depuis `position` ; une ligne sans retour
  /// final n'est pas lue (elle est en cours d'écriture). Un fichier plus court que la position,
  /// ou dont le début a changé, est relu en entier : jamais de lecture depuis une position fausse.
  static func lire(_ url: URL, depuis position: Position?, morceau: Int = 8 << 20,
                   ligne: (Data) throws -> Void) throws -> ResultatLecture {
    let fh = try FileHandle(forReadingFrom: url)
    defer { try? fh.close() }
    let taille = Int(try fh.seekToEnd())
    var depart = 0
    var relu = false
    if let p = position {
      let debut = try octets(fh, longueur: min(p.longueurEmpreinte, taille))
      if taille < p.octets || debut.count != p.longueurEmpreinte || fnv1a(debut) != p.empreinte {
        relu = true
      } else {
        depart = p.octets
      }
    }
    try fh.seek(toOffset: UInt64(depart))
    var lu = depart
    var consommes = depart
    var lignes = 0
    var reste = Data()
    while lu < taille {
      guard let bloc = try fh.read(upToCount: min(morceau, taille - lu)), !bloc.isEmpty else { break }
      lu += bloc.count
      reste.append(bloc)
      var debutLigne = reste.startIndex
      while let fin = reste[debutLigne...].firstIndex(of: 0x0A) {
        if fin > debutLigne {
          try ligne(Data(reste[debutLigne..<fin]))
          lignes += 1
        }
        consommes += fin - debutLigne + 1
        debutLigne = fin + 1
      }
      reste = Data(reste[debutLigne...])
    }
    let longueur = min(tailleEmpreinte, consommes)
    let empreinte = fnv1a(try octets(fh, longueur: longueur))
    return ResultatLecture(position: Position(octets: consommes, longueurEmpreinte: longueur, empreinte: empreinte),
                           reluEnEntier: relu, lignes: lignes)
  }

  /// Les `longueur` premiers octets du fichier.
  private static func octets(_ fh: FileHandle, longueur: Int) throws -> Data {
    guard longueur > 0 else { return Data() }
    try fh.seek(toOffset: 0)
    return try fh.read(upToCount: longueur) ?? Data()
  }
}
