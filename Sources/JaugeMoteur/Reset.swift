import Foundation

/// Réglages du reset gratuit (conception 2.5). Les valeurs proposées sont déclarées ici, une
/// seule fois ; l'appli les rendra réglables (étape 4).
public struct ParametresReset: Equatable, Sendable {
  /// Une baisse d'au moins ce nombre de points hors d'une remise normale est une baisse hors remise.
  public var baisseMin: Double
  /// Deux remises annoncées à moins de cet écart sont la même.
  public var toleranceRemise: Double
  /// Le niveau de jauge où le conseil propose d'utiliser un reset.
  public var niveauVise: Double
  /// Une jauge à ce niveau ou en dessous est à zéro : elle se lit au point près.
  public var zeroMax: Double
  /// Au-delà de cet écart entre les deux mesures de la jauge semaine qui entourent un reset, on
  /// ne sait plus si elle est retombée à zéro à cet instant.
  public var ecartMax: Double

  public init(baisseMin: Double, toleranceRemise: Double, niveauVise: Double, zeroMax: Double, ecartMax: Double) {
    self.baisseMin = baisseMin
    self.toleranceRemise = toleranceRemise
    self.niveauVise = niveauVise
    self.zeroMax = zeroMax
    self.ecartMax = ecartMax
  }

  public static let proposes = ParametresReset(baisseMin: 10, toleranceRemise: 120, niveauVise: 95, zeroMax: 2, ecartMax: 900)
}

/// Les deux sortes de reset de la page « Votre utilisation » de l'app (relevée le 06/12/2026).
public enum SorteReset: String, CaseIterable, Sendable {
  case complet, fable

  /// La jauge hebdomadaire que le reset remet à zéro, et que son conseil regarde.
  public var jauge: String {
    switch self {
    case .complet: "semaine"
    case .fable: "semaine_fable"
    }
  }
}

/// Un reset gratuit déclaré : sa sorte et son expiration.
public struct ResetDeclare: Equatable, Sendable {
  public let sorte: SorteReset
  public let expiration: Double

  public init(sorte: SorteReset, expiration: Double) {
    self.sorte = sorte
    self.expiration = expiration
  }
}

/// Ce qu'une baisse hors remise dit de l'hypothèse « un reset gratuit ne déplace pas la remise
/// normale » (conception 2.5).
public enum Hypothese: Equatable, Sendable {
  case confirmee
  case infirmee(avant: Double, apres: Double)
  case nonVerifiable(raison: String)
}

/// Une baisse d'une jauge entre deux mesures successives, sans remise normale entre elles.
public struct BaisseHorsRemise: Equatable, Sendable {
  public let cle: String
  /// La dernière mesure avant la baisse et la première après : elle a eu lieu entre elles.
  public let avant: PointJauge
  public let apres: PointJauge
  public let hypothese: Hypothese
}

public struct Detection: Equatable, Sendable {
  public let baisses: [BaisseHorsRemise]
  /// Les baisses d'au moins `baisseMin` points attribuées à une remise normale.
  public let baissesNormales: Int
  /// Les baisses qu'on ne sait pas juger : la mesure d'avant n'annonce pas de remise, et la
  /// jauge n'a pas de série de remises hebdomadaires.
  public let nonJugees: Int
}

/// Conception 2.5 : les baisses hors remise d'une jauge. Une baisse d'au moins `baisseMin`
/// points entre deux mesures successives, sans remise normale entre elles. La remise normale est
/// celle qu'annonce la mesure d'avant ; à défaut (relevés de l'app), pour une jauge
/// hebdomadaire, l'une des remises `ancre` + n × 7 jours ; sans ancre (jauge 5 h), la baisse
/// n'est pas jugée. Une baisse qui enjambe une remise normale lui est attribuée : un reset
/// gratuit dans le même intervalle ne se voit pas.
public func detecterBaisses(_ points: [PointJauge], cle: String, ancre: Double?, parametres: ParametresReset) -> Detection {
  let tries = points.sorted { ($0.t, $0.pct) < ($1.t, $1.pct) }
  var baisses: [BaisseHorsRemise] = []
  var normales = 0, nonJugees = 0
  for (p, q) in zip(tries, tries.dropFirst()) where p.pct - q.pct >= parametres.baisseMin {
    let normale: Bool
    if let r = p.remise {
      normale = q.t >= r - parametres.toleranceRemise
    } else if let ancre {
      // La première remise de la série ancre + n × 7 j qui tombe au plus tard à q.t.
      let n = ((q.t + parametres.toleranceRemise - ancre) / dureeSemaine).rounded(.down)
      normale = ancre + n * dureeSemaine > p.t - parametres.toleranceRemise
    } else {
      nonJugees += 1
      continue
    }
    if normale {
      normales += 1
      continue
    }
    let hypothese: Hypothese
    if let r0 = p.remise, let r1 = q.remise {
      hypothese = abs(r1 - r0) <= parametres.toleranceRemise ? .confirmee : .infirmee(avant: r0, apres: r1)
    } else {
      hypothese = .nonVerifiable(raison: "remise à zéro inconnue sur la mesure \(p.remise == nil ? "d'avant" : "d'après")")
    }
    baisses.append(BaisseHorsRemise(cle: cle, avant: p, apres: q, hypothese: hypothese))
  }
  return Detection(baisses: baisses, baissesNormales: normales, nonJugees: nonJugees)
}

