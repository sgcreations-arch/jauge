import Foundation
import os
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.3 et maquette 6 (étape 6a) : les cinq notifications, une fois par événement. La
/// panne d'origine : la semaine franchit 80 % et rien ne le dit hors du panneau.
@Suite("Notifications") struct NotificationsTests {
  let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)
  let paris = TimeZone(identifier: "Europe/Paris")!
  let maintenant = instant("2026-12-08T11:00:00Z")
  let remise = instant("2026-12-09T00:00:00Z")
  var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  // MARK: le vrai cycle

  func fauxMac(_ mesures: [String]) throws -> Emplacements {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(mesures.map { $0 + "\n" }.joined(), dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    return Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                        dossier: jauge, catalogue: catalogue)
  }

  func semaine(_ t: String, _ pct: Double) -> String {
    ligneMesure("2026-12-08T\(t)Z", jauges: [("Weekly · all models", pct, "2026-12-09T00:00:00Z")])
  }

  func date(_ t: String) -> Date { Date(timeIntervalSince1970: instant("2026-12-08T\(t)Z")) }

  func notificationsDuCycle(_ c: Cycle, _ t: String) throws -> [NotificationJauge] {
    guard case .menu(let m, _, _) = c.executer(maintenant: date(t), calendrier: utc, fuseau: paris) else {
      throw ErreurReglages(description: "pas de menu")
    }
    return m.notifications
  }

  func lire(_ e: Emplacements, _ nom: String) -> String {
    (try? Data(contentsOf: e.dossier.appending(path: nom))).map { String(decoding: $0, as: UTF8.self) } ?? ""
  }

  @Test("NT1 — la semaine mesurée à 82 % : une notification, notée une fois acceptée, et plus jamais reproposée (la panne d'origine)")
  func nt1() throws {
    let e = try fauxMac([semaine("10:58:00", 82)])
    let c = Cycle(e)
    let n = try #require(try notificationsDuCycle(c, "11:00:00").first { $0.type == .seuil })
    #expect(n.titre == "Semaine à 82 %")
    #expect(n.corps == "Seuil de 80 % atteint ; reset mer. 1 h.")
    #expect(n.onglet == .semaine)
    #expect(c.noter([EnvoiNotification(n, refus: nil)], maintenant: date("11:00:05")) == nil)
    #expect(try !notificationsDuCycle(c, "11:01:00").contains { $0.cle == n.cle })
    #expect(try !notificationsDuCycle(Cycle(e), "11:02:00").contains { $0.cle == n.cle }, "relu de notifications.json au lancement")
    #expect(lire(e, "notifications.json").contains("\"\(n.cle)\" : \"2026-12-08T11:00:05Z\""), "\(lire(e, "notifications.json"))")
    #expect(lire(e, "jauge.log").contains("notification envoyée : Semaine à 82 % — Seuil de 80 % atteint ; reset mer. 1 h."))
  }

  @Test("NT2 — un refus de macOS n'est pas noté : la notification revient au cycle suivant, son refus n'est écrit qu'une fois")
  func nt2() throws {
    let e = try fauxMac([semaine("10:58:00", 82)])
    let c = Cycle(e)
    let n = try #require(try notificationsDuCycle(c, "11:00:00").first { $0.type == .seuil })
    #expect(c.noter([EnvoiNotification(n, refus: "notifications refusées par macOS")], maintenant: date("11:00:05")) == nil)
    #expect(try notificationsDuCycle(c, "11:01:00").contains { $0.cle == n.cle })
    #expect(c.noter([EnvoiNotification(n, refus: "notifications refusées par macOS")], maintenant: date("11:01:05")) == nil)
    let journal = lire(e, "jauge.log")
    #expect(journal.components(separatedBy: "notification non envoyée : Semaine à 82 % — notifications refusées par macOS").count == 2, "\(journal)")
    #expect(!FileManager.default.fileExists(atPath: e.dossier.appending(path: "notifications.json").path))
  }

  @Test("NT12 — par le vrai cycle : un reset utilisé et retiré de la réserve est notifié, avec le texte du journal")
  func nt12() throws {
    let deux = { (h: String, s: Double) in
      ligneMesure("2026-12-08T\(h):00Z", jauges: [("Weekly · all models", s, "2026-12-09T00:00:00Z"), ("Weekly · Fable", 0, "2026-12-09T00:00:00Z")])
    }
    let e = try fauxMac([deux("09:00", 28), deux("10:00", 30)])
    let c = Cycle(e)
    _ = c.executer(maintenant: date("10:01:00"), calendrier: utc, fuseau: paris)
    var (r, _) = try chargerReglages(dossier: e.dossier, catalogueInitial: nil, maintenant: 0)
    let complet = ResetDeclare(sorte: .complet, expiration: instant("2026-12-10T22:00:00Z"))
    r.resets = [complet]
    try enregistrerReglages(r, dossier: e.dossier)
    try FileHandle(forWritingTo: e.dossier.appending(path: "mesures/2026-12-08.jsonl")).ecrireAuBout(deux("10:05", 0) + "\n" + deux("10:30", 1) + "\n")
    guard case .menu(let m, _, let evenements) = c.executer(maintenant: date("11:00:00"), calendrier: utc, fuseau: paris) else {
      Issue.record("pas de menu")
      return
    }
    let n = m.notifications.filter { $0.cle.hasPrefix("retrait-") }
    #expect(n.map(\.titre) == ["Reset complet utilisé"])
    #expect(n.map(\.corps) == evenements, "\(evenements)")
  }

  @Test("NT13 — par le vrai cycle : la dernière mesure du module a 3 h 20, Claude a répondu il y a 20 min : mesure perdue")
  func nt13() throws {
    let e = try fauxMac([semaine("07:40:00", 30)])
    try ecrire(ligneReponse(id: "msg-1", t: "2026-12-08T10:40:00Z") + "\n",
               dans: e.sources.transcriptions.appending(path: "-Users-essai-projet/sess-1.jsonl"))
    let n = try notificationsDuCycle(Cycle(e), "11:00:00").filter { $0.type == .mesurePerdue }
    #expect(n.map(\.corps) == ["Dernière mesure du module il y a 3 h 20 min, alors que Claude a répondu il y a 20 min : vérifie que le module tourne."])
  }

  // MARK: le calcul, sur un état inventé

  func hebdo(_ mesures: [(avant: Double, pct: Double)], jauge cle: String = "semaine", prevision: ResultatPrevision = .impossible(raison: "essai"),
             remise r: Double? = nil, conseils: [ConseilReset] = []) -> JaugeHebdo {
    let rem = r ?? remise
    let pts = mesures.map { PointJauge(t: maintenant - $0.avant, pct: $0.pct, remise: rem) }
    let dernier = pts.last ?? PointJauge(t: maintenant - 7200, pct: 85, remise: rem)
    var h = JaugeHebdo(cle: cle, perimetre: [], mesures: pts.count,
                       etat: EtatHebdo(depart: Depart(niveau: dernier.pct, mesure: dernier, estime: pts.isEmpty, note: nil), remise: rem,
                                       consomme: dernier.pct, passees: [], prevision: prevision),
                       passees: [], rejeux: [], conseils: conseils, budget: nil)
    h.pointsSemaine = pts
    return h
  }

  func etat(_ semaines: [JaugeHebdo], cinq: CinqHeures? = nil, quiConsomme: [ConsommationFenetre] = [],
            derniereReponse: Double? = nil) -> Etat {
    var e = Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: semaines,
                 resetsSansJauge: [], cinqHeures: cinq, detections: [], resetsUtilises: [], retraits: [], catalogue: nil,
                 forfait: .sansCatalogue, quiConsomme: quiConsomme)
    e.derniereReponse = derniereReponse
    return e
  }

  func notifs(_ e: Etat, reserve: [ResetDeclare] = [], retraits: [Retrait] = [], derniereMesure: Double? = nil) -> [NotificationJauge] {
    notifications(de: e, reserve: reserve, retraits: retraits, derniereMesure: derniereMesure,
                  parametres: ParametresNotifications(seuilsSemaine: [80, 90], seuilCinqHeures: 90, actives: Set(TypeNotification.allCases)),
                  fuseau: paris)
  }

  func seuils(_ e: Etat) -> [NotificationJauge] { notifs(e).filter { $0.type == .seuil } }

  @Test("NT3 — seuils de la semaine : sur la dernière mesure, le plus haut franchi seul, qui couvre les autres ; jamais sur une estimation")
  func nt3() {
    #expect(seuils(etat([hebdo([(120, 79)])])).isEmpty)
    let a = seuils(etat([hebdo([(120, 85)])]))
    #expect(a.map(\.cle) == ["seuil-semaine-\(Int(remise))-80"] && a.first?.couvre == [])
    let b = seuils(etat([hebdo([(120, 92)])]))
    #expect(b.map(\.cle) == ["seuil-semaine-\(Int(remise))-90"] && b.first?.couvre == ["seuil-semaine-\(Int(remise))-80"])
    #expect(b.first?.corps == "Seuil de 90 % atteint ; reset mer. 1 h.")
    #expect(seuils(etat([hebdo([])])).isEmpty, "niveau estimé à 85 %, aucune mesure de la semaine")
    #expect(seuils(etat([hebdo([(120, 81)], jauge: "semaine_fable")])).first?.titre == "Semaine Fable à 81 %")
    #expect(seuils(etat([hebdo([(120, 95)], remise: maintenant - 60)])).isEmpty, "remise passée")
  }

  @Test("NT4 — seuil de la limite de 5 h, sur sa dernière mesure et tant que sa remise n'est pas passée")
  func nt4() {
    let cinq = { (pct: Double, remise: Double) in
      CinqHeures(depart: Depart(niveau: pct, mesure: PointJauge(t: self.maintenant - 60, pct: pct, remise: remise), estime: false, note: nil),
                 projection: nil, conseils: [])
    }
    let n = seuils(etat([], cinq: cinq(91, maintenant + 5400)))
    #expect(n.map(\.titre) == ["Limite de 5 h à 91 %"])
    #expect(n.first?.corps == "Seuil de 90 % atteint ; remise à 13 h 30.")
    #expect(seuils(etat([], cinq: cinq(89, maintenant + 5400))).isEmpty)
    #expect(seuils(etat([], cinq: cinq(95, maintenant - 1))).isEmpty)
  }

  func prevue(_ p: Double) -> ResultatPrevision {
    .prevue(Prevision(bas: 70, median: 104, haut: 130, probabilite100: p, franchissement: nil, semaines: 4,
                      semainesFinEstimee: 0, peuDHistorique: false))
  }

  @Test("NT5 — dépassement prévu au-delà de 50 % de risque, une fois par semaine et par jauge")
  func nt5() {
    let n = notifs(etat([hebdo([(120, 60)], prevision: prevue(0.62))])).filter { $0.type == .depassement }
    #expect(n.map(\.titre) == ["Semaine : dépassement prévu"])
    #expect(n.first?.corps == "62 % de risque d'atteindre 100 % avant le reset mer. 1 h ; fin prévue vers 104 %.")
    #expect(n.first?.cle == "depassement-semaine-\(Int(remise))")
    #expect(notifs(etat([hebdo([(120, 60)], prevision: prevue(0.5))])).allSatisfy { $0.type != .depassement })
    #expect(notifs(etat([hebdo([(120, 60)])])).allSatisfy { $0.type != .depassement })
  }

  func quinzeMinutes(_ libelle: String?) -> [ConsommationFenetre] {
    let parts = libelle.map {
      [PartEstimee(part: Part(cle: "/Users/essai/\($0)", libelle: $0, cout: 8, part: 0.8, couts: [:]), points: [])]
    } ?? []
    return [ConsommationFenetre(fenetre: Fenetre(nom: "15 min", debut: maintenant - 900, fin: maintenant), coutLocal: 10, points: [],
                                axes: [PartsAxe(axe: .projet, parts: parts)], horsDeCeMac: [])]
  }

  @Test("NT6 — emballement : 5 points mesurés en 10 min, le projet qui consomme le plus, au plus une fois par heure")
  func nt6() {
    let e = notifs(etat([hebdo([(480, 41), (240, 44), (60, 47)])], quiConsomme: quinzeMinutes("projet-a")))
      .filter { $0.type == .emballement }
    #expect(e.map(\.titre) == ["Emballement : +6 points en 7 min"])
    #expect(e.first?.corps == "Semaine à 47 %, surtout dans le projet projet-a.")
    #expect(e.first?.onglet == .quiConsomme && e.first?.renouvelableApres == 3600)
    let sansProjet = notifs(etat([hebdo([(480, 41), (60, 47)])], quiConsomme: quinzeMinutes(nil))).filter { $0.type == .emballement }
    #expect(sansProjet.first?.corps == "Semaine à 47 %.")
    #expect(notifs(etat([hebdo([(480, 43), (60, 47)])])).allSatisfy { $0.type != .emballement }, "+4 seulement")
    #expect(notifs(etat([hebdo([(1200, 40), (700, 47)])])).allSatisfy { $0.type != .emballement }, "dernière mesure vieille de 11 min")
    #expect(notifs(etat([hebdo([(900, 40), (300, 44), (60, 46)])])).allSatisfy { $0.type != .emballement }, "la hausse est plus lente")
  }

  @Test("NT7 — resets : le moment conseillé atteint, l'expiration dans moins de 24 h, un reset utilisé")
  func nt7() {
    let complet = ResetDeclare(sorte: .complet, expiration: maintenant + 3 * 86_400)
    let fable = ResetDeclare(sorte: .fable, expiration: maintenant + 5 * 86_400)
    let utiliser = { (dans: Double) in ConseilReset(reset: complet, conseil: .utiliser(vers: self.maintenant + dans, gainJusqua: 20, avantExpiration: false)) }
    let moment = notifs(etat([hebdo([(120, 60)], conseils: [utiliser(-60)])])).filter { $0.type == .reset }
    #expect(moment.map(\.titre) == ["Reset complet : c'est le moment"])
    #expect(moment.first?.corps.hasPrefix("À utiliser maintenant, jusqu'à +20 points ; il expire ") == true)
    #expect(notifs(etat([hebdo([(120, 60)], conseils: [utiliser(60)])])).allSatisfy { $0.type != .reset })
    let recharger = ConseilReset(reset: fable, conseil: .recharger(vers: maintenant - 30, remise: maintenant + 3600))
    let r = notifs(etat([], cinq: CinqHeures(depart: nil, projection: nil, conseils: [recharger])))
    #expect(r.map(\.cle) == ["reset-moment-fable-\(Int(fable.expiration))-\(Int(maintenant + 3600))"])
    #expect(r.first?.corps == "La limite de 5 h est atteinte : un reset Fable la recharge, sans attendre 13 h.")

    let proches = [ResetDeclare(sorte: .complet, expiration: maintenant + 23 * 3600), ResetDeclare(sorte: .complet, expiration: maintenant + 23 * 3600),
                   ResetDeclare(sorte: .fable, expiration: maintenant + 25 * 3600)]
    let x = notifs(etat([]), reserve: proches)
    #expect(x.map(\.titre) == ["Reset complet : expire bientôt"])
    #expect(x.first?.corps == "2 resets expirent mer. 11 h.")

    let indetermine = Retrait(reset: ResetUtilise(debut: maintenant - 1800, fin: maintenant - 1500, baisses: [],
                                                  attribution: .indeterminee(raison: "essai")), retire: nil)
    let retire = Retrait(reset: ResetUtilise(debut: maintenant - 900, fin: maintenant - 600, baisses: [], attribution: .sorte(.fable)),
                         retire: fable)
    let u = notifs(etat([]), retraits: [indetermine, retire])
    #expect(u.map(\.titre) == ["Reset utilisé : réserve à vérifier", "Reset Fable utilisé"])
    #expect(u.allSatisfy { $0.onglet == .resets })
  }

  @Test("NT8 — mesure perdue : 3 h sans mesure du module alors que Claude a répondu depuis ; rien sinon")
  func nt8() {
    let m = maintenant - (3 * 3600 + 600)
    let n = notifs(etat([], derniereReponse: maintenant - 1200), derniereMesure: m)
    #expect(n.map(\.titre) == ["Mesure perdue"])
    #expect(n.first?.corps == "Dernière mesure du module il y a 3 h 10 min, alors que Claude a répondu il y a 20 min : vérifie que le module tourne.")
    #expect(n.first?.onglet == .reglages && n.first?.cle == "mesure-perdue-\(Int(m))")
    #expect(notifs(etat([], derniereReponse: maintenant - 60), derniereMesure: maintenant - 2 * 3600 - 3000).isEmpty, "2 h 50")
    #expect(notifs(etat([], derniereReponse: maintenant - 4 * 3600), derniereMesure: maintenant - 5 * 3600).isEmpty, "Claude silencieux depuis 4 h")
    #expect(notifs(etat([], derniereReponse: maintenant - 60), derniereMesure: nil).isEmpty, "le module n'a jamais mesuré")
  }

  // MARK: la mémoire

  func notification(_ cle: String, couvre: [String] = [], renouvelable: Double? = nil) -> NotificationJauge {
    NotificationJauge(cle: cle, couvre: couvre, type: .seuil, titre: cle, corps: "", onglet: .semaine, renouvelableApres: renouvelable)
  }

  @Test("NT9 — la mémoire : une fois par clé, renouvelable après son délai, ce qu'elle couvre noté avec elle, oubli après 35 jours")
  func nt9() throws {
    var m = MemoireNotifications()
    m.noter(notification("a", couvre: ["b"]), a: maintenant)
    #expect(m.aEnvoyer([notification("a"), notification("b"), notification("c")], maintenant: maintenant + 10).map(\.cle) == ["c"])
    m.noter(notification("e", renouvelable: 3600), a: maintenant)
    #expect(m.aEnvoyer([notification("e", renouvelable: 3600)], maintenant: maintenant + 3599).isEmpty)
    #expect(m.aEnvoyer([notification("e", renouvelable: 3600)], maintenant: maintenant + 3600).count == 1)
    #expect(try lireMemoire(try ecrireMemoire(m)) == m)
    m.noter(notification("z"), a: maintenant + 36 * 86_400)
    #expect(m.envoyees.keys.sorted() == ["z"])
  }

  @Test("NT10 — notifications.json absent : mémoire vide sans rien dire ; illisible : vide, et la raison est dite")
  func nt10() throws {
    let d = try dossierTemporaire()
    let absent = chargerMemoire(dossier: d)
    #expect(absent.memoire == MemoireNotifications() && absent.alerte == nil)
    try ecrire("{pas du json", dans: d.appending(path: "notifications.json"))
    let illisible = chargerMemoire(dossier: d)
    #expect(illisible.memoire == MemoireNotifications())
    #expect(illisible.alerte == "notifications.json : pas un objet JSON : mémoire des notifications recréée, certaines ont pu partir deux fois")
    try ecrire(#"{"version":2,"envoyees":{}}"#, dans: d.appending(path: "notifications.json"))
    #expect(chargerMemoire(dossier: d).alerte?.hasPrefix("notifications.json : version absente ou autre que 1") == true)
  }
}

