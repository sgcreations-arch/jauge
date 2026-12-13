import Foundation
import JaugeMoteur
import JaugeSources

/// L'onglet que le clic sur une notification ouvre (maquette 6) : son nom tel que la barre de la
/// fenêtre l'écrit.
public enum OngletNotifie: String, CaseIterable, Equatable, Sendable {
  case semaine = "Semaine", quiConsomme = "Qui consomme", resets = "Resets", reglages = "Réglages"
}

/// Les cinq types de la conception 3.3 ; l'étape 6b les rendra désactivables un à un.
public enum TypeNotification: String, CaseIterable, Equatable, Sendable {
  case depassement, seuil, emballement, reset, mesurePerdue = "mesure_perdue"
}

/// Une notification à envoyer : un titre court, une phrase qui dit le fait et son chiffre.
public struct NotificationJauge: Equatable, Sendable {
  /// L'événement qu'elle signale : une notification n'est envoyée qu'une fois par clé.
  public let cle: String
  /// Les événements qu'elle signale en même temps (un seuil plus bas franchi dans le même cycle) :
  /// notés comme envoyés avec elle.
  public let couvre: [String]
  public let type: TypeNotification
  public let titre: String
  public let corps: String
  public let onglet: OngletNotifie
  /// nil : jamais renvoyée ; sinon, elle peut repartir ce délai après son dernier envoi.
  public let renouvelableApres: Double?
}

/// Les déclencheurs de la conception 3.3. Les seuils viennent des réglages.
public struct ParametresNotifications: Sendable {
  public let seuilsSemaine: [Double]
  public let seuilCinqHeures: Double
  /// Dépassement prévu : probabilité d'atteindre 100 % avant la remise au-delà de 50 %.
  public let risqueDepassement: Double = 0.5
  /// Emballement : au moins 5 points mesurés en 10 min, au plus une notification par heure.
  public let emballementPoints: Double = 5
  public let emballementFenetre: Double = 600
  public let emballementSilence: Double = 3600
  /// Reset : expiration dans moins de 24 h.
  public let expirationProche: Double = 86_400
  /// Mesure perdue : aucune mesure du module depuis 3 h, alors que Claude a répondu depuis.
  public let mesurePerdueApres: Double = 3 * 3600

  /// Les types activés dans les réglages (6b) : un type désactivé n'est ni envoyé, ni noté.
  public let actives: Set<TypeNotification>

  public init(seuilsSemaine: [Double], seuilCinqHeures: Double, actives: Set<TypeNotification>) {
    self.seuilsSemaine = seuilsSemaine
    self.seuilCinqHeures = seuilCinqHeures
    self.actives = actives
  }
}

/// « Semaine », « Semaine Fable ».
func nomJaugeHebdo(_ cle: String) -> String { cle == "semaine_fable" ? "Semaine Fable" : "Semaine" }

/// Les notifications que l'état justifie maintenant, avant toute mémoire de ce qui est déjà parti.
/// `retraits` : ceux du premier calcul du cycle, avant qu'ils soient appliqués à la réserve ;
/// `derniereMesure` : l'instant de la dernière mesure du module, nil s'il n'en a jamais écrit.
public func notifications(de etat: Etat, reserve: [ResetDeclare], retraits: [Retrait], derniereMesure: Double?,
                          parametres p: ParametresNotifications, fuseau: TimeZone) -> [NotificationJauge] {
  let f = Formats(maintenant: etat.maintenant, fuseau: fuseau)
  var n: [NotificationJauge] = []
  for h in etat.semaines where h.cle == "semaine" || h.cle == "semaine_fable" {
    n += depassement(h, p, f) + seuilsSemaine(h, p, f)
  }
  n += seuilCinqHeures(etat.cinqHeures, p, f)
  n += emballement(etat, p, f)
  n += momentsDeReset(etat, f) + expirations(reserve, p, f)
  n += retraits.map { r in
    let titre: String
    if case .sorte(let s) = r.reset.attribution, r.retire != nil {
      titre = "Reset \(nomSorte(s)) utilisé"
    } else {
      titre = "Reset utilisé : réserve à vérifier"
    }
    return NotificationJauge(cle: "retrait-\(Int(r.reset.debut))", couvre: [], type: .reset, titre: titre,
                             corps: texteRetrait(r, maintenant: etat.maintenant, fuseau: fuseau), onglet: .resets,
                             renouvelableApres: nil)
  }
  n += mesurePerdue(etat, derniereMesure: derniereMesure, p, f)
  var vues = Set<String>()
  return n.filter { p.actives.contains($0.type) && vues.insert($0.cle).inserted }
}

func depassement(_ h: JaugeHebdo, _ p: ParametresNotifications, _ f: Formats) -> [NotificationJauge] {
  guard let e = h.etat, let remise = e.remise, f.maintenant < remise, case .prevue(let pr) = e.prevision,
        pr.probabilite100 > p.risqueDepassement else { return [] }
  return [NotificationJauge(cle: "depassement-\(h.cle)-\(Int(remise))", couvre: [], type: .depassement,
                            titre: "\(nomJaugeHebdo(h.cle)) : dépassement prévu",
                            corps: "\(f.pct(pr.probabilite100 * 100)) de risque d'atteindre 100 % avant le reset \(f.quand(remise)) ; fin prévue vers \(f.pct(pr.median)).",
                            onglet: .semaine, renouvelableApres: nil)]
}

