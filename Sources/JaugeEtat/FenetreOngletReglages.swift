import Foundation
import JaugeSources

/// Ce que les cycles ont lu depuis le lancement de l'appli (conception 3.2, 5e) : un cycle ne lit
/// que les lignes nouvelles, son propre compte vaut presque toujours zéro et rien ne le garde.
public struct CumulLecture: Equatable, Sendable {
  public struct Compte: Equatable, Sendable {
    public var lignes = 0
    public var illisibles = 0
    public var relusEnEntier = 0
    mutating func ajouter(_ b: BilanSource) {
      lignes += b.lignes
      illisibles += b.illisibles
      relusEnEntier += b.relusEnEntier
    }
  }
  /// Le premier cycle de l'appli.
  public let depuis: Double
  public var mesures = Compte()
  public var transcriptions = Compte()

  public init(depuis: Double) { self.depuis = depuis }

  public mutating func ajouter(_ b: Bilan) {
    mesures.ajouter(b.mesures)
    transcriptions.ajouter(b.transcriptions)
  }
}

/// Une source au diagnostic : son nom, puis ce qu'on en sait, une ligne par fait.
public struct LigneSource: Equatable, Sendable {
  public let nom: String
  public let details: [String]
}

/// L'onglet Réglages et diagnostic (conception 3.2, 5e).
public struct VueReglages: Equatable, Sendable {
  /// Les réglages modifiables ici, tels qu'ils sont : « Marge du budget du jour : 5 points ».
  public let reglages: [String]
  /// Ce que l'éditeur part de modifier.
  public let saisie: SaisieReglages
  /// « Aucun problème », ou « 2 problèmes ».
  public let bilan: String
  public let problemes: [String]
  /// Ce qui est notable sans être un problème : un dossier absent, un cache refait.
  public let remarques: [String]
  public let sources: [LigneSource]
  /// « Dernier cycle à 15 h 30, en 0,3 s » : la durée est connue après le cycle, `Cycle` la pose.
  public var cycle: String
  /// « Lignes lues depuis le lancement de l'appli, à 15 h 17. »
  public let depuis: String
  /// Le dossier de données, celui où l'appli écrit : le bouton l'ouvre dans le Finder.
  public let dossier: String
  /// Les notifications (6b) : le cycle les pose, après avoir lu la mémoire.
  public var notifications: VueNotifications? = nil
}

/// « 30 528 » : un entier avec l'espace des milliers.
func entierLisible(_ n: Int) -> String {
  let chiffres = String(abs(n))
  var groupes: [String] = []
  var reste = Substring(chiffres)
  while reste.count > 3 {
    groupes.insert(String(reste.suffix(3)), at: 0)
    reste = reste.dropLast(3)
  }
  groupes.insert(String(reste), at: 0)
  return (n < 0 ? "-" : "") + groupes.joined(separator: " ")
}

/// « 30 528 réponses » : `compte`, avec l'espace des milliers.
func compteLisible(_ n: Int, _ singulier: String, _ pluriel: String) -> String { "\(entierLisible(n)) \(n > 1 ? pluriel : singulier)" }

/// « Dernier cycle à 15 h 30, en 0,3 s » ; sans durée connue, l'heure seule.
public func texteCycle(_ t: Double, duree: Double?, fuseau: TimeZone) -> String {
  let f = Formats(maintenant: t, fuseau: fuseau)
  guard let duree else { return "Dernier cycle à \(f.heure(t))" }
  return "Dernier cycle à \(f.heure(t)), en \(String(format: "%.1f", duree).replacingOccurrences(of: ".", with: ",")) s"
}

