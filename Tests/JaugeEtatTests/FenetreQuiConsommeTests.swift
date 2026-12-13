import Foundation
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeMoteur
@testable import JaugeSources

/// Conception 3.2, onglet Qui consomme (5c). La panne d'origine : ce que 2.6 calcule — trois
/// fenêtres, trois axes, des points par jauge, l'écart hors de ce Mac — ne se lisait qu'en trois
/// lignes dans le panneau, ou dans la sortie de `jauge-calcul`.
@Suite("Fenêtre, onglet Qui consomme") struct FenetreQuiConsommeTests {
  /// Lundi 07/12/2026, 18 h 09 à Paris.
  let maintenant = instant("2026-12-07T17:09:00Z")
  let paris = TimeZone(identifier: "Europe/Paris")!

  func part(_ libelle: String, _ p: Double, _ cinq: Estimation? = nil) -> PartEstimee {
    PartEstimee(part: Part(cle: libelle, libelle: libelle, cout: p * 1e6, part: p, couts: [:]),
                points: cinq.map { [PointsJauge(cle: "cinq_heures", estimation: $0)] } ?? [])
  }

  func fenetre(_ nom: String, debut: Double, cout: Double = 98_280_000, sessions: [PartEstimee], projets: [PartEstimee] = [],
               modeles: [PartEstimee] = [], points: [PointsJauge] = [], hors: [EcartJauge] = []) -> ConsommationFenetre {
    ConsommationFenetre(fenetre: Fenetre(nom: nom, debut: debut, fin: maintenant), coutLocal: cout, points: points,
                        axes: [PartsAxe(axe: .session, parts: sessions), PartsAxe(axe: .projet, parts: projets),
                               PartsAxe(axe: .modele, parts: modeles)],
                        horsDeCeMac: hors)
  }

  func etat(_ q: [ConsommationFenetre]) -> Etat {
    Etat(maintenant: maintenant, reponses: 0, ecrituresNonReparties: 0, etalonnages: [], semaines: [], resetsSansJauge: [],
         cinqHeures: nil, detections: [], resetsUtilises: [], retraits: [], catalogue: nil, forfait: .sansCatalogue, quiConsomme: q)
  }

  @Test("FC1 — un cycle pose l'onglet dans la fenêtre : trois fenêtres, ouvert sur « Aujourd'hui » (la panne d'origine)")
  func fc1() throws {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try ecrire(ligneMesure("2026-12-08T08:30:00Z", jauges: [("Weekly · all models", 28, "2026-12-09T00:00:00Z")]) + "\n",
               dans: jauge.appending(path: "mesures/2026-12-08.jsonl"))
    let catalogue = Data(#"{"releve_le":"2026-12-07","source":"essai","forfaits":[{"nom":"Max","prix_mensuel":100,"cinq_heures":5,"semaine":5,"fable":0.5}]}"#.utf8)
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: catalogue)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    guard case .menu(let m, _, _) = Cycle(e).executer(maintenant: Date(timeIntervalSince1970: instant("2026-12-08T09:00:00Z")),
                                                      calendrier: utc, fuseau: paris) else {
      Issue.record("cycle refusé")
      return
    }
    let v = try #require(m.fenetre?.quiConsomme)
    #expect(v.fenetres.map(\.nom) == ["15 min", "Aujourd'hui", "Cette semaine"])
    #expect(v.fenetres[v.ouverture].nom == "Aujourd'hui")
    #expect(v.jauges.map(\.titre) == ["5 heures", "Semaine"])
    #expect(v.fenetres.allSatisfy { $0.vide == "Aucune réponse de ce Mac sur cette fenêtre." && $0.sessions == 0 })
  }

  @Test("FC2 — dix lignes au plus, puis « N autres » dont la part et les points font le compte")
  func fc2() {
    let douze = (1...12).map { part("session \($0)", $0 <= 10 ? 0.09 : 0.05, .points(1.5)) }
    let v = vueQuiConsomme(de: etat([fenetre("aujourd'hui", debut: maintenant - 3600, sessions: douze,
                                             points: [PointsJauge(cle: "cinq_heures", estimation: .points(18))])]), fuseau: paris)
    let lignes = v.fenetres[0].axes[.session] ?? []
    #expect(lignes.count == 11)
    #expect(lignes[0] == LigneConso(libelle: "session 1", part: 0.09, partTexte: "9 %", points: ["cinq_heures": "≈ 1,5", "semaine": "—"]))
    #expect(lignes[10].libelle == "2 autres" && lignes[10].partTexte == "10 %" && lignes[10].points["cinq_heures"] == "≈ 3,0")
    #expect(lignes[10].points["semaine"] == "—")
    #expect(v.fenetres[0].sessions == 12 && v.fenetres[0].totaux["cinq_heures"] == "≈ 18 pt")
  }

