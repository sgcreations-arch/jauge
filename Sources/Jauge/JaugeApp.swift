import AppKit
import JaugeAppli
import JaugeEtat
import SwiftUI

/// Jauge dans la barre des menus (conception 1.2, 3.1). Options de lancement : aucune, le vrai
/// dossier de Jauge ; `--dossier <d>`, les vraies sources et l'écriture dans `d` ; `--racine <r>`,
/// un Mac inventé. L'entrée du programme est `Entree`, qui traite d'abord `--retirer-lancement`.
struct JaugeApp: App {
  @NSApplicationDelegateAdaptor(Delegue.self) private var delegue
  @State private var appli = Appli.partagee

  var body: some Scene {
    MenuBarExtra {
      Panneau(modele: appli.modele, ouvrir: { appli.fenetre.montrer() }, declarer: { appli.fenetre.montrer(onglet: .resets) })
    } label: {
      let b = appli.modele.barre
      Image(nsImage: imageBarre(texte: b.texte, teinte: b.teinte))
        .accessibilityLabel("Jauge \(b.texte)")
    }
    .menuBarExtraStyle(.window)
  }
}

/// Ce qui fait tourner l'appli : le cycle toutes les 60 s, et tout de suite quand une mesure
/// arrive dans `mesures/`.
@MainActor final class Appli {
  /// Une seule : le délégué y trouve la fenêtre quand une adresse jauge:// arrive.
  static let partagee = Appli()
  let modele: Modele
  let fenetre: ControleurFenetre
  private let mesures: URL
  private var surveillant: Surveillant?

  init() {
    let catalogue = Bundle.main.url(forResource: "catalogue-forfaits", withExtension: "json")
      .flatMap { try? Data(contentsOf: $0) }
    let emplacements = Emplacements.duLancement(CommandLine.arguments, catalogue: catalogue)
    let moteur = Moteur(emplacements)
    let notifieur = Notifieur(ouvrir: { Appli.partagee.fenetre.montrer(onglet: $0) })
    notifieur.demarrer()
    modele = Modele(executer: { await moteur.executer() }, modifier: { await moteur.modifier($0) },
                    envoyer: { await notifieur.envoyer($0) }, noter: { await moteur.noter($0) },
                    autorisation: { await notifieur.autorisation() }, lanceur: LancementSession.lanceur,
                    journaliser: { await moteur.journaliser($0) })
    fenetre = ControleurFenetre(modele: modele)
    mesures = emplacements.sources.mesures
    Task {
      while true {
        surveiller()
        await modele.rafraichir()
        try? await Task.sleep(for: .seconds(60))
      }
    }
  }

  /// Le dossier des mesures n'existe qu'une fois le module passé : retenté à chaque tour.
  private func surveiller() {
    guard surveillant == nil else { return }
    let modele = self.modele
    surveillant = Surveillant(dossier: mesures) {
      Task { @MainActor in await modele.rafraichir() }
    }
  }
}

/// Reçoit les adresses jauge:// (conception 1.4) : jauge://fenetre ouvre la fenêtre ; une autre est
/// écartée, et c'est écrit dans le journal du système.
final class Delegue: NSObject, NSApplicationDelegate {
  func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls {
      if url.scheme == "jauge" && url.host() == "fenetre" {
        MainActor.assumeIsolated { Appli.partagee.fenetre.montrer() }
      } else {
        NSLog("Jauge : adresse non reconnue, écartée : %@", url.absoluteString)
      }
    }
  }
}

/// La couleur d'une teinte dans le panneau.
func couleur(_ t: Teinte) -> Color {
  switch t {
  case .normale: .accentColor
  case .orange: .orange
  case .rouge: .red
  case .estimee: .secondary
  }
}

/// Le panneau sous l'étiquette, d'après la maquette validée le 06/12/2026.
struct Panneau: View {
  let modele: Modele
  let ouvrir: () -> Void
  let declarer: () -> Void

