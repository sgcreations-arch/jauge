import Testing
@testable import JaugeMoteur

@Suite("Qui consomme") struct QuiConsommeTests {
  let t0 = instant("2026-12-06T15:00:00Z")
  let p = ParametresQuiConsomme.proposes
  let tout = Famille.allCases
  let e = Etalonnage(taux: [.opus: .etalonne(tau: 1e-6, bas: 0.9e-6, haut: 1.1e-6, blocs: 9),
                            .sonnet: .nonEtalonne(raison: "0 bloc(s) où sonnet domine, il en faut 5")],
                     blocs: 9, blocsSansConsommationLocale: 0)

  func r(_ dt: Double, _ session: String, _ cwd: String?, _ cout: Double, modele: String = "claude-opus-5-5") -> ReponseSituee {
    ReponseSituee(t: t0 + dt, modele: modele, session: session, cwd: cwd, cout: cout)
  }

  @Test("QC1 — par session : la part du coût local de [début, fin[, le titre, à défaut le dossier du projet")
  func qc1() {
    let reponses = [r(0, "a", "/u/x/etudes", 6), r(60, "b", "/u/x/rapports", 3), r(120, "c", nil, 1), r(120, "a", "/u/x/etudes", 0),
                    r(600, "b", "/u/x/rapports", 50), r(-1, "a", "/u/x/etudes", 50)]
    let parts = ventiler(reponses, axe: .session, de: t0, a: t0 + 600, projets: projetsDesSessions(reponses),
                         titres: ["a": "Agenda", "b": "  "])
    #expect(parts.map(\.cle) == ["a", "b", "c"])
    #expect(parts.map(\.libelle) == ["Agenda", "rapports", "session sans titre ni projet"])
    #expect(parts.map(\.part) == [0.6, 0.3, 0.1])
    #expect(parts[0].couts == [.opus: 6])
  }

  @Test("QC2 — par projet : le dossier où la session a été lancée, même après un changement de dossier")
  func qc2() {
    let reponses = [r(30, "a", "/u/x/rapports/src", 4), r(0, "a", "/u/x/rapports", 1), r(10, "b", "/u/y/etudes", 2), r(20, "c", nil, 3)]
    let projets = projetsDesSessions(reponses)
    #expect(projets == ["a": "/u/x/rapports", "b": "/u/y/etudes"])
    let parts = ventiler(reponses, axe: .projet, de: t0, a: t0 + 60, projets: projets, titres: [:])
    #expect(parts.map(\.cle) == ["/u/x/rapports", "", "/u/y/etudes"])
    #expect(parts.map(\.libelle) == ["rapports", "projet inconnu", "etudes"])
    #expect(parts.map(\.cout) == [5, 3, 2])
  }

  @Test("QC3 — par modèle : l'identifiant du modèle, ses coûts rangés par famille")
  func qc3() {
    let reponses = [r(0, "a", "/u", 2, modele: "claude-sonnet-5-5"), r(1, "a", "/u", 6), r(2, "b", "/u", 2)]
    let parts = ventiler(reponses, axe: .modele, de: t0, a: t0 + 60, projets: [:], titres: [:])
    #expect(parts.map(\.libelle) == ["claude-opus-5-5", "claude-sonnet-5-5"])
    #expect(parts.map(\.couts) == [[.opus: 8], [.sonnet: 2]])
  }

