import Foundation
import JaugeSources

// Outil de relevé (étape 2) : lit les vraies sources dans une base à part, deux fois de
// suite, et dit ce qu'il a lu. Il n'écrit rien dans le dossier de Jauge.
//   jauge-releve [--base <fichier.sqlite>] [--avant <date ISO>] [--racine <dossier>]
// `--racine` lit un faux Mac (<dossier>/Jauge, /projects, /Claude) au lieu du vrai : c'est
// ainsi que la confrontation avec compter-jetons.mjs s'éprouve sur des totaux connus.

func argument(_ nom: String) -> String? {
  let a = CommandLine.arguments
  guard let i = a.firstIndex(of: nom), a.indices.contains(i + 1) else { return nil }
  return a[i + 1]
}

func nombre(_ v: Int?) -> String { v.map(String.init) ?? "—" }

let cheminBase = argument("--base") ?? FileManager.default.temporaryDirectory.appending(path: "jauge-releve.sqlite").path
var avant = Date.distantFuture
if let texte = argument("--avant") {
  guard let d = dateISO(texte) else {
    print("Erreur : --avant illisible : \(texte)")
    exit(2)
  }
  avant = d
}
let chemins: Chemins
if let racine = argument("--racine") {
  let r = URL(filePath: racine)
  chemins = Chemins(donnees: r.appending(path: "Jauge"), transcriptions: r.appending(path: "projects"),
                    appClaude: r.appending(path: "Claude"))
} else {
  chemins = .reels()
}

do {
  let cache = try Cache.ouvrir(cheminBase)
  let refaite = cache.reconstruction.map { " (refaite : \($0))" } ?? ""
  print("Base : \(cheminBase)\(refaite)")
  for passe in 1...2 {
    let debut = Date()
    let bilan = releverTout(chemins, cache: cache)
    print(String(format: "Passe %ld : %.1f s", passe, Date().timeIntervalSince(debut)))
    for (nom, b) in [("mesures", bilan.mesures), ("transcriptions", bilan.transcriptions),
                     ("relevés", bilan.releves), ("titres", bilan.titres)] {
      print("  \(nom) : \(b.fichiers) fichier(s), \(b.lignes) ligne(s), \(b.illisibles) illisible(s), \(b.relusEnEntier) relu(s) en entier")
      for n in b.notes { print("    note : \(n)") }
      for e in b.erreurs { print("    erreur : \(e)") }
    }
  }
  for table in ["mesures", "jauges", "reponses", "releves", "titres"] {
    let n = try cache.base.entier("SELECT count(*) FROM \(table)")
    print("  table \(table) : \(nombre(n)) ligne(s)")
  }
  print("Par modèle, réponses horodatées avant \(argument("--avant") ?? "toute date") :")
  try cache.base.requete("""
    SELECT modele, count(*), sum(entree), sum(sortie), sum(lecture_cache), sum(ecriture_cache), sum(ecriture_5m), sum(ecriture_1h)
    FROM reponses WHERE horodatage < ? GROUP BY modele ORDER BY modele
    """, [.reel(avant.timeIntervalSince1970)]) { l in
    print("TOTAL \(l.texte(0) ?? "—") \((1...7).map { nombre(l.entier(Int32($0))) }.joined(separator: " "))")
  }
} catch {
  print("Erreur : \(error)")
  exit(1)
}