  @Test("FC3 — des points inconnus : « — » sur chaque ligne, et la raison dite ; une jauge non étalonnée aussi")
  func fc3() {
    let q = fenetre("cette semaine", debut: maintenant - 5 * 86_400, sessions: [part("session 1", 1)],
                    points: [PointsJauge(cle: "cinq_heures", estimation: .inconnue(raison: "haiku n'est pas étalonnée"))])
    let o = vueQuiConsomme(de: etat([q]), fuseau: paris).fenetres[0]
    #expect(o.axes[.session]?[0].points == ["cinq_heures": "—", "semaine": "—"])
    #expect(o.totaux == ["cinq_heures": "inconnus", "semaine": "inconnus"])
    #expect(o.notes["cinq_heures"] == "Points inconnus : haiku n'est pas étalonnée. La part du coût local, elle, reste exacte.")
    #expect(o.notes["semaine"] == "Points inconnus : la jauge n'est pas étalonnée. La part du coût local, elle, reste exacte.")
    #expect(o.axes[.session]?[0].partTexte == "100 %")
  }

  @Test("FC4 — la période de chaque fenêtre, en clair ; sans remise connue, la semaine le dit")
  func fc4() {
    let vue = vueQuiConsomme(de: etat([
      fenetre("15 min", debut: maintenant - 900, sessions: []),
      fenetre("aujourd'hui", debut: instant("2026-12-07T03:00:00Z"), sessions: []),
      fenetre("cette semaine", debut: instant("2026-12-02T00:00:00Z"), sessions: []),
      fenetre("7 derniers jours", debut: maintenant - 7 * 86_400, sessions: []),
    ]), fuseau: paris)
    #expect(vue.fenetres.map(\.periode) == [
      "Les 15 dernières minutes, depuis 17 h 54",
      "Aujourd'hui, depuis 4 h",
      "Cette semaine, depuis la remise du mer. 02/12 à 1 h",
      "Les 7 derniers jours, depuis le lun. 30/11 à 18 h 09 : la remise de la semaine n'est pas connue",
    ])
    #expect(vue.fenetres.map(\.coutLocal) == Array(repeating: "98,3 M d'unités", count: 4))
  }

  @Test("FC5 — hors de ce Mac : au-delà de la résolution, en orange, dans un sens comme dans l'autre ; une jauge non étalonnée le dit")
  func fc5() {
    func hors(_ e: Ecart) -> EcartAffiche {
      vueQuiConsomme(de: etat([fenetre("aujourd'hui", debut: maintenant - 3600, sessions: [],
                                       hors: [EcartJauge(cle: "cinq_heures", ecart: e)])]), fuseau: paris).fenetres[0].horsDeCeMac["cinq_heures"]!
    }
    #expect(hors(.horsDeCeMac(points: 4.1, couvert: 3.7 * 3600)) == EcartAffiche(texte: "+4,1 pt sur 3 h 40 de mesures", alerte: true))
    #expect(hors(.surestime(points: 2.5, couvert: 3600)) == EcartAffiche(texte: "le local est surestimé de 2,5 pt, sur 1 h de mesures", alerte: true))
    #expect(hors(.dansLaResolution(points: -1.1, couvert: 660))
              == EcartAffiche(texte: "dans la résolution de la jauge (-1,1 pt sur 11 min de mesures)", alerte: false))
    #expect(hors(.inconnu(raison: "aucune paire de mesures")) == EcartAffiche(texte: "inconnu : aucune paire de mesures", alerte: false))
    let semaine = vueQuiConsomme(de: etat([fenetre("aujourd'hui", debut: maintenant - 3600, sessions: [])]), fuseau: paris)
    #expect(semaine.fenetres[0].horsDeCeMac["semaine"] == EcartAffiche(texte: "inconnu : la jauge n'est pas étalonnée", alerte: false))
  }

  @Test("FC6 — les compteurs suivent les trois axes, au-delà des dix lignes montrées ; une fenêtre avec réponses n'est pas vide")
  func fc6() {
    let o = vueQuiConsomme(de: etat([fenetre("aujourd'hui", debut: maintenant - 3600,
                                             sessions: (1...11).map { part("s\($0)", 1 / 11) },
                                             projets: [part("projet-a", 0.7), part("notes", 0.3)], modeles: [part("opus", 1)])]),
                           fuseau: paris).fenetres[0]
    #expect(o.sessions == 11 && o.projets == 2 && o.modeles == 1 && o.vide == nil)
    #expect(o.axes[.projet]?.map(\.libelle) == ["projet-a", "notes"] && o.axes[.modele]?.map(\.partTexte) == ["100 %"])
  }

  @Test("FC7 — un nombre qui s'arrondit à zéro ne porte pas de signe ; trop peu de mesures se dit (vu le 11/12/2026)")
  func fc7() {
    let f = Formats(maintenant: 0, fuseau: paris)
    #expect(f.points(-0.02) == "0,0" && f.points(-0.3) == "-0,3" && f.points(0.04) == "0,0" && f.points(-0.4) == "-0,4")
    #expect(ecartAffiche(.dansLaResolution(points: -0.02, couvert: 900), f).texte
      == "dans la résolution de la jauge (0,0 pt sur 15 min de mesures)")
    #expect(ecartAffiche(.inconnu(raison: "moins de 10 min de mesures sur cette fenêtre"), f)
      == EcartAffiche(texte: "inconnu : moins de 10 min de mesures sur cette fenêtre", alerte: false))
  }
}
