import Foundation
import Testing
@testable import JaugeMoteur

@Suite("Meilleur forfait") struct MeilleurForfaitTests {
  let remise = instant("2026-12-09T00:00:00Z")
  let maintenant = instant("2026-12-07T08:00:00Z")

  // Catalogue inventé : seule la forme est celle de la page des tarifs.
  let petit = Forfait(nom: "Petit", prixMensuel: 10, cinqHeures: .fois(1), semaine: .fois(1), fable: .enCredits)
  let moyen = Forfait(nom: "Moyen", prixMensuel: 50, cinqHeures: .fois(4), semaine: .fois(4), fable: .inclus(part: 0.5))
  let grand = Forfait(nom: "Grand", prixMensuel: 90, cinqHeures: .sansLimite, semaine: .fois(8), fable: .inclus(part: 0.5))
  let gratuit = Forfait(nom: "Gratuit", prixMensuel: 0, cinqHeures: .inconnue, semaine: .inconnue, fable: .absent)
  var catalogue: Catalogue { Catalogue(releveLe: "2026-01-02", source: "page inventée", forfaits: [petit, moyen, grand, gratuit]) }

  /// La k-ième semaine terminée avant la remise.
  func semaine(_ k: Int, _ s: Consomme, fable: Consomme? = nil, coutFable: Double = 0) -> SemaineForfait {
    let fin = remise - Double(k) * dureeSemaine
    return SemaineForfait(debut: fin - dureeSemaine, fin: fin, semaine: s, fable: fable, coutFable: coutFable)
  }

  func fenetre(_ k: Int, _ c: Consomme) -> FenetreForfait {
    let debut = remise - Double(k) * dureeSemaine - 2 * 86_400
    return FenetreForfait(debut: debut, fin: debut + dureeCinqHeures, consomme: c)
  }

  /// Six semaines de 20 points sur Moyen.
  var six: [SemaineForfait] { (1...6).map { semaine($0, .mesure(20)) } }

  func bilan(_ s: [SemaineForfait], _ f: [FenetreForfait] = [], actuel: String? = "Moyen", catalogue c: Catalogue? = nil,
             parametres: ParametresForfait = .proposes) -> BilanForfait? {
    guard case .bilan(let b) = comparerForfaits(c ?? catalogue, actuel: actuel, semaines: s, fenetres: f, maintenant: maintenant,
                                                calendrier: calendrierParis(), parametres: parametres) else { return nil }
    return b
  }

  func comparaison(_ b: BilanForfait?, _ nom: String) -> Comparaison? { b?.comparaisons.first { $0.forfait.nom == nom } }

  @Test("MF1 — chaque limite se rapporte avec sa capacité : une fenêtre de 5 h bloque le petit forfait, jamais celui sans limite de 5 h")
  func mf1() {
    let w = fenetre(2, .mesure(30))
    let b = bilan(six, [w])
    #expect(comparaison(b, "Petit")?.blocages == [Blocage(debut: w.debut, jauge: "cinq_heures", niveau: 120, reconstitue: false)])
    #expect(comparaison(b, "Petit")?.niveauMax == 80)
    #expect(comparaison(b, "Grand")?.blocages == [])
    #expect(comparaison(b, "Grand")?.niveauMax == 10)
    #expect(comparaison(b, "Gratuit")?.nonCompare == "sa limite hebdomadaire n'est pas chiffrée")
    #expect(b?.verdict == .garder)
    // Une fenêtre à 100 % sur le forfait actuel : seul celui sans limite de 5 h passe.
    let pleine = bilan(six, [fenetre(2, .mesure(100))])
    #expect(comparaison(pleine, "Moyen")?.blocages.map(\.jauge) == ["cinq_heures"])
    #expect(comparaison(pleine, "Grand")?.blocages == [])
    #expect(pleine?.verdict == .monter(vers: "Grand", surcout: 40))
  }

  @Test("MF2 — sans blocage, le moins cher l'emporte, avec l'économie ; Fable servi y est une réserve nommée")
  func mf2() {
    let b = bilan(six, [fenetre(2, .mesure(20))])
    #expect(b?.verdict == .descendre(vers: "Petit", economie: 40))
    #expect(comparaison(b, "Petit")?.reserve == nil)
    let avecFable = bilan(Array(six.prefix(5)) + [semaine(6, .mesure(20), fable: .mesure(0), coutFable: 3)])
    #expect(comparaison(avecFable, "Petit")?.reserve == "Fable y serait payé en crédits d'utilisation, coût non estimé")
    #expect(comparaison(avecFable, "Grand")?.reserve == nil)
    #expect(avecFable?.verdict == .descendre(vers: "Petit", economie: 40))
  }

  @Test("MF3 — le forfait actuel bloqué, par la semaine ou par Fable : monter vers celui qui ne bloque pas, avec le surcoût")
  func mf3() {
    let parSemaine = bilan(Array(six.prefix(5)) + [semaine(6, .mesure(100))])
    #expect(comparaison(parSemaine, "Moyen")?.blocages.map(\.jauge) == ["semaine"])
    #expect(parSemaine?.verdict == .monter(vers: "Grand", surcout: 40))
    // Fable : 100 % de la part de Moyen (0,5 × 4) ; Grand en a deux fois plus (0,5 × 8).
    let parFable = bilan(Array(six.prefix(5)) + [semaine(6, .mesure(30), fable: .mesure(100))])
    #expect(comparaison(parFable, "Moyen")?.blocages == [Blocage(debut: semaine(6, .mesure(30)).debut, jauge: "semaine_fable", niveau: 100, reconstitue: false)])
    #expect(comparaison(parFable, "Grand")?.blocages == [])
    #expect(parFable?.verdict == .monter(vers: "Grand", surcout: 40))
  }

