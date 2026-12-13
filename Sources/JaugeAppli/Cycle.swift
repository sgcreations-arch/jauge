import Foundation
import JaugeEtat
import JaugeMoteur
import JaugeSources

/// Où l'appli lit et où elle écrit (conception 1.4). En vrai, un seul dossier de Jauge : le module
/// y écrit ses mesures ; l'appli, ses réglages, son cache, son résumé et son journal.
public struct Emplacements: Sendable {
  /// Ce qui est lu : mesures du module, transcriptions, données de l'app Claude.
  public let sources: Chemins
  /// Ce qui est écrit : `reglages.json`, `jauge.sqlite`, `resume.json`, `jauge.log`.
  public let dossier: URL
  /// Le catalogue validé, copié dans `reglages.json` au premier lancement ; nil : aucun à copier.
  public let catalogue: Data?

  public init(sources: Chemins, dossier: URL, catalogue: Data?) {
    self.sources = sources
    self.dossier = dossier
    self.catalogue = catalogue
  }

  /// Le vrai Mac : tout dans `~/Library/Application Support/Jauge/`.
  public static func reels(catalogue: Data?) -> Emplacements {
    let c = Chemins.reels()
    return Emplacements(sources: c, dossier: c.donnees, catalogue: catalogue)
  }

  /// Les emplacements d'après les options de lancement : aucune, le vrai Mac ; `--dossier <d>`,
  /// les vraies sources et l'écriture dans `d` (pour éprouver l'appli sans toucher au vrai
  /// dossier) ; `--racine <r>`, un Mac inventé (`r/Jauge`, `r/projects`, `r/Claude`), comme
  /// `jauge-releve`.
  public static func duLancement(_ arguments: [String], catalogue: Data?) -> Emplacements {
    func argument(_ nom: String) -> String? {
      guard let i = arguments.firstIndex(of: nom), arguments.indices.contains(i + 1) else { return nil }
      return arguments[i + 1]
    }
    var sources = Chemins.reels()
    if let racine = argument("--racine") {
      let r = URL(filePath: racine)
      sources = Chemins(donnees: r.appending(path: "Jauge"), transcriptions: r.appending(path: "projects"),
                        appClaude: r.appending(path: "Claude"))
    }
    return Emplacements(sources: sources, dossier: argument("--dossier").map { URL(filePath: $0) } ?? sources.donnees,
                        catalogue: catalogue)
  }
}

/// Ce qu'un cycle donne au menu.
public enum ResultatCycle: Sendable {
  /// Le menu ; `alertes` : ce qui ne va pas sans empêcher le calcul ; `evenements` : ce que le
  /// cycle a fait aux réglages (un reset utilisé appliqué à la réserve).
  case menu(Menu, alertes: [String], evenements: [String])
  /// Rien n'a pu être calculé ; la raison est dite, et rien n'est écrit à la place.
  case refus(String)
}

/// Ce que macOS a fait d'une notification du cycle (6a).
public struct EnvoiNotification: Equatable, Sendable {
  public let notification: NotificationJauge
  /// nil : macOS l'a acceptée ; sinon, la raison de son refus.
  public let refus: String?

  public init(_ notification: NotificationJauge, refus: String?) {
    self.notification = notification
    self.refus = refus
  }
}

/// Ce que les onglets Resets, Forfait et Réglages changent dans les réglages.
public enum Modification: Equatable, Sendable {
  case declarer(SorteReset, expiration: Double, nombre: Int)
  case retirer(ResetDeclare)
  case catalogue([Forfait])
  case catalogueReleve
  case reglages(marge: Double, heureDebutJour: Int, moisForfait: Int)
  case notifications(seuilsSemaine: [Double], seuilCinqHeures: Double, actives: Set<TypeNotification>)
}

/// Le cycle de l'appli (conception 1.2) : relire les sources, charger les réglages, calculer,
/// appliquer les resets utilisés, écrire le résumé, tenir le journal. Le cache reste ouvert d'un
/// cycle à l'autre : seul le premier relit tout.
public final class Cycle {
  public let emplacements: Emplacements
  let journal: Journal
  var cache: Cache?
  /// Ce que les cycles ont lu depuis le lancement de l'appli, pour le diagnostic (5e).
  var cumul: CumulLecture?
  /// Ce qui est déjà parti, lu de `notifications.json` au premier cycle, puis tenu ici.
  var memoire: MemoireNotifications?
  /// Les notifications refusées par macOS déjà écrites au journal depuis le lancement : une fois chacune.
  var refusSignales = Set<String>()
  /// Pourquoi la mémoire a été refaite au lancement ; l'onglet Réglages le dit tant que l'appli tourne.
  var memoireRefaite: String?

  public init(_ emplacements: Emplacements) {
    self.emplacements = emplacements
    journal = Journal(fichier: emplacements.dossier.appending(path: "jauge.log"))
  }

