import Foundation

/// Ce que macOS dit du lancement de Jauge à l'ouverture de session (conception 3.3, étape 6c),
/// lu par l'appli auprès de `SMAppService`.
public enum EtatLancement: Equatable, Sendable {
  case active
  case inactive
  /// Demandé, mais macOS attend un accord dans les Réglages Système.
  case aApprouver
  /// macOS ne retrouve pas l'appli enregistrée.
  case introuvable
  /// Une réponse que cette version ne connaît pas, nommée par son numéro.
  case inconnu(Int)
}

/// L'appli tourne-t-elle depuis `~/Applications/Jauge.app` ? Le lancement n'est réglable que
/// là : `SMAppService` enregistre le chemin de l'appli qui tourne (choix de conception, 6c).
public func estInstallee(chemin: String, dossierPersonnel: String) -> Bool {
  URL(filePath: chemin).standardizedFileURL.path
    == URL(filePath: dossierPersonnel).appending(path: "Applications/Jauge.app").standardizedFileURL.path
}

/// La ligne de l'onglet Réglages : le texte, s'il signale un problème, la position de
/// l'interrupteur, s'il est utilisable, et si le bouton vers les Réglages Système paraît.
public struct LigneLancement: Equatable, Sendable {
  public let texte: String
  public let probleme: Bool
  public let active: Bool
  public let modifiable: Bool
  public let boutonReglages: Bool
}

/// Hors de `~/Applications`, l'interrupteur est grisé et la ligne dit pourquoi, quel que soit
/// l'état lu : il ne décrirait pas cette copie-ci.
public func ligneLancement(_ etat: EtatLancement?, chemin: String, dossierPersonnel: String) -> LigneLancement {
  guard estInstallee(chemin: chemin, dossierPersonnel: dossierPersonnel) else {
    return LigneLancement(texte: "Jauge tourne depuis \(chemin), pas depuis ~/Applications : installée par outils/installer.sh, elle pourra s'ouvrir avec la session.",
                          probleme: false, active: false, modifiable: false, boutonReglages: false)
  }
  switch etat {
  case nil:
    return LigneLancement(texte: "Ce que macOS dit du lancement n'est pas encore lu.", probleme: false, active: false, modifiable: false,
                          boutonReglages: false)
  case .active?:
    return LigneLancement(texte: "Jauge s'ouvre à l'ouverture de session.", probleme: false, active: true, modifiable: true,
                          boutonReglages: false)
  case .inactive?:
    return LigneLancement(texte: "Jauge ne s'ouvre pas à l'ouverture de session.", probleme: false, active: false, modifiable: true,
                          boutonReglages: false)
  case .aApprouver?:
    return LigneLancement(texte: "Demandé, mais à approuver dans Réglages Système › Général › Ouverture : Jauge ne s'ouvrira pas d'ici là.",
                          probleme: true, active: true, modifiable: true, boutonReglages: true)
  case .introuvable?:
    return LigneLancement(texte: "macOS ne retrouve pas Jauge pour l'ouverture de session.", probleme: true, active: false, modifiable: true,
                          boutonReglages: true)
  case .inconnu(let n)?:
    return LigneLancement(texte: "Réponse de macOS inconnue (\(n)) : l'état du lancement ne se lit pas.", probleme: true, active: false,
                          modifiable: true, boutonReglages: true)
  }
}

/// L'effet attendu d'une demande : activer donne `active`, ou `aApprouver` (macOS a pris la
/// demande et attend l'accord) ; désactiver donne `inactive`. Tout autre état relu après la
/// demande est un refus, nommé par `texteEffetManque`.
public func effetAtteint(demande actif: Bool, relu: EtatLancement) -> Bool {
  actif ? (relu == .active || relu == .aApprouver) : relu == .inactive
}

public func texteEffetManque(demande actif: Bool, relu: EtatLancement) -> String {
  let lu: String
  switch relu {
  case .active: lu = "activé"
  case .inactive: lu = "désactivé"
  case .aApprouver: lu = "à approuver"
  case .introuvable: lu = "appli introuvable"
  case .inconnu(let n): lu = "réponse inconnue (\(n))"
  }
  return "macOS n'a pas pris en compte la demande : lancement \(actif ? "activé" : "désactivé") demandé, relu « \(lu) »"
}

/// La ligne du journal, écrite seulement quand `effetAtteint` l'a relu.
public func texteLancementModifie(demande actif: Bool, relu: EtatLancement) -> String {
  guard actif else { return "Lancement à l'ouverture de session désactivé" }
  return relu == .aApprouver ? "Lancement à l'ouverture de session demandé, à approuver dans les Réglages Système"
    : "Lancement à l'ouverture de session activé"
}

/// `Jauge --retirer-lancement` (7a) : l'option se cherche après le chemin du programme.
public func retraitDemande(_ arguments: [String]) -> Bool {
  arguments.dropFirst().contains("--retirer-lancement")
}

/// Ce que `Jauge --retirer-lancement` rend à `desinstaller.sh` (7a) : la phrase, et si le retrait
/// est attesté.
public struct RetraitLancement: Equatable, Sendable {
  public let texte: String
  public let reussi: Bool
}

/// Retire le lancement à l'ouverture de session avant que l'appli soit effacée : seule l'appli peut
/// le faire, `SMAppService` ne répondant qu'à elle. Déjà désactivé : rien n'est demandé. Sinon, la
/// demande passe, l'état est relu, et seul « désactivé » relu atteste le retrait.
public func retirerLancement(lire: () -> EtatLancement, changer: (Bool) -> String?) -> RetraitLancement {
  guard lire() != .inactive else {
    return RetraitLancement(texte: "Lancement à l'ouverture de session déjà retiré : rien n'est demandé à macOS", reussi: true)
  }
  let refus = changer(false)
  let relu = lire()
  if let refus { return RetraitLancement(texte: "Lancement non retiré : \(refus)", reussi: false) }
  guard effetAtteint(demande: false, relu: relu) else {
    return RetraitLancement(texte: texteEffetManque(demande: false, relu: relu), reussi: false)
  }
  return RetraitLancement(texte: "Lancement à l'ouverture de session retiré", reussi: true)
}
