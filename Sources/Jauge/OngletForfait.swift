import JaugeAppli
import JaugeEtat
import JaugeMoteur
import SwiftUI

/// L'onglet Forfait (conception 3.2, 5d) : le verdict et ses preuves, une carte par forfait, le
/// tableau par mois, le catalogue. Il ne calcule rien : `VueForfait` vient du cycle ; modifier ou
/// remettre le catalogue passe par le modèle, qui relance un cycle — ce qui s'affiche est toujours
/// tiré des réglages relus.
struct OngletForfait: View {
  let vue: VueForfait?
  let modele: Modele
  /// nil hors modification ; sinon le catalogue en saisie.
  @State private var saisies: [SaisieForfait]?
  @State private var remettre = false
  @State private var retour: (texte: String, refus: Bool)?

  /// `saisies` : ouvert en modification (l'aperçu s'en sert pour montrer l'éditeur).
  init(vue: VueForfait?, modele: Modele, saisies: [SaisieForfait]? = nil) {
    self.vue = vue
    self.modele = modele
    _saisies = State(initialValue: saisies)
  }

  var body: some View {
    if let vue {
      VStack(alignment: .leading, spacing: 18) {
        verdict(vue)
        if !vue.cartes.isEmpty { cartes(vue) }
        if !vue.mois.isEmpty { parMois(vue) }
        catalogue(vue)
      }
      .confirmationDialog("Revenir au catalogue relevé ?", isPresented: $remettre) {
        Button("Revenir au catalogue relevé", role: .destructive) {
          Task {
            let refus = await modele.modifier(.catalogueReleve)
            retour = refus.map { ("Rien n'est changé : \($0)", true) } ?? ("Catalogue relevé remis.", false)
          }
        }
        Button("Annuler", role: .cancel) {}
      } message: {
        Text("Tes modifications du catalogue sont remplacées par le catalogue relevé. La version d'avant des réglages reste dans reglages.json.bak.")
      }
    } else {
      Text("Le forfait n'est pas encore calculé.").foregroundStyle(.secondary)
    }
  }

  func couleur(_ t: TonVerdict) -> Color {
    switch t {
    case .favorable: .green
    case .alerte: .orange
    case .neutre: .primary
    }
  }

  func verdict(_ vue: VueForfait) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(vue.verdict).font(.title3.weight(.medium)).foregroundStyle(couleur(vue.ton))
      ForEach(Array(vue.preuves.enumerated()), id: \.offset) { i, p in
        Text(p).font(.callout).foregroundStyle(i == vue.preuves.count - 1 && vue.preuves.count > 1 ? Color.orange : Color.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
    .background(couleur(vue.ton).opacity(vue.ton == .neutre ? 0.06 : 0.1), in: RoundedRectangle(cornerRadius: 8))
  }

  func cartes(_ vue: VueForfait) -> some View {
    // Quatre cartes par ligne : le catalogue relevé en compte quatre.
    let lignes = stride(from: 0, to: vue.cartes.count, by: 4).map { Array(vue.cartes[$0..<min($0 + 4, vue.cartes.count)]) }
    return Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
      ForEach(Array(lignes.enumerated()), id: \.offset) { _, ligne in
        GridRow {
          ForEach(Array(ligne.enumerated()), id: \.offset) { _, c in
            carte(c)
          }
        }
      }
    }
  }

