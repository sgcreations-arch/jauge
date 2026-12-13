import AppKit
import JaugeAppli
import JaugeEtat
import SwiftUI

/// L'onglet Réglages et diagnostic (conception 3.2, 5e) : les réglages modifiables, ceux de
/// l'étape 6 grisés, puis l'état de chaque source. Il ne calcule rien : `VueReglages` vient du
/// cycle ; modifier passe par le modèle, qui relance un cycle — ce qui s'affiche est toujours tiré
/// des réglages relus.
struct OngletReglages: View {
  let vue: VueReglages?
  let modele: Modele
  /// nil hors modification ; sinon les réglages en saisie.
  @State private var saisie: SaisieReglages?
  @State private var retour: (texte: String, refus: Bool)?
  /// nil hors modification ; sinon les notifications en saisie (6b).
  @State private var saisieNotif: SaisieNotifications?
  @State private var retourNotif: (texte: String, refus: Bool)?
  /// Le chemin de l'appli qui tourne : le lancement ne se règle que depuis ~/Applications (6c).
  let cheminAppli: String
  /// Le refus de la dernière demande de lancement ; nil quand elle a abouti.
  @State private var retourLancement: String?

  /// `saisie`, `saisieNotif` : ouvert en modification (l'aperçu s'en sert pour montrer les éditeurs).
  init(vue: VueReglages?, modele: Modele, cheminAppli: String, saisie: SaisieReglages? = nil,
       saisieNotif: SaisieNotifications? = nil) {
    self.vue = vue
    self.modele = modele
    self.cheminAppli = cheminAppli
    _saisie = State(initialValue: saisie)
    _saisieNotif = State(initialValue: saisieNotif)
  }

  var body: some View {
    if let vue {
      VStack(alignment: .leading, spacing: 18) {
        reglages(vue)
        if let n = vue.notifications { notifications(n) }
        diagnostic(vue)
      }
    } else {
      Text("Les réglages ne sont pas encore lus.").foregroundStyle(.secondary)
    }
  }

