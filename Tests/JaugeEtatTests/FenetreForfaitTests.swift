import Foundation
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.2, onglet Forfait (5d). La panne d'origine : ce que 2.7 calcule — verdict et ses
/// preuves, forfait par forfait, mois par mois — ne se lisait qu'en une ligne dans le panneau, ou
/// dans la sortie de `jauge-calcul` ; et le catalogue ne se modifiait qu'en éditant `reglages.json`.
@Suite("Fenêtre, onglet Forfait") struct FenetreForfaitTests {
  /// Lundi 07/12/2026, 18 h 09 à Paris.
  let maintenant = instant("2026-12-07T17:09:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!

  // Catalogue inventé : seule la forme est celle de la page des tarifs.
  let petit = Forfait(nom: "Petit", prixMensuel: 10, cinqHeures: .fois(1), semaine: .fois(1), fable: .enCredits)
  let moyen = Forfait(nom: "Moyen", prixMensuel: 50, cinqHeures: .fois(4), semaine: .fois(4), fable: .inclus(part: 0.5))
  let grand = Forfait(nom: "Grand", prixMensuel: 90, cinqHeures: .sansLimite, semaine: .fois(8), fable: .inclus(part: 0.5))
  let gratuit = Forfait(nom: "Gratuit", prixMensuel: 0, cinqHeures: .inconnue, semaine: .inconnue, fable: .absent)
  var catalogue: Catalogue { Catalogue(releveLe: "2026-01-02", source: "page inventée", forfaits: [petit, moyen, grand, gratuit]) }
  let catalogueTexte = Data(#"{"releve_le":"2026-01-02","source":"page inventée","forfaits":[{"nom":"Petit","prix_mensuel":10,"cinq_heures":1,"semaine":1,"fable":"credits"},{"nom":"Moyen","prix_mensuel":50,"cinq_heures":4,"semaine":4,"fable":0.5},{"nom":"Grand","prix_mensuel":90,"cinq_heures":"sans_limite","semaine":8,"fable":0.5},{"nom":"Gratuit","prix_mensuel":0,"cinq_heures":null,"semaine":null,"fable":"absent"}]}"#.utf8)

  func etat(_ forfait: EtatForfait, catalogue c: Catalogue? = nil) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: [], resetsSansJauge: [],
         cinqHeures: nil, detections: [], resetsUtilises: [], retraits: [], catalogue: c ?? catalogue, forfait: forfait, quiConsomme: [])
  }

  func bilan(_ verdict: Verdict, comparaisons: [Comparaison] = [], mois: [MoisForfait] = []) -> EtatForfait {
    .compare(.bilan(BilanForfait(actuel: moyen, debutPeriode: instant("2026-09-06T22:00:00Z"), semaines: 12, exploitables: 10,
                                 reconstituees: 7, fenetres: 81, fenetresInconnues: 2, fenetresReconstituees: 77,
                                 comparaisons: comparaisons, mois: mois, verdict: verdict)))
  }

  func vue(_ e: Etat, releve: Catalogue? = nil, mois: Int = 3) -> VueForfait { vueForfait(de: e, releve: releve, mois: mois, fuseau: paris) }

  @Test("FF1 — un cycle pose l'onglet dans la fenêtre, avec son catalogue (la panne d'origine)")
  func ff1() throws {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(ligneMesure("2026-12-08T08:30:00Z", jauges: [("Weekly · all models", 28, "2026-12-09T00:00:00Z")]) + "\n",
               dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: catalogueTexte)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    guard case .menu(let m, _, _) = Cycle(e).executer(maintenant: Date(timeIntervalSince1970: instant("2026-12-08T09:00:00Z")),
                                                      calendrier: utc, fuseau: paris) else {
      Issue.record("pas de menu")
      return
    }
    let v = try #require(m.fenetre?.forfait)
    #expect(!v.verdict.isEmpty)
    #expect(v.catalogue.map(\.nom) == ["Petit", "Moyen", "Grand", "Gratuit"])
    #expect(v.releve == "relevé le 02/01/2026" && v.source == "page inventée" && !v.modifie)
    #expect(v.saisies.map(\.nom) == ["Petit", "Moyen", "Grand", "Gratuit"])
  }

