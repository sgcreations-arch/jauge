import Foundation
import JaugeEtat
import JaugeMoteur
import JaugeSources

// Outil de calcul (étapes 3a à 3e), en lecture seule, sur une base déjà relevée par
// jauge-releve : étalonne chaque jauge et vérifie l'étalonnage, puis prévoit chaque jauge
// hebdomadaire, rejoue cette prévision sur les semaines passées, conseille les resets déclarés,
// calcule le budget du jour et le franchissement de la jauge 5 h, détecte les resets utilisés
// sur les trois jauges, compare les forfaits du catalogue, et dit qui consomme.
//   jauge-calcul --base <fichier.sqlite> [--seuil <points>] [--maintenant <date ISO 8601>]
//                [--reset complet|fable:<date ISO 8601 d'expiration>] … [--catalogue <fichier.json>]
//                [--reglages <reglages.json>, au lieu de --reset et --catalogue]
//                [--resume <dossier> : y écrit resume.json, ce qu'affiche le bouton du module]
//                [--menu : imprime aussi le menu de la barre, tel que l'appli le montre]
// Les calculs vivent dans JaugeEtat (calculerEtat), que l'appli lit aussi : l'outil ne fait qu'imprimer.

func argument(_ nom: String) -> String? {
  let a = CommandLine.arguments
  guard let i = a.firstIndex(of: nom), a.indices.contains(i + 1) else { return nil }
  return a[i + 1]
}

func parMillion(_ tau: Double) -> String { String(format: "%.3f", tau * 1e6) }
func pourcent(_ x: Double) -> String { String(format: "%.0f %%", x * 100) }
func pts(_ x: Double) -> String { String(format: "%.1f", x) }
let format = DateFormatter()
format.dateFormat = "EEE dd/MM HH:mm"
format.locale = Locale(identifier: "fr_FR")
format.timeZone = .current
func date(_ t: Double) -> String { format.string(from: Date(timeIntervalSince1970: t)) }
func duree(_ s: Double) -> String {
  let minutes = Int((s / 60).rounded())
  return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
}
func nomAxe(_ a: Axe) -> String {
  switch a {
  case .session: "session"
  case .projet: "projet"
  case .modele: "modèle"
  }
}
func euros(_ x: Double) -> String { String(format: "%.2f €", x) }
let formatMois = DateFormatter()
formatMois.dateFormat = "MMMM yyyy"
formatMois.locale = Locale(identifier: "fr_FR")
formatMois.timeZone = .current
func mois(_ t: Double) -> String { formatMois.string(from: Date(timeIntervalSince1970: t)) }
func libelle(_ v: Verdict) -> String {
  switch v {
  case .pasAssezDeRecul(let n, let r): "pas assez de recul : \(n) semaine(s) exploitable(s) sur la période, il en faut \(r)"
  case .garder: "garder le forfait actuel"
  case .descendre(let vers, let e): "descendre vers \(vers) : −\(euros(e)) par mois"
  case .monter(let vers, let s): "monter vers \(vers) : +\(euros(s)) par mois"
  case .aucun: "aucun forfait du catalogue ne passe la période sans blocage"
  }
}
func nomSorte(_ s: SorteReset) -> String {
  switch s {
  case .complet: "complet"
  case .fable: "Fable"
  }
}
func libelle(_ c: Conseil) -> String {
  switch c {
  case .impossible(let raison): "conseil impossible : \(raison)"
  case .garder(let d):
    "garde-le, la semaine n'atteint pas 100 % ; après la remise, il ne reste valable que \(duree(d.duree))"
      + (d.semaines == 0 ? ", et aucune semaine passée ne dit ce qu'elles donnent"
         // d.semaines > 0 : au moins un niveau a été lu, donc un plus haut existe.
         : " ; à ce stade, sur \(d.semaines) semaine(s) passée(s), au plus \(pts(d.auPlus!)) %, et \(d.atteintes) à \(pts(ParametresReset.proposes.niveauVise)) % ou plus")
  case .expireraSansServir: "il expirera sans servir, la jauge n'atteint pas 100 % avant son expiration"
  case .recharger(let vers, let remise):
    "à utiliser vers le \(date(vers)), quand la limite de 5 h sera atteinte : il évite d'attendre sa remise du \(date(remise))"
  case .limiteNonAtteinte(let remise): "rien à faire, la limite de 5 h n'est pas atteinte avant sa remise du \(date(remise))"
  case .tropTot(let jusqua): "trop tôt pour conseiller : la fenêtre de 5 h a ouvert il y a moins de 30 min, rien n'est projeté avant le \(date(jusqua))"
  case .utiliser(let vers, let gain, let avant):
    "à utiliser vers le \(date(vers)), jusqu'à +\(pts(gain)) points" + (avant ? " — son dernier moment utile, avant qu'il expire" : "")
  case .enReserve: "en réserve, un autre expire avant lui"
  case .expire: "expiré sans servir"
  }
}