  public func executer(maintenant: Date, calendrier: Calendar, fuseau: TimeZone) -> ResultatCycle {
    let debut = Date()
    var (resultat, bilan) = calculer(maintenant: maintenant, calendrier: calendrier, fuseau: fuseau)
    let secondes = Date().timeIntervalSince(debut)
    let duree = String(format: "%.1f", secondes)
    if case .menu(var m, let alertes, let evenements) = resultat {
      m.fenetre?.reglages?.cycle = texteCycle(maintenant.timeIntervalSince1970, duree: secondes, fuseau: fuseau)
      resultat = .menu(m, alertes: alertes, evenements: evenements)
    }
    let lignes: [String]
    switch resultat {
    case .refus(let raison): lignes = ["cycle refusé en \(duree) s : \(raison)"]
    case .menu(let m, let alertes, let evenements):
      lignes = evenements + alertes.map { "alerte : \($0)" } + ["cycle en \(duree) s : \(m.barre) ; \(bilan)"]
    }
    do {
      for l in lignes { try journal.ecrire(l, a: maintenant) }
    } catch {
      if case .menu(let m, let alertes, let evenements) = resultat {
        resultat = .menu(m, alertes: alertes + ["journal non écrit : \(error.localizedDescription)"], evenements: evenements)
      }
    }
    return resultat
  }

  /// Déclare ou retire un reset (onglet Resets), modifie ou remet le catalogue (onglet Forfait),
  /// modifie la marge, le début de la journée ou la période du forfait (onglet Réglages, 3.2) :
  /// relit les réglages, les change, les enregistre (copie `.bak`) et l'écrit au journal. nil quand
  /// c'est fait ; sinon la raison, et rien n'a été écrit. Le cycle suivant relit les réglages : ce
  /// que les onglets affichent vient d'eux.
  public func modifier(_ m: Modification, maintenant: Date, fuseau: TimeZone) -> String? {
    let t = maintenant.timeIntervalSince1970
    do {
      let r = try chargerReglages(dossier: emplacements.dossier, catalogueInitial: emplacements.catalogue, maintenant: t).reglages
      let apres: Reglages, ligne: String
      switch m {
      case .declarer(let sorte, let expiration, let nombre):
        apres = try declarerResets(r, sorte: sorte, expiration: expiration, nombre: nombre, maintenant: t)
        ligne = texteDeclaration(sorte: sorte, expiration: expiration, nombre: nombre, maintenant: t, fuseau: fuseau)
      case .retirer(let reset):
        apres = try retirerReset(r, reset)
        ligne = texteRetraitManuel(reset, maintenant: t, fuseau: fuseau)
      case .catalogue(let forfaits):
        apres = try modifierCatalogue(r, forfaits: forfaits)
        ligne = texteCatalogueModifie(avant: r.catalogue, apres: apres.catalogue)
      case .catalogueReleve:
        apres = try remettreCatalogue(r, releve: emplacements.catalogue)
        ligne = texteCatalogueRemis(apres.catalogue)
      case .reglages(let marge, let heure, let mois):
        apres = try modifierReglages(r, marge: marge, heureDebutJour: heure, moisForfait: mois)
        ligne = texteReglagesModifies(avant: r, apres: apres)
      case .notifications(let seuils, let cinq, let actives):
        apres = try modifierNotifications(r, seuilsSemaine: seuils, seuilCinqHeures: cinq, actives: actives)
        ligne = texteNotificationsModifiees(avant: r, apres: apres)
      }
      try enregistrerReglages(apres, dossier: emplacements.dossier)
      try? journal.ecrire(ligne, a: maintenant)
      return nil
    } catch {
      return "\(error)"
    }
  }