/// Sur la dernière mesure de la semaine en cours, jamais sur une estimation. Plusieurs seuils
/// franchis d'un coup : une seule notification, le plus haut, qui couvre les autres.
func seuilsSemaine(_ h: JaugeHebdo, _ p: ParametresNotifications, _ f: Formats) -> [NotificationJauge] {
  guard let remise = h.etat?.remise, f.maintenant < remise, let m = h.pointsSemaine.last else { return [] }
  let franchis = p.seuilsSemaine.filter { m.pct >= $0 }.sorted()
  guard let haut = franchis.last else { return [] }
  let cle = { (s: Double) in "seuil-\(h.cle)-\(Int(remise))-\(Int(s))" }
  return [NotificationJauge(cle: cle(haut), couvre: franchis.dropLast().map(cle), type: .seuil,
                            titre: "\(nomJaugeHebdo(h.cle)) à \(f.pct(m.pct))",
                            corps: "Seuil de \(f.pct(haut)) atteint ; reset \(f.quand(remise)).",
                            onglet: .semaine, renouvelableApres: nil)]
}

func seuilCinqHeures(_ c: CinqHeures?, _ p: ParametresNotifications, _ f: Formats) -> [NotificationJauge] {
  guard let m = c?.depart?.mesure, let remise = m.remise, f.maintenant < remise, m.pct >= p.seuilCinqHeures else { return [] }
  return [NotificationJauge(cle: "seuil-cinq_heures-\(Int(remise))-\(Int(p.seuilCinqHeures))", couvre: [], type: .seuil,
                            titre: "Limite de 5 h à \(f.pct(m.pct))",
                            corps: "Seuil de \(f.pct(p.seuilCinqHeures)) atteint ; remise \(f.aQuand(remise)).",
                            onglet: .semaine, renouvelableApres: nil)]
}

/// La hausse mesurée de la semaine (tous modèles) dans les 10 min qui précèdent sa dernière mesure,
/// depuis le plus bas de ces 10 min ; le projet nommé est celui qui consomme le plus ces 15 min.
func emballement(_ etat: Etat, _ p: ParametresNotifications, _ f: Formats) -> [NotificationJauge] {
  guard let pts = etat.semaine("semaine")?.pointsSemaine, let der = pts.last,
        f.maintenant - der.t <= p.emballementFenetre,
        let bas = pts.filter({ $0.t >= der.t - p.emballementFenetre && $0.t < der.t }).min(by: { $0.pct < $1.pct }),
        der.pct - bas.pct >= p.emballementPoints else { return [] }
  let minutes = max(1, Int(((der.t - bas.t) / 60).rounded()))
  let projet = etat.quiConsomme.first { $0.fenetre.nom == "15 min" }?.axes.first { $0.axe == .projet }?
    .parts.first { !$0.part.cle.isEmpty }?.part.libelle
  return [NotificationJauge(cle: "emballement-semaine", couvre: [], type: .emballement,
                            titre: "Emballement : +\(Int((der.pct - bas.pct).rounded())) points en \(minutes) min",
                            corps: "Semaine à \(f.pct(der.pct))" + (projet.map { ", surtout dans le projet \($0)" } ?? "") + ".",
                            onglet: .quiConsomme, renouvelableApres: p.emballementSilence)]
}

/// L'heure conseillée d'un reset est arrivée : une fois par reset, et pour un reset Fable qui
/// recharge la limite de 5 h, une fois par fenêtre de 5 h.
func momentsDeReset(_ etat: Etat, _ f: Formats) -> [NotificationJauge] {
  let conseils = etat.semaines.flatMap(\.conseils) + (etat.cinqHeures?.conseils ?? [])
  return conseils.compactMap { c in
    let r = c.reset
    let base = "reset-moment-\(r.sorte.rawValue)-\(Int(r.expiration))"
    switch c.conseil {
    case .utiliser(let vers, let gain, _) where vers <= f.maintenant:
      return NotificationJauge(cle: base, couvre: [], type: .reset, titre: "Reset \(nomSorte(r.sorte)) : c'est le moment",
                               corps: "À utiliser maintenant, jusqu'à +\(f.enPoints(gain)) ; il expire \(f.quand(r.expiration)).",
                               onglet: .resets, renouvelableApres: nil)
    case .recharger(let vers, let remise) where vers <= f.maintenant:
      return NotificationJauge(cle: "\(base)-\(Int(remise))", couvre: [], type: .reset,
                               titre: "Reset \(nomSorte(r.sorte)) : c'est le moment",
                               corps: "La limite de 5 h est atteinte : un reset Fable la recharge, sans attendre \(f.quand(remise)).",
                               onglet: .resets, renouvelableApres: nil)
    default:
      return nil
    }
  }
}

