import Foundation
import os
import Testing
@testable import JaugeAppli
@testable import JaugeSources

/// Conception 1.2 : l'appli relit ses sources toutes les 60 s, et tout de suite quand un fichier de
/// `mesures/` change. La panne d'origine : une mesure du module attendait jusqu'à une minute.
@Suite("Surveillant des mesures") struct SurveillantTests {
  /// Un Mac inventé dont le dossier de mesures existe depuis un moment. Mesuré le 08/12/2026 :
  /// juste après le départ d'un flux, FSEvents rapporte parfois la création faite l'instant
  /// d'avant (un signal à 0,01 s, sans aucune écriture) ; un test qui le prendrait pour le sien
  /// passerait pour la mauvaise raison. Attendre avant de surveiller l'écarte.
  func dossierJauge() async throws -> (jauge: URL, mesures: URL, jour: URL) {
    let jauge = try dossierTemporaire().appending(path: "Jauge")
    let jour = jauge.appending(path: "mesures/2026-12-08.jsonl")
    try ecrire("{}\n", dans: jour)
    try await Task.sleep(for: .milliseconds(1500))
    return (jauge, jauge.appending(path: "mesures"), jour)
  }

  /// Les signaux reçus, comptés : le test compare avant et après son écriture.
  func surveiller(_ dossier: URL) async throws -> (Surveillant, OSAllocatedUnfairLock<Int>) {
    let compte = OSAllocatedUnfairLock(initialState: 0)
    let s = try #require(Surveillant(dossier: dossier, latence: 0.1) { compte.withLock { $0 += 1 } })
    try await Task.sleep(for: .milliseconds(500))
    return (s, compte)
  }

  /// Vrai si le compte dépasse `n` dans les `secondes` qui viennent.
  func depasse(_ compte: OSAllocatedUnfairLock<Int>, _ n: Int, secondes: Double) async -> Bool {
    let fin = Date().addingTimeInterval(secondes)
    while Date() < fin {
      if compte.withLock({ $0 }) > n { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return compte.withLock { $0 } > n
  }

  func ajouterLigne(_ f: URL) throws {
    let h = try FileHandle(forWritingTo: f)
    try h.seekToEnd()
    try h.write(contentsOf: Data("{}\n".utf8))
    try h.close()
  }

  @Test("SV1 — une ligne ajoutée au fichier de mesures du jour prévient tout de suite (la panne d'origine)")
  func sv1() async throws {
    let d = try await dossierJauge()
    let (s, compte) = try await surveiller(d.mesures)
    let avant = compte.withLock { $0 }
    try ajouterLigne(d.jour)
    #expect(await depasse(compte, avant, secondes: 5))
    withExtendedLifetime(s) {}
  }

  @Test("SV2 — ce que l'appli écrit à côté des mesures ne prévient de rien : un cycle n'en relance pas un autre")
  func sv2() async throws {
    let d = try await dossierJauge()
    let (s, compte) = try await surveiller(d.mesures)
    let avant = compte.withLock { $0 }
    for nom in ["resume.json", "reglages.json", "jauge.log", "jauge.sqlite"] {
      try ecrire("{}", dans: d.jauge.appending(path: nom))
    }
    try await Task.sleep(for: .seconds(2))
    #expect(compte.withLock { $0 } == avant)
    // Témoin : le flux vivait bien, une mesure qui arrive ensuite prévient.
    try ajouterLigne(d.jour)
    #expect(await depasse(compte, avant, secondes: 5))
    withExtendedLifetime(s) {}
  }

  @Test("SV3 — un dossier de mesures absent ne se surveille pas : nil, et le cycle de 60 s reste")
  func sv3() throws {
    let absent = try dossierTemporaire().appending(path: "Jauge/mesures")
    #expect(Surveillant(dossier: absent) {} == nil)
    let fichier = try dossierTemporaire().appending(path: "mesures")
    try ecrire("pas un dossier", dans: fichier)
    #expect(Surveillant(dossier: fichier) {} == nil)
  }

  @Test("EM1 — sans option, l'appli lit et écrit dans le vrai dossier de Jauge")
  func em1() {
    let e = Emplacements.duLancement(["Jauge"], catalogue: nil)
    #expect(e.dossier == Chemins.reels().donnees)
    #expect(e.sources.transcriptions == Chemins.reels().transcriptions)
  }

  @Test("EM2 — --dossier : elle écrit ailleurs et lit toujours les vraies sources ; --racine : un Mac inventé")
  func em2() {
    let e = Emplacements.duLancement(["Jauge", "--dossier", "/tmp/essai-jauge"], catalogue: Data("{}".utf8))
    #expect(e.dossier == URL(filePath: "/tmp/essai-jauge"))
    #expect(e.sources.mesures == Chemins.reels().mesures)
    #expect(e.catalogue == Data("{}".utf8))
    let f = Emplacements.duLancement(["Jauge", "--racine", "/tmp/faux-mac"], catalogue: nil)
    #expect(f.sources.mesures == URL(filePath: "/tmp/faux-mac/Jauge/mesures"))
    #expect(f.sources.transcriptions == URL(filePath: "/tmp/faux-mac/projects"))
    #expect(f.dossier == URL(filePath: "/tmp/faux-mac/Jauge"))
  }
}
