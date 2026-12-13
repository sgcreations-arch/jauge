import JaugeAppli
import JaugeEtat
import ServiceManagement

/// Le lancement à l'ouverture de session (conception 4.3, étape 6c) : le seul endroit qui parle à
/// `SMAppService`. Le modèle relit l'état après chaque demande ; c'est lui qui atteste l'effet.
enum LancementSession {
  static var lanceur: Lanceur {
    Lanceur(lire: { etat() }, changer: { changer($0) })
  }

  /// Ce que macOS en dit maintenant. Une réponse que cette version ne connaît pas est nommée par son
  /// numéro, jamais rangée d'office.
  static func etat() -> EtatLancement {
    let s = SMAppService.mainApp.status
    switch s {
    case .enabled: return .active
    case .notRegistered: return .inactive
    case .requiresApproval: return .aApprouver
    case .notFound: return .introuvable
    @unknown default: return .inconnu(s.rawValue)
    }
  }

  /// Enregistre ou retire l'appli qui tourne ; nil quand macOS accepte, sinon sa raison.
  static func changer(_ actif: Bool) -> String? {
    do {
      if actif { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      return nil
    } catch {
      return "macOS refuse — \(error.localizedDescription)"
    }
  }
}
