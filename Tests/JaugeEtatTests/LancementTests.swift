import Foundation
import os
import Testing
@testable import JaugeAppli
@testable import JaugeEtat
@testable import JaugeSources

/// Conception 3.3 et 4.3, étape 6c : le lancement à l'ouverture de session se règle dans l'onglet
/// Réglages, seulement quand Jauge tourne depuis `~/Applications`. La panne d'origine : rien ne le
/// règle, et rien ne dit ce que macOS en sait.
@MainActor @Suite("Lancement à l'ouverture de session") struct LancementTests {
  let maison = "/Users/essai"
  var installee: String { "\(maison)/Applications/Jauge.app" }

  /// Un faux macOS : l'état qu'il rend, ce qu'on lui a demandé, et sa réponse à la demande.
  final class FauxMacOS: Sendable {
    let etat: OSAllocatedUnfairLock<EtatLancement>
    let demandes = OSAllocatedUnfairLock(initialState: [Bool]())
    let reponse: @Sendable (Bool) -> (refus: String?, apres: EtatLancement)
    init(_ depart: EtatLancement, reponse: @escaping @Sendable (Bool) -> (refus: String?, apres: EtatLancement)) {
      etat = OSAllocatedUnfairLock(initialState: depart)
      self.reponse = reponse
    }
    var lanceur: Lanceur {
      Lanceur(lire: { self.etat.withLock { $0 } },
              changer: { actif in
                self.demandes.withLock { $0.append(actif) }
                let r = self.reponse(actif)
                self.etat.withLock { $0 = r.apres }
                return r.refus
              })
    }
  }

  /// macOS qui fait ce qu'on lui demande.
  static func docile(_ depart: EtatLancement) -> FauxMacOS { FauxMacOS(depart) { (nil, $0 ? .active : .inactive) } }

  func modele(_ mac: FauxMacOS, journal: OSAllocatedUnfairLock<[String]>) -> Modele {
    Modele(executer: { .refus("essai") }, lanceur: mac.lanceur,
           journaliser: { ligne in journal.withLock { $0.append(ligne) }; return nil })
  }

  @Test("LA1 — depuis ~/Applications, activer passe la demande à macOS, relit l'état et l'écrit au journal (la panne d'origine)")
  func la1() async {
    let mac = Self.docile(.inactive), journal = OSAllocatedUnfairLock(initialState: [String]())
    let m = modele(mac, journal: journal)
    #expect(await m.changerLancement(true, chemin: installee, dossierPersonnel: maison) == nil)
    #expect(mac.demandes.withLock { $0 } == [true])
    #expect(m.lancement == .active)
    #expect(journal.withLock { $0 } == ["Lancement à l'ouverture de session activé"])
    #expect(await m.changerLancement(false, chemin: installee, dossierPersonnel: maison) == nil)
    #expect(m.lancement == .inactive)
    #expect(journal.withLock { $0 }.last == "Lancement à l'ouverture de session désactivé")
  }