  func carte(_ c: CarteForfait) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        Text(c.nom).font(.body.weight(.medium))
        if c.actuel { Text("· actuel").foregroundStyle(.secondary) }
      }
      Text(c.prix).font(.callout).foregroundStyle(.secondary)
      Text(c.etat).font(.callout).foregroundStyle(c.bloque ? Color.red : Color.primary).fixedSize(horizontal: false, vertical: true)
      ForEach(c.details, id: \.self) { d in
        Text(d).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if !c.blocages.isEmpty {
        DisclosureGroup("Voir les blocages") {
          VStack(alignment: .leading, spacing: 2) {
            ForEach(c.blocages, id: \.self) { b in
              Text(b).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
      }
    }
    .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    .overlay { if c.actuel { RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2) } }
  }

  func parMois(_ vue: VueForfait) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Par mois").font(.headline)
      Text(vue.porteeMois).font(.caption).foregroundStyle(.secondary)
      Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
        GridRow {
          Text("Mois")
          Text("Semaines")
          Text("Fenêtres de 5 h")
          ForEach(vue.colonnes, id: \.self) { Text($0).gridColumnAlignment(.trailing) }
        }
        .font(.caption).foregroundStyle(.secondary)
        Divider()
        ForEach(Array(vue.mois.enumerated()), id: \.offset) { _, m in
          GridRow {
            Text(m.mois)
            Text(m.semaines).foregroundStyle(.secondary)
            Text(m.fenetres).foregroundStyle(.secondary)
            ForEach(vue.colonnes, id: \.self) { nom in
              let c = m.cases[nom]
              Text(c?.texte ?? "—").monospacedDigit().foregroundStyle(c?.bloque == true ? Color.red : Color.primary)
            }
          }
        }
      }
      .font(.callout)
    }
  }

  func catalogue(_ vue: VueForfait) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text("Catalogue").font(.headline)
        if let r = vue.releve {
          Text(r + (vue.modifie ? " · modifié depuis" : "")).font(.callout).foregroundStyle(vue.modifie ? Color.orange : Color.secondary)
        }
      }
      if let s = vue.source {
        Text(s).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if saisies != nil {
        editeur
      } else {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
          GridRow {
            Text("Forfait")
            Text("Prix")
            Text("Limite de 5 h")
            Text("Hebdomadaire")
            Text("Fable")
          }
          .font(.caption).foregroundStyle(.secondary)
          Divider()
          ForEach(Array(vue.catalogue.enumerated()), id: \.offset) { _, l in
            GridRow {
              Text(l.nom)
              Text(l.prix).monospacedDigit()
              Text(l.cinqHeures)
              Text(l.semaine)
              Text(l.fable).fixedSize(horizontal: false, vertical: true)
            }
          }
        }
        .font(.callout)
        HStack(spacing: 10) {
          Button("Modifier le catalogue") {
            saisies = vue.saisies
            retour = nil
          }
          .disabled(vue.saisies.isEmpty)
          if vue.modifie { Button("Revenir au catalogue relevé") { remettre = true } }
        }
      }
      if let retour {
        Text(retour.texte).font(.callout).foregroundStyle(retour.refus ? Color.orange : Color.green)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  var editeur: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array((saisies ?? []).enumerated()), id: \.offset) { i, s in
        VStack(alignment: .leading, spacing: 6) {
          Text(s.nom).font(.body.weight(.medium))
          HStack(spacing: 8) {
            Text("Prix").foregroundStyle(.secondary)
            TextField("", text: champ(i, \.prix)).frame(width: 70)
            Text("€ par mois").foregroundStyle(.secondary)
          }
          capacite("Limite de 5 h", i, \.cinqHeures, \.cinqHeuresFois)
          capacite("Limite hebdomadaire", i, \.semaine, \.semaineFois)
          HStack(spacing: 8) {
            Text("Fable").foregroundStyle(.secondary)
            Picker("", selection: champ(i, \.fable)) {
              Text("inclus").tag(SorteFable.inclus)
              Text("en crédits").tag(SorteFable.credits)
              Text("absent").tag(SorteFable.absent)
              Text("inconnu").tag(SorteFable.inconnu)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            if s.fable == .inclus {
              Text("jusqu'à").foregroundStyle(.secondary)
              TextField("", text: champ(i, \.fablePart)).frame(width: 50)
              Text("% de l'hebdomadaire").foregroundStyle(.secondary)
            }
          }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
      }
      HStack(spacing: 10) {
        Button("Enregistrer") { enregistrer() }.keyboardShortcut(.defaultAction)
        Button("Annuler") {
          saisies = nil
          retour = nil
        }
      }
      Text("Les limites se disent en fois celles de Pro. Le catalogue est vérifié comme au chargement, puis enregistré tout de suite ; la version d'avant des réglages reste dans reglages.json.bak.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  func capacite(_ titre: String, _ i: Int, _ sorte: WritableKeyPath<SaisieForfait, SorteCapacite>,
                _ fois: WritableKeyPath<SaisieForfait, String>) -> some View {
    HStack(spacing: 8) {
      Text(titre).foregroundStyle(.secondary)
      Picker("", selection: champ(i, sorte)) {
        Text("chiffrée").tag(SorteCapacite.fois)
        Text("sans limite").tag(SorteCapacite.sansLimite)
        Text("non chiffrée").tag(SorteCapacite.inconnue)
      }
      .pickerStyle(.segmented).labelsHidden().fixedSize()
      if saisies?[i][keyPath: sorte] == .fois {
        Text("×").foregroundStyle(.secondary)
        TextField("", text: champ(i, fois)).frame(width: 50)
      }
    }
  }

  /// Un champ de la i-ème saisie.
  func champ<T>(_ i: Int, _ k: WritableKeyPath<SaisieForfait, T>) -> Binding<T> {
    Binding(get: { saisies![i][keyPath: k] }, set: { saisies![i][keyPath: k] = $0 })
  }

  func enregistrer() {
    guard let saisies else { return }
    let forfaits: [Forfait]
    do {
      forfaits = try forfaitsSaisis(saisies)
    } catch {
      retour = ("\(error)", true)
      return
    }
    Task {
      let refus = await modele.modifier(.catalogue(forfaits))
      if let refus {
        retour = ("Rien n'est changé : \(refus)", true)
      } else {
        self.saisies = nil
        retour = ("Catalogue enregistré.", false)
      }
    }
  }
}
