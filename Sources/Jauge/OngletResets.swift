import JaugeAppli
import JaugeEtat
import JaugeMoteur
import SwiftUI

/// L'onglet Resets (conception 3.2, 5b) : la réserve et ses conseils, déclarer, l'historique. Il ne
/// calcule rien : `VueResets` vient du cycle ; déclarer et retirer passent par le modèle, qui
/// relance un cycle — la réserve affichée est toujours celle des réglages relus.
struct OngletResets: View {
  let vue: VueResets?
  let modele: Modele
  @State private var sorte: SorteReset = .complet
  @State private var expiration = Date().addingTimeInterval(7 * 86_400)
  @State private var nombre = 1
  @State private var aRetirer: LigneReserve?
  @State private var retour: (texte: String, refus: Bool)?

  var body: some View {
    if let vue {
      VStack(alignment: .leading, spacing: 18) {
        reserve(vue)
        declarer
        historique(vue)
      }
      .confirmationDialog("Retirer ce reset de ta réserve ?", isPresented: confirmation, presenting: aRetirer) { l in
        Button("Retirer", role: .destructive) {
          Task {
            let refus = await modele.modifier(.retirer(l.reset))
            retour = refus.map { ("Rien n'est retiré : \($0)", true) } ?? ("\(l.titre) retiré de ta réserve.", false)
          }
        }
        Button("Annuler", role: .cancel) {}
      } message: { l in
        Text("\(l.titre), \(l.expiration). La version d'avant des réglages reste dans reglages.json.bak.")
      }
    } else {
      Text("La réserve n'est pas encore calculée.").foregroundStyle(.secondary)
    }
  }

  var confirmation: Binding<Bool> {
    Binding(get: { aRetirer != nil }, set: { if !$0 { aRetirer = nil } })
  }

  func reserve(_ vue: VueResets) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Réserve").font(.headline)
      if let note = vue.noteReserve {
        Text(note).foregroundStyle(.secondary)
      }
      ForEach(Array(vue.reserve.enumerated()), id: \.offset) { _, l in
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline) {
            Text(l.titre).font(.body.weight(.medium))
            Text("· \(l.expiration)" + (l.etat.map { " · \($0)" } ?? "")).foregroundStyle(.secondary)
            Spacer()
            Button("Retirer") { aRetirer = l }
          }
          ForEach(l.conseils, id: \.self) { c in
            Text(c).font(.callout).foregroundStyle(l.aSurveiller ? Color.orange : Color.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
      }
    }
  }

  var declarer: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Déclarer un reset").font(.headline)
      HStack(spacing: 12) {
        Picker("", selection: $sorte) {
          Text("Complet").tag(SorteReset.complet)
          Text("Fable").tag(SorteReset.fable)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        DatePicker("expire le", selection: $expiration, displayedComponents: [.date, .hourAndMinute]).fixedSize()
        Stepper("nombre : \(nombre)", value: $nombre, in: 1...10).fixedSize()
        Button("Déclarer") {
          Task {
            let refus = await modele.modifier(.declarer(sorte, expiration: expiration.timeIntervalSince1970, nombre: nombre))
            retour = refus.map { ("Rien n'est déclaré : \($0)", true) } ?? ("Déclaré.", false)
          }
        }
      }
      Text("Recopie la sorte, la date et le nombre de la page « Votre utilisation » de Claude. Les réglages sont enregistrés tout de suite, la version d'avant gardée dans reglages.json.bak.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if let retour {
        Text(retour.texte).font(.callout).foregroundStyle(retour.refus ? Color.orange : Color.green)
      }
    }
  }

  func historique(_ vue: VueResets) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(vue.titreHistorique).font(.headline)
      if let note = vue.noteHistorique {
        Text(note).foregroundStyle(.secondary)
      }
      ForEach(Array(vue.historique.enumerated()), id: \.offset) { _, h in
        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline) {
            Text(h.quand)
            Text(h.sorte).foregroundStyle(h.note == nil ? Color.primary : Color.orange)
            Spacer()
          }
          Text(h.baisses).font(.callout).foregroundStyle(.secondary)
          if let n = h.note {
            Text(n).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
          }
        }
        Divider()
      }
    }
  }
}