/// La sorte de reset qui explique un groupe de baisses, ou pourquoi on ne la connaît pas.
public enum Attribution: Equatable, Sendable {
  case sorte(SorteReset)
  case indeterminee(raison: String)
}

/// Un reset utilisé : les baisses hors remise qui ont lieu au même moment, sur une ou plusieurs
/// jauges, et la sorte de reset qui les explique.
public struct ResetUtilise: Equatable, Sendable {
  /// Le reset a eu lieu entre ces deux instants : là où les intervalles de ses baisses se
  /// recouvrent.
  public let debut: Double
  public let fin: Double
  public let baisses: [BaisseHorsRemise]
  public let attribution: Attribution
}

/// Conception 2.5 : regroupe les baisses hors remise des trois jauges qui ont lieu au même
/// moment, et attribue chaque groupe d'après la jauge semaine qui l'entoure. Un reset complet
/// remet la jauge semaine à zéro ; un reset Fable remet à zéro Fable et la limite de 5 h, et ne
/// retire de la jauge semaine que la part de Fable.
public func resetsUtilises(_ baisses: [BaisseHorsRemise], semaine: [PointJauge], fable: [PointJauge],
                           parametres: ParametresReset) -> [ResetUtilise] {
  var groupes: [(debut: Double, fin: Double, baisses: [BaisseHorsRemise])] = []
  for b in baisses.sorted(by: { ($0.avant.t, $0.cle) < ($1.avant.t, $1.cle) }) {
    if let g = groupes.last, b.avant.t < g.fin {
      groupes[groupes.count - 1] = (max(g.debut, b.avant.t), min(g.fin, b.apres.t), g.baisses + [b])
    } else {
      groupes.append((b.avant.t, b.apres.t, [b]))
    }
  }
  let s = semaine.sorted { ($0.t, $0.pct) < ($1.t, $1.pct) }
  let f = fable.sorted { ($0.t, $0.pct) < ($1.t, $1.pct) }
  return groupes.map { g in
    ResetUtilise(debut: g.debut, fin: g.fin, baisses: g.baisses,
                 attribution: attribuer(debut: g.debut, fin: g.fin, semaine: s, fable: f, parametres: parametres))
  }
}

func attribuer(debut: Double, fin: Double, semaine: [PointJauge], fable: [PointJauge], parametres p: ParametresReset) -> Attribution {
  guard let avant = semaine.last(where: { $0.t <= debut }), let apres = semaine.first(where: { $0.t >= fin }) else {
    return .indeterminee(raison: "aucune mesure de la jauge semaine de part et d'autre")
  }
  guard apres.t - avant.t <= p.ecartMax else {
    return .indeterminee(raison: "les mesures de la jauge semaine qui l'entourent sont à \(Int(((apres.t - avant.t) / 60).rounded())) min l'une de l'autre")
  }
  // Un reset complet l'aurait remise à zéro.
  if apres.pct > p.zeroMax { return .sorte(.fable) }
  guard avant.pct - apres.pct >= p.baisseMin else {
    return .indeterminee(raison: "la jauge semaine était à \(Int(avant.pct.rounded())) % : trop bas pour distinguer un reset complet d'un reset Fable")
  }
  guard let fb = fable.last(where: { $0.t <= debut }) else {
    return .indeterminee(raison: "la jauge semaine est retombée à zéro, et Fable n'était pas mesurée avant")
  }
  guard fb.pct <= p.zeroMax else {
    return .indeterminee(raison: "la jauge semaine est retombée à zéro et Fable était à \(Int(fb.pct.rounded())) % : reset complet, ou reset Fable si toute la semaine était du Fable")
  }
  return .sorte(.complet)
}

/// Un reset utilisé, et le reset déclaré qu'il retire de la réserve : celui de la même sorte qui
/// expire le premier, encore valable au moment du reset. nil quand la sorte est indéterminée ou
/// qu'aucun ne correspond — c'est dit, rien n'est retiré à la place.
public struct Retrait: Equatable, Sendable {
  public let reset: ResetUtilise
  public let retire: ResetDeclare?
}

/// Les resets utilisés que l'appli n'a pas encore appliqués à la réserve : ceux qui finissent
/// après `depuis` (conception 2.5) ; tous, sans marque.
public func resetsNonAppliques(_ utilises: [ResetUtilise], depuis: Double?) -> [ResetUtilise] {
  guard let depuis else { return utilises }
  return utilises.filter { $0.fin > depuis }
}

/// Applique les resets utilisés à la réserve, dans l'ordre du temps. L'appli ne lui passe que
/// ceux qu'elle n'a pas encore appliqués (étape 4).
public func retirerDeLaReserve(_ resets: [ResetUtilise], reserve: [ResetDeclare]) -> (reste: [ResetDeclare], retraits: [Retrait]) {
  var reste = reserve
  var retraits: [Retrait] = []
  for r in resets.sorted(by: { $0.debut < $1.debut }) {
    guard case .sorte(let sorte) = r.attribution else {
      retraits.append(Retrait(reset: r, retire: nil))
      continue
    }
    let candidats = reste.indices.filter { reste[$0].sorte == sorte && reste[$0].expiration >= r.debut }
    guard let i = candidats.min(by: { reste[$0].expiration < reste[$1].expiration }) else {
      retraits.append(Retrait(reset: r, retire: nil))
      continue
    }
    retraits.append(Retrait(reset: r, retire: reste.remove(at: i)))
  }
  return (reste, retraits)
}
