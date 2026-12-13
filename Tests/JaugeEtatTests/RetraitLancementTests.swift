import Testing
@testable import JaugeEtat

/// Conception 4.3, étape 7a : `desinstaller.sh` retire le lancement à l'ouverture de session par
/// l'appli elle-même, avant de l'effacer. La panne d'origine : effacer l'appli laisserait macOS
/// chercher à l'ouvrir à chaque session, une entrée introuvable dans les Réglages Système.
@Suite("Retrait du lancement") struct RetraitLancementTests {
  /// Un faux macOS : l'état, et les demandes reçues.
  final class FauxMacOS {
    var etat: EtatLancement
    var demandes: [Bool] = []
    let reponse: (Bool) -> (refus: String?, apres: EtatLancement)
    init(_ etat: EtatLancement, reponse: @escaping (Bool) -> (refus: String?, apres: EtatLancement) = { (nil, $0 ? .active : .inactive) }) {
      self.etat = etat
      self.reponse = reponse
    }
    func retirer() -> RetraitLancement {
      retirerLancement(lire: { self.etat }, changer: { actif in
        self.demandes.append(actif)
        let r = self.reponse(actif)
        self.etat = r.apres
        return r.refus
      })
    }
  }

  @Test("DS1 — activé : le retrait est demandé, relu désactivé, et réussi (la panne d'origine)")
  func ds1() {
    let mac = FauxMacOS(.active)
    #expect(mac.retirer() == RetraitLancement(texte: "Lancement à l'ouverture de session retiré", reussi: true))
    #expect(mac.demandes == [false] && mac.etat == .inactive)
  }

  @Test("DS2 — déjà désactivé : rien n'est demandé à macOS, et c'est un succès")
  func ds2() {
    let mac = FauxMacOS(.inactive)
    #expect(mac.retirer() == RetraitLancement(texte: "Lancement à l'ouverture de session déjà retiré : rien n'est demandé à macOS", reussi: true))
    #expect(mac.demandes.isEmpty)
  }

  @Test("DS3 — à approuver, introuvable ou réponse inconnue : le retrait est demandé aussi")
  func ds3() {
    for depart in [EtatLancement.aApprouver, .introuvable, .inconnu(9)] {
      let mac = FauxMacOS(depart)
      #expect(mac.retirer().reussi)
      #expect(mac.demandes == [false])
    }
  }

  @Test("DS4 — macOS refuse : sa raison est rendue, et c'est un échec")
  func ds4() {
    let mac = FauxMacOS(.active) { _ in ("macOS refuse — Operation not permitted", .active) }
    #expect(mac.retirer() == RetraitLancement(texte: "Lancement non retiré : macOS refuse — Operation not permitted", reussi: false))
  }

  @Test("DS5 — macOS accepte sans que l'état relu suive : échec, nommé par ce qui a été relu")
  func ds5() {
    let mac = FauxMacOS(.active) { _ in (nil, .introuvable) }
    #expect(mac.retirer() == RetraitLancement(
      texte: "macOS n'a pas pris en compte la demande : lancement désactivé demandé, relu « appli introuvable »", reussi: false))
    let toujours = FauxMacOS(.aApprouver) { _ in (nil, .aApprouver) }
    #expect(!toujours.retirer().reussi)
  }

  @Test("DS6 — l'option se lit après le chemin du programme, et seulement elle : sans elle, l'appli s'ouvre")
  func ds6() {
    #expect(retraitDemande(["/Users/essai/Applications/Jauge.app/Contents/MacOS/Jauge", "--retirer-lancement"]))
    #expect(!retraitDemande(["/Users/essai/Applications/Jauge.app/Contents/MacOS/Jauge"]))
    #expect(!retraitDemande(["/Users/essai/Applications/Jauge.app/Contents/MacOS/Jauge", "--racine", "/Users/essai/Mac"]))
    #expect(!retraitDemande(["--retirer-lancement"]))
  }
}
