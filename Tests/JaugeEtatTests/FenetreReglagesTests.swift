import Foundation
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.2, onglet Réglages et diagnostic (5e). La panne d'origine : la marge, le début de
/// la journée et la période du forfait ne se changeaient qu'en éditant `reglages.json` ; et l'état
/// des sources — lignes illisibles, fichiers relus, surfaces vues, dernière mesure — ne se lisait
/// nulle part, hors du journal.
@Suite("Fenêtre, onglet Réglages et diagnostic") struct FenetreReglagesTests {
  /// Mardi 08/12/2026, 10 h à Paris.
  let maintenant = instant("2026-12-08T09:00:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!
  let catalogueTexte = Data(#"{"releve_le":"2026-01-02","source":"page inventée","forfaits":[{"nom":"Petit","prix_mensuel":10,"cinq_heures":1,"semaine":1,"fable":"credits"}]}"#.utf8)

  func reglages() throws -> Reglages { try reglagesProposes(catalogue: catalogueTexte, maintenant: maintenant) }

  /// Un Mac inventé dans un dossier temporaire : une mesure, deux réponses, aucun relevé de l'app.
  func macEtCycle() throws -> (URL, Cycle) {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(ligneMesure("2026-12-08T08:30:00Z", jauges: [("Weekly · all models", 28, "2026-12-09T00:00:00Z")]) + "\n",
               dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    try ecrire([ligneReponse(id: "a", t: "2026-12-08T08:00:00Z"), ligneReponse(id: "b", t: "2026-12-08T08:10:00Z")].joined(separator: "\n") + "\n",
               dans: r.appending(path: "projects/-Users-essai-projet/sess-1.jsonl"))
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: catalogueTexte)
    return (jauge, Cycle(e))
  }

  var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  func vue(_ c: Cycle, a t: Double) -> VueReglages? {
    guard case .menu(let m, _, _) = c.executer(maintenant: Date(timeIntervalSince1970: t), calendrier: utc, fuseau: paris) else { return nil }
    return m.fenetre?.reglages
  }

  @Test("OR1 — un cycle pose l'onglet Réglages dans la fenêtre : réglages et état des sources (la panne d'origine)")
  func or1() throws {
    let (_, c) = try macEtCycle()
    let v = try #require(vue(c, a: maintenant))
    #expect(v.reglages == ["Marge du budget du jour : 5 points", "Début de la journée : 4 h", "Période du verdict du forfait : 3 mois"])
    #expect(v.bilan == "Aucun problème" && v.problemes.isEmpty)
    #expect(v.sources.map(\.nom) == ["Mesures du module", "Transcriptions", "Relevés de Claude Desktop", "Titres de sessions"])
    #expect(v.sources[0].details[0] == "1 mesure ; la dernière il y a 30 min, état ok")
    #expect(v.sources[1].details[0] == "1 fichier suivi, 2 réponses")
    // Ni relevés de l'app ni dossier des sessions : ce n'est pas un problème, c'est noté.
    #expect(v.remarques.contains { $0.hasPrefix("Relevés de Claude Desktop : fichier absent") })
    #expect(v.sources[2].details == ["aucun relevé"])
    #expect(v.cycle.hasPrefix("Dernier cycle à 10 h, en ") && v.cycle.hasSuffix(" s"))
    #expect(v.dossier == c.emplacements.dossier.path)
  }

  @Test("OR2 — l'éditeur part des réglages enregistrés ; le lancement a sa ligne, tenue par LA (6c)")
  func or2() throws {
    let v = vueReglages(try reglages(), bilan: Bilan(mesures: .init(), transcriptions: .init(), releves: .init(), titres: .init()),
                        cache: .success(EtatCache()), cumul: CumulLecture(depuis: maintenant), reconstruction: nil, dossier: URL(filePath: "/essai/Jauge"),
                        maintenant: maintenant, fuseau: paris)
    #expect(v.saisie == SaisieReglages(marge: "5", heureDebutJour: 4, moisForfait: "3"))
  }

  @Test("OR3 — la saisie se lit en clair, la virgule comprise ; un nombre illisible est refusé et nommé")
  func or3() throws {
    let lu = try reglagesSaisis(SaisieReglages(marge: " 5,5 ", heureDebutJour: 6, moisForfait: "2"))
    #expect(lu.marge == 5.5 && lu.heureDebutJour == 6 && lu.moisForfait == 2)
    #expect(throws: ErreurReglages(description: "marge illisible (« 5 pts ») : rien n'est enregistré")) {
      try reglagesSaisis(SaisieReglages(marge: "5 pts", heureDebutJour: 4, moisForfait: "3"))
    }
    #expect(throws: ErreurReglages(description: "période du forfait illisible (« 2,5 ») : un nombre entier de mois ; rien n'est enregistré")) {
      try reglagesSaisis(SaisieReglages(marge: "5", heureDebutJour: 4, moisForfait: "2,5"))
    }
    #expect(saisie(de: try modifierReglages(try reglages(), marge: 7.5, heureDebutJour: 4, moisForfait: 3)).marge == "7,5")
  }