  @Test("MF4 — moins de 6 semaines exploitables sur les 3 derniers mois : pas assez de recul ; les inconnues et les plus anciennes ne comptent pas")
  func mf4() {
    let s = (1...5).map { semaine($0, .mesure(20)) } + (6...8).map { semaine($0, .inconnu(raison: "x")) }
      + [semaine(15, .mesure(20)), semaine(16, .mesure(20))]
    let b = bilan(s)
    #expect(b?.verdict == .pasAssezDeRecul(exploitables: 5, requises: 6))
    #expect(b?.semaines == 8)
    #expect(bilan(s, parametres: ParametresForfait(mois: 6, tolerance: 0, minSemaines: 6))?.verdict == .descendre(vers: "Petit", economie: 40))
  }

  @Test("MF5 — le tableau par mois range chaque semaine et chaque fenêtre au mois de son début, et compte les reconstituées à part")
  func mf5() {
    let s = [semaine(6, .reconstitue(20)), semaine(5, .inconnu(raison: "x"))] + (2...4).map { semaine($0, .mesure(20)) }
      + [semaine(1, .mesure(30))]
    let b = bilan(s, [fenetre(1, .mesure(40)), fenetre(2, .inconnu(raison: "y"))])
    #expect(b?.mois.map(\.debut) == [instant("2026-09-30T22:00:00Z"), instant("2026-10-31T23:00:00Z")])
    #expect(b?.mois.map(\.semaines) == [2, 4])
    #expect(b?.mois.map(\.reconstituees) == [1, 0])
    #expect(b?.mois.map(\.inconnues) == [1, 0])
    #expect(b?.mois.map(\.fenetres) == [0, 2])
    #expect(b?.mois.map(\.fenetresInconnues) == [0, 1])
    #expect(b?.mois.last?.lignes == [
      LigneForfait(nom: "Petit", prix: 10, niveauMax: 120, semainesBloquees: 1, fenetresBloquees: 1),
      LigneForfait(nom: "Moyen", prix: 50, niveauMax: 30, semainesBloquees: 0, fenetresBloquees: 0),
      LigneForfait(nom: "Grand", prix: 90, niveauMax: 15, semainesBloquees: 0, fenetresBloquees: 0),
    ])
    #expect(b?.exploitables == 5)
    #expect(b?.reconstituees == 1)
    #expect(b?.fenetres == 2 && b?.fenetresInconnues == 1 && b?.fenetresReconstituees == 0)
  }

  @Test("MF6 — tolérance : un blocage toléré ne disqualifie pas ; si tous bloquent, aucun forfait n'est conseillé")
  func mf6() {
    let s = Array(six.prefix(5)) + [semaine(6, .mesure(30))]
    #expect(bilan(s)?.verdict == .garder)
    #expect(bilan(s, parametres: ParametresForfait(mois: 3, tolerance: 1, minSemaines: 6))?.verdict == .descendre(vers: "Petit", economie: 40))
    let tous = Array(six.prefix(5)) + [semaine(6, .mesure(1000))]
    #expect(bilan(tous)?.verdict == .aucun)
  }

  @Test("MF7 — sans forfait actuel nommé, hors du catalogue, ou sans limite hebdomadaire chiffrée : impossible, et la raison est dite")
  func mf7() {
    let r = { (nom: String?, c: Catalogue) in
      comparerForfaits(c, actuel: nom, semaines: self.six, fenetres: [], maintenant: self.maintenant, calendrier: calendrierParis(),
                       parametres: .proposes)
    }
    #expect(r(nil, catalogue) == .impossible(raison: "aucune mesure ne nomme le forfait actuel"))
    #expect(r("Énorme", catalogue) == .impossible(raison: "le forfait actuel « Énorme » n'est pas dans le catalogue"))
    #expect(r("gratuit", catalogue)
      == .impossible(raison: "la limite hebdomadaire du forfait actuel « Gratuit » n'est pas chiffrée : rien ne s'y rapporte"))
    // Actuel sans limite de 5 h chiffrée : les forfaits qui en ont une ne se comparent pas, les autres si.
    let b = bilan(six, actuel: "Grand")
    #expect(comparaison(b, "Petit")?.nonCompare == "la limite de 5 h du forfait actuel n'est pas chiffrée : ses fenêtres ne s'y rapportent pas")
    #expect(comparaison(b, "Grand")?.nonCompare == nil)
  }

  @Test("MF8 — un blocage dit s'il vient d'une semaine ou d'une fenêtre reconstituée, qui sous-estime (5d)")
  func mf8() {
    let s = Array(six.prefix(5)) + [semaine(6, .reconstitue(30))]
    let b = bilan(s, [fenetre(2, .reconstitue(30)), fenetre(3, .mesure(30))])
    // Rapportées à Petit (×1, contre ×4 pour Moyen) : 30 points deviennent 120 %.
    #expect(comparaison(b, "Petit")?.blocages.map(\.jauge) == ["semaine", "cinq_heures", "cinq_heures"])
    #expect(comparaison(b, "Petit")?.blocages.map(\.reconstitue) == [true, false, true])
  }
}
