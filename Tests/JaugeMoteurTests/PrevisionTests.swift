import Testing
@testable import JaugeMoteur

@Suite("Prévision de fin de semaine") struct PrevisionTests {
  let remise = instant("2026-12-08T23:59:59Z")
  let jour = 86_400.0
  let tout = Famille.allCases
  let vide = Consommation([])
  var debut: Double { remise - dureeSemaine }

  func passees(_ p: [PointJauge], _ c: Consommation? = nil) -> [Semaine] {
    semainesPassees(p, remise: remise, consommation: c ?? vide, familles: tout, toleranceFin: 6 * 3600)
  }

  func prevoir(_ niveau: Double, jour j: Double, _ s: [Semaine], consomme: Double? = nil, c: Consommation? = nil) -> ResultatPrevision {
    prevoirSemaine(niveau: niveau, consomme: consomme ?? niveau, maintenant: debut + j * jour, remise: remise, passees: s,
                   consommation: c ?? vide, familles: tout, parametres: .proposes)
  }

  @Test("PR1 — la prévision s'appuie sur ce que les semaines passées ont mesuré, pas sur ce que ce Mac en a vu")
  func pr1() {
    // Une semaine passée de 30 % au jour 3 à 60 % à la fin, sans rien consommé sur ce Mac.
    let r = prevoir(30, jour: 3, passees(mesures(semaine: 1, [(3, 30), (6.95, 60)], remise: remise)))
    guard case .prevue(let p) = r else { Issue.record("\(r)"); return }
    #expect(p.median == 60)
    #expect(p.probabilite100 == 0)
    #expect(p.franchissement == nil)
    #expect(p.semaines == 1)
  }

  @Test("PR2 — sans remise à zéro, ou une fois passée, pas de prévision, et la raison est dite")
  func pr2() {
    let s = passees(mesures(semaine: 1, [(3, 30), (6.95, 60)], remise: remise))
    #expect(prevoirSemaine(niveau: 30, consomme: 30, maintenant: debut + 3 * jour, remise: nil, passees: s, consommation: vide,
                           familles: tout, parametres: .proposes) == .impossible(raison: "remise à zéro inconnue : aucune date n'est inventée"))
    #expect(prevoirSemaine(niveau: 30, consomme: 30, maintenant: remise + 1, remise: remise, passees: s, consommation: vide,
                           familles: tout, parametres: .proposes) == .impossible(raison: "la remise à zéro est passée depuis la dernière mesure"))
  }

  @Test("PR3 — une semaine dont la fin est inconnue ne sert pas ; sans autre, pas de prévision")
  func pr3() {
    let s = passees(mesures(semaine: 1, [(1, 5)], remise: remise))
    #expect(s.first?.finConnue == .inconnue)
    #expect(prevoir(10, jour: 3, s) == .impossible(raison: "aucune semaine passée exploitable : il en faut une dont la fin est mesurée ou estimable"))
  }

  @Test("PR4 — chaque semaine pèse par sa ressemblance, et son reste est mis au rythme de celle-ci")
  func pr4() {
    // A : 10 au jour 2 comme maintenant, finit à 40. B : 40 au jour 2, finit à 60 : poids 11/41,
    // rythme √(11/41) ; son issue est 10 + 20 × √(11/41).
    let s = passees(mesures(semaine: 1, [(2, 10), (6.95, 40)], remise: remise) + mesures(semaine: 2, [(2, 40), (6.95, 60)], remise: remise))
    guard case .prevue(let p) = prevoir(10, jour: 2, s) else { Issue.record("pas de prévision"); return }
    #expect(p.median == 40)
    #expect(abs(p.bas - (10 + 20 * (11.0 / 41).squareRoot())) < 1e-9)
    #expect(p.haut == 40)
    #expect(p.semaines == 2)
  }

  @Test("PR5 — 100 % atteint : la probabilité, et l'instant où la semaine qui l'atteint y arrivait")
  func pr5() {
    let s = passees(mesures(semaine: 1, [(3, 50), (5, 100), (6.95, 100)], remise: remise))
    guard case .prevue(let p) = prevoir(50, jour: 3, s), let f = p.franchissement else { Issue.record("pas de franchissement"); return }
    #expect(p.probabilite100 == 1)
    #expect(f - (debut + 5 * jour) >= 0)
    #expect(f - (debut + 5 * jour) <= 60)
  }

  @Test("PR6 — l'instant n'est donné que si la probabilité dépasse 50 %")
  func pr6() {
    let s = passees(mesures(semaine: 1, [(3, 50), (6.95, 100)], remise: remise) + mesures(semaine: 2, [(3, 50), (6.95, 60)], remise: remise))
    guard case .prevue(let p) = prevoir(50, jour: 3, s) else { Issue.record("pas de prévision"); return }
    #expect(p.probabilite100 == 0.5)
    #expect(p.franchissement == nil)
  }

  @Test("PR7 — « peu d'historique » ne compte que les semaines dont la fin est mesurée")
  func pr7() {
    let mesurees = (1...3).flatMap { mesures(semaine: $0, [(2, 10), (6.95, 20)], remise: remise) }
    guard case .prevue(let a) = prevoir(10, jour: 2, passees(mesurees)) else { Issue.record("pas de prévision"); return }
    #expect(a.peuDHistorique == false)
    // Deux des trois finissent loin de leur dernière mesure, prolongées au rythme de la semaine.
    let c = Consommation((2...3).map { ReponseCoutee(t: remise - Double($0 + 1) * dureeSemaine + jour, famille: .opus, cout: 5) })
    let melange = mesures(semaine: 1, [(2, 10), (6.95, 20)], remise: remise) + (2...3).flatMap { mesures(semaine: $0, [(2, 10)], remise: remise) }
    guard case .prevue(let b) = prevoir(10, jour: 2, passees(melange, c), c: c) else { Issue.record("pas de prévision"); return }
    #expect(b.semaines == 3)
    #expect(b.semainesFinEstimee == 2)
    #expect(b.peuDHistorique)
  }

  @Test("PR8 — le rythme relatif est borné entre 0,5 et 2")
  func pr8() {
    // Cette semaine a déjà consommé 99 quand la semaine passée n'avait rien consommé au même moment.
    let s = passees(mesures(semaine: 1, [(6.95, 10)], remise: remise))
    guard case .prevue(let p) = prevoir(50, jour: 0, s, consomme: 99) else { Issue.record("pas de prévision"); return }
    #expect(p.median == 70)
  }
}