guard let cheminBase = argument("--base") else {
  print("Usage : jauge-calcul --base <fichier.sqlite> [--seuil <points>] [--maintenant <date ISO 8601>]")
  exit(2)
}
var parametres = ParametresEtalonnage.proposes
if let texte = argument("--seuil") {
  guard let v = Double(texte), v > 0 else {
    print("Erreur : --seuil illisible : \(texte)")
    exit(2)
  }
  parametres.seuilPoints = v
}
var maintenant = Date().timeIntervalSince1970
if let texte = argument("--maintenant") {
  guard let d = dateISO(texte) else {
    print("Erreur : --maintenant illisible : \(texte)")
    exit(2)
  }
  maintenant = d.timeIntervalSince1970
}
// La réserve déclarée (conception 2.5) : une option par reset, sa sorte puis son expiration.
var resetsDeclares: [ResetDeclare] = []
for (i, a) in CommandLine.arguments.enumerated() where a == "--reset" {
  let texte = CommandLine.arguments.indices.contains(i + 1) ? CommandLine.arguments[i + 1] : ""
  guard let r = resetDeclare(texte) else {
    print("Erreur : --reset illisible : « \(texte) », attendu complet:<date ISO 8601> ou fable:<date ISO 8601>")
    exit(2)
  }
  resetsDeclares.append(r)
}
// Le catalogue des forfaits (conception 2.7) : un fichier, jamais une valeur écrite ici.
var catalogue: Catalogue?
if let chemin = argument("--catalogue") {
  do {
    catalogue = try lireCatalogue(Data(contentsOf: URL(filePath: chemin)))
  } catch let e as ErreurCatalogue {
    print("Erreur : catalogue refusé : \(e.description)")
    exit(2)
  } catch {
    print("Erreur : catalogue illisible : \(chemin)")
    exit(2)
  }
}
// Les réglages de l'appli (conception 1.4) : resets, catalogue, marge, début de journée et mois
// du verdict ensemble, tels que l'appli les lit. Ils excluent --reset et --catalogue.
var reglages: Reglages?
if let chemin = argument("--reglages") {
  guard resetsDeclares.isEmpty, catalogue == nil else {
    print("Erreur : --reglages exclut --reset et --catalogue")
    exit(2)
  }
  do {
    reglages = try lireReglages(Data(contentsOf: URL(filePath: chemin)))
  } catch let e as ErreurReglages {
    print("Erreur : réglages refusés : \(e.description)")
    exit(2)
  } catch {
    print("Erreur : réglages illisibles : \(chemin)")
    exit(2)
  }
}
// resume.json (conception 1.4) : écrit seulement sur demande, dans un dossier qui existe déjà.
// La base, elle, reste en lecture seule.
var dossierResume: URL?
if let chemin = argument("--resume") {
  var estDossier: ObjCBool = false
  guard FileManager.default.fileExists(atPath: chemin, isDirectory: &estDossier), estDossier.boolValue else {
    print("Erreur : --resume : dossier absent : \(chemin)")
    exit(2)
  }
  dossierResume = URL(filePath: chemin)
}
// Cache.ouvrir créerait une base absente, et effacerait une base d'un autre schéma ou qui
// échoue au contrôle d'intégrité : un outil en lecture seule refuse les trois avant d'y toucher.
guard FileManager.default.fileExists(atPath: cheminBase) else {
  print("Erreur : base absente : \(cheminBase)")
  exit(2)
}
do {
  let verif = try Base(chemin: cheminBase)
  let version = try verif.entier("PRAGMA user_version")
  var controle: String?
  try verif.requete("PRAGMA quick_check") { l in if controle == nil { controle = l.texte(0) } }
  guard version == Cache.versionSchema, controle == "ok" else {
    print("Erreur : base refusée, rien n'y est écrit — schéma \(version.map(String.init) ?? "illisible") (attendu \(Cache.versionSchema)), contrôle « \(controle ?? "illisible") » : relancer jauge-releve.")
    exit(1)
  }
  let cache = try Cache.ouvrir(cheminBase)
  var entrees = reglages?.entrees() ?? Entrees(resets: resetsDeclares, catalogue: catalogue)
  entrees.etalonnage = parametres
  let etat = try calculerEtat(cache, entrees: entrees, maintenant: maintenant, calendrier: .current)
  print("Réponses : \(etat.reponses) ; écritures en cache non réparties : \(etat.ecrituresNonReparties)")
  print("Taux en points de jauge par million d'unités de coût, fourchette du 1er au 3e quartile ; blocs de \(String(format: "%g", parametres.seuilPoints)) points ou plus.")
  for j in etat.etalonnages {
    print("== \(j.cle) : \(j.points) points, \(j.transitions) transitions, \(j.blocs) blocs")
    guard let e = j.etalonnage, let v = j.verification else {
      print("   périmètre inconnu : jauge non étalonnée")
      continue
    }
    print("   blocs sans consommation locale : \(e.blocsSansConsommationLocale)")
    for f in j.perimetre {
      switch e.taux[f] {
      case .etalonne(let tau, let bas, let haut, let n)?:
        print("   \(f.rawValue) : τ = \(parMillion(tau)) [\(parMillion(bas)) – \(parMillion(haut))] sur \(n) blocs")
      case .nonEtalonne(let raison)?:
        print("   \(f.rawValue) : non étalonnée — \(raison)")
      case nil:
        print("   \(f.rawValue) : sans étalonnage")
      }
    }
    // Deux tiers des blocs pour apprendre, le dernier tiers pour juger : il faut donc au moins
    // 8 blocs pour que l'apprentissage en ait 5. En deçà, la ligne dit pourquoi rien n'est jugé.
    let absolus = v.ecarts.map(abs).sorted()
    if absolus.isEmpty {
      print("   vérification impossible : \(j.blocs - v.blocsVerifies) bloc(s) d'apprentissage, \(v.blocsVerifies) de vérification, \(v.nonPredits) non prédit(s) ; l'apprentissage demande \(parametres.minBlocs) blocs où une famille domine")
    } else {
      let median = absolus[absolus.count / 2]
      let proches = Double(absolus.filter { $0 <= 0.5 }.count) / Double(absolus.count)
      print("   vérification sur les \(v.blocsVerifies) blocs les plus récents : écart médian \(pourcent(median)), \(pourcent(proches)) à ±50 %, \(v.nonPredits) non prédit(s)")
    }
  }

  print("")
  print("Prévision au \(date(maintenant)) (heure de ce Mac).")
  for h in etat.semaines {
    print("== \(h.cle) : \(h.mesures) mesures (module et relevés de l'app)")
    guard let eh = h.etat else {
      print("   aucune mesure")
      continue
    }
    print("   départ : \(pts(eh.depart.niveau)) % (mesure du \(date(eh.depart.mesure.t)))" + (eh.depart.note.map { " — \($0)" } ?? ""))
    print("   consommé cette semaine : \(pts(eh.consomme)) ; remise à zéro : " + (eh.remise.map(date) ?? "inconnue"))
    for p in h.passees {
      let w = p.semaine
      let fin = p.fin.map { "fin \(pts($0))" } ?? "fin inconnue"
      let rythme = w.rythme.map { "rythme \(parMillion($0)) pt/M" } ?? "sans consommation locale"
      print("   semaine du \(date(w.debut)) : \(w.reperes.count - 1) mesure(s), fin \(w.finConnue.libelle), \(fin), \(rythme)")
    }
    switch eh.prevision {
    case .impossible(let raison):
      print("   prévision impossible : \(raison)")
    case .prevue(let p):
      print("   fin de semaine : \(pts(p.bas)) / \(pts(p.median)) / \(pts(p.haut)) % (10, 50, 90 %) ; 100 % atteint : \(pourcent(p.probabilite100))"
            + (p.franchissement.map { ", vers \(date($0))" } ?? ""))
      print("   sur \(p.semaines) semaine(s), dont \(p.semainesFinEstimee) à fin estimée" + (p.peuDHistorique ? " — peu d'historique" : ""))
    }
    if h.rejeux.isEmpty {
      print("   rejeu impossible : il faut deux semaines exploitables")
    } else {
      let rejeux = h.rejeux
      let ecarts = rejeux.map { abs($0.prevue.median - $0.reel) }.sorted()
      let dedans = Double(rejeux.filter { $0.reel >= $0.prevue.bas && $0.reel <= $0.prevue.haut }.count) / Double(rejeux.count)
      print("   rejeu : \(rejeux.count) prévision(s) sur \(Set(rejeux.map(\.semaine)).count) semaine(s), écart médian \(pts(ecarts[ecarts.count / 2])) points, fin réelle entre 10 et 90 % : \(pourcent(dedans))")
    }
    for c in h.conseils {
      print("   reset \(nomSorte(c.reset.sorte)) déclaré, expire le \(date(c.reset.expiration)) : \(libelle(c.conseil))")
    }
    guard let bj = h.budget else {
      print("   budget du jour : impossible sans remise à zéro à venir")
      continue
    }
    let b = bj.budget
    print("   budget du jour : \(pts(b.resteAujourdhui)) points sur \(pts(b.disponible)) disponibles"
          + (b.heures.map { String(format: ", soit %.1f h d'usage actif", $0) } ?? "")
          + (b.noteHeures.map { " ; \($0)" } ?? "")
          + (b.sansContrainte ? " — aucune contrainte cette semaine" : "")
          + (bj.profilsPlats ? " ; profils plats, faute de consommation locale" : ""))
  }
  for sorte in etat.resetsSansJauge {
    print("== reset \(nomSorte(sorte)) déclaré : jauge \(sorte.jauge) jamais mesurée, pas de conseil hebdomadaire")
  }
  if let c = etat.cinqHeures {
    if let d = c.depart {
      let suite: String
      switch c.projection {
      case .limite(let x)?: suite = "au rythme de la dernière demi-heure, 100 % vers \(date(x))"
      case .tropTot(let jusqua)?: suite = "trop tôt pour projeter : la fenêtre a ouvert il y a moins de 30 min, rien n'est projeté avant le \(date(jusqua))"
      case .aucune?, nil: suite = "pas de 100 % avant la remise à zéro au rythme de la dernière demi-heure"
      }
      print("== cinq_heures : \(pts(d.niveau)) %" + (d.mesure.remise.map { ", remise à zéro \(date($0))" } ?? "") + (d.note.map { " — \($0)" } ?? "") + " ; " + suite)
    } else {
      print("== cinq_heures : aucune mesure du module")
    }
    for x in c.conseils {
      print("   reset Fable déclaré, expire le \(date(x.reset.expiration)), pour la limite de 5 h : \(libelle(x.conseil))")
    }
  }

  print("")
  print("Resets utilisés : baisses d'au moins \(pts(entrees.reset.baisseMin)) points hors d'une remise normale, regroupées quand elles ont lieu au même moment.")
  for dj in etat.detections {
    guard let d = dj.detection else {
      print("== \(dj.cle) : jamais mesurée")
      continue
    }
    print("== \(dj.cle) : \(d.baissesNormales) baisse(s) à une remise normale, \(d.baisses.count) hors remise"
          + (d.nonJugees > 0 ? ", \(d.nonJugees) non jugée(s) faute de remise connue" : ""))
  }
  if etat.resetsUtilises.isEmpty { print("   aucun reset utilisé") }
  if let marque = entrees.detecteJusqua, etat.retraits.count < etat.resetsUtilises.count {
    print("   \(etat.resetsUtilises.count - etat.retraits.count) reset(s) utilisé(s) finissant avant le \(date(marque)), déjà appliqué(s) à la réserve ou antérieur(s) à elle")
  }
  for r in etat.retraits {
    let sorte: String
    switch r.reset.attribution {
    case .sorte(let s): sorte = "reset \(nomSorte(s))"
    case .indeterminee(let raison): sorte = "reset de sorte indéterminée (\(raison))"
    }
    print("   \(sorte), entre le \(date(r.reset.debut)) et le \(date(r.reset.fin)) ; "
          + (r.retire.map { "retirerait le reset déclaré qui expire le \(date($0.expiration))" } ?? "aucun reset déclaré n'est retiré"))
    for b in r.reset.baisses {
      let hypothese: String
      switch b.hypothese {
      case .confirmee: hypothese = "remise normale inchangée"
      case .infirmee(let avant, let apres): hypothese = "remise normale déplacée du \(date(avant)) au \(date(apres))"
      case .nonVerifiable(let raison): hypothese = "hypothèse non vérifiable, \(raison)"
      }
      print("     \(b.cle) : \(pts(b.avant.pct)) → \(pts(b.apres.pct)) % — \(hypothese)")
    }
  }

  print("")
  if let catalogue = etat.catalogue {
    print("Meilleur forfait au \(date(maintenant)) : catalogue relevé le \(catalogue.releveLe) — \(catalogue.source).")
  }
  switch etat.forfait {
  case .sansCatalogue:
    print("Meilleur forfait : aucun catalogue donné (--catalogue <fichier.json>), rien n'est comparé.")
  case .sansRemise:
    print("   comparaison impossible : la remise à zéro de la jauge semaine est inconnue, les semaines ne s'alignent sur rien")
  case .compare(.impossible(let raison)):
    print("   comparaison impossible : \(raison)")
  case .compare(.bilan(let b)):
    print("   forfait actuel : \(b.actuel.nom), \(euros(b.actuel.prixMensuel)) par mois")
    print("   période du verdict : depuis le \(date(b.debutPeriode)) ; \(b.semaines) semaine(s) terminée(s), \(b.exploitables) exploitable(s), dont \(b.reconstituees) reconstituée(s) ; \(b.fenetres) fenêtre(s) de 5 h, dont \(b.fenetresReconstituees) reconstituée(s) et \(b.fenetresInconnues) inconnue(s)")
    for c in b.comparaisons {
      if let raison = c.nonCompare {
        print("== \(c.forfait.nom) : non comparé — \(raison)")
        continue
      }
      let bs = c.blocages.filter { $0.jauge != "cinq_heures" }, bf = c.blocages.filter { $0.jauge == "cinq_heures" }
      print("== \(c.forfait.nom), \(euros(c.forfait.prixMensuel)) par mois : semaine au plus \(c.niveauMax.map { pts($0) + " %" } ?? "— (sans limite, ou aucune semaine connue)") ; \(bs.count) semaine(s) et \(bf.count) fenêtre(s) de 5 h bloquée(s)"
            + (c.reserve.map { " — réserve : \($0)" } ?? ""))
      for x in bs { print("   \(x.jauge) : semaine du \(date(x.debut)), \(pts(x.niveau)) %") }
      for x in bf.suffix(3) { print("   fenêtre de 5 h du \(date(x.debut)), \(pts(x.niveau)) %") }
      if bf.count > 3 { print("   … et \(bf.count - 3) fenêtre(s) bloquée(s) plus ancienne(s)") }
    }
    print("   Par mois : semaines (reconstituées, inconnues) ; fenêtres de 5 h (inconnues) ; pour chaque forfait, semaine au plus, semaines / fenêtres bloquées.")
    for m in b.mois {
      print("   \(mois(m.debut)) : \(m.semaines) semaine(s) (\(m.reconstituees), \(m.inconnues)) ; \(m.fenetres) fenêtre(s) (\(m.fenetresInconnues)) — "
            + m.lignes.map { "\($0.nom) \($0.niveauMax.map { pts($0) + " %" } ?? "—") \($0.semainesBloquees) / \($0.fenetresBloquees)" }.joined(separator: " · "))
    }
    let cible: String? = switch b.verdict {
    case .descendre(let vers, _), .monter(let vers, _): vers
    default: nil
    }
    let reserve = b.comparaisons.first { $0.forfait.nom == cible }?.reserve
    print("   verdict : \(libelle(b.verdict))" + (reserve.map { " — réserve : \($0)" } ?? ""))
  }
  print("")
  print("Qui consomme au \(date(maintenant)) : part du coût local de ce Mac, points estimés (≈) pour chaque jauge étalonnée.")
  for q in etat.quiConsomme {
    print("== \(q.fenetre.nom), depuis le \(date(q.fenetre.debut)) : \(String(format: "%.2f", q.coutLocal / 1e6)) M d'unités de coût local")
    print("   points : " + q.points.map { p -> String in
      switch p.estimation {
      case .points(let x): "\(p.cle) ≈ \(pts(x))"
      case .inconnue(let raison): "\(p.cle) inconnus — \(raison)"
      }
    }.joined(separator: " ; "))
    for a in q.axes {
      guard !a.parts.isEmpty else {
        print("   par \(nomAxe(a.axe)) : aucune consommation locale")
        continue
      }
      print("   par \(nomAxe(a.axe)) (\(a.parts.count)) :")
      for pe in a.parts.prefix(8) {
        let points = pe.points.map { j -> String in
          switch j.estimation {
          case .points(let x): "≈ \(pts(x)) pt \(j.cle)"
          case .inconnue(let raison): "points \(j.cle) inconnus — \(raison)"
          }
        }
        print("     \(pourcent(pe.part.part)) \(pe.part.libelle)" + (points.isEmpty ? "" : " — " + points.joined(separator: ", ")))
      }
      if a.parts.count > 8 {
        let reste = a.parts.dropFirst(8)
        print("     … et \(reste.count) autre(s), \(pourcent(reste.reduce(0.0) { $0 + $1.part.part }))")
      }
    }
    for h in q.horsDeCeMac {
      let ligne: String
      switch h.ecart {
      case .horsDeCeMac(let x, let couvert): ligne = "+\(pts(x)) points, sur \(duree(couvert)) de mesures"
      case .surestime(let x, let couvert): ligne = "τ surestime le local de \(pts(x)) points, sur \(duree(couvert)) de mesures"
      case .dansLaResolution(let x, let couvert): ligne = "dans la résolution de la jauge (\(pts(x)) point), sur \(duree(couvert)) de mesures"
      case .inconnu(let raison): ligne = "inconnu — \(raison)"
      }
      print("   hors de ce Mac (\(h.cle)) : \(ligne)")
    }
  }
  if CommandLine.arguments.contains("--menu") {
    let m = menu(de: etat, fuseau: .current)
    print("")
    print("Menu de la barre : \(m.barre) [\(m.teinteBarre.rawValue)] ; \(m.source)")
    for j in m.jauges {
      print("   \(j.titre) : \(j.valeur) [\(j.teinte.rawValue)] — \(j.detail)" + (j.remise.map { " ; \($0)" } ?? ""))
    }
    print("   Aujourd'hui : \(m.aujourdhui)")
    for r in m.resets { print("   \(r)") }
    print("   \(m.forfait)")
    print("   \(titreEnCeMoment) :")
    for l in m.enCeMoment { print("     \(l.libelle)" + (l.valeur.isEmpty ? "" : " : \(l.valeur)")) }
  }
  if let dossierResume {
    print("")
    if let r = resume(de: etat) {
      try enregistrerResume(r, dossier: dossierResume)
      let texte = String(decoding: try ecrireResume(r), as: UTF8.self).trimmingCharacters(in: .newlines)
      print("Résumé écrit dans \(dossierResume.appending(path: "resume.json").path) : \(texte)")
    } else {
      print("Résumé non écrit : la jauge de la semaine n'a jamais été mesurée.")
    }
  }
} catch {
  print("Erreur : \(error)")
  exit(1)
}
