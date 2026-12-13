import Foundation
import JaugeMoteur
import JaugeSources

/// Ce que les calculs demandent en plus des sources : les resets déclarés et le catalogue
/// (réglages choisis), et les paramètres de chaque calcul.
public struct Entrees: Sendable {
  public var resets: [ResetDeclare]
  public var catalogue: Catalogue?
  public var etalonnage: ParametresEtalonnage
  public var prevision: ParametresPrevision
  public var budget: ParametresBudget
  public var reset: ParametresReset
  public var forfait: ParametresForfait
  public var quiConsomme: ParametresQuiConsomme
  /// Jusqu'où les resets utilisés ont déjà été appliqués à la réserve ; nil : aucun ne l'a été.
  public var detecteJusqua: Double?

  /// Les paramètres proposés de chaque calcul ; resets et catalogue sont toujours donnés.
  public init(resets: [ResetDeclare], catalogue: Catalogue?) {
    self.resets = resets
    self.catalogue = catalogue
    etalonnage = .proposes
    prevision = .proposes
    budget = .proposes
    reset = .proposes
    forfait = .proposes
    quiConsomme = .proposes
    detecteJusqua = nil
  }
}

/// L'étalonnage d'une jauge (2.2) et sa vérification.
public struct EtalonnageJauge: Sendable {
  public let cle: String
  /// Vide quand le périmètre de la jauge est inconnu : elle n'est alors pas étalonnée.
  public let perimetre: [Famille]
  public let points: Int
  public let transitions: Int
  public let blocs: Int
  public let etalonnage: Etalonnage?
  public let verification: Verification?
}

/// Une semaine passée et son consommé à sa fin, nil s'il ne se lit pas.
public struct SemainePassee: Sendable {
  public let semaine: Semaine
  public let fin: Double?
}

public struct BudgetJour: Sendable {
  public let budget: Budget
  /// Les profils de la semaine sont plats, faute de consommation locale.
  public let profilsPlats: Bool
}

/// Une jauge hebdomadaire : prévision (2.3), rejeu, conseils de reset (2.5), budget du jour (2.4).
public struct JaugeHebdo: Sendable {
  public let cle: String
  public let perimetre: [Famille]
  /// Mesures du module et relevés de l'app.
  public let mesures: Int
  /// nil sans aucune mesure.
  public let etat: EtatHebdo?
  /// Les semaines passées de `etat`, de la plus ancienne à la plus récente.
  public let passees: [SemainePassee]
  public let rejeux: [Rejeu]
  public let conseils: [ConseilReset]
  /// nil sans remise à zéro à venir.
  public let budget: BudgetJour?
  /// Les mesures de la semaine en cours, pour la courbe de l'onglet Semaine (3.2) ; vide sans
  /// remise à zéro à venir.
  public var pointsSemaine: [PointJauge] = []
  /// Les journées de la semaine en cours ; vide sans remise à zéro à venir.
  public var jours: [JourSemaine] = []
}

/// La jauge 5 h, lue dans les mesures du module seules.
public struct CinqHeures: Sendable {
  public let depart: Depart?
  /// nil sans point de départ.
  public let projection: ProjectionCinqHeures?
  public let conseils: [ConseilReset]
}

/// La détection des baisses hors remise sur une jauge ; nil si la jauge n'a jamais été mesurée.
public struct DetectionJauge: Sendable {
  public let cle: String
  public let detection: Detection?
}

public enum EtatForfait: Sendable {
  case sansCatalogue
  /// La remise à zéro de la jauge semaine est inconnue : les semaines ne s'alignent sur rien.
  case sansRemise
  case compare(ResultatForfait)
}

/// Les points d'une jauge pour une consommation donnée.
public struct PointsJauge: Sendable {
  public let cle: String
  public let estimation: Estimation
}

public struct PartEstimee: Sendable {
  public let part: Part
  /// Pour chaque jauge étalonnée dont la fenêtre compte des points.
  public let points: [PointsJauge]
}

public struct PartsAxe: Sendable {
  public let axe: Axe
  public let parts: [PartEstimee]
}

public struct EcartJauge: Sendable {
  public let cle: String
  public let ecart: Ecart
}

