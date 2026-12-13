import AppKit
import JaugeAppli
import JaugeEtat
import UserNotifications

/// Les notifications macOS (conception 3.3, étape 6a) : l'autorisation demandée au lancement,
/// l'envoi, et le clic qui ouvre la fenêtre sur l'onglet concerné. Ce que macOS accepte est
/// rendu au cycle, qui le note : l'acceptation est attestée, l'affichage ne l'est pas — macOS
/// peut la ranger sans bannière (mode Concentration, style « Aucun »).
final class Notifieur: NSObject, UNUserNotificationCenterDelegate, Sendable {
  /// Ce que fait un clic : ouvrir la fenêtre sur cet onglet.
  let ouvrir: @Sendable @MainActor (Onglet) -> Void

  init(ouvrir: @escaping @Sendable @MainActor (Onglet) -> Void) {
    self.ouvrir = ouvrir
  }

  /// Au lancement : macOS demande l'accord une fois ; la réponse est écrite dans le journal du système.
  func demarrer() {
    let centre = UNUserNotificationCenter.current()
    centre.delegate = self
    centre.requestAuthorization(options: [.alert, .sound]) { accorde, erreur in
      NSLog("Jauge : notifications %@%@", accorde ? "autorisées" : "refusées",
            erreur.map { " — \($0.localizedDescription)" } ?? "")
    }
  }

  /// Ce que macOS répond maintenant, relu à chaque cycle pour l'onglet Réglages (6b). Une réponse
  /// que cette version ne connaît pas est nommée par son numéro, jamais rangée d'office.
  func autorisation() async -> EtatAutorisation {
    let r = await UNUserNotificationCenter.current().notificationSettings()
    switch r.authorizationStatus {
    case .authorized, .provisional: return .autorisees(banniere: r.alertStyle != .none)
    case .denied: return .refusees
    case .notDetermined: return .nonDemandees
    @unknown default: return .inconnue(r.authorizationStatus.rawValue)
    }
  }

  /// Passe les notifications à macOS ; pour chacune, accepté ou la raison du refus.
  func envoyer(_ notifications: [NotificationJauge]) async -> [EnvoiNotification] {
    let centre = UNUserNotificationCenter.current()
    let reglages = await centre.notificationSettings()
    guard reglages.authorizationStatus == .authorized || reglages.authorizationStatus == .provisional else {
      let refus = "notifications non autorisées par macOS (Réglages Système › Notifications › Jauge)"
      return notifications.map { EnvoiNotification($0, refus: refus) }
    }
    var envois: [EnvoiNotification] = []
    for n in notifications {
      let contenu = UNMutableNotificationContent()
      contenu.title = n.titre
      contenu.body = n.corps
      contenu.sound = .default
      contenu.userInfo = ["onglet": n.onglet.rawValue]
      do {
        try await centre.add(UNNotificationRequest(identifier: n.cle, content: contenu, trigger: nil))
        envois.append(EnvoiNotification(n, refus: nil))
      } catch {
        envois.append(EnvoiNotification(n, refus: "refusée par macOS — \(error.localizedDescription)"))
      }
    }
    return envois
  }

  /// Jauge vit dans la barre des menus : sans ceci, macOS tairait la bannière dès que l'appli est active.
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
    -> UNNotificationPresentationOptions {
    [.banner, .sound, .list]
  }

  /// Le clic : la fenêtre, sur l'onglet que la notification nomme. Un nom que la fenêtre ne connaît
  /// pas est écrit dans le journal du système, et la fenêtre s'ouvre sur Semaine.
  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    let nom = response.notification.request.content.userInfo["onglet"] as? String ?? ""
    guard let onglet = Onglet(rawValue: nom) else {
      NSLog("Jauge : onglet inconnu dans une notification, Semaine ouvert à la place : « %@ »", nom)
      await ouvrir(.semaine)
      return
    }
    await ouvrir(onglet)
  }
}