  @Test("FF2 — le verdict en tête, et sa couleur ; ce qui empêche de comparer est dit à sa place")
  func ff2() {
    let cas: [(EtatForfait, String, TonVerdict)] = [
      (bilan(.garder), "Garder Moyen, 50,00 € par mois", .favorable),
      (bilan(.descendre(vers: "Petit", economie: 40)), "Descendre vers Petit : −40,00 € par mois", .neutre),
      (bilan(.monter(vers: "Grand", surcout: 40)), "Monter vers Grand : +40,00 € par mois", .alerte),
      (bilan(.aucun), "Aucun forfait du catalogue ne passe sans blocage", .alerte),
      (bilan(.pasAssezDeRecul(exploitables: 3, requises: 6)), "Pas assez de recul : 3 semaines exploitables sur 6 requises", .neutre),
      (bilan(.pasAssezDeRecul(exploitables: 1, requises: 6)), "Pas assez de recul : 1 semaine exploitable sur 6 requises", .neutre),
      (.compare(.impossible(raison: "aucune mesure ne nomme le forfait actuel")), "Pas de comparaison : aucune mesure ne nomme le forfait actuel", .neutre),
      (.sansCatalogue, "Pas de catalogue : aucune comparaison", .neutre),
      (.sansRemise, "La remise à zéro de la semaine est inconnue : aucune comparaison", .neutre),
    ]
    for (f, texte, ton) in cas {
      let v = vue(etat(f))
      #expect(v.verdict == texte && v.ton == ton)
    }
    // Sans bilan : ni preuves, ni cartes, ni tableau ; le catalogue reste montré, et modifiable.
    let sans = vue(etat(.sansRemise))
    #expect(sans.preuves.isEmpty && sans.cartes.isEmpty && sans.mois.isEmpty && sans.catalogue.count == 4 && sans.saisies.count == 4)
  }

