import AppKit
import Charts
import JaugeAppli
import JaugeEtat
import SwiftUI

/// La fenêtre détaillée (conception 3.2), tenue par AppKit : une seule, recréée si elle a été
/// fermée, mise devant par « Ouvrir Jauge » comme par l'adresse jauge://fenetre.
@MainActor final class ControleurFenetre {
  let modele: Modele
  let navigation = Navigation()
  private var fenetre: NSWindow?

  init(modele: Modele) { self.modele = modele }

  /// Met la fenêtre devant ; sur cet onglet, s'il est donné (« Déclarer un reset » : Resets).
  func montrer(onglet: Onglet? = nil) {
    if let onglet { navigation.onglet = onglet }
    if fenetre == nil {
      let f = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 640),
                       styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
      f.title = "Jauge"
      f.isReleasedWhenClosed = false
      f.contentView = NSHostingView(rootView: FenetreJauge(modele: modele, navigation: navigation))
      f.center()
      fenetre = f
    }
    NSApp.activate()
    fenetre?.makeKeyAndOrderFront(nil)
  }
}

/// Les cinq onglets : Semaine (5a), Qui consomme (5c), Resets (5b), Forfait (5d), Réglages (5e).
enum Onglet: String, CaseIterable, Identifiable {
  case semaine = "Semaine", quiConsomme = "Qui consomme", resets = "Resets", forfait = "Forfait", reglages = "Réglages"
  var id: String { rawValue }
}

/// La version de l'appli, sha du commit construit : le panneau et l'onglet Réglages la montrent.
var versionAppli: String {
  Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "hors paquet"
}

/// L'onglet montré : partagé entre la fenêtre et ce qui l'ouvre.
@MainActor @Observable final class Navigation {
  var onglet: Onglet = .semaine
}

struct FenetreJauge: View {
  let modele: Modele
  @Bindable var navigation: Navigation
  @State private var cle = "semaine"

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        ForEach(Onglet.allCases) { o in
          Button(o.rawValue) { navigation.onglet = o }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(navigation.onglet == o ? Color.secondary.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
      }
      .padding(10)
      Divider()
      ScrollView {
        Group {
          if let refus = modele.refus {
            Text("Rien n'est calculé : \(refus)").foregroundStyle(.orange)
          } else if let v = modele.menu?.fenetre {
            switch navigation.onglet {
            case .resets: OngletResets(vue: v.resets, modele: modele)
            case .quiConsomme: OngletQuiConsomme(vue: v.quiConsomme)
            case .forfait: OngletForfait(vue: v.forfait, modele: modele)
            case .reglages: OngletReglages(vue: v.reglages, modele: modele, cheminAppli: Bundle.main.bundlePath)
            case .semaine: VueSemaine(fenetre: v, cle: $cle)
            }
          } else {
            Text("premier calcul…").foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
      }
    }
    .frame(minWidth: 620, minHeight: 520)
  }
}

struct VueSemaine: View {
  let fenetre: VueFenetre
  @Binding var cle: String

  var body: some View {
    let o = fenetre.semaines.first { $0.cle == cle } ?? fenetre.semaines.first
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Picker("", selection: $cle) {
          ForEach(fenetre.semaines, id: \.cle) { Text($0.titre).tag($0.cle) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        Spacer()
        Circle().fill(fenetre.estime ? Color.secondary : Color.green).frame(width: 7, height: 7)
        Text(fenetre.source).font(.caption).foregroundStyle(.secondary)
      }
      if let o {
        HStack(spacing: 10) {
          ForEach(o.chiffres, id: \.libelle) { c in
            VStack(alignment: .leading, spacing: 2) {
              Text(c.libelle).font(.caption).foregroundStyle(.secondary)
              Text(c.valeur).font(.title2.monospacedDigit()).foregroundStyle(c.libelle == "Maintenant" ? couleur(o.teinte) : .primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
          }
        }
        Text(o.ligne).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        CourbeSemaine(onglet: o)
        Text("Consommation par jour").font(.headline)
        BarresJours(onglet: o)
        if let n = o.noteJours {
          Text(n).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      } else {
        Text("Aucune jauge hebdomadaire mesurée.").foregroundStyle(.secondary)
      }
    }
  }
}

struct CourbeSemaine: View {
  let onglet: OngletSemaine
  func d(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Chart {
        if let m = onglet.maintenant, let r = onglet.remise, let e = onglet.eventail {
          AreaMark(x: .value("t", d(m.t)), yStart: .value("bas", m.pct), yEnd: .value("haut", m.pct), series: .value("s", "fourchette"))
            .foregroundStyle(Color.accentColor.opacity(0.25))
          AreaMark(x: .value("t", d(r)), yStart: .value("bas", e.bas), yEnd: .value("haut", e.haut), series: .value("s", "fourchette"))
            .foregroundStyle(Color.accentColor.opacity(0.25))
          LineMark(x: .value("t", d(m.t)), y: .value("%", m.pct), series: .value("s", "prévision"))
            .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
          LineMark(x: .value("t", d(r)), y: .value("%", e.median), series: .value("s", "prévision"))
            .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
        ForEach(Array(onglet.mesures.enumerated()), id: \.offset) { _, p in
          LineMark(x: .value("t", d(p.t)), y: .value("%", p.pct), series: .value("s", "mesures"))
            .lineStyle(StrokeStyle(lineWidth: 2))
        }
        RuleMark(y: .value("100 %", 100)).foregroundStyle(.red).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
      }
      .chartYScale(domain: 0...105)
      .chartXScale(domain: d(onglet.debut ?? 0)...d(onglet.remise ?? 1))
      .frame(height: 220)
      Text("La fourchette relie le niveau de maintenant aux deux bornes de fin de semaine : la prévision ne donne que la fin, pas le chemin.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct BarresJours: View {
  let onglet: OngletSemaine

  var body: some View {
    Chart {
      ForEach(Array(onglet.jours.enumerated()), id: \.offset) { _, j in
        if let p = j.points {
          BarMark(x: .value("jour", j.libelle), y: .value("points", p), width: 24)
            .foregroundStyle(j.enCours ? Color.accentColor.opacity(0.4) : Color.accentColor)
        }
        if let h = j.habituel {
          LineMark(x: .value("jour", j.libelle), y: .value("points", h), series: .value("s", "habituel"))
            .interpolationMethod(.stepCenter)
            .foregroundStyle(.gray).lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
        }
      }
    }
    .chartXScale(domain: onglet.jours.map(\.libelle))
    .frame(height: 150)
  }
}
