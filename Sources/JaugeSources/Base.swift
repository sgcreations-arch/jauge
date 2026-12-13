import Foundation
import SQLite3

/// Une erreur de SQLite, avec son message.
public struct ErreurBase: Error, CustomStringConvertible {
  public let description: String
}

/// Une valeur liée à un paramètre de requête.
public enum Valeur {
  case entier(Int)
  case reel(Double)
  case texte(String)
  case nul
}

/// Une ligne de résultat ; les colonnes se lisent par leur rang, à partir de 0.
public struct Ligne {
  fileprivate let stmt: OpaquePointer

  public func estNul(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
  public func entier(_ i: Int32) -> Int? { estNul(i) ? nil : Int(sqlite3_column_int64(stmt, i)) }
  public func reel(_ i: Int32) -> Double? { estNul(i) ? nil : sqlite3_column_double(stmt, i) }
  public func texte(_ i: Int32) -> String? {
    guard !estNul(i), let c = sqlite3_column_text(stmt, i) else { return nil }
    return String(cString: c)
  }
}

/// Une connexion SQLite, sans rien de plus que ce dont Jauge se sert.
public final class Base {
  private let db: OpaquePointer

  public init(chemin: String) throws {
    var p: OpaquePointer?
    let rc = sqlite3_open_v2(chemin, &p, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
    guard rc == SQLITE_OK, let ouverte = p else {
      let message = p.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
      sqlite3_close(p)
      throw ErreurBase(description: "ouverture de \(chemin) : \(message)")
    }
    db = ouverte
  }

  deinit { sqlite3_close(db) }

  private func erreur(_ contexte: String) -> ErreurBase {
    ErreurBase(description: "\(contexte) : \(String(cString: sqlite3_errmsg(db)))")
  }

  /// Une ou plusieurs instructions sans paramètre.
  public func executer(_ sql: String) throws {
    var message: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(db, sql, nil, nil, &message) != SQLITE_OK {
      let texte = message.map { String(cString: $0) } ?? "erreur sans message"
      sqlite3_free(message)
      throw ErreurBase(description: texte)
    }
  }

  /// Une instruction avec paramètres ; `ligne` est appelée pour chaque ligne de résultat.
  public func requete(_ sql: String, _ valeurs: [Valeur] = [], ligne: (Ligne) throws -> Void = { _ in }) throws {
    var p: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &p, nil) == SQLITE_OK, let stmt = p else { throw erreur("préparation") }
    defer { sqlite3_finalize(stmt) }
    let transitoire = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (rang, valeur) in valeurs.enumerated() {
      let i = Int32(rang + 1)
      let rc: Int32
      switch valeur {
      case .entier(let v): rc = sqlite3_bind_int64(stmt, i, Int64(v))
      case .reel(let v): rc = sqlite3_bind_double(stmt, i, v)
      case .texte(let v): rc = sqlite3_bind_text(stmt, i, v, -1, transitoire)
      case .nul: rc = sqlite3_bind_null(stmt, i)
      }
      guard rc == SQLITE_OK else { throw erreur("paramètre \(i)") }
    }
    while true {
      let rc = sqlite3_step(stmt)
      if rc == SQLITE_DONE { return }
      guard rc == SQLITE_ROW else { throw erreur("exécution") }
      try ligne(Ligne(stmt: stmt))
    }
  }

  /// Le premier entier de la première ligne ; nil s'il n'y a pas de ligne ou si la valeur est NULL.
  public func entier(_ sql: String, _ valeurs: [Valeur] = []) throws -> Int? {
    var resultat: Int?
    var premiere = true
    try requete(sql, valeurs) { l in
      if premiere { resultat = l.entier(0); premiere = false }
    }
    return resultat
  }

  /// Tout ou rien : une erreur annule tout ce que `corps` a écrit.
  public func transaction<T>(_ corps: () throws -> T) throws -> T {
    try executer("BEGIN IMMEDIATE")
    do {
      let resultat = try corps()
      try executer("COMMIT")
      return resultat
    } catch {
      try? executer("ROLLBACK")
      throw error
    }
  }
}