  @Test("OR4 — modifier vérifie comme au chargement : hors bornes ou identique, refusé, rien n'est changé")
  func or4() throws {
    let r = try reglages()
    let s = try modifierReglages(r, marge: 8, heureDebutJour: 5, moisForfait: 6)
    #expect(s.marge == 8 && s.heureDebutJour == 5 && s.moisForfait == 6)
    // Le reste ne bouge pas : seuils, resets, marque de détection, catalogue tel qu'il a été lu.
    #expect(s.seuilsSemaine == r.seuilsSemaine && s.seuilCinqHeures == r.seuilCinqHeures && s.resets == r.resets
            && s.resetsDetectesJusqua == r.resetsDetectesJusqua && s.catalogueLu == r.catalogueLu)
    #expect(throws: ErreurReglages(description: "réglages refusés — « marge » hors de 0 à 100 : rien n'est enregistré")) {
      try modifierReglages(r, marge: 100, heureDebutJour: 4, moisForfait: 3)
    }
    #expect(throws: ErreurReglages(description: "réglages refusés — « heure_debut_jour » hors de 0 à 23 : rien n'est enregistré")) {
      try modifierReglages(r, marge: 5, heureDebutJour: 24, moisForfait: 3)
    }
    #expect(throws: ErreurReglages(description: "réglages refusés — « mois_forfait » doit valoir au moins 1 : rien n'est enregistré")) {
      try modifierReglages(r, marge: 5, heureDebutJour: 4, moisForfait: 0)
    }
    #expect(throws: ErreurReglages(description: "les réglages n'ont pas changé : rien n'est enregistré")) {
      try modifierReglages(r, marge: 5, heureDebutJour: 4, moisForfait: 3)
    }
  }

  @Test("OR5 — le journal ne nomme que ce qui a changé, avant puis après")
  func or5() throws {
    let r = try reglages()
    #expect(texteReglagesModifies(avant: r, apres: try modifierReglages(r, marge: 8, heureDebutJour: 4, moisForfait: 3))
            == "Réglages modifiés : marge 5 → 8 points")
    #expect(texteReglagesModifies(avant: r, apres: try modifierReglages(r, marge: 5.5, heureDebutJour: 6, moisForfait: 1))
            == "Réglages modifiés : marge 5 → 5,5 points, début de journée 4 h → 6 h, période du forfait 3 → 1 mois")
    // Une marge inchangée ne se nomme pas.
    #expect(texteReglagesModifies(avant: r, apres: try modifierReglages(r, marge: 5, heureDebutJour: 6, moisForfait: 3))
            == "Réglages modifiés : début de journée 4 h → 6 h")
  }

  @Test("OR6 — la fenêtre modifie les réglages, version d'avant gardée et journal tenu ; un refus n'écrit rien")
  func or6() throws {
    let (jauge, c) = try macEtCycle()
    _ = vue(c, a: maintenant)
    func lire(_ nom: String) -> String? { (try? Data(contentsOf: jauge.appending(path: nom))).map { String(decoding: $0, as: UTF8.self) } }
    let t = Date(timeIntervalSince1970: maintenant)
    #expect(c.modifier(.reglages(marge: 8, heureDebutJour: 6, moisForfait: 2), maintenant: t, fuseau: paris) == nil)
    let apres = try lireReglages(Data(try #require(lire("reglages.json")).utf8))
    #expect(apres.marge == 8 && apres.heureDebutJour == 6 && apres.moisForfait == 2)
    #expect(try lireReglages(Data(try #require(lire("reglages.json.bak")).utf8)).marge == 5)
    #expect(try #require(lire("jauge.log")).contains("Réglages modifiés : marge 5 → 8 points, début de journée 4 h → 6 h, période du forfait 3 → 2 mois"))
    // Le cycle suivant relit les réglages : l'onglet les dit.
    #expect(vue(c, a: maintenant)?.reglages.first == "Marge du budget du jour : 8 points")
    let avant = lire("reglages.json"), copie = lire("reglages.json.bak")
    #expect(c.modifier(.reglages(marge: 120, heureDebutJour: 6, moisForfait: 2), maintenant: t, fuseau: paris)
            == "réglages refusés — « marge » hors de 0 à 100 : rien n'est enregistré")
    #expect(lire("reglages.json") == avant && lire("reglages.json.bak") == copie)
  }

  @Test("OR7 — le diagnostic nomme chaque problème avec sa source ; le notable sans gravité va aux remarques")
  func or7() throws {
    var b = Bilan(mesures: .init(), transcriptions: .init(), releves: .init(), titres: .init())
    b.transcriptions.erreurs = ["sess-9.jsonl : lecture interrompue"]
    b.titres.notes = ["dossier absent : /essai/Claude/claude-code-sessions"]
    var c = EtatCache()
    c.mesures = 12_345
    c.derniereMesure = .init(t: maintenant - 180, etat: "indisponible", raison: "get_usage a répondu une erreur")
    c.reponses = 30_528
    c.surfaces = [.init(nom: "claude-desktop", reponses: 30_500), .init(nom: nil, reponses: 28)]
    c.fichiersTranscriptions = 403
    c.releves = 2
    c.dernierReleve = maintenant - 3600
    c.titres = 90
    let v = vueReglages(try reglages(), bilan: b, cache: .success(c), cumul: CumulLecture(depuis: maintenant - 600),
                        reconstruction: "schéma 0 au lieu de 1", dossier: URL(filePath: "/essai/Jauge"), maintenant: maintenant, fuseau: paris)
    #expect(v.bilan == "2 problèmes")
    #expect(v.problemes == ["Transcriptions : sess-9.jsonl : lecture interrompue",
                            "Mesures du module : la dernière, il y a 3 min, dit « indisponible » : get_usage a répondu une erreur"])
    #expect(v.remarques == ["Titres de sessions : dossier absent : /essai/Claude/claude-code-sessions",
                            "Cache refait depuis les sources au lancement : schéma 0 au lieu de 1"])
    #expect(v.sources[0].details[0] == "12 345 mesures ; la dernière il y a 3 min, état « indisponible » : get_usage a répondu une erreur")
    #expect(v.sources[1].details[0] == "403 fichiers suivis, 30 528 réponses")
    #expect(v.sources[1].details[1] == "Surfaces vues : claude-desktop (30 500), sans surface (28)")
    #expect(v.sources[2].details == ["2 relevés ; le dernier il y a 1 h"])
    #expect(v.sources[3].details == ["90 titres"])
    #expect(v.depuis == "Lignes comptées depuis le lancement de l'appli, à 9 h 50.")
    // Aucune mesure reçue : c'est un problème ; un cache illisible aussi, et les compteurs restent.
    let vide = vueReglages(try reglages(), bilan: Bilan(mesures: .init(), transcriptions: .init(), releves: .init(), titres: .init()),
                           cache: .success(EtatCache()), cumul: CumulLecture(depuis: maintenant), reconstruction: nil, dossier: URL(filePath: "/essai/Jauge"),
                           maintenant: maintenant, fuseau: paris)
    #expect(vide.problemes == ["Mesures du module : aucune mesure reçue du module"])
    struct Panne: Error, CustomStringConvertible { var description: String { "base verrouillée" } }
    let panne = vueReglages(try reglages(), bilan: Bilan(mesures: .init(), transcriptions: .init(), releves: .init(), titres: .init()),
                            cache: .failure(Panne()), cumul: CumulLecture(depuis: maintenant), reconstruction: nil, dossier: URL(filePath: "/essai/Jauge"),
                            maintenant: maintenant, fuseau: paris)
    #expect(panne.problemes == ["Cache illisible pour le diagnostic : base verrouillée"])
    #expect(panne.sources.map(\.nom) == ["Mesures du module", "Transcriptions"])
  }

  @Test("OR8 — illisibles et fichiers relus se comptent depuis le lancement, d'un cycle à l'autre")
  func or8() throws {
    let (_, c) = try macEtCycle()
    let premier = try #require(vue(c, a: maintenant))
    #expect(premier.sources[1].details[2] == "Depuis le lancement : 2 lignes lues, 0 illisible, 0 fichier relu en entier")
    // Une ligne illisible arrive — elle porte un usage, sinon elle serait seulement ignorée (2.1) : le
    // cycle suivant ne lit qu'elle, le compte la garde avec les autres.
    let fichier = c.emplacements.sources.transcriptions.appending(path: "-Users-essai-projet/sess-1.jsonl")
    let h = try FileHandle(forWritingTo: fichier)
    try h.seekToEnd()
    try h.write(contentsOf: Data(#"{"type":"assistant","usage": pas du json"#.utf8) + Data("\n".utf8))
    try h.close()
    let second = try #require(vue(c, a: maintenant + 60))
    #expect(second.sources[1].details[2] == "Depuis le lancement : 3 lignes lues, 1 illisible, 0 fichier relu en entier")
    #expect(second.depuis == "Lignes comptées depuis le lancement de l'appli, à 10 h.")
  }

  @Test("OR9 — l'état du cache : des nombres, les surfaces par fréquence, les seuls fichiers de transcription")
  func or9() throws {
    let d = try dossierTemporaire()
    let chemins = Chemins(donnees: d.appending(path: "Jauge"), transcriptions: d.appending(path: "projects"), appClaude: d.appending(path: "Claude"))
    try ecrire(ligneMesure("2026-12-08T08:30:00Z", jauges: [("Weekly · all models", 28, nil)]) + "\n",
               dans: chemins.mesures.appending(path: "2026-12-08.jsonl"))
    let desktop = ligneReponse(id: "a", t: "2026-12-08T08:00:00Z").replacingOccurrences(of: #""cwd""#, with: #""entrypoint":"claude-desktop","cwd""#)
    try ecrire(desktop + "\n" + ligneReponse(id: "b", t: "2026-12-08T08:10:00Z") + "\n",
               dans: chemins.transcriptions.appending(path: "-Users-essai-projet/sess-1.jsonl"))
    try ecrire(ligneReponse(id: "c", t: "2026-12-08T08:20:00Z").replacingOccurrences(of: #""cwd""#, with: #""entrypoint":"claude-desktop","cwd""#) + "\n",
               dans: chemins.transcriptions.appending(path: "-Users-essai-autre/sess-2.jsonl"))
    let cache = try Cache.ouvrir(d.appending(path: "cache.sqlite").path)
    _ = releverTout(chemins, cache: cache)
    // Un dossier voisin dont le nom commence pareil n'est pas un dossier de transcriptions.
    try cache.base.requete("INSERT INTO positions (chemin, octets, longueur_empreinte, empreinte) VALUES (?, 0, 0, 0)",
                           [.texte(d.appending(path: "projects-voisin/x.jsonl").path)])
    try cache.base.requete("INSERT INTO titres (session_id, titre) VALUES ('sess-1', 'Session inventée')")
    let e = try etatDuCache(cache, transcriptions: chemins.transcriptions)
    #expect(e.mesures == 1 && e.derniereMesure == .init(t: instant("2026-12-08T08:30:00Z"), etat: "ok", raison: nil))
    #expect(e.reponses == 3)
    #expect(e.surfaces == [.init(nom: "claude-desktop", reponses: 2), .init(nom: nil, reponses: 1)])
    #expect(e.fichiersTranscriptions == 2)
    #expect(e.releves == 0 && e.dernierReleve == nil && e.titres == 1)
  }

  @Test("OR10 — la durée du cycle s'écrit à la française, et seulement si elle est connue")
  func or10() {
    #expect(texteCycle(maintenant, duree: 0.34, fuseau: paris) == "Dernier cycle à 10 h, en 0,3 s")
    #expect(texteCycle(maintenant + 1800, duree: nil, fuseau: paris) == "Dernier cycle à 10 h 30")
    #expect(entierLisible(1_234_567) == "1 234 567" && entierLisible(999) == "999" && entierLisible(-4_000) == "-4 000")
  }
}