/// Qui consomme sur une fenêtre (2.6).
public struct ConsommationFenetre: Sendable {
  public let fenetre: Fenetre
  /// Le coût local de la fenêtre, toutes familles.
  public let coutLocal: Double
  public let points: [PointsJauge]
  public let axes: [PartsAxe]
  public let horsDeCeMac: [EcartJauge]
}

/// Tout ce que les calculs disent à un instant : ce que l'outil imprime et ce que l'appli
/// affiche, calculé une seule fois.
public struct Etat: Sendable {
  public let maintenant: Double
  public let reponses: Int
  public let ecrituresNonReparties: Int
  public let etalonnages: [EtalonnageJauge]
  public let semaines: [JaugeHebdo]
  /// Les sortes de reset déclarées dont la jauge n'a jamais été mesurée.
  public let resetsSansJauge: [SorteReset]
  /// nil si la jauge 5 h n'a jamais été mesurée.
  public let cinqHeures: CinqHeures?
  public let detections: [DetectionJauge]
  public let resetsUtilises: [ResetUtilise]
  public let retraits: [Retrait]
  public let catalogue: Catalogue?
  public let forfait: EtatForfait
  public let quiConsomme: [ConsommationFenetre]
  /// L'instant de la dernière réponse lue dans les transcriptions ; nil sans aucune (6a, mesure perdue).
  public var derniereReponse: Double? = nil

  public func semaine(_ cle: String) -> JaugeHebdo? { semaines.first { $0.cle == cle } }
}

