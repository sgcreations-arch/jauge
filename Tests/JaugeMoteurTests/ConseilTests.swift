import Testing
@testable import JaugeMoteur

@Suite("Reset gratuit : conseil") struct ConseilTests {
  let remise = instant("2026-12-09T00:00:00Z")
  let jour = 86_400.0
  let tout = Famille.allCases
  let vide = Consommation([])
  var debut: Double { remise - dureeSemaine }
  /// Une semaine qui dépasse : 100 % au jour 5, un reset gratuit, puis 30 de plus — 130 consommés.
  let depasse: [(jour: Double, pct: Double)] = [(0, 0), (1, 20), (2, 40), (3, 60), (4, 80), (5, 100), (5.5, 0), (6.9, 30)]
  /// Une semaine qui dépasse davantage : 160 consommés.
  let depassePlus: [(jour: Double, pct: Double)] = [(0, 0), (1, 20), (2, 40), (3, 60), (4, 80), (5, 100), (5.5, 0), (6.9, 60)]
  /// Une semaine sage : 40 au jour 2, 60 à la fin.
  let sage: [(jour: Double, pct: Double)] = [(0, 0), (2, 40), (6.95, 60)]

  func semaines(_ profils: [[(jour: Double, pct: Double)]]) -> [Semaine] {
    let points = profils.enumerated().flatMap { mesures(semaine: $0.offset + 1, $0.element, remise: remise) }
    return semainesPassees(points, remise: remise, consommation: vide, familles: tout, toleranceFin: 6 * 3600)
  }

  func conseils(_ reserve: [ResetDeclare], niveau: Double = 40, jour j: Double = 2, remise r: Double?? = .none,
                _ passees: [Semaine]) -> [ConseilReset] {
    conseillerResets(reserve, sorte: .complet, niveau: niveau, consomme: niveau, maintenant: debut + j * jour,
                     remise: r ?? remise, passees: passees, consommation: vide, familles: tout,
                     prevision: .proposes, parametres: .proposes)
  }

  func garder(_ c: Conseil?) -> DebutDeSemaine? {
    if case .garder(let d) = c { return d }
    Issue.record("conseil inattendu : \(String(describing: c))")
    return nil
  }

  func utiliser(_ c: Conseil?) -> (vers: Double, gain: Double, avant: Bool)? {
    if case .utiliser(let v, let g, let a) = c { return (v, g, a) }
    Issue.record("conseil inattendu : \(String(describing: c))")
    return nil
  }

  @Test("CN1 — la semaine dépasse : l'utiliser quand la jauge arrive vers 95 %, avec le gain « jusqu'à »")
  func cn1() {
    let r = ResetDeclare(sorte: .complet, expiration: remise + 3 * jour)
    guard let u = utiliser(conseils([r], semaines([depasse, depasse, depasse])).first?.conseil) else { return }
    // 95 % est atteint au jour 4,75 (entre 80 au jour 4 et 100 au jour 5), à la minute près.
    #expect(u.vers >= debut + 4.75 * jour && u.vers < debut + 4.75 * jour + 60)
    #expect(abs(u.gain - 35) < 0.1)
    #expect(u.avant == false)
  }

  @Test("CN2 — il expire avant ce moment : au dernier moment utile, avec le gain à cet instant")
  func cn2() {
    let r = ResetDeclare(sorte: .complet, expiration: debut + 4 * jour)
    guard let u = utiliser(conseils([r], semaines([depasse, depasse, depasse])).first?.conseil) else { return }
    #expect(u.vers == debut + 4 * jour)
    // À l'expiration la jauge est à 80, et il reste 50 à consommer : le reset en rend 50.
    #expect(u.gain == 50)
    #expect(u.avant)
  }

  @Test("CN3 — la semaine ne dépasse pas : « garde-le », ou il expirera sans servir")
  func cn3() {
    let passees = semaines([sage, sage, sage])
    #expect(garder(conseils([ResetDeclare(sorte: .complet, expiration: remise + 3 * jour)], passees).first?.conseil) != nil)
    #expect(conseils([ResetDeclare(sorte: .complet, expiration: remise)], passees).first?.conseil == .expireraSansServir)
  }

  @Test("CN4 — déjà au niveau visé : maintenant")
  func cn4() {
    let r = ResetDeclare(sorte: .complet, expiration: remise + 3 * jour)
    guard let u = utiliser(conseils([r], niveau: 96, semaines([depasse, depasse, depasse])).first?.conseil) else { return }
    #expect(u.vers == debut + 2 * jour)
    #expect(u.gain == 96)
    #expect(u.avant == false)
  }

  @Test("CN5 — le premier à expirer reçoit le conseil, les suivants sont en réserve, l'expiré est dit, l'autre sorte n'y est pas")
  func cn5() {
    let maintenant = debut + 2 * jour
    let expire = ResetDeclare(sorte: .complet, expiration: maintenant)
    let premier = ResetDeclare(sorte: .complet, expiration: remise + 3 * jour)
    let second = ResetDeclare(sorte: .complet, expiration: remise + 10 * jour)
    let fable = ResetDeclare(sorte: .fable, expiration: remise + jour)
    let c = conseils([second, fable, premier, expire], semaines([sage, sage, sage]))
    #expect(c.map(\.reset) == [expire, premier, second])
    #expect(c.first?.conseil == .expire)
    #expect(garder(c.dropFirst().first?.conseil) != nil)
    #expect(c.last?.conseil == .enReserve)
  }

