import Foundation
import Testing
@testable import JaugeSources

@Suite("Lecture par morceaux") struct LecteurLignesTests {
  func lire(_ url: URL, _ p: Position?, morceau: Int = 1 << 20) throws -> (lignes: [String], r: ResultatLecture) {
    var lignes: [String] = []
    let r = try LecteurLignes.lire(url, depuis: p, morceau: morceau) { lignes.append(String(decoding: $0, as: UTF8.self)) }
    return (lignes, r)
  }

  @Test("LL1 — une ligne en cours d'écriture n'est lue qu'une fois finie")
  func ll1() throws {
    let f = try dossierTemporaire().appending(path: "t.jsonl")
    try ecrire("a\nb", dans: f)
    let un = try lire(f, nil)
    #expect(un.lignes == ["a"])
    #expect(un.r.position.octets == 2)
    try ajouter("c\n", a: f)
    let deux = try lire(f, un.r.position)
    #expect(deux.lignes == ["bc"])
    #expect(deux.r.reluEnEntier == false)
  }

  @Test("LL2 — une seconde lecture ne rend que ce qui a été ajouté")
  func ll2() throws {
    let f = try dossierTemporaire().appending(path: "t.jsonl")
    try ecrire("a\nb\n", dans: f)
    let un = try lire(f, nil)
    try ajouter("c\n", a: f)
    let deux = try lire(f, un.r.position)
    #expect(deux.lignes == ["c"])
    #expect(deux.r.lignes == 1)
    let trois = try lire(f, deux.r.position)
    #expect(trois.lignes == [])
  }

  @Test("LL3 — un fichier raccourci est relu en entier, même si son début n'a pas changé")
  func ll3() throws {
    // Plus long que l'empreinte (4096 octets) : seule la taille peut trahir la coupe.
    let f = try dossierTemporaire().appending(path: "t.jsonl")
    let lignes = (100..<200).map { "ligne \($0) " + String(repeating: "x", count: 40) }
    try ecrire(lignes.joined(separator: "\n") + "\n", dans: f)
    let un = try lire(f, nil)
    #expect(un.r.position.octets > LecteurLignes.tailleEmpreinte)
    try ecrire(lignes.prefix(90).joined(separator: "\n") + "\n", dans: f)
    let deux = try lire(f, un.r.position)
    #expect(deux.r.reluEnEntier)
    #expect(deux.lignes.count == 90)
  }

  @Test("LL4 — un fichier dont le début a changé est relu en entier, même plus long")
  func ll4() throws {
    let f = try dossierTemporaire().appending(path: "t.jsonl")
    try ecrire("a\nb\n", dans: f)
    let un = try lire(f, nil)
    try ecrire("z\nb\nc\n", dans: f)
    let deux = try lire(f, un.r.position)
    #expect(deux.lignes == ["z", "b", "c"])
    #expect(deux.r.reluEnEntier)
  }

  @Test("LL5 — une ligne à cheval sur deux morceaux reste entière ; les lignes vides sont sautées")
  func ll5() throws {
    let f = try dossierTemporaire().appending(path: "t.jsonl")
    try ecrire("abcdef\n\ngh\n", dans: f)
    let r = try lire(f, nil, morceau: 3)
    #expect(r.lignes == ["abcdef", "gh"])
    #expect(r.r.position.octets == 11)
  }

  @Test("LL6 — la position survit à la réouverture ; une erreur annule la lecture du fichier")
  func ll6() throws {
    let d = try dossierTemporaire()
    let f = d.appending(path: "t.jsonl")
    try ecrire("ok\nmauvaise\n", dans: f)
    do {
      let cache = try cacheNeuf(d)
      var bilan = BilanSource()
      cache.lireNouvellesLignes(f, bilan: &bilan) { $0 == Data("ok".utf8) }
      #expect(bilan.fichiers == 1)
      #expect(bilan.lignes == 2)
      #expect(bilan.illisibles == 1)
    }
    try ajouter("ok\n", a: f)
    let cache = try cacheNeuf(d)
    var deux = BilanSource()
    cache.lireNouvellesLignes(f, bilan: &deux) { _ in true }
    #expect(deux.lignes == 1)

    struct Panne: Error {}
    try ajouter("x\n", a: f)
    var trois = BilanSource()
    cache.lireNouvellesLignes(f, bilan: &trois) { _ in throw Panne() }
    #expect(trois.erreurs.count == 1)
    #expect(trois.lignes == 0)
    var quatre = BilanSource()
    cache.lireNouvellesLignes(f, bilan: &quatre) { _ in true }
    #expect(quatre.lignes == 1)
  }

  @Test("LL7 — un dossier absent est une note, un fichier à sa place une erreur")
  func ll7() throws {
    let d = try dossierTemporaire()
    var bilan = BilanSource()
    #expect(fichiers(sous: d.appending(path: "absent"), garder: { _ in true }, bilan: &bilan) == nil)
    #expect(bilan.notes == ["dossier absent : \(d.appending(path: "absent").path)"])
    try ecrire("x", dans: d.appending(path: "fichier"))
    #expect(fichiers(sous: d.appending(path: "fichier"), garder: { _ in true }, bilan: &bilan) == nil)
    #expect(bilan.erreurs == ["pas un dossier : \(d.appending(path: "fichier").path)"])
    try ecrire("x", dans: d.appending(path: "sous/b.jsonl"))
    try ecrire("x", dans: d.appending(path: "a.jsonl"))
    try ecrire("x", dans: d.appending(path: "c.txt"))
    let liste = fichiers(sous: d, garder: { $0.pathExtension == "jsonl" }, bilan: &bilan)
    #expect(liste?.map(\.lastPathComponent) == ["a.jsonl", "b.jsonl"])
  }
}