/// Calcule l'état à `maintenant`, en lecture seule sur le cache.
public func calculerEtat(_ cache: Cache, entrees e: Entrees, maintenant: Double, calendrier: Calendar) throws -> Etat {
  let (situees, nonReparties) = try cache.reponsesSituees()
  let reponses = situees.map(\.coutee)
  let consommation = Consommation(reponses)
  let cles = try cache.clesJauge()

  var etalonnages: [String: Etalonnage] = [:]
  var lignes: [EtalonnageJauge] = []
  for cle in cles {
    let perimetre = familles(pourJauge: cle)
    let points = try cache.pointsJauge(cle: cle)
    let tr = transitions(points, toleranceRemise: e.etalonnage.toleranceRemise)
    let bs = blocs(tr, consommation: consommation, seuilPoints: e.etalonnage.seuilPoints)
    guard !perimetre.isEmpty else {
      lignes.append(EtalonnageJauge(cle: cle, perimetre: [], points: points.count, transitions: tr.count, blocs: bs.count,
                                    etalonnage: nil, verification: nil))
      continue
    }
    let et = etalonner(bs, familles: perimetre, parametres: e.etalonnage)
    etalonnages[cle] = et
    // Deux tiers des blocs pour apprendre, le dernier tiers pour juger.
    let v = verifierEtalonnage(bs, familles: perimetre, parametres: e.etalonnage, partApprentissage: 2.0 / 3.0)
    lignes.append(EtalonnageJauge(cle: cle, perimetre: perimetre, points: points.count, transitions: tr.count, blocs: bs.count,
                                  etalonnage: et, verification: v))
  }

  var remiseHebdo: Double?
  var remises: [String: Double] = [:], pointsPar: [String: [PointJauge]] = [:]
  var hebdos: [JaugeHebdo] = []
  for cle in cles where cle.hasPrefix("semaine") {
    let perimetre = familles(pourJauge: cle)
    guard !perimetre.isEmpty else { continue }
    let points = try cache.pointsJauge(cle: cle) + (try cache.relevesJauge(cle: cle))
    pointsPar[cle] = points
    guard let etat = etatHebdo(points, maintenant: maintenant, consommation: consommation, familles: perimetre,
                               etalonnage: etalonnages[cle], parametres: e.prevision) else {
      hebdos.append(JaugeHebdo(cle: cle, perimetre: perimetre, mesures: points.count, etat: nil, passees: [], rejeux: [],
                               conseils: [], budget: nil))
      continue
    }
    let passees = etat.passees.sorted(by: { $0.debut < $1.debut }).map {
      SemainePassee(semaine: $0, fin: $0.consomme(a: $0.fin, consommation: consommation, familles: perimetre))
    }
    let rejeux = rejouer(etat.passees, consommation: consommation, familles: perimetre, parametres: e.prevision)
    if cle == "semaine" { remiseHebdo = etat.remise }
    remises[cle] = etat.remise
    var conseils: [ConseilReset] = []
    for sorte in SorteReset.allCases where sorte.jauge == cle {
      conseils += conseillerResets(e.resets, sorte: sorte, niveau: etat.depart.niveau, consomme: etat.consomme,
                                   maintenant: maintenant, remise: etat.remise, passees: etat.passees, consommation: consommation,
                                   familles: perimetre, prevision: e.prevision, parametres: e.reset)
    }
    var budget: BudgetJour?
    if let remise = etat.remise, maintenant < remise {
      let debutSemaine = remise - dureeSemaine
      let debutProfil = debutSemaine - Double(e.budget.semainesProfil) * dureeSemaine
      let profil = profils(consommation, familles: perimetre, de: debutProfil, a: debutSemaine, calendrier: calendrier,
                           heureDebutJour: e.budget.heureDebutJour)
      var pph: Double?, noteHeures: String?
      if let et = etalonnages[cle] {
        switch pointsParHeureActive(consommation, familles: perimetre, de: debutProfil, a: debutSemaine, etalonnage: et) {
        case .points(let p): pph = p
        case .inconnue(let raison): noteHeures = "heures inconnues : \(raison)"
        }
      } else {
        noteHeures = "heures inconnues : jauge non étalonnée"
      }
      var haut: Double?
      if case .prevue(let p) = etat.prevision { haut = p.haut }
      let b = budgetDuJour(niveau: etat.depart.niveau, maintenant: maintenant, remise: remise, profils: profil,
                           scenarioHaut: haut, pointsParHeure: pph, noteHeures: noteHeures, calendrier: calendrier,
                           parametres: e.budget)
      budget = BudgetJour(budget: b, profilsPlats: profil.plat)
    }
    var h = JaugeHebdo(cle: cle, perimetre: perimetre, mesures: points.count, etat: etat, passees: passees,
                       rejeux: rejeux, conseils: conseils, budget: budget)
    if let remise = etat.remise, maintenant < remise {
      h.pointsSemaine = points.filter { $0.t >= remise - dureeSemaine && $0.t <= maintenant }.sorted { $0.t < $1.t }
      h.jours = joursDeLaSemaine(points, remise: remise, maintenant: maintenant, passees: etat.passees,
                                 consommation: consommation, familles: perimetre, calendrier: calendrier,
                                 heureDebutJour: e.budget.heureDebutJour)
    }
    hebdos.append(h)
  }
  let resetsSansJauge = SorteReset.allCases.filter { s in !cles.contains(s.jauge) && e.resets.contains { $0.sorte == s } }

  var cinqHeures: CinqHeures?
  if cles.contains("cinq_heures") {
    // Jauge 5 h : les mesures du module seules ; ses relevés n'annoncent pas de remise.
    let points = try cache.pointsJauge(cle: "cinq_heures")
    pointsPar["cinq_heures"] = points
    let d = pointDeDepart(points, maintenant: maintenant, consommation: consommation, familles: familles(pourJauge: "cinq_heures"),
                          etalonnage: etalonnages["cinq_heures"], ageMax: e.prevision.ageMaxMesure)
    let p = d.map { projectionCinqHeures(points, depart: $0, maintenant: maintenant) }
    cinqHeures = CinqHeures(depart: d, projection: p,
                            conseils: conseillerCinqHeures(e.resets, depart: d, projection: p, maintenant: maintenant))
  }

  var detections: [DetectionJauge] = []
  var baisses: [BaisseHorsRemise] = []
  for cle in ["semaine", "semaine_fable", "cinq_heures"] {
    guard let points = pointsPar[cle] else {
      detections.append(DetectionJauge(cle: cle, detection: nil))
      continue
    }
    // La jauge 5 h n'a pas de série de remises hebdomadaires : sans remise annoncée, une baisse n'y est pas jugée.
    let d = detecterBaisses(points, cle: cle, ancre: cle == "cinq_heures" ? nil : remises[cle], parametres: e.reset)
    baisses += d.baisses
    detections.append(DetectionJauge(cle: cle, detection: d))
  }
  let utilises = resetsUtilises(baisses, semaine: pointsPar["semaine"] ?? [], fable: pointsPar["semaine_fable"] ?? [],
                                parametres: e.reset)

  let forfait: EtatForfait
  if let catalogue = e.catalogue {
    if let remise = remises["semaine"] {
      let depuis = reponses.map(\.t).min() ?? remise
      let semaines = historiqueSemaines(semaine: pointsPar["semaine"] ?? [], fable: pointsPar["semaine_fable"] ?? [], remise: remise,
                                        depuis: depuis, consommation: consommation, etalonnageSemaine: etalonnages["semaine"],
                                        etalonnageFable: etalonnages["semaine_fable"], toleranceFin: e.prevision.toleranceFin)
      // Fenêtres de 5 h : reconstituées jusqu'à la première fenêtre mesurée, mesurées ensuite.
      let mesurees = fenetresMesurees(pointsPar["cinq_heures"] ?? [], maintenant: maintenant, toleranceRemise: e.reset.toleranceRemise)
      let fenetres = fenetresReconstituees(consommation, de: depuis, a: mesurees.map(\.debut).min() ?? maintenant - dureeCinqHeures,
                                           etalonnage: etalonnages["cinq_heures"]) + mesurees
      forfait = .compare(comparerForfaits(catalogue, actuel: try cache.forfaitActuel(), semaines: semaines, fenetres: fenetres,
                                          maintenant: maintenant, calendrier: calendrier, parametres: e.forfait))
    } else {
      forfait = .sansRemise
    }
  } else {
    forfait = .sansCatalogue
  }

  let projets = projetsDesSessions(situees), titres = try cache.titres()
  var quiConsomme: [ConsommationFenetre] = []
  for f in fenetresQuiConsomme(maintenant: maintenant, remiseHebdo: remiseHebdo, calendrier: calendrier,
                               heureDebutJour: e.budget.heureDebutJour) {
    let couts = consommation.couts(de: f.debut, a: f.fin)
    var estimables: [(cle: String, etalonnage: Etalonnage)] = []
    var totaux: [PointsJauge] = []
    for cle in cles {
      guard let et = etalonnages[cle] else { continue }
      let x = hausseLocale(couts: couts, familles: familles(pourJauge: cle), etalonnage: et)
      totaux.append(PointsJauge(cle: cle, estimation: x))
      if case .points(let p) = x, p > 0 { estimables.append((cle, et)) }
    }
    let axes = Axe.allCases.map { axe in
      PartsAxe(axe: axe, parts: ventiler(situees, axe: axe, de: f.debut, a: f.fin, projets: projets, titres: titres).map { part in
        PartEstimee(part: part, points: estimables.map {
          PointsJauge(cle: $0.cle, estimation: hausseLocale(couts: part.couts, familles: familles(pourJauge: $0.cle),
                                                            etalonnage: $0.etalonnage))
        })
      })
    }
    var hors: [EcartJauge] = []
    for cle in cles where etalonnages[cle] != nil {
      // Les relevés de l'app ne portent pas de remise : seules les mesures du module servent ici.
      hors.append(EcartJauge(cle: cle, ecart: ecartHorsDeCeMac(try cache.pointsJauge(cle: cle), de: f.debut, a: f.fin,
                                                                consommation: consommation, familles: familles(pourJauge: cle),
                                                                etalonnage: etalonnages[cle], parametres: e.quiConsomme)))
    }
    quiConsomme.append(ConsommationFenetre(fenetre: f, coutLocal: couts.values.reduce(0, +), points: totaux, axes: axes,
                                           horsDeCeMac: hors))
  }

  var resultat = Etat(maintenant: maintenant, reponses: reponses.count, ecrituresNonReparties: nonReparties, etalonnages: lignes,
              semaines: hebdos, resetsSansJauge: resetsSansJauge, cinqHeures: cinqHeures, detections: detections,
              resetsUtilises: utilises,
              retraits: retirerDeLaReserve(resetsNonAppliques(utilises, depuis: e.detecteJusqua), reserve: e.resets).retraits,
              catalogue: e.catalogue, forfait: forfait, quiConsomme: quiConsomme)
  resultat.derniereReponse = reponses.map(\.t).max()
  return resultat
}