  @Test("LA2 — hors de ~/Applications, refusé sans rien demander à macOS ni écrire au journal")
  func la2() async {
    let mac = Self.docile(.inactive), journal = OSAllocatedUnfairLock(initialState: [String]())
    let m = modele(mac, journal: journal)
    for chemin in ["/Users/essai/Developer/jauge/build/Jauge.app", "/Applications/Jauge.app", "/Users/autre/Applications/Jauge.app"] {
      #expect(await m.changerLancement(true, chemin: chemin, dossierPersonnel: maison)
        == "Jauge ne tourne pas depuis ~/Applications : rien n'est demandé à macOS")
    }
    #expect(mac.demandes.withLock { $0 }.isEmpty && journal.withLock { $0 }.isEmpty)
    #expect(m.lancement == nil)
  }

  @Test("LA3 — macOS accepte sans que l'état relu suive : refusé, nommé, rien au journal")
  func la3() async {
    let mac = FauxMacOS(.inactive) { _ in (nil, .inactive) }, journal = OSAllocatedUnfairLock(initialState: [String]())
    let m = modele(mac, journal: journal)
    #expect(await m.changerLancement(true, chemin: installee, dossierPersonnel: maison)
      == "macOS n'a pas pris en compte la demande : lancement activé demandé, relu « désactivé »")
    #expect(m.lancement == .inactive && journal.withLock { $0 }.isEmpty)
    let introuvable = FauxMacOS(.active) { _ in (nil, .introuvable) }
    let m2 = modele(introuvable, journal: journal)
    #expect(await m2.changerLancement(false, chemin: installee, dossierPersonnel: maison)
      == "macOS n'a pas pris en compte la demande : lancement désactivé demandé, relu « appli introuvable »")
    #expect(journal.withLock { $0 }.isEmpty)
  }

  @Test("LA4 — macOS refuse : sa raison est rendue, l'état relu montré, rien au journal")
  func la4() async {
    let mac = FauxMacOS(.inactive) { _ in ("macOS refuse — Operation not permitted", .inactive) }
    let journal = OSAllocatedUnfairLock(initialState: [String]())
    let m = modele(mac, journal: journal)
    #expect(await m.changerLancement(true, chemin: installee, dossierPersonnel: maison) == "macOS refuse — Operation not permitted")
    #expect(m.lancement == .inactive && journal.withLock { $0 }.isEmpty)
  }

  @Test("LA5 — activé mais à approuver : accepté, et le journal dit qu'il reste à approuver")
  func la5() async {
    let mac = FauxMacOS(.inactive) { _ in (nil, .aApprouver) }, journal = OSAllocatedUnfairLock(initialState: [String]())
    let m = modele(mac, journal: journal)
    #expect(await m.changerLancement(true, chemin: installee, dossierPersonnel: maison) == nil)
    #expect(m.lancement == .aApprouver)
    #expect(journal.withLock { $0 } == ["Lancement à l'ouverture de session demandé, à approuver dans les Réglages Système"])
  }

  @Test("LA6 — le journal qui ne s'écrit pas : l'effet reste, une alerte le dit")
  func la6() async {
    let mac = Self.docile(.inactive)
    let m = Modele(executer: { .refus("essai") }, lanceur: mac.lanceur, journaliser: { _ in "disque plein" })
    #expect(await m.changerLancement(true, chemin: installee, dossierPersonnel: maison) == nil)
    #expect(m.lancement == .active)
    #expect(m.alertes == ["journal non écrit : disque plein"])
  }

  @Test("LA7 — l'état est relu à chaque cycle")
  func la7() async {
    let mac = Self.docile(.inactive)
    let m = Modele(executer: { .refus("essai") }, lanceur: mac.lanceur)
    #expect(m.lancement == nil)
    await m.rafraichir()
    #expect(m.lancement == .inactive)
    mac.etat.withLock { $0 = .aApprouver }
    await m.rafraichir()
    #expect(m.lancement == .aApprouver)
  }

  @Test("LA8 — installée : seul ~/Applications/Jauge.app du dossier personnel, chemin normalisé")
  func la8() {
    #expect(estInstallee(chemin: installee, dossierPersonnel: maison))
    #expect(estInstallee(chemin: "/Users/essai/Applications/../Applications/Jauge.app/", dossierPersonnel: maison))
    #expect(!estInstallee(chemin: "/Users/essai/Developer/jauge/build/Jauge.app", dossierPersonnel: maison))
    #expect(!estInstallee(chemin: "/Applications/Jauge.app", dossierPersonnel: maison))
    #expect(!estInstallee(chemin: "/Users/essai/Applications/Jauge-ancienne.app", dossierPersonnel: maison))
  }

  @Test("LA9 — la ligne de l'onglet, pour chaque réponse de macOS, et hors de ~/Applications")
  func la9() {
    let l = { (e: EtatLancement?) in ligneLancement(e, chemin: self.installee, dossierPersonnel: self.maison) }
    #expect(l(nil) == LigneLancement(texte: "Ce que macOS dit du lancement n'est pas encore lu.", probleme: false, active: false,
                                     modifiable: false, boutonReglages: false))
    #expect(l(.active) == LigneLancement(texte: "Jauge s'ouvre à l'ouverture de session.", probleme: false, active: true,
                                         modifiable: true, boutonReglages: false))
    #expect(l(.inactive) == LigneLancement(texte: "Jauge ne s'ouvre pas à l'ouverture de session.", probleme: false, active: false,
                                           modifiable: true, boutonReglages: false))
    #expect(l(.aApprouver) == LigneLancement(texte: "Demandé, mais à approuver dans Réglages Système › Général › Ouverture : Jauge ne s'ouvrira pas d'ici là.",
                                             probleme: true, active: true, modifiable: true, boutonReglages: true))
    #expect(l(.introuvable) == LigneLancement(texte: "macOS ne retrouve pas Jauge pour l'ouverture de session.", probleme: true,
                                              active: false, modifiable: true, boutonReglages: true))
    #expect(l(.inconnu(9)) == LigneLancement(texte: "Réponse de macOS inconnue (9) : l'état du lancement ne se lit pas.", probleme: true,
                                             active: false, modifiable: true, boutonReglages: true))
    let depot = "/Users/essai/Developer/jauge/build/Jauge.app"
    #expect(ligneLancement(.active, chemin: depot, dossierPersonnel: maison)
      == LigneLancement(texte: "Jauge tourne depuis \(depot), pas depuis ~/Applications : installée par outils/installer.sh, elle pourra s'ouvrir avec la session.",
                        probleme: false, active: false, modifiable: false, boutonReglages: false))
  }

  @Test("LA10 — par le vrai moteur : la ligne arrive dans jauge.log ; un journal impossible à écrire le dit")
  func la10() async throws {
    let r = try dossierTemporaire()
    let jauge = r.appending(path: "Jauge")
    try FileManager.default.createDirectory(at: jauge, withIntermediateDirectories: true)
    let e = Emplacements(sources: Chemins(donnees: jauge, transcriptions: r.appending(path: "projects"), appClaude: r.appending(path: "Claude")),
                         dossier: jauge, catalogue: nil)
    #expect(await Moteur(e).journaliser("Lancement à l'ouverture de session activé") == nil)
    let journal = String(decoding: try Data(contentsOf: jauge.appending(path: "jauge.log")), as: UTF8.self)
    #expect(journal.hasSuffix("Lancement à l'ouverture de session activé\n"))
    let bloque = r.appending(path: "Bloque")
    try FileManager.default.createDirectory(at: bloque.appending(path: "jauge.log"), withIntermediateDirectories: true)
    let e2 = Emplacements(sources: e.sources, dossier: bloque, catalogue: nil)
    #expect(await Moteur(e2).journaliser("x") != nil)
  }
}