/// Les resets déclarés qui expirent dans moins de 24 h : une notification par sorte et expiration.
func expirations(_ reserve: [ResetDeclare], _ p: ParametresNotifications, _ f: Formats) -> [NotificationJauge] {
  let proches = reserve.filter { $0.expiration > f.maintenant && $0.expiration - f.maintenant <= p.expirationProche }
  let groupes = Dictionary(grouping: proches) { "\($0.sorte.rawValue)-\(Int($0.expiration))" }
  return groupes.keys.sorted().compactMap { k in
    guard let g = groupes[k], let r = g.first else { return nil }
    let corps = g.count == 1 ? "Il expire \(f.quand(r.expiration))." : "\(g.count) resets expirent \(f.quand(r.expiration))."
    return NotificationJauge(cle: "reset-expire-\(k)", couvre: [], type: .reset, titre: "Reset \(nomSorte(r.sorte)) : expire bientôt",
                             corps: corps, onglet: .resets, renouvelableApres: nil)
  }
}

func mesurePerdue(_ etat: Etat, derniereMesure: Double?, _ p: ParametresNotifications, _ f: Formats) -> [NotificationJauge] {
  // La réponse est de moins de 3 h, la mesure de plus de 3 h : la réponse est donc venue après elle.
  guard let dm = derniereMesure, let dr = etat.derniereReponse, f.maintenant - dm >= p.mesurePerdueApres,
        f.maintenant - dr <= p.mesurePerdueApres else { return [] }
  return [NotificationJauge(cle: "mesure-perdue-\(Int(dm))", couvre: [], type: .mesurePerdue, titre: "Mesure perdue",
                            corps: "Dernière mesure du module \(f.age(dm)), alors que Claude a répondu \(f.age(dr)) : vérifie que le module tourne.",
                            onglet: .reglages, renouvelableApres: nil)]
}

/// Ce qui est déjà parti (maquette 6) : clé de l'événement → instant où macOS a accepté la
/// notification. Tenu dans `notifications.json`, écrit par l'appli.
public struct MemoireNotifications: Equatable, Sendable {
  public private(set) var envoyees: [String: Double]

  public init(envoyees: [String: Double] = [:]) {
    self.envoyees = envoyees
  }

  /// Ce qui reste à envoyer : jamais parti, ou renouvelable et son délai écoulé.
  public func aEnvoyer(_ n: [NotificationJauge], maintenant: Double) -> [NotificationJauge] {
    n.filter { x in
      guard let t = envoyees[x.cle] else { return true }
      guard let d = x.renouvelableApres else { return false }
      return maintenant - t >= d
    }
  }

  /// Note une notification acceptée par macOS, et ce qu'elle couvre ; oublie ce qui a plus de
  /// 35 jours : aucun événement ne dure si longtemps.
  public mutating func noter(_ n: NotificationJauge, a t: Double) {
    for c in [n.cle] + n.couvre { envoyees[c] = t }
    envoyees = envoyees.filter { t - $0.value < 35 * 86_400 }
  }
}

/// `notifications.json` : `{"version":1,"envoyees":{"<clé>":"<instant ISO>"}}`.
public func ecrireMemoire(_ m: MemoireNotifications) throws -> Data {
  let format = ISO8601DateFormatter()
  let o: ValeurJSON = .objet([
    "version": .nombre(1),
    "envoyees": .objet(m.envoyees.mapValues { .texte(format.string(from: Date(timeIntervalSince1970: $0))) }),
  ])
  let e = JSONEncoder()
  e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
  return try e.encode(o)
}

public func lireMemoire(_ d: Data) throws -> MemoireNotifications {
  let refus = { (r: String) in ErreurReglages(description: "notifications.json : \(r)") }
  guard let v = try? JSONDecoder().decode(ValeurJSON.self, from: d), case .objet(let o) = v else { throw refus("pas un objet JSON") }
  guard case .nombre(1)? = o["version"] else { throw refus("version absente ou autre que 1") }
  guard case .objet(let e)? = o["envoyees"] else { throw refus("« envoyees » absent") }
  var envoyees: [String: Double] = [:]
  for (cle, valeur) in e {
    guard case .texte(let s) = valeur, let t = dateISO(s) else { throw refus("instant illisible pour « \(cle) »") }
    envoyees[cle] = t.timeIntervalSince1970
  }
  return MemoireNotifications(envoyees: envoyees)
}

/// La mémoire du dossier. Absente : vide, sans rien dire (premier lancement). Illisible : vide, et
/// la raison, puisque des notifications déjà parties pourront repartir.
public func chargerMemoire(dossier: URL) -> (memoire: MemoireNotifications, alerte: String?) {
  let fichier = dossier.appending(path: "notifications.json")
  guard FileManager.default.fileExists(atPath: fichier.path) else { return (MemoireNotifications(), nil) }
  do {
    return (try lireMemoire(try Data(contentsOf: fichier)), nil)
  } catch {
    return (MemoireNotifications(), "\(error) : mémoire des notifications recréée, certaines ont pu partir deux fois")
  }
}

public func enregistrerMemoire(_ m: MemoireNotifications, dossier: URL) throws {
  try ecrireMemoire(m).write(to: dossier.appending(path: "notifications.json"), options: .atomic)
}
