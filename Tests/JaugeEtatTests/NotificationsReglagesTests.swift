import Foundation
import os
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.3 et maquette 6 (étape 6b) : les notifications se règlent dans l'onglet Réglages.
/// La panne d'origine : aucune ne se désactive, et les seuils ne se changent qu'à la main dans
/// `reglages.json`.
@Suite("Notifications, réglages") struct NotificationsReglagesTests {
  let catalogue = #"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#
  let paris = TimeZone(identifier: "Europe/Paris")!
  let maintenant = instant("2026-12-08T11:00:00Z")
  var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  func fauxMac(_ mesures: [String]) throws -> Emplacements {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(mesures.map { $0 + "\n" }.joined(), dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    return Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                        dossier: jauge, catalogue: Data(catalogue.utf8))
  }

  func semaine(_ t: String, _ pct: Double) -> String {
    ligneMesure("2026-12-08T\(t)Z", jauges: [("Weekly · all models", pct, "2026-12-09T00:00:00Z")])
  }

  func date(_ t: String) -> Date { Date(timeIntervalSince1970: instant("2026-12-08T\(t)Z")) }

  func menu(_ c: Cycle, _ t: String) throws -> (Menu, [String]) {
    guard case .menu(let m, _, let e) = c.executer(maintenant: date(t), calendrier: utc, fuseau: paris) else {
      throw ErreurReglages(description: "pas de menu")
    }
    return (m, e)
  }

  func lire(_ e: Emplacements, _ nom: String) -> String {
    (try? Data(contentsOf: e.dossier.appending(path: nom))).map { String(decoding: $0, as: UTF8.self) } ?? ""
  }

  let tous = Set(TypeNotification.allCases)

