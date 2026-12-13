import Foundation
import JaugeEtat
import JaugeMoteur

// Outil des réglages (étape 4a) : crée reglages.json s'il manque, avec les valeurs proposées et le
// catalogue donné ; ajoute des resets gratuits déclarés ; dit ce que le fichier contient. Un
// fichier illisible est refusé et reste tel quel ; chaque enregistrement garde la version d'avant
// dans reglages.json.bak.
// Retirer un reset déclaré, à la main : quand l'appli ne sait pas lequel retirer (sorte
// indéterminée), c'est à faire à la main (conception 2.5).
//   jauge-reglages --dossier <dossier> [--catalogue <fichier.json>] [--declarer complet|fable:<date ISO 8601>] …
//                  [--retirer complet|fable:<date ISO 8601>] …

func argument(_ nom: String) -> String? {
  let a = CommandLine.arguments
  guard let i = a.firstIndex(of: nom), a.indices.contains(i + 1) else { return nil }
  return a[i + 1]
}

func nombre(_ x: Double) -> String { String(format: "%g", x) }

guard let chemin = argument("--dossier") else {
  print("Usage : jauge-reglages --dossier <dossier> [--catalogue <fichier.json>] [--declarer complet|fable:<date ISO 8601>] …")
  exit(2)
}
let dossier = URL(filePath: chemin)
var declares: [ResetDeclare] = []
for (i, a) in CommandLine.arguments.enumerated() where a == "--declarer" {
  let texte = CommandLine.arguments.indices.contains(i + 1) ? CommandLine.arguments[i + 1] : ""
  guard let r = resetDeclare(texte) else {
    print("Erreur : --declarer illisible : « \(texte) », attendu complet:<date ISO 8601> ou fable:<date ISO 8601>")
    exit(2)
  }
  declares.append(r)
}
var aRetirer: [ResetDeclare] = []
for (i, a) in CommandLine.arguments.enumerated() where a == "--retirer" {
  let texte = CommandLine.arguments.indices.contains(i + 1) ? CommandLine.arguments[i + 1] : ""
  guard let r = resetDeclare(texte) else {
    print("Erreur : --retirer illisible : « \(texte) », attendu complet:<date ISO 8601> ou fable:<date ISO 8601>")
    exit(2)
  }
  aRetirer.append(r)
}
var catalogue: Data?
if let c = argument("--catalogue") {
  guard let d = try? Data(contentsOf: URL(filePath: c)) else {
    print("Erreur : catalogue illisible : \(c)")
    exit(2)
  }
  catalogue = d
}
let format = DateFormatter()
format.dateFormat = "EEE dd/MM/yyyy HH:mm"
format.locale = Locale(identifier: "fr_FR")
format.timeZone = .current

do {
  if let conversion = try convertirReglages(dossier: dossier) { print(conversion) }
  var (r, cree) = try chargerReglages(dossier: dossier, catalogueInitial: catalogue, maintenant: Date().timeIntervalSince1970)
  print("\(dossier.appending(path: "reglages.json").path) : " + (cree ? "créé avec les valeurs proposées" : "lu"))
  for x in aRetirer {
    // Un seul exemplaire par --retirer : deux resets identiques se retirent par deux --retirer.
    guard let i = r.resets.firstIndex(of: x) else {
      print("Erreur : aucun reset \(x.sorte.rawValue) déclaré n'expire le \(format.string(from: Date(timeIntervalSince1970: x.expiration))) ; rien n'est retiré")
      exit(1)
    }
    r.resets.remove(at: i)
  }
  if !declares.isEmpty || !aRetirer.isEmpty {
    r.resets += declares
    try enregistrerReglages(r, dossier: dossier)
    print("\(declares.count) reset(s) déclaré(s), \(aRetirer.count) retiré(s) ; la version d'avant est gardée dans reglages.json.bak")
  }
  print("marge \(nombre(r.marge)) points ; journée à \(r.heureDebutJour) h ; seuils semaine \(r.seuilsSemaine.map(nombre).joined(separator: ", ")) % ; 5 h \(nombre(r.seuilCinqHeures)) % ; forfait sur \(r.moisForfait) mois")
  print("catalogue relevé le \(r.catalogue.releveLe) — \(r.catalogue.source) : \(r.catalogue.forfaits.map(\.nom).joined(separator: ", "))")
  print("resets utilisés appliqués jusqu'au \(format.string(from: Date(timeIntervalSince1970: r.resetsDetectesJusqua)))")
  if r.resets.isEmpty { print("aucun reset déclaré") }
  for x in r.resets.sorted(by: { $0.expiration < $1.expiration }) {
    print("reset \(x.sorte.rawValue), expire le \(format.string(from: Date(timeIntervalSince1970: x.expiration)))")
  }
} catch let e as ErreurReglages {
  print("Erreur : \(e.description)")
  exit(1)
} catch {
  print("Erreur : \(error)")
  exit(1)
}