  @Test("FF3 — sous le verdict, toujours : la période, ce qu'elle contient, et que le reconstitué sous-estime")
  func ff3() {
    #expect(vue(etat(bilan(.garder))).preuves == [
      "Sur les 3 derniers mois, depuis le 07/09 : 10 semaines exploitables sur 12, dont 7 reconstituées ; 81 fenêtres de 5 h, dont 77 reconstituées et 2 inconnues.",
      "Le reconstitué sous-estime : ce qui se fait hors de ce Mac n'y est pas.",
    ])
    #expect(vue(etat(bilan(.garder)), mois: 1).preuves.first?.hasPrefix("Sur le dernier mois, depuis le 07/09 : ") == true)
  }

  @Test("FF4 — une carte par forfait : non comparé et pourquoi ; sinon ses blocages, son niveau, l'écart de prix, sa réserve")
  func ff4() {
    let s = instant("2026-10-19T22:00:00Z"), w = instant("2026-10-23T12:00:00Z")
    let immense = Forfait(nom: "Immense", prixMensuel: 50, cinqHeures: .sansLimite, semaine: .sansLimite, fable: .inclus(part: 1))
    let comparaisons = [
      Comparaison(forfait: petit, nonCompare: nil,
                  blocages: [Blocage(debut: s, jauge: "semaine", niveau: 315.1, reconstitue: true),
                             Blocage(debut: s, jauge: "semaine_fable", niveau: 120, reconstitue: false),
                             Blocage(debut: w, jauge: "cinq_heures", niveau: 375, reconstitue: false)],
                  niveauMax: 315.1, reserve: "Fable y serait payé en crédits d'utilisation, coût non estimé"),
      Comparaison(forfait: moyen, nonCompare: nil, blocages: [], niveauMax: 78.8, reserve: nil),
      Comparaison(forfait: grand, nonCompare: nil, blocages: [], niveauMax: 39.4, reserve: nil),
      Comparaison(forfait: immense, nonCompare: nil, blocages: [], niveauMax: nil, reserve: nil),
      Comparaison(forfait: gratuit, nonCompare: "sa limite hebdomadaire n'est pas chiffrée", blocages: [], niveauMax: nil, reserve: nil),
    ]
    let c = vue(etat(bilan(.garder, comparaisons: comparaisons))).cartes
    #expect(c.map(\.nom) == ["Petit", "Moyen", "Grand", "Immense", "Gratuit"] && c.map(\.actuel) == [false, true, false, false, false])
    #expect(c[0].prix == "10,00 € par mois" && c[0].etat == "bloqué : 1 semaine, 1 fenêtre de 5 h" && c[0].bloque)
    #expect(c[0].details == ["au plus 315 % de sa limite hebdomadaire", "−40,00 € par mois",
                             "Fable y serait payé en crédits d'utilisation, coût non estimé"])
    #expect(c[0].blocages == ["semaine du mar. 20/10 : 315 %, reconstituée", "Fable, semaine du mar. 20/10 : 120 %, mesurée",
                              "fenêtre de 5 h du ven. 23/10 à 14 h : 375 %, mesurée"])
    #expect(c[1].etat == "aucun blocage" && !c[1].bloque && c[1].details == ["au plus 79 % de sa limite hebdomadaire"] && c[1].blocages.isEmpty)
    #expect(c[2].details == ["au plus 39 % de sa limite hebdomadaire", "+40,00 € par mois"])
    #expect(c[3].details == ["sans limite hebdomadaire"])
    #expect(c[4].etat == "non comparé : sa limite hebdomadaire n'est pas chiffrée" && !c[4].bloque && c[4].details.isEmpty)
  }

  @Test("FF5 — le tableau par mois : semaines et fenêtres, puis une colonne par forfait comparé, en rouge s'il bloque")
  func ff5() {
    let comparaisons = [Comparaison(forfait: petit, nonCompare: nil, blocages: [], niveauMax: nil, reserve: nil),
                        Comparaison(forfait: moyen, nonCompare: nil, blocages: [], niveauMax: nil, reserve: nil),
                        Comparaison(forfait: gratuit, nonCompare: "sa limite hebdomadaire n'est pas chiffrée", blocages: [], niveauMax: nil, reserve: nil)]
    let octobre = MoisForfait(debut: instant("2026-09-30T22:00:00Z"), semaines: 4, reconstituees: 3, inconnues: 1, fenetres: 31,
                              fenetresInconnues: 1,
                              lignes: [LigneForfait(nom: "Petit", prix: 10, niveauMax: 315.1, semainesBloquees: 2, fenetresBloquees: 11),
                                       LigneForfait(nom: "Moyen", prix: 50, niveauMax: nil, semainesBloquees: 0, fenetresBloquees: 0)])
    let novembre = MoisForfait(debut: instant("2026-10-31T23:00:00Z"), semaines: 1, reconstituees: 0, inconnues: 0, fenetres: 0,
                               fenetresInconnues: 0,
                               lignes: [LigneForfait(nom: "Petit", prix: 10, niveauMax: 98.2, semainesBloquees: 0, fenetresBloquees: 3)])
    let v = vue(etat(bilan(.garder, comparaisons: comparaisons, mois: [octobre, novembre])))
    #expect(v.colonnes == ["Petit", "Moyen"])
    #expect(v.mois.map(\.mois) == ["octobre 2026", "novembre 2026"])
    #expect(v.mois[0].semaines == "4 · 3 reconstituées · 1 inconnue" && v.mois[0].fenetres == "31 · 1 inconnue")
    #expect(v.mois[0].cases["Petit"] == CaseMois(texte: "315 % · 2 sem. · 11 fen.", bloque: true))
    #expect(v.mois[0].cases["Moyen"] == CaseMois(texte: "—", bloque: false))
    // Une semaine à 98 % ne bloque pas ; des fenêtres de 5 h qui atteignent 100 % bloquent la case.
    #expect(v.mois[1].semaines == "1" && v.mois[1].fenetres == "0" && v.mois[1].cases["Petit"] == CaseMois(texte: "98 % · 3 fen.", bloque: true))
  }

  @Test("FF6 — le catalogue tel qu'il est, sa date de relevé et sa source ; modifié s'il diffère de celui livré")
  func ff6() {
    let v = vue(etat(.sansCatalogue), releve: catalogue)
    #expect(v.catalogue == [
      LigneCatalogue(nom: "Petit", prix: "10,00 €", cinqHeures: "×1", semaine: "×1", fable: "payé en crédits d'utilisation"),
      LigneCatalogue(nom: "Moyen", prix: "50,00 €", cinqHeures: "×4", semaine: "×4", fable: "inclus, 50 % de l'hebdomadaire"),
      LigneCatalogue(nom: "Grand", prix: "90,00 €", cinqHeures: "sans limite", semaine: "×8", fable: "inclus, 50 % de l'hebdomadaire"),
      LigneCatalogue(nom: "Gratuit", prix: "0,00 €", cinqHeures: "non chiffrée", semaine: "non chiffrée", fable: "absent"),
    ])
    #expect(v.releve == "relevé le 02/01/2026" && !v.modifie)
    let change = Catalogue(releveLe: "2026-01-02", source: "page inventée",
                           forfaits: [Forfait(nom: "Petit", prixMensuel: 12, cinqHeures: .fois(1.5), semaine: .fois(1), fable: .enCredits)])
    let m = vue(etat(.sansCatalogue, catalogue: change), releve: catalogue)
    #expect(m.modifie && m.catalogue[0].prix == "12,00 €" && m.catalogue[0].cinqHeures == "×1,5")
    #expect(!vue(etat(.sansCatalogue, catalogue: change), releve: nil).modifie)
  }

  @Test("FF7 — la saisie part du catalogue et y revient ; un nombre illisible est refusé et nommé")
  func ff7() throws {
    #expect(saisie(de: moyen) == SaisieForfait(nom: "Moyen", prix: "50", cinqHeures: .fois, cinqHeuresFois: "4", semaine: .fois,
                                               semaineFois: "4", fable: .inclus, fablePart: "50"))
    #expect(try forfaitsSaisis(catalogue.forfaits.map(saisie(de:))) == catalogue.forfaits)
    var s = saisie(de: petit)
    s.prix = " 24,5 "
    s.cinqHeures = .sansLimite
    s.fable = .inclus
    s.fablePart = "25"
    #expect(try forfaitsSaisis([s]) == [Forfait(nom: "Petit", prixMensuel: 24.5, cinqHeures: .sansLimite, semaine: .fois(1), fable: .inclus(part: 0.25))])
    s.prix = "2x"
    #expect(throws: ErreurReglages(description: "Petit : prix illisible (« 2x ») : rien n'est enregistré")) { try forfaitsSaisis([s]) }
  }

  @Test("FF8 — modifier le catalogue : validé comme au chargement, relevé et source gardés ; fautif, renommé ou identique, refusé")
  func ff8() throws {
    let r = try reglagesProposes(catalogue: catalogueTexte, maintenant: maintenant)
    let plusCher = [Forfait(nom: "Petit", prixMensuel: 12, cinqHeures: .fois(1), semaine: .fois(1), fable: .enCredits), moyen, grand, gratuit]
    let s = try modifierCatalogue(r, forfaits: plusCher)
    #expect(s.catalogue == Catalogue(releveLe: "2026-01-02", source: "page inventée", forfaits: plusCher))
    #expect(try lireReglages(try ecrireReglages(s)).catalogue == s.catalogue)
    #expect(texteCatalogueModifie(avant: r.catalogue, apres: s.catalogue) == "Catalogue modifié : Petit")
    let negatif = [Forfait(nom: "Petit", prixMensuel: -1, cinqHeures: .fois(1), semaine: .fois(1), fable: .enCredits), moyen, grand, gratuit]
    #expect(throws: ErreurReglages(description: "catalogue refusé — forfait « Petit » : prix mensuel absent ou négatif : rien n'est enregistré")) {
      try modifierCatalogue(r, forfaits: negatif)
    }
    #expect(throws: ErreurReglages(description: "les forfaits ne sont plus ceux du catalogue : rien n'est enregistré")) {
      try modifierCatalogue(r, forfaits: [moyen, grand, gratuit])
    }
    #expect(throws: ErreurReglages(description: "le catalogue n'a pas changé : rien n'est enregistré")) {
      try modifierCatalogue(r, forfaits: catalogue.forfaits)
    }
    // Revenir au relevé : celui livré, tel quel ; déjà là, absent ou illisible, refusé.
    #expect(try remettreCatalogue(s, releve: catalogueTexte).catalogue == catalogue)
    #expect(texteCatalogueRemis(catalogue) == "Catalogue relevé du 02/01/2026 remis")
    #expect(throws: ErreurReglages(description: "le catalogue est déjà celui du relevé : rien n'est enregistré")) {
      try remettreCatalogue(r, releve: catalogueTexte)
    }
    #expect(throws: ErreurReglages(description: "aucun catalogue relevé livré avec l'appli : rien n'est enregistré")) {
      try remettreCatalogue(s, releve: nil)
    }
  }

  @Test("FF9 — la fenêtre modifie et remet le catalogue dans les réglages, version d'avant gardée et journal tenu ; un refus n'écrit rien")
  func ff9() throws {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(ligneMesure("2026-12-08T08:30:00Z", jauges: [("Weekly · all models", 28, "2026-12-09T00:00:00Z")]) + "\n",
               dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: catalogueTexte)
    let c = Cycle(e)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let t = Date(timeIntervalSince1970: instant("2026-12-08T09:00:00Z"))
    _ = c.executer(maintenant: t, calendrier: utc, fuseau: paris)
    func lire(_ nom: String) -> String? { (try? Data(contentsOf: jauge.appending(path: nom))).map { String(decoding: $0, as: UTF8.self) } }
    let plusCher = [Forfait(nom: "Petit", prixMensuel: 12, cinqHeures: .fois(1), semaine: .fois(1), fable: .enCredits), moyen, grand, gratuit]
    #expect(c.modifier(.catalogue(plusCher), maintenant: t, fuseau: paris) == nil)
    #expect(try lireReglages(Data(try #require(lire("reglages.json")).utf8)).catalogue.forfaits == plusCher)
    #expect(try lireReglages(Data(try #require(lire("reglages.json.bak")).utf8)).catalogue == catalogue)
    #expect(try #require(lire("jauge.log")).contains("Catalogue modifié : Petit"))
    // Le cycle suivant relit les réglages : l'onglet dit le catalogue modifié.
    guard case .menu(let m, _, _) = c.executer(maintenant: t, calendrier: utc, fuseau: paris) else {
      Issue.record("pas de menu")
      return
    }
    #expect(m.fenetre?.forfait?.modifie == true && m.fenetre?.forfait?.catalogue.first?.prix == "12,00 €")
    #expect(c.modifier(.catalogueReleve, maintenant: t, fuseau: paris) == nil)
    #expect(try lireReglages(Data(try #require(lire("reglages.json")).utf8)).catalogue == catalogue)
    #expect(try #require(lire("jauge.log")).contains("Catalogue relevé du 02/01/2026 remis"))
    let avant = lire("reglages.json"), copie = lire("reglages.json.bak")
    #expect(c.modifier(.catalogueReleve, maintenant: t, fuseau: paris) == "le catalogue est déjà celui du relevé : rien n'est enregistré")
    #expect(lire("reglages.json") == avant && lire("reglages.json.bak") == copie)
  }

  @Test("FF10 — le tableau par mois dit sa portée : tout l'historique, quand le verdict ne lit que sa période")
  func ff10() {
    let octobre = MoisForfait(debut: instant("2026-09-30T22:00:00Z"), semaines: 4, reconstituees: 0, inconnues: 0, fenetres: 0,
                              fenetresInconnues: 0, lignes: [])
    let e = etat(bilan(.garder, mois: [octobre]))
    #expect(vue(e).porteeMois == "Sur tout l'historique ; le verdict ne lit que les 3 derniers mois.")
    #expect(vue(e, mois: 1).porteeMois == "Sur tout l'historique ; le verdict ne lit que le dernier mois.")
    // Sans bilan, pas de tableau, donc rien à situer.
    #expect(vue(etat(.sansCatalogue)).porteeMois == "")
  }
}