  var version: String { versionAppli }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      entete
      if let refus = modele.refus {
        Text("Rien n'est calculé : \(refus)")
          .font(.callout)
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let m = modele.menu {
        ForEach(m.jauges, id: \.cle) { LigneJauge(jauge: $0) }
        Divider()
        Rubrique("Aujourd'hui") { Texte(m.aujourdhui) }
        VStack(alignment: .leading, spacing: 3) {
          ForEach(m.resets, id: \.self) { Texte($0) }
          Button("Déclarer un reset") { declarer() }.buttonStyle(.link).font(.callout)
        }
        Texte(m.forfait)
        Rubrique(titreEnCeMoment) {
          ForEach(Array(m.enCeMoment.enumerated()), id: \.offset) { _, l in
            HStack(alignment: .firstTextBaseline) {
              Texte(l.libelle)
              Spacer(minLength: 8)
              Text(l.valeur).font(.callout.monospacedDigit())
            }
          }
        }
      }
      ForEach(modele.alertes, id: \.self) { a in
        Text(a).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(modele.evenements, id: \.self) { e in
        Text(e).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Divider()
      HStack {
        Button("Rafraîchir") { Task { await modele.rafraichir() } }
          .keyboardShortcut("r")
        Button("Ouvrir Jauge") { ouvrir() }
          .keyboardShortcut("o")
        Spacer()
        Text(version).font(.caption).foregroundStyle(.tertiary)
        Spacer()
        Button("Quitter") { NSApplication.shared.terminate(nil) }
          .keyboardShortcut("q")
      }
    }
    .padding(14)
    .frame(width: 360)
  }

  var entete: some View {
    HStack(alignment: .firstTextBaseline) {
      Text("Jauge").font(.headline)
      Spacer()
      if let m = modele.menu {
        Circle().fill(m.estime ? Color.secondary : Color.green).frame(width: 7, height: 7)
        Text(m.source).font(.caption).foregroundStyle(.secondary)
      } else if modele.refus == nil {
        Text("premier calcul…").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

/// Un texte du panneau, qui passe à la ligne plutôt que d'être coupé.
struct Texte: View {
  let s: String
  init(_ s: String) { self.s = s }
  var body: some View { Text(s).font(.callout).fixedSize(horizontal: false, vertical: true) }
}

/// Un titre de section et ce qu'elle contient.
struct Rubrique<Contenu: View>: View {
  let titre: String
  let contenu: Contenu
  init(_ titre: String, @ViewBuilder contenu: () -> Contenu) {
    self.titre = titre
    self.contenu = contenu()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(titre).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      contenu
    }
  }
}

/// Une jauge : titre et valeur, la barre, le détail et la remise à zéro.
struct LigneJauge: View {
  let jauge: JaugeMenu

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        Text(jauge.titre).font(.callout.weight(.medium))
        Spacer()
        Text(jauge.valeur).font(.callout.monospacedDigit().weight(.semibold)).foregroundStyle(couleur(jauge.teinte))
      }
      BarreJauge(jauge: jauge)
      HStack(alignment: .firstTextBaseline) {
        Text(jauge.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        if let r = jauge.remise { Text(r).font(.caption).foregroundStyle(.secondary) }
      }
    }
  }
}

/// La barre d'une jauge : le niveau en plein, la fourchette en bande, la prévision médiane en repère.
struct BarreJauge: View {
  let jauge: JaugeMenu

  var body: some View {
    GeometryReader { g in
      let w = g.size.width
      let x = { (p: Double) in w * CGFloat(min(max(p, 0), 100) / 100) }
      let c = couleur(jauge.teinte)
      ZStack(alignment: .leading) {
        Capsule().fill(.quaternary).frame(height: 6)
        if let f = jauge.fourchette {
          Rectangle().fill(c.opacity(0.25)).frame(width: max(x(f.upperBound) - x(f.lowerBound), 2), height: 6)
            .offset(x: x(f.lowerBound))
        }
        if let n = jauge.niveau {
          Capsule().fill(c).frame(width: max(x(n), 3), height: 6)
        }
        if let p = jauge.prevision {
          Rectangle().fill(c).frame(width: 2, height: 12).offset(x: x(p) - 1)
        }
      }
      .frame(height: 12)
    }
    .frame(height: 12)
  }
}
