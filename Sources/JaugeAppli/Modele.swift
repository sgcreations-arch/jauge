import Foundation
import JaugeEtat
import Observation

/// Ce que montrent la barre et le panneau, d'un cycle à l'autre (conception 1.2, 3.1).
@MainActor @Observable public final class Modele {
  /// Le dernier menu calculé ; nil avant le premier cycle, et après un refus : aucun chiffre d'un
  /// cycle précédent n'est montré comme s'il valait encore.
  public private(set) var menu: Menu?
  /// La raison du dernier refus ; nil quand le dernier cycle a abouti.
  public private(set) var refus: String?
  /// Ce qui ne va pas sans empêcher le calcul, au dernier cycle.
  public private(set) var alertes: [String] = []
  /// Ce que les cycles ont fait aux réglages depuis le lancement, le plus récent d'abord, cinq au
  /// plus : le journal garde le reste.
  public private(set) var evenements: [String] = []
  /// Ce que macOS a répondu pour les notifications, relu à chaque cycle ; nil tant qu'il n'est pas lu.
  public private(set) var autorisation: EtatAutorisation?
  /// Ce que macOS dit du lancement à l'ouverture de session (6c), relu à chaque cycle ; nil tant
  /// qu'il n'est pas lu.
  public private(set) var lancement: EtatLancement?
  /// Le nombre de cycles exécutés depuis le lancement.
  public private(set) var cycles = 0
  private var enCours = false
  private var aRefaire = false
  private let executer: @Sendable () async -> ResultatCycle
  private let modificateur: (@Sendable (Modification) async -> String?)?
  private let envoyer: (@Sendable ([NotificationJauge]) async -> [EnvoiNotification])?
  private let noter: (@Sendable ([EnvoiNotification]) async -> String?)?
  private let lireAutorisation: (@Sendable () async -> EtatAutorisation)?
  private let lanceur: Lanceur?
  private let journaliser: (@Sendable (String) async -> String?)?

  /// `envoyer` passe les notifications du cycle à macOS ; `noter` écrit ce qu'il en a fait (6a) ;
  /// `autorisation` lit ce que macOS a répondu (6b) ; `lanceur` lit et change le lancement à
  /// l'ouverture de session, et `journaliser` en écrit l'effet au journal (6c).
  public init(executer: @escaping @Sendable () async -> ResultatCycle,
              modifier: (@Sendable (Modification) async -> String?)? = nil,
              envoyer: (@Sendable ([NotificationJauge]) async -> [EnvoiNotification])? = nil,
              noter: (@Sendable ([EnvoiNotification]) async -> String?)? = nil,
              autorisation: (@Sendable () async -> EtatAutorisation)? = nil,
              lanceur: Lanceur? = nil,
              journaliser: (@Sendable (String) async -> String?)? = nil) {
    self.executer = executer
    self.modificateur = modifier
    self.envoyer = envoyer
    self.noter = noter
    self.lireAutorisation = autorisation
    self.lanceur = lanceur
    self.journaliser = journaliser
  }

  /// Active ou retire le lancement à l'ouverture de session (6c), puis relit l'état : nil quand
  /// l'effet relu est celui demandé, sinon la raison. Refusé hors de `~/Applications`, sans rien
  /// demander à macOS. Le journal n'est écrit qu'une fois l'effet relu ; s'il ne s'écrit pas,
  /// l'effet reste, et une alerte le dit.
  public func changerLancement(_ actif: Bool, chemin: String, dossierPersonnel: String) async -> String? {
    guard let lanceur else { return "lancement impossible à régler : aucun lanceur" }
    guard estInstallee(chemin: chemin, dossierPersonnel: dossierPersonnel) else {
      return "Jauge ne tourne pas depuis ~/Applications : rien n'est demandé à macOS"
    }
    let refus = await lanceur.changer(actif)
    let relu = await lanceur.lire()
    lancement = relu
    if let refus { return refus }
    guard effetAtteint(demande: actif, relu: relu) else { return texteEffetManque(demande: actif, relu: relu) }
    if let journaliser, let e = await journaliser(texteLancementModifie(demande: actif, relu: relu)) {
      alertes.append("journal non écrit : \(e)")
    }
    return nil
  }