  func reglages(_ vue: VueReglages) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Réglages").font(.headline)
      if saisie != nil {
        editeur
      } else {
        ForEach(vue.reglages, id: \.self) { Text($0) }
        Button("Modifier les réglages") {
          saisie = vue.saisie
          retour = nil
        }
      }
      if let retour {
        Text(retour.texte).font(.callout).foregroundStyle(retour.refus ? Color.orange : Color.green)
          .fixedSize(horizontal: false, vertical: true)
      }
      lancementSession.padding(.top, 6)
    }
  }

  var editeur: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text("Marge du budget du jour").foregroundStyle(.secondary)
        TextField("", text: champ(\.marge)).frame(width: 60)
        Text("points").foregroundStyle(.secondary)
      }
      HStack(spacing: 8) {
        Text("Début de la journée").foregroundStyle(.secondary)
        Picker("", selection: champ(\.heureDebutJour)) {
          ForEach(0..<24, id: \.self) { Text("\($0) h").tag($0) }
        }
        .labelsHidden().fixedSize()
      }
      HStack(spacing: 8) {
        Text("Période du verdict du forfait").foregroundStyle(.secondary)
        TextField("", text: champ(\.moisForfait)).frame(width: 50)
        Text("mois").foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Button("Enregistrer") { enregistrer() }.keyboardShortcut(.defaultAction)
        Button("Annuler") {
          saisie = nil
          retour = nil
        }
      }
      Text("Les réglages sont vérifiés comme au chargement, puis enregistrés tout de suite ; la version d'avant reste dans reglages.json.bak.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
  }

  /// Le lancement à l'ouverture de session (6c) : l'interrupteur, ce que macOS en dit, et le bouton
  /// vers les Réglages Système quand il faut y aller. Grisé hors de ~/Applications.
  var lancementSession: some View {
    let l = ligneLancement(modele.lancement, chemin: cheminAppli, dossierPersonnel: NSHomeDirectory())
    return VStack(alignment: .leading, spacing: 4) {
      Toggle("Lancement à l'ouverture de session", isOn: Binding(get: { l.active }, set: { changerLancement($0) }))
        .toggleStyle(.switch).disabled(!l.modifiable)
      HStack(spacing: 10) {
        Text(l.texte).font(.callout).foregroundStyle(l.probleme ? Color.orange : Color.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if l.boutonReglages {
          Button("Ouvrir les Réglages Système") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
          }
        }
      }
      if let retourLancement {
        Text(retourLancement).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  func changerLancement(_ actif: Bool) {
    Task {
      retourLancement = await modele.changerLancement(actif, chemin: cheminAppli, dossierPersonnel: NSHomeDirectory())
    }
  }

  /// Les notifications (6b) : ce que macOS en permet, chaque type et son déclencheur, puis l'éditeur.
  func notifications(_ n: VueNotifications) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Notifications").font(.headline)
      if let a = modele.autorisation {
        let t = texteAutorisation(a)
        HStack(spacing: 10) {
          Text(t.texte).foregroundStyle(t.probleme ? Color.orange : Color.green).fixedSize(horizontal: false, vertical: true)
          if t.probleme {
            Button("Ouvrir les Réglages Système") {
              NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
            }
          }
        }
      } else {
        Text("Ce que macOS permet n'est pas encore lu.").foregroundStyle(.secondary)
      }
      if let m = n.memoire { Text(m).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
      if saisieNotif != nil {
        editeurNotifications(n)
      } else {
        Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 6) {
          ForEach(n.lignes, id: \.nom) { l in
            GridRow {
              Image(systemName: l.active ? "bell.fill" : "bell.slash").foregroundStyle(l.active ? Color.primary : Color.secondary)
              Text(l.nom).font(.body.weight(.medium)).foregroundStyle(l.active ? Color.primary : Color.secondary)
              Text(l.active ? l.declencheur : "désactivées").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
          }
        }
        Button("Modifier les notifications") {
          saisieNotif = n.saisie
          retourNotif = nil
        }
      }
      if let retourNotif {
        Text(retourNotif.texte).font(.callout).foregroundStyle(retourNotif.refus ? Color.orange : Color.green)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  func editeurNotifications(_ n: VueNotifications) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(n.lignes, id: \.nom) { l in
        Toggle(isOn: active(l.type)) {
          VStack(alignment: .leading, spacing: 1) {
            Text(l.nom)
            Text(l.declencheur).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      HStack(spacing: 8) {
        Text("Seuils de la semaine").foregroundStyle(.secondary)
        TextField("", text: champNotif(\.seuilsSemaine)).frame(width: 90)
        Text("%").foregroundStyle(.secondary)
      }
      HStack(spacing: 8) {
        Text("Seuil de la limite de 5 h").foregroundStyle(.secondary)
        TextField("", text: champNotif(\.seuilCinqHeures)).frame(width: 50)
        Text("%").foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Button("Enregistrer") { enregistrerNotifications() }.keyboardShortcut(.defaultAction)
        Button("Annuler") {
          saisieNotif = nil
          retourNotif = nil
        }
      }
      Text("Des nombres entiers de %, ceux de la semaine séparés par des virgules. Vérifiés comme au chargement, puis enregistrés tout de suite ; la version d'avant reste dans reglages.json.bak.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
  }

  func diagnostic(_ vue: VueReglages) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Diagnostic").font(.headline)
      VStack(alignment: .leading, spacing: 4) {
        Text(vue.bilan).font(.body.weight(.medium)).foregroundStyle(vue.problemes.isEmpty ? Color.green : Color.orange)
        ForEach(vue.problemes, id: \.self) { Text($0).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        ForEach(vue.remarques, id: \.self) { Text($0).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
      }
      Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 8) {
        ForEach(vue.sources, id: \.nom) { s in
          GridRow {
            Text(s.nom).font(.body.weight(.medium))
            VStack(alignment: .leading, spacing: 2) {
              ForEach(s.details, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .font(.callout)
      VStack(alignment: .leading, spacing: 2) {
        Text(vue.depuis)
        Text("\(vue.cycle) · version \(versionAppli)")
        Text("Données : \(vue.dossier)").textSelection(.enabled)
      }
      .font(.caption).foregroundStyle(.secondary)
      Button("Afficher le dossier de données dans le Finder") {
        NSWorkspace.shared.open(URL(filePath: vue.dossier))
      }
    }
  }

  /// Un champ de la saisie.
  func champ<T>(_ k: WritableKeyPath<SaisieReglages, T>) -> Binding<T> {
    Binding(get: { saisie![keyPath: k] }, set: { saisie![keyPath: k] = $0 })
  }

  func champNotif(_ k: WritableKeyPath<SaisieNotifications, String>) -> Binding<String> {
    Binding(get: { saisieNotif![keyPath: k] }, set: { saisieNotif![keyPath: k] = $0 })
  }

  func active(_ t: TypeNotification) -> Binding<Bool> {
    Binding(get: { saisieNotif!.actives.contains(t) },
            set: { if $0 { saisieNotif!.actives.insert(t) } else { saisieNotif!.actives.remove(t) } })
  }

  func enregistrerNotifications() {
    guard let saisieNotif else { return }
    let lu: (seuilsSemaine: [Double], seuilCinqHeures: Double, actives: Set<TypeNotification>)
    do {
      lu = try notificationsSaisies(saisieNotif)
    } catch {
      retourNotif = ("\(error)", true)
      return
    }
    Task {
      let refus = await modele.modifier(.notifications(seuilsSemaine: lu.seuilsSemaine, seuilCinqHeures: lu.seuilCinqHeures, actives: lu.actives))
      if let refus {
        retourNotif = ("Rien n'est changé : \(refus)", true)
      } else {
        self.saisieNotif = nil
        retourNotif = ("Notifications enregistrées.", false)
      }
    }
  }

  func enregistrer() {
    guard let saisie else { return }
    let lu: (marge: Double, heureDebutJour: Int, moisForfait: Int)
    do {
      lu = try reglagesSaisis(saisie)
    } catch {
      retour = ("\(error)", true)
      return
    }
    Task {
      let refus = await modele.modifier(.reglages(marge: lu.marge, heureDebutJour: lu.heureDebutJour, moisForfait: lu.moisForfait))
      if let refus {
        retour = ("Rien n'est changé : \(refus)", true)
      } else {
        self.saisie = nil
        retour = ("Réglages enregistrés.", false)
      }
    }
  }
}