/// Le modèle passe les notifications du cycle à macOS, puis ce qu'il en a fait au moteur.
@MainActor @Suite("Notifications, modèle") struct NotificationsModeleTests {
  func menu(_ n: [NotificationJauge]) -> Menu {
    var m = Menu(barre: "82 %", teinteBarre: .orange, source: "mesuré à l'instant", estime: false, jauges: [], aujourdhui: "",
                 resets: [], forfait: "", enCeMoment: [])
    m.notifications = n
    return m
  }

  let n = NotificationJauge(cle: "seuil", couvre: [], type: .seuil, titre: "Semaine à 82 %", corps: "Seuil de 80 % atteint.",
                            onglet: .semaine, renouvelableApres: nil)

  @Test("NT11 — envoyées puis notées ; un refus devient une alerte du panneau ; sans notification, rien n'est envoyé")
  func nt11() async {
    let envoyees = OSAllocatedUnfairLock(initialState: [[NotificationJauge]]())
    let notees = OSAllocatedUnfairLock(initialState: [[EnvoiNotification]]())
    let refus = "notifications refusées par macOS"
    let resultats = OSAllocatedUnfairLock(initialState: [ResultatCycle.menu(menu([n]), alertes: [], evenements: []),
                                                          .menu(menu([]), alertes: [], evenements: [])])
    let m = Modele(executer: { resultats.withLock { $0.removeFirst() } },
                   envoyer: { x in
                     envoyees.withLock { $0.append(x) }
                     return x.map { EnvoiNotification($0, refus: refus) }
                   },
                   noter: { e in
                     notees.withLock { $0.append(e) }
                     return nil
                   })
    await m.rafraichir()
    #expect(envoyees.withLock { $0 } == [[n]])
    #expect(notees.withLock { $0 } == [[EnvoiNotification(n, refus: refus)]])
    #expect(m.alertes == ["1 notification(s) non envoyée(s) : \(refus)"])
    await m.rafraichir()
    #expect(envoyees.withLock { $0.count } == 1, "le second cycle n'a rien à envoyer")
    #expect(m.alertes.isEmpty)
  }
}
