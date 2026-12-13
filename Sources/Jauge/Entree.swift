import Foundation
import JaugeEtat

/// L'entrée du programme. `--retirer-lancement` (7a, pour `desinstaller.sh`) retire Jauge de
/// l'ouverture de session et répond sans rien ouvrir : la phrase sur la sortie, code 0 quand le
/// retrait est attesté, 1 sinon. Sans elle, l'appli dans la barre des menus.
@main enum Entree {
  @MainActor static func main() {
    guard retraitDemande(CommandLine.arguments) else {
      JaugeApp.main()
      return
    }
    let r = retirerLancement(lire: LancementSession.etat, changer: LancementSession.changer)
    print(r.texte)
    exit(r.reussi ? 0 : 1)
  }
}