  /// Déclare ou retire un reset, puis relance un cycle : la réserve affichée est celle des réglages
  /// relus. nil quand c'est fait ; sinon la raison.
  public func modifier(_ m: Modification) async -> String? {
    guard let modificateur else { return "modification impossible : aucun moteur" }
    let refus = await modificateur(m)
    await rafraichir()
    return refus
  }

  /// Le texte et la teinte de la barre : « … » avant le premier cycle, « ! » en orange après un refus.
  public var barre: (texte: String, teinte: Teinte) {
    if refus != nil { return ("!", .orange) }
    guard let menu else { return ("…", .estimee) }
    return (menu.barre, menu.teinteBarre)
  }

  /// Lance un cycle. Demandé pendant un cycle — une mesure arrivée, le minuteur, le bouton —, il
  /// n'en lance pas un second en parallèle : un seul autre suit, à la fin de celui-ci.
  public func rafraichir() async {
    if enCours {
      aRefaire = true
      return
    }
    enCours = true
    repeat {
      aRefaire = false
      let r = await executer()
      appliquer(r)
      if let lireAutorisation { autorisation = await lireAutorisation() }
      if let lanceur { lancement = await lanceur.lire() }
      if case .menu(let m, _, _) = r, !m.notifications.isEmpty, let envoyer {
        let envois = await envoyer(m.notifications)
        if let noter, let a = await noter(envois) { alertes.append(a) }
        let refus = envois.compactMap(\.refus)
        if let premier = refus.first { alertes.append("\(refus.count) notification(s) non envoyée(s) : \(premier)") }
      }
      cycles += 1
    } while aRefaire
    enCours = false
  }

  func appliquer(_ r: ResultatCycle) {
    switch r {
    case .menu(let m, let a, let e):
      menu = m
      refus = nil
      alertes = a
      evenements = Array((e.reversed() + evenements).prefix(5))
    case .refus(let raison):
      menu = nil
      refus = raison
      alertes = []
    }
  }
}

/// Ce que l'appli sait faire du lancement à l'ouverture de session (6c) : lire l'état que macOS
/// en donne, et le changer — nil quand macOS accepte la demande, sinon la raison.
public struct Lanceur: Sendable {
  public let lire: @Sendable () async -> EtatLancement
  public let changer: @Sendable (Bool) async -> String?

  public init(lire: @escaping @Sendable () async -> EtatLancement, changer: @escaping @Sendable (Bool) async -> String?) {
    self.lire = lire
    self.changer = changer
  }
}

/// Le cycle, tenu à l'écart du fil principal : le premier relevé dure une dizaine de secondes.
public actor Moteur {
  let cycle: Cycle

  public init(_ emplacements: Emplacements) {
    cycle = Cycle(emplacements)
  }

  /// Une modification des réglages, dans le même acteur que les cycles : jamais en même temps.
  public func modifier(_ m: Modification) -> String? {
    cycle.modifier(m, maintenant: Date(), fuseau: .current)
  }

  /// Ce que macOS a fait des notifications d'un cycle (6a), dans le même acteur que les cycles.
  public func noter(_ envois: [EnvoiNotification]) -> String? {
    cycle.noter(envois, maintenant: Date())
  }

  /// Une ligne au journal venue de l'appli (6c), dans le même acteur que les cycles.
  public func journaliser(_ ligne: String) -> String? {
    cycle.journaliser(ligne, maintenant: Date())
  }

  /// Un cycle à l'instant, au calendrier et au fuseau du Mac, comme `jauge-calcul`.
  public func executer() -> ResultatCycle {
    cycle.executer(maintenant: Date(), calendrier: .current, fuseau: .current)
  }
}