  /// Une ligne au journal, venue de l'appli (6c) : nil quand elle est écrite, sinon la raison.
  public func journaliser(_ ligne: String, maintenant: Date) -> String? {
    do {
      try journal.ecrire(ligne, a: maintenant)
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  /// Ce que macOS a fait des notifications d'un cycle : une notification acceptée est notée dans
  /// `notifications.json` et au journal, et ne repartira plus ; une notification refusée n'est pas
  /// notée, elle sera reproposée, et son refus n'est écrit au journal qu'une fois depuis le
  /// lancement. nil quand c'est fait ; sinon, ce qui n'a pas pu être écrit.
  public func noter(_ envois: [EnvoiNotification], maintenant: Date) -> String? {
    let t = maintenant.timeIntervalSince1970
    var m = memoire ?? chargerMemoire(dossier: emplacements.dossier).memoire
    var lignes: [String] = []
    for e in envois {
      let n = e.notification
      if let refus = e.refus {
        if refusSignales.insert(n.cle).inserted { lignes.append("notification non envoyée : \(n.titre) — \(refus)") }
      } else {
        m.noter(n, a: t)
        lignes.append("notification envoyée : \(n.titre) — \(n.corps)")
      }
    }
    memoire = m
    for l in lignes { try? journal.ecrire(l, a: maintenant) }
    guard envois.contains(where: { $0.refus == nil }) else { return nil }
    do {
      try enregistrerMemoire(m, dossier: emplacements.dossier)
      return nil
    } catch {
      return "notifications.json non écrit — \(error)"
    }
  }

  /// Le cycle lui-même, et ce qu'il a fait du résumé.
  func calculer(maintenant: Date, calendrier: Calendar, fuseau: TimeZone) -> (ResultatCycle, String) {
    let dossier = emplacements.dossier
    do {
      try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
    } catch {
      return (.refus("dossier de Jauge impossible à créer : \(dossier.path)"), "")
    }
    var alertes: [String] = []
    let cache: Cache
    if let c = self.cache {
      cache = c
    } else {
      do {
        cache = try Cache.ouvrir(dossier.appending(path: "jauge.sqlite").path)
      } catch {
        return (.refus("cache impossible à ouvrir — \(error)"), "")
      }
      if let r = cache.reconstruction { alertes.append("cache refait depuis les sources : \(r)") }
      self.cache = cache
    }
    let b = releverTout(emplacements.sources, cache: cache)
    var cumul = self.cumul ?? CumulLecture(depuis: maintenant.timeIntervalSince1970)
    cumul.ajouter(b)
    self.cumul = cumul
    let erreurs = [b.mesures, b.transcriptions, b.releves, b.titres].flatMap(\.erreurs)
    if let e = erreurs.first { alertes.append("relevé incomplet, \(erreurs.count) erreur(s), dont : \(e)") }
    let t = maintenant.timeIntervalSince1970
    var conversion: String?
    do {
      conversion = try convertirReglages(dossier: dossier)
    } catch {
      return (.refus("réglages non convertis en version 3 — \(error)"), "")
    }
    var reglages: Reglages
    do {
      reglages = try chargerReglages(dossier: dossier, catalogueInitial: emplacements.catalogue, maintenant: t).reglages
    } catch {
      return (.refus("réglages refusés — \(error)"), "")
    }
    var etat: Etat
    var evenements = conversion.map { [$0] } ?? []
    var retraits: [Retrait] = []
    do {
      etat = try calculerEtat(cache, entrees: reglages.entrees(), maintenant: t, calendrier: calendrier)
      retraits = etat.retraits
      var apres = reglages
      if let r = appliquerRetraits(apres, etat: etat) {
        apres = r
        evenements += etat.retraits.map { texteRetrait($0, maintenant: t, fuseau: fuseau) }
      }
      if let (r, expires) = retirerExpires(apres, etat: etat) {
        apres = r
        evenements += expires.map { texteExpire($0, maintenant: t, fuseau: fuseau) }
      }
      if apres != reglages {
        do {
          try enregistrerReglages(apres, dossier: dossier)
        } catch {
          return (.refus("réglages non enregistrés après un retrait de la réserve — \(error)"), "")
        }
        reglages = apres
        etat = try calculerEtat(cache, entrees: reglages.entrees(), maintenant: t, calendrier: calendrier)
      }
    } catch {
      return (.refus("calcul impossible — \(error)"), "")
    }
    var bilan = "résumé non écrit, la semaine n'a jamais été mesurée"
    if let r = resume(de: etat) {
      do {
        try enregistrerResume(r, dossier: dossier)
        bilan = "résumé écrit"
      } catch {
        alertes.append("résumé non écrit — \(error)")
        bilan = "résumé non écrit"
      }
    }
    var m = JaugeEtat.menu(de: etat, fuseau: fuseau)
    m.fenetre = vueFenetre(de: etat, fuseau: fuseau)
    m.fenetre?.resets = vueResets(de: etat, reserve: reglages.resets, fuseau: fuseau)
    m.fenetre?.quiConsomme = vueQuiConsomme(de: etat, fuseau: fuseau)
    m.fenetre?.forfait = vueForfait(de: etat, releve: emplacements.catalogue.flatMap { try? lireCatalogue($0) },
                                    mois: reglages.moisForfait, fuseau: fuseau)
    let etatCache: Result<EtatCache, any Error> = Result { try etatDuCache(cache, transcriptions: emplacements.sources.transcriptions) }
    m.fenetre?.reglages = vueReglages(reglages, bilan: b, cache: etatCache, cumul: cumul, reconstruction: cache.reconstruction,
                                      dossier: dossier, maintenant: t, fuseau: fuseau)
    if memoire == nil {
      let (lue, alerte) = chargerMemoire(dossier: dossier)
      memoire = lue
      memoireRefaite = alerte
      if let alerte { alertes.append(alerte) }
    }
    let candidates = notifications(de: etat, reserve: reglages.resets, retraits: retraits,
                                   derniereMesure: (try? etatCache.get())?.derniereMesure?.t,
                                   parametres: ParametresNotifications(seuilsSemaine: reglages.seuilsSemaine,
                                                                       seuilCinqHeures: reglages.seuilCinqHeures,
                                                                       actives: reglages.notificationsActives),
                                   fuseau: fuseau)
    m.fenetre?.reglages?.notifications = vueNotifications(reglages, memoire: memoireRefaite)
    m.notifications = memoire?.aEnvoyer(candidates, maintenant: t) ?? candidates
    return (.menu(m, alertes: alertes, evenements: evenements), bilan)
  }
}