  @Test("NR1 — l'emballement désactivé dans l'onglet ne part plus, le seuil si ; c'est écrit et dit au journal (la panne d'origine)")
  func nr1() throws {
    let e = try fauxMac([semaine("10:52:00", 76), semaine("10:58:00", 82)])
    let c = Cycle(e)
    #expect(Set(try menu(c, "10:59:00").0.notifications.map(\.type)) == [.seuil, .emballement])
    #expect(c.modifier(.notifications(seuilsSemaine: [80, 90], seuilCinqHeures: 90, actives: tous.subtracting([.emballement])),
                       maintenant: date("10:59:30"), fuseau: paris) == nil)
    #expect(try menu(c, "11:00:00").0.notifications.map(\.type) == [.seuil])
    #expect(lire(e, "reglages.json").contains(#""emballement" : false"#))
    #expect(lire(e, "jauge.log").contains("Notifications modifiées : notifications « emballement » désactivées"))
  }

  func v2(_ en_plus: String = "") -> String {
    #"{"version": 2, "marge": 5, "heure_debut_jour": 4, "seuils_semaine": [80, 90], "seuil_cinq_heures": 90, "mois_forfait": 3, "resets": [], "resets_detectes_jusqua": "2026-12-08T08:00:00Z", "catalogue": \#(catalogue)\#(en_plus)}"#
  }

  func v3(_ notifications: String) -> String {
    v2(#", "notifications": \#(notifications)"#).replacingOccurrences(of: #""version": 2"#, with: #""version": 3"#)
  }

  @Test("NR2 — la version 2 se lit, toutes les notifications actives ; l'écriture est en version 3, et se relit à l'identique")
  func nr2() throws {
    let r = try lireReglages(Data(v2().utf8))
    #expect(r.notificationsActives == tous)
    var s = r
    s.notificationsActives.remove(.mesurePerdue)
    let texte = String(decoding: try ecrireReglages(s), as: UTF8.self)
    #expect(texte.contains(#""version" : 3"#) && texte.contains(#""mesure_perdue" : false"#) && texte.contains(#""seuil" : true"#))
    #expect(try lireReglages(Data(texte.utf8)) == s)
    let lu = try lireReglages(Data(v3(#"{"depassement": true, "seuil": false, "emballement": true, "reset": true, "mesure_perdue": true}"#).utf8))
    #expect(lu.notificationsActives == tous.subtracting([.seuil]))
  }

  @Test("NR3 — en version 3, chaque faute des notifications est refusée et nommée ; en version 2, le champ n'existe pas", arguments: [
    (#"{"version": 3, "marge": 5}"#, "« notifications » manque ou n'est pas un objet"),
    (#"BRUIT"#, "type de notification inconnu « bruit »"),
    (#"OUI"#, "« notifications.seuil » manque ou n'est pas vrai ou faux"),
    (#"SANSRESET"#, "« notifications.reset » manque ou n'est pas vrai ou faux"),
    (#"V2"#, "« notifications » n'existe qu'en version 3"),
    (#"V4"#, "version 4 inconnue, seules les versions 2 et 3 se lisent"),
  ])
  func nr3(cas: String, attendu: String) {
    let complet = #"{"depassement": true, "seuil": true, "emballement": true, "reset": true, "mesure_perdue": true}"#
    let texte: String
    switch cas {
    case "BRUIT": texte = v3(complet.replacingOccurrences(of: "}", with: #", "bruit": true}"#))
    case "OUI": texte = v3(complet.replacingOccurrences(of: #""seuil": true"#, with: #""seuil": "oui""#))
    case "SANSRESET": texte = v3(complet.replacingOccurrences(of: #""reset": true, "#, with: ""))
    case "V2": texte = v2(#", "notifications": \#(complet)"#)
    case "V4": texte = v3(complet).replacingOccurrences(of: #""version": 3"#, with: #""version": 4"#)
    default: texte = v2().replacingOccurrences(of: #""version": 2"#, with: #""version": 3"#)
    }
    #expect(throws: ErreurReglages(description: "reglages.json : \(attendu)")) { try lireReglages(Data(texte.utf8)) }
  }

  @Test("NR4 — par le vrai cycle : un reglages.json en version 2 est converti une fois, la version 2 gardée en .bak, et c'est dit")
  func nr4() throws {
    let e = try fauxMac([semaine("10:58:00", 30)])
    try ecrire(v2(), dans: e.dossier.appending(path: "reglages.json"))
    let c = Cycle(e)
    let texte = "reglages.json converti de la version 2 à la version 3 : les cinq notifications activées ; la version 2 reste dans reglages.json.bak"
    #expect(try menu(c, "11:00:00").1 == [texte])
    #expect(lire(e, "reglages.json").contains(#""version" : 3"#))
    #expect(lire(e, "reglages.json.bak") == v2())
    #expect(lire(e, "jauge.log").contains(texte))
    #expect(try menu(c, "11:01:00").1.isEmpty, "déjà en version 3")
    #expect(try convertirReglages(dossier: e.dossier) == nil)
    #expect(lire(e, "reglages.json.bak") == v2(), "rien de réécrit")
  }

  @Test("NR5 — la saisie des seuils : des entiers, séparés par des virgules, des espaces ou « et » ; l'illisible est refusé et nommé")
  func nr5() throws {
    let s = { (semaine: String, cinq: String) in SaisieNotifications(seuilsSemaine: semaine, seuilCinqHeures: cinq, actives: self.tous) }
    for t in ["80, 90", "80 et 90", " 80;90 ", "80,90"] {
      #expect(try notificationsSaisies(s(t, "90")).seuilsSemaine == [80, 90], "\(t)")
    }
    #expect(try notificationsSaisies(s("75", " 95 ")).seuilCinqHeures == 95)
    #expect(throws: ErreurReglages(description: "seuil de la semaine illisible (« 85.5 ») : des nombres entiers de %, séparés par des virgules ; rien n'est enregistré")) {
      try notificationsSaisies(s("80, 85.5", "90"))
    }
    #expect(throws: ErreurReglages(description: "aucun seuil de la semaine : il en faut au moins un ; rien n'est enregistré")) {
      try notificationsSaisies(s("  ", "90"))
    }
    #expect(throws: ErreurReglages(description: "seuil de la limite de 5 h illisible (« 9x ») : un nombre entier de % ; rien n'est enregistré")) {
      try notificationsSaisies(s("80", "9x"))
    }
    var r = try lireReglages(Data(v2().utf8))
    #expect(saisieNotifications(de: r) == s("80, 90", "90"))
    r.seuilsSemaine = [85.5]
    #expect(saisieNotifications(de: r).seuilsSemaine == "85.5", "un seuil décimal se montre tel quel, pour être refusé plutôt que changé")
  }

  @Test("NR6 — modifiées, les notifications sont vérifiées comme au chargement ; rien de changé est refusé")
  func nr6() throws {
    let r = try lireReglages(Data(v2().utf8))
    #expect(throws: ErreurReglages(description: "notifications refusées — « seuils_semaine » doit être une liste croissante de % entre 0 et 100 : rien n'est enregistré")) {
      try modifierNotifications(r, seuilsSemaine: [90, 80], seuilCinqHeures: 90, actives: tous)
    }
    #expect(throws: ErreurReglages(description: "notifications refusées — « seuil_cinq_heures » hors de 0 à 100 : rien n'est enregistré")) {
      try modifierNotifications(r, seuilsSemaine: [80, 90], seuilCinqHeures: 0, actives: tous)
    }
    #expect(throws: ErreurReglages(description: "les notifications n'ont pas changé : rien n'est enregistré")) {
      try modifierNotifications(r, seuilsSemaine: [80, 90], seuilCinqHeures: 90, actives: tous)
    }
    let s = try modifierNotifications(r, seuilsSemaine: [75, 90], seuilCinqHeures: 95, actives: tous.subtracting([.reset]))
    #expect(s.seuilsSemaine == [75, 90] && s.seuilCinqHeures == 95 && s.notificationsActives == tous.subtracting([.reset]))
  }

  @Test("NR7 — le journal ne nomme que ce qui a changé")
  func nr7() throws {
    let r = try lireReglages(Data(v2().utf8))
    let seuils = try modifierNotifications(r, seuilsSemaine: [75, 90], seuilCinqHeures: 95, actives: tous)
    #expect(texteNotificationsModifiees(avant: r, apres: seuils)
      == "Notifications modifiées : seuils de la semaine 80 et 90 % → 75 et 90 %, seuil de la limite de 5 h 90 → 95 %")
    let types = try modifierNotifications(r, seuilsSemaine: [80, 90], seuilCinqHeures: 90, actives: tous.subtracting([.depassement, .mesurePerdue]))
    #expect(texteNotificationsModifiees(avant: r, apres: types)
      == "Notifications modifiées : notifications « dépassement prévu » désactivées, notifications « mesure perdue » désactivées")
    #expect(texteNotificationsModifiees(avant: types, apres: r)
      == "Notifications modifiées : notifications « dépassement prévu » réactivées, notifications « mesure perdue » réactivées")
  }

  @Test("NR8 — par le vrai cycle : une modification refusée n'écrit rien, ni réglages, ni copie, ni journal")
  func nr8() throws {
    let e = try fauxMac([semaine("10:58:00", 30)])
    let c = Cycle(e)
    _ = try menu(c, "11:00:00")
    let avant = lire(e, "reglages.json"), journal = lire(e, "jauge.log")
    let refus = c.modifier(.notifications(seuilsSemaine: [90, 80], seuilCinqHeures: 90, actives: tous), maintenant: date("11:00:30"), fuseau: paris)
    #expect(refus?.hasPrefix("notifications refusées — « seuils_semaine »") == true, "\(refus ?? "")")
    #expect(lire(e, "reglages.json") == avant && lire(e, "jauge.log") == journal)
    #expect(!FileManager.default.fileExists(atPath: e.dossier.appending(path: "reglages.json.bak").path))
  }

  @Test("NR9 — la partie Notifications : chaque type, son déclencheur tiré des réglages, actif ou non ; la mémoire refaite le reste dite")
  func nr9() throws {
    var r = try lireReglages(Data(v2().utf8))
    r.notificationsActives.remove(.emballement)
    let v = vueNotifications(r, memoire: nil)
    #expect(v.lignes.map(\.nom) == ["Dépassement prévu", "Seuils", "Emballement", "Resets gratuits", "Mesure perdue"])
    #expect(v.lignes.map(\.declencheur) == ["risque d'atteindre 100 % avant le reset au-delà de 50 %",
                                            "semaine à 80 et 90 %, limite de 5 h à 90 %",
                                            "+5 points en 10 min, au plus une par heure",
                                            "moment conseillé, expiration dans moins de 24 h, reset utilisé",
                                            "aucune mesure du module depuis 3 h alors que Claude répond"])
    #expect(v.lignes.map(\.active) == [true, true, false, true, true])
    #expect(v.saisie == saisieNotifications(de: r))

    let e = try fauxMac([semaine("10:58:00", 30)])
    try ecrire("{pas du json", dans: e.dossier.appending(path: "notifications.json"))
    let c = Cycle(e)
    let note = "notifications.json : pas un objet JSON : mémoire des notifications recréée, certaines ont pu partir deux fois"
    #expect(try menu(c, "11:00:00").0.fenetre?.reglages?.notifications?.memoire == note)
    #expect(try menu(c, "11:01:00").0.fenetre?.reglages?.notifications?.memoire == note, "dit tant que l'appli tourne")
    #expect(try menu(Cycle(try fauxMac([semaine("10:58:00", 30)])), "11:00:00").0.fenetre?.reglages?.notifications?.memoire == nil)
  }

  @Test("NR10 — un type désactivé n'est pas proposé par le calcul ; les autres le sont toujours")
  func nr10() throws {
    var h = JaugeHebdo(cle: "semaine", perimetre: [], mesures: 1,
                       etat: EtatHebdo(depart: Depart(niveau: 85, mesure: PointJauge(t: maintenant - 60, pct: 85, remise: instant("2026-12-09T00:00:00Z")),
                                                      estime: false, note: nil),
                                       remise: instant("2026-12-09T00:00:00Z"), consomme: 85, passees: [],
                                       prevision: .prevue(Prevision(bas: 90, median: 104, haut: 120, probabilite100: 0.7, franchissement: nil,
                                                                    semaines: 4, semainesFinEstimee: 0, peuDHistorique: false))),
                       passees: [], rejeux: [], conseils: [], budget: nil)
    h.pointsSemaine = [PointJauge(t: maintenant - 60, pct: 85, remise: instant("2026-12-09T00:00:00Z"))]
    let etat = Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: [h], resetsSansJauge: [],
                    cinqHeures: nil, detections: [], resetsUtilises: [], retraits: [], catalogue: nil, forfait: .sansCatalogue, quiConsomme: [])
    let types = { (a: Set<TypeNotification>) in
      notifications(de: etat, reserve: [], retraits: [], derniereMesure: nil,
                    parametres: ParametresNotifications(seuilsSemaine: [80, 90], seuilCinqHeures: 90, actives: a), fuseau: self.paris).map(\.type)
    }
    #expect(types(tous) == [.depassement, .seuil])
    #expect(types(tous.subtracting([.seuil])) == [.depassement])
    #expect(types([]).isEmpty)
  }

  @Test("NR12 — relever un autre catalogue garde les notifications désactivées")
  func nr12() throws {
    var r = try lireReglages(Data(v2().utf8))
    r.notificationsActives = [.seuil]
    let autre = catalogue.replacingOccurrences(of: "2026-12-07", with: "2026-12-12")
    let s = try avecCatalogue(r, try JSONDecoder().decode(ValeurJSON.self, from: Data(autre.utf8)))
    #expect(s.notificationsActives == [.seuil])
    #expect(s.catalogue != r.catalogue)
  }

  @Test("NR13 — par le vrai cycle : un reglages.json en version 2 mais faux n'est pas converti ; le refus du chargement le nomme")
  func nr13() throws {
    let e = try fauxMac([semaine("10:58:00", 30)])
    let faux = v2().replacingOccurrences(of: #""marge": 5"#, with: #""marge": "5""#)
    try ecrire(faux, dans: e.dossier.appending(path: "reglages.json"))
    guard case .refus(let raison) = Cycle(e).executer(maintenant: date("11:00:00"), calendrier: utc, fuseau: paris) else {
      Issue.record("le cycle aurait dû refuser")
      return
    }
    #expect(raison == "réglages refusés — reglages.json : « marge » manque ou n'est pas un nombre")
    #expect(lire(e, "reglages.json") == faux)
    #expect(!FileManager.default.fileExists(atPath: e.dossier.appending(path: "reglages.json.bak").path))
  }
}

/// L'autorisation de macOS, telle que l'onglet la dit, relue par le modèle à chaque cycle.
@MainActor @Suite("Notifications, autorisation") struct NotificationsAutorisationTests {
  @Test("NR11 — chaque réponse de macOS a sa phrase ; tout ce qui empêche une bannière est un problème ; le modèle la relit à chaque cycle")
  func nr11() async {
    #expect(texteAutorisation(.autorisees(banniere: true)) == ("Autorisées par macOS.", false))
    #expect(texteAutorisation(.autorisees(banniere: false))
      == ("Autorisées par macOS, mais sans bannière : le style choisi pour Jauge est « Aucun ».", true))
    #expect(texteAutorisation(.refusees) == ("Refusées par macOS : aucune notification ne s'affiche.", true))
    #expect(texteAutorisation(.nonDemandees) == ("Pas encore demandées à macOS : elles le seront au prochain lancement.", true))
    #expect(texteAutorisation(.inconnue(7)) == ("Réponse de macOS inconnue (7) : l'état des notifications ne se lit pas.", true))

    let reponses = OSAllocatedUnfairLock(initialState: [EtatAutorisation.autorisees(banniere: true), .refusees])
    let m = Modele(executer: { .refus("essai") }, autorisation: { reponses.withLock { $0.removeFirst() } })
    #expect(m.autorisation == nil)
    await m.rafraichir()
    #expect(m.autorisation == .autorisees(banniere: true))
    await m.rafraichir()
    #expect(m.autorisation == .refusees)
  }
}
