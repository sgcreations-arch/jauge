import JaugeEtat
import JaugeMoteur
import SwiftUI

/// L'onglet Qui consomme (conception 3.2, 5c) : une fenêtre, un axe et une jauge à la fois. Il ne
/// calcule rien : `VueQuiConsomme` vient du cycle.
struct OngletQuiConsomme: View {
  let vue: VueQuiConsomme?
  @State private var fenetre: Int?
  @State private var axe: Axe = .session
  @State private var jauge = "cinq_heures"

  var body: some View {
    if let vue, !vue.fenetres.isEmpty {
      let i = min(fenetre ?? vue.ouverture, vue.fenetres.count - 1)
      let o = vue.fenetres[i]
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 14) {
          Picker("", selection: Binding(get: { i }, set: { fenetre = $0 })) {
            ForEach(Array(vue.fenetres.enumerated()), id: \.offset) { k, f in Text(f.nom).tag(k) }
          }
          .pickerStyle(.segmented).labelsHidden().fixedSize()
          Text("points de").foregroundStyle(.secondary)
          Picker("", selection: $jauge) {
            ForEach(vue.jauges, id: \.cle) { Text($0.titre).tag($0.cle) }
          }
          .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        Text(o.periode).font(.callout).foregroundStyle(.secondary)
        HStack(spacing: 10) {
          CaseChiffre(titre: "Coût local", valeur: o.coutLocal)
          CaseChiffre(titre: "Sessions", valeur: "\(o.sessions)")
          CaseChiffre(titre: "Projets · modèles", valeur: "\(o.projets) · \(o.modeles)")
          CaseChiffre(titre: "Points, estimés", valeur: o.totaux[jauge] ?? "inconnus")
        }
        Picker("", selection: $axe) {
          Text("Sessions").tag(Axe.session)
          Text("Projets").tag(Axe.projet)
          Text("Modèles").tag(Axe.modele)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        if let vide = o.vide {
          Text(vide).foregroundStyle(.secondary)
        } else {
          Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
              Text("Nom")
              Text("Part du coût local")
              Text("Part").gridColumnAlignment(.trailing)
              Text("≈ points").gridColumnAlignment(.trailing)
            }
            .font(.caption).foregroundStyle(.secondary)
            Divider()
            ForEach(Array((o.axes[axe] ?? []).enumerated()), id: \.offset) { _, l in
              GridRow {
                Text(l.libelle).lineLimit(1).truncationMode(.middle)
                BarrePart(part: l.part).frame(width: 150, height: 8)
                Text(l.partTexte).monospacedDigit()
                Text(l.points[jauge] ?? "—").monospacedDigit().foregroundStyle(.secondary)
              }
            }
          }
        }
        if let h = o.horsDeCeMac[jauge] {
          (Text("Hors de ce Mac").bold() + Text(" · \(h.texte)"))
            .foregroundStyle(h.alerte ? Color.orange : Color.primary)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
        if let n = o.notes[jauge] {
          Text(n).font(.caption).foregroundStyle(.secondary)
        }
      }
    } else {
      Text("Qui consomme n'est pas encore calculé.").foregroundStyle(.secondary)
    }
  }
}

/// Un chiffre de tête : son titre, puis sa valeur.
struct CaseChiffre: View {
  let titre: String
  let valeur: String

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(titre).font(.caption).foregroundStyle(.secondary)
      Text(valeur).font(.title3.weight(.medium))
    }
    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
  }
}

/// La part du coût local, en barre.
struct BarrePart: View {
  let part: Double

  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.secondary.opacity(0.15))
        Capsule().fill(Color.accentColor).frame(width: g.size.width * min(max(part, 0), 1))
      }
    }
  }
}