/// Conception 3.2 (5e) : les réglages, puis l'état de chaque source. `bilan` est la lecture du
/// cycle en cours ; `cache`, ce que le cache garde, ou la raison pour laquelle il ne se lit pas ;
/// `reconstruction`, la raison pour laquelle le cache a été refait au lancement.
public func vueReglages(_ r: Reglages, bilan: Bilan, cache: Result<EtatCache, any Error>, cumul: CumulLecture,
                        reconstruction: String?, dossier: URL, maintenant: Double, fuseau: TimeZone) -> VueReglages {
  let f = Formats(maintenant: maintenant, fuseau: fuseau)
  let reglages = ["Marge du budget du jour : \(nombreCourt(r.marge)) point" + (r.marge >= 2 ? "s" : ""),
                  "Début de la journée : \(r.heureDebutJour) h",
                  "Période du verdict du forfait : " + (r.moisForfait == 1 ? "1 mois" : "\(r.moisForfait) mois")]

  let noms = [("Mesures du module", bilan.mesures), ("Transcriptions", bilan.transcriptions),
              ("Relevés de Claude Desktop", bilan.releves), ("Titres de sessions", bilan.titres)]
  var problemes = noms.flatMap { nom, b in b.erreurs.map { "\(nom) : \($0)" } }
  var remarques = noms.flatMap { nom, b in b.notes.map { "\(nom) : \($0)" } }
  if let reconstruction { remarques.append("Cache refait depuis les sources au lancement : \(reconstruction)") }

  func lus(_ c: CumulLecture.Compte) -> String {
    "Depuis le lancement : \(compteLisible(c.lignes, "ligne lue", "lignes lues")), \(compteLisible(c.illisibles, "illisible", "illisibles")), "
      + "\(compteLisible(c.relusEnEntier, "fichier relu en entier", "fichiers relus en entier"))"
  }
  var sources: [LigneSource]
  switch cache {
  case .failure(let e):
    problemes.append("Cache illisible pour le diagnostic : \(e)")
    sources = [LigneSource(nom: "Mesures du module", details: [lus(cumul.mesures)]),
               LigneSource(nom: "Transcriptions", details: [lus(cumul.transcriptions)])]
  case .success(let c):
    var mesure: String
    if let d = c.derniereMesure {
      mesure = "la dernière \(f.age(d.t))"
      if d.etat == "ok" {
        mesure += ", état ok"
      } else {
        let etat = d.raison.map { "« \(d.etat) » : \($0)" } ?? "« \(d.etat) »"
        mesure += ", état \(etat)"
        problemes.append("Mesures du module : la dernière, \(f.age(d.t)), dit \(etat)")
      }
    } else {
      mesure = "aucune mesure reçue"
      problemes.append("Mesures du module : aucune mesure reçue du module")
    }
    let surfaces = c.surfaces.isEmpty ? "aucune"
      : c.surfaces.map { "\($0.nom ?? "sans surface") (\(entierLisible($0.reponses)))" }.joined(separator: ", ")
    let releves = c.dernierReleve.map { "\(compteLisible(c.releves, "relevé", "relevés")) ; le dernier \(f.age($0))" } ?? "aucun relevé"
    sources = [
      LigneSource(nom: "Mesures du module", details: ["\(compteLisible(c.mesures, "mesure", "mesures")) ; \(mesure)", lus(cumul.mesures)]),
      LigneSource(nom: "Transcriptions", details: [
        "\(compteLisible(c.fichiersTranscriptions, "fichier suivi", "fichiers suivis")), \(compteLisible(c.reponses, "réponse", "réponses"))",
        "Surfaces vues : \(surfaces)", lus(cumul.transcriptions),
      ]),
      LigneSource(nom: "Relevés de Claude Desktop", details: [releves]),
      LigneSource(nom: "Titres de sessions", details: [compteLisible(c.titres, "titre", "titres")]),
    ]
  }
  let etat = problemes.isEmpty ? "Aucun problème" : compteLisible(problemes.count, "problème", "problèmes")
  return VueReglages(reglages: reglages, saisie: saisie(de: r), bilan: etat, problemes: problemes,
                     remarques: remarques, sources: sources, cycle: texteCycle(maintenant, duree: nil, fuseau: fuseau),
                     depuis: "Lignes comptées depuis le lancement de l'appli, \(f.aQuand(cumul.depuis)).", dossier: dossier.path)
}