  @Test("CN6 — sans prévision, pas de conseil, et la raison est dite")
  func cn6() {
    let r = ResetDeclare(sorte: .complet, expiration: remise + 3 * jour)
    #expect(conseils([r], []).first?.conseil
      == .impossible(raison: "aucune semaine passée exploitable : il en faut une dont la fin est mesurée ou estimable"))
    #expect(conseils([r], remise: .some(nil), semaines([depasse])).first?.conseil
      == .impossible(raison: "remise à zéro inconnue : aucune date n'est inventée"))
  }

  @Test("CN7 — plus d'une chance sur deux d'atteindre 100 % ; le gain « jusqu'à » est le 9e décile des scénarios")
  func cn7() {
    let r = ResetDeclare(sorte: .complet, expiration: remise + 3 * jour)
    #expect(garder(conseils([r], semaines([depasse, sage])).first?.conseil) != nil)
    // Trois scénarios de même poids : vers 95 %, la semaine sage rend 9, celle qui dépasse 35, et
    // celle qui dépasse davantage 65. La médiane serait 35 ; « jusqu'à » dit 65.
    guard let u = utiliser(conseils([r], semaines([sage, depasse, depassePlus])).first?.conseil) else { return }
    #expect(abs(u.gain - 65) < 0.1)
    #expect(u.vers >= debut + 4.75 * jour && u.vers < debut + 4.75 * jour + 60)
  }

  /// Une semaine qui part vite : 96 % dès le premier jour, puis presque plus rien.
  let rapide: [(jour: Double, pct: Double)] = [(0, 0), (1, 96), (6.9, 100)]

  @Test("CN8 — « garde-le » dit combien de temps il restera valable après la remise, et ce que les semaines passées en disent")
  func cn8() {
    let passees = semaines([sage, sage, rapide])
    // Il expire le jeudi 23:00, 46 h après la remise du mercredi 01:00.
    guard let d = garder(conseils([ResetDeclare(sorte: .complet, expiration: remise + 46 * 3600)], passees).first?.conseil) else { return }
    #expect(d.duree == 46 * 3600)
    #expect(d.semaines == 3)
    // 46 h après leur début, les semaines sages en étaient à 38,3 % ; la rapide à 96,6 %.
    #expect(d.atteintes == 1)
    #expect(abs((d.auPlus ?? 0) - (96 + 4 * 22.0 / (5.9 * 24))) < 1e-9)
    // Valable plus d'une semaine après la remise : toute la semaine suivante compte, pas davantage.
    guard let s = garder(conseils([ResetDeclare(sorte: .complet, expiration: remise + 10 * jour)], passees).first?.conseil) else { return }
    #expect(s.duree == dureeSemaine)
    #expect(s.atteintes == 1)
    #expect(s.auPlus == 100)
  }

  func cinqHeures(_ reserve: [ResetDeclare], niveau: Double?, remise5h: Double?, franchissement: Double?, maintenant: Double) -> [ConseilReset] {
    let depart = niveau.map { Depart(niveau: $0, mesure: PointJauge(t: maintenant - 60, pct: $0, remise: remise5h), estime: false, note: nil) }
    return conseillerCinqHeures(reserve, depart: depart, projection: franchissement.map { .limite($0) } ?? .aucune, maintenant: maintenant)
  }

  @Test("CN9 — la limite de 5 h va être atteinte avant sa remise : un reset Fable la recharge, et seulement lui")
  func cn9() {
    let maintenant = debut + 2 * jour, r5 = maintenant + 2 * 3600
    let fable = ResetDeclare(sorte: .fable, expiration: remise + 90 * jour)
    let complet = ResetDeclare(sorte: .complet, expiration: remise + jour)
    #expect(cinqHeures([complet, fable], niveau: 70, remise5h: r5, franchissement: maintenant + 3600, maintenant: maintenant)
      == [ConseilReset(reset: fable, conseil: .recharger(vers: maintenant + 3600, remise: r5))])
    #expect(cinqHeures([fable], niveau: 30, remise5h: r5, franchissement: nil, maintenant: maintenant).first?.conseil == .limiteNonAtteinte(remise: r5))
    let bientot = ResetDeclare(sorte: .fable, expiration: maintenant + 1800)
    #expect(cinqHeures([fable, bientot], niveau: 70, remise5h: r5, franchissement: maintenant + 3600, maintenant: maintenant)
      == [ConseilReset(reset: bientot, conseil: .expireraSansServir), ConseilReset(reset: fable, conseil: .enReserve)])
  }

  @Test("CN10 — sans mesure de la jauge 5 h ou de sa remise, pas de conseil, et la raison est dite")
  func cn10() {
    let maintenant = debut + 2 * jour
    let fable = ResetDeclare(sorte: .fable, expiration: remise + 90 * jour)
    #expect(cinqHeures([fable], niveau: nil, remise5h: nil, franchissement: nil, maintenant: maintenant).first?.conseil
      == .impossible(raison: "aucune mesure de la jauge 5 h"))
    #expect(cinqHeures([fable], niveau: 30, remise5h: nil, franchissement: nil, maintenant: maintenant).first?.conseil
      == .impossible(raison: "remise de la jauge 5 h inconnue"))
    #expect(cinqHeures([fable], niveau: 30, remise5h: maintenant - 60, franchissement: nil, maintenant: maintenant).first?.conseil
      == .impossible(raison: "la dernière mesure de la jauge 5 h date d'une fenêtre terminée"))
  }
}