  @Test("QC4 — les fenêtres : 15 min, aujourd'hui depuis 4 h, la semaine depuis la dernière remise normale")
  func qc4() {
    let paris = calendrierParis()
    // Dimanche 6 décembre 2026, 03:30 à Paris : la journée a commencé samedi à 4 h.
    let m = instant("2026-12-06T02:30:00Z")
    let remise = instant("2026-12-09T00:00:00Z")
    let f = fenetresQuiConsomme(maintenant: m, remiseHebdo: remise, calendrier: paris, heureDebutJour: 4)
    #expect(f == [Fenetre(nom: "15 min", debut: m - 900, fin: m),
                  Fenetre(nom: "aujourd'hui", debut: instant("2026-12-05T03:00:00Z"), fin: m),
                  Fenetre(nom: "cette semaine", debut: remise - dureeSemaine, fin: m)])
    // Une remise annoncée déjà passée ouvre la semaine en cours ; sans remise, les 7 derniers jours.
    #expect(fenetresQuiConsomme(maintenant: remise + 3600, remiseHebdo: remise, calendrier: paris, heureDebutJour: 4)[2].debut == remise)
    #expect(fenetresQuiConsomme(maintenant: m, remiseHebdo: nil, calendrier: paris, heureDebutJour: 4)[2]
      == Fenetre(nom: "7 derniers jours", debut: m - dureeSemaine, fin: m))
  }

  func point(_ dt: Double, _ pct: Double, _ remise: Double? = nil) -> PointJauge { PointJauge(t: t0 + dt, pct: pct, remise: remise) }

  @Test("QC5 — hors de ce Mac : la hausse mesurée moins le local × τ, paire de mesures par paire, durée couverte dite")
  func qc5() {
    // Une remise à zéro tombe dans la fenêtre : la paire qui l'enjambe monte de 6 à 8, mais ne dit
    // pas ce qui a été consommé entre ses deux mesures ; elle est écartée, avec ce que ce Mac y a
    // consommé. Restent 5 + 4 = 9 points, dont ce Mac explique 6.
    let r1 = t0 + 350, r2 = r1 + 18_000
    let points = [point(60, 1, r1), point(300, 6, r1 + 1), point(400, 8, r2), point(840, 12, r2)]
    let local = Consommation([ReponseCoutee(t: t0 + 100, famille: .opus, cout: 6e6), ReponseCoutee(t: t0 + 350, famille: .opus, cout: 50e6)])
    #expect(ecartHorsDeCeMac(points, de: t0, a: t0 + 900, consommation: local, familles: tout, etalonnage: e, parametres: p)
      == .horsDeCeMac(points: 3, couvert: 680))
    let plus = Consommation([ReponseCoutee(t: t0 + 100, famille: .opus, cout: 7.5e6)])
    #expect(ecartHorsDeCeMac(points, de: t0, a: t0 + 900, consommation: plus, familles: tout, etalonnage: e, parametres: p)
      == .dansLaResolution(points: 1.5, couvert: 680))
    let trop = Consommation([ReponseCoutee(t: t0 + 100, famille: .opus, cout: 11e6)])
    #expect(ecartHorsDeCeMac(points, de: t0, a: t0 + 900, consommation: trop, familles: tout, etalonnage: e, parametres: p)
      == .surestime(points: 2, couvert: 680))
  }

  @Test("QC6 — une paire dont la jauge baisse, ou sans remise, est écartée ; sans paire, ou sans étalonnage, inconnu")
  func qc6() {
    let vide = Consommation([])
    let r = t0 + 18_000
    #expect(ecartHorsDeCeMac([point(0, 30, r), point(300, 20, r), point(900, 25, r)], de: t0, a: t0 + 900, consommation: vide,
                             familles: tout, etalonnage: e, parametres: p) == .horsDeCeMac(points: 5, couvert: 600))
    #expect(ecartHorsDeCeMac([point(0, 10), point(600, 12)], de: t0, a: t0 + 900, consommation: vide, familles: tout, etalonnage: e,
                             parametres: p) == .inconnu(raison: "aucune paire de mesures successives dans une même fenêtre de la jauge"))
    #expect(ecartHorsDeCeMac([point(0, 10, r), point(1000, 30, r)], de: t0, a: t0 + 900, consommation: vide, familles: tout,
                             etalonnage: e, parametres: p) == .inconnu(raison: "aucune paire de mesures successives dans une même fenêtre de la jauge"))
    let sonnet = Consommation([ReponseCoutee(t: t0 + 10, famille: .sonnet, cout: 1e6)])
    #expect(ecartHorsDeCeMac([point(0, 10, r), point(900, 12, r)], de: t0, a: t0 + 900, consommation: sonnet, familles: tout,
                             etalonnage: e, parametres: p)
      == .inconnu(raison: "sonnet non étalonnée : 0 bloc(s) où sonnet domine, il en faut 5"))
    #expect(ecartHorsDeCeMac([point(0, 10, r)], de: t0, a: t0 + 900, consommation: vide, familles: tout, etalonnage: nil, parametres: p)
      == .inconnu(raison: "jauge non étalonnée"))
  }

  @Test("QC7 — moins de 10 min de mesures couvertes : inconnu, jamais « dans la résolution » (vu le 11/12/2026)")
  func qc7() {
    // Le cas vu : quatre mesures en 15 s à la relance, hausse nulle, un soupçon de local.
    let r = t0 + 18_000
    let quatre = [point(0, 8, r), point(5.8, 8, r), point(8.6, 8, r), point(14.6, 8, r)]
    let soupcon = Consommation([ReponseCoutee(t: t0 + 3, famille: .opus, cout: 2e4)])
    #expect(ecartHorsDeCeMac(quatre, de: t0, a: t0 + 900, consommation: soupcon, familles: tout, etalonnage: e, parametres: p)
      == .inconnu(raison: "moins de 10 min de mesures sur cette fenêtre"))
    // Le contraire : 10 min tout juste suffisent.
    #expect(ecartHorsDeCeMac([point(0, 8, r), point(600, 8, r)], de: t0, a: t0 + 900, consommation: Consommation([]), familles: tout,
                             etalonnage: e, parametres: p) == .dansLaResolution(points: 0, couvert: 600))
  }
}
