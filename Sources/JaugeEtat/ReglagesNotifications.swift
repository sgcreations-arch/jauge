import Foundation

/// Le nom d'un type de notification, tel que l'onglet et le journal l'écrivent.
public func nomType(_ t: TypeNotification) -> String {
  switch t {
  case .depassement: "dépassement prévu"
  case .seuil: "seuils"
  case .emballement: "emballement"
  case .reset: "resets gratuits"
  case .mesurePerdue: "mesure perdue"
  }
}

/// Les seuils et les types actifs tels que l'éditeur de l'onglet Réglages les saisit (6b) : les
/// seuils en texte, comme on les tape ; chaque type par un interrupteur.
public struct SaisieNotifications: Equatable, Sendable {
  public var seuilsSemaine: String
  public var seuilCinqHeures: String
  public var actives: Set<TypeNotification>

  public init(seuilsSemaine: String, seuilCinqHeures: String, actives: Set<TypeNotification>) {
    self.seuilsSemaine = seuilsSemaine
    self.seuilCinqHeures = seuilCinqHeures
    self.actives = actives
  }
}

/// Un seuil tel qu'il s'écrit dans l'éditeur : un entier tel quel, sinon avec son point — qui sera
/// refusé à l'enregistrement plutôt que changé en silence.
func texteSeuil(_ x: Double) -> String { x == x.rounded() ? String(Int(x)) : String(x) }

public func saisieNotifications(de r: Reglages) -> SaisieNotifications {
  SaisieNotifications(seuilsSemaine: r.seuilsSemaine.map(texteSeuil).joined(separator: ", "),
                      seuilCinqHeures: texteSeuil(r.seuilCinqHeures), actives: r.notificationsActives)
}

/// Les valeurs d'une saisie. Un seuil est un nombre entier de % ; ceux de la semaine se séparent
/// par des virgules, des espaces ou « et ». Un seuil illisible est refusé et nommé ; les bornes
/// sont celles de `reglages.json`, vérifiées à l'enregistrement par `modifierNotifications`.
public func notificationsSaisies(_ s: SaisieNotifications) throws
  -> (seuilsSemaine: [Double], seuilCinqHeures: Double, actives: Set<TypeNotification>) {
  let morceaux = s.seuilsSemaine.replacingOccurrences(of: " et ", with: ",")
    .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }).map(String.init)
  var semaine: [Double] = []
  for m in morceaux {
    guard let n = Int(m) else {
      throw ErreurReglages(description: "seuil de la semaine illisible (« \(m) ») : des nombres entiers de %, séparés par des virgules ; rien n'est enregistré")
    }
    semaine.append(Double(n))
  }
  guard !semaine.isEmpty else {
    throw ErreurReglages(description: "aucun seuil de la semaine : il en faut au moins un ; rien n'est enregistré")
  }
  guard let cinq = Int(s.seuilCinqHeures.trimmingCharacters(in: .whitespaces)) else {
    throw ErreurReglages(description: "seuil de la limite de 5 h illisible (« \(s.seuilCinqHeures) ») : un nombre entier de % ; rien n'est enregistré")
  }
  return (semaine, Double(cinq), s.actives)
}

/// Les seuils et les types actifs, modifiés dans l'onglet Réglages (6b). Vérifiés comme au
/// chargement : écrits puis relus par `lireReglages`, qui seul porte les bornes. Refusé, et rien
/// n'est changé : une valeur hors bornes, ou rien de changé.
public func modifierNotifications(_ r: Reglages, seuilsSemaine: [Double], seuilCinqHeures: Double,
                                  actives: Set<TypeNotification>) throws -> Reglages {
  var s = r
  s.seuilsSemaine = seuilsSemaine
  s.seuilCinqHeures = seuilCinqHeures
  s.notificationsActives = actives
  do {
    s = try lireReglages(ecrireReglages(s))
  } catch let e as ErreurReglages {
    let faute = e.description.hasPrefix("reglages.json : ") ? String(e.description.dropFirst(16)) : e.description
    throw ErreurReglages(description: "notifications refusées — \(faute) : rien n'est enregistré")
  }
  guard s != r else { throw ErreurReglages(description: "les notifications n'ont pas changé : rien n'est enregistré") }
  return s
}

/// « 80 et 90 % », « 80, 85 et 90 % ».
func listeSeuils(_ s: [Double]) -> String {
  let t = s.map(nombreCourt)
  return (t.count < 2 ? t.joined() : t.dropLast().joined(separator: ", ") + " et " + t.last!) + " %"
}

/// La ligne du journal : seuls les changements, avant puis après.
/// « Notifications modifiées : seuils de la semaine 80 et 90 % → 75 et 90 %, notifications « emballement » désactivées ».
public func texteNotificationsModifiees(avant: Reglages, apres: Reglages) -> String {
  var changes: [String] = []
  if avant.seuilsSemaine != apres.seuilsSemaine {
    changes.append("seuils de la semaine \(listeSeuils(avant.seuilsSemaine)) → \(listeSeuils(apres.seuilsSemaine))")
  }
  if avant.seuilCinqHeures != apres.seuilCinqHeures {
    changes.append("seuil de la limite de 5 h \(nombreCourt(avant.seuilCinqHeures)) → \(nombreCourt(apres.seuilCinqHeures)) %")
  }
  for t in TypeNotification.allCases where avant.notificationsActives.contains(t) != apres.notificationsActives.contains(t) {
    changes.append("notifications « \(nomType(t)) » \(apres.notificationsActives.contains(t) ? "réactivées" : "désactivées")")
  }
  return "Notifications modifiées : " + changes.joined(separator: ", ")
}

/// Ce que macOS a répondu à la demande d'autorisation, lu par l'appli.
public enum EtatAutorisation: Equatable, Sendable {
  /// Autorisées ; `banniere` faux quand le style choisi dans les Réglages Système est « Aucun ».
  case autorisees(banniere: Bool)
  case refusees
  case nonDemandees
  /// Une réponse que cette version ne connaît pas, nommée par son numéro.
  case inconnue(Int)
}

/// La ligne de l'onglet, et si elle signale un problème (une notification n'atteindra pas l'écran).
public func texteAutorisation(_ a: EtatAutorisation) -> (texte: String, probleme: Bool) {
  switch a {
  case .autorisees(true): ("Autorisées par macOS.", false)
  case .autorisees(false): ("Autorisées par macOS, mais sans bannière : le style choisi pour Jauge est « Aucun ».", true)
  case .refusees: ("Refusées par macOS : aucune notification ne s'affiche.", true)
  case .nonDemandees: ("Pas encore demandées à macOS : elles le seront au prochain lancement.", true)
  case .inconnue(let n): ("Réponse de macOS inconnue (\(n)) : l'état des notifications ne se lit pas.", true)
  }
}

/// Un type de notification dans l'onglet : son nom, ce qui le déclenche, et s'il est actif.
public struct LigneNotification: Equatable, Sendable {
  public let type: TypeNotification
  public let nom: String
  public let declencheur: String
  public let active: Bool
}

/// La partie Notifications de l'onglet Réglages (6b).
public struct VueNotifications: Equatable, Sendable {
  public let lignes: [LigneNotification]
  public let saisie: SaisieNotifications
  /// La mémoire des notifications refaite au lancement, et ce que ça veut dire ; nil sinon.
  public let memoire: String?
}

/// Les lignes de l'onglet : chaque déclencheur se lit dans les réglages et dans
/// `ParametresNotifications`, les mêmes valeurs que le calcul.
public func vueNotifications(_ r: Reglages, memoire: String?) -> VueNotifications {
  let p = ParametresNotifications(seuilsSemaine: r.seuilsSemaine, seuilCinqHeures: r.seuilCinqHeures, actives: r.notificationsActives)
  let declencheur: [TypeNotification: String] = [
    .depassement: "risque d'atteindre 100 % avant le reset au-delà de \(nombreCourt(p.risqueDepassement * 100)) %",
    .seuil: "semaine à \(listeSeuils(r.seuilsSemaine)), limite de 5 h à \(nombreCourt(r.seuilCinqHeures)) %",
    .emballement: "+\(nombreCourt(p.emballementPoints)) points en \(Int(p.emballementFenetre / 60)) min, au plus une par heure",
    .reset: "moment conseillé, expiration dans moins de \(Int(p.expirationProche / 3600)) h, reset utilisé",
    .mesurePerdue: "aucune mesure du module depuis \(Int(p.mesurePerdueApres / 3600)) h alors que Claude répond",
  ]
  let lignes = TypeNotification.allCases.map { t in
    LigneNotification(type: t, nom: nomType(t).prefix(1).uppercased() + nomType(t).dropFirst(), declencheur: declencheur[t] ?? "",
                      active: r.notificationsActives.contains(t))
  }
  return VueNotifications(lignes: lignes, saisie: saisieNotifications(de: r), memoire: memoire)
}

/// `reglages.json` en version 2 : réécrit en version 3, les cinq notifications actives, la version
/// 2 gardée dans `reglages.json.bak`. Le texte du journal ; nil quand il n'y avait rien à convertir.
/// Un fichier absent, illisible ou faux n'est pas converti : le chargement qui suit le refuse en le nommant.
public func convertirReglages(dossier: URL) throws -> String? {
  let fichier = dossier.appending(path: "reglages.json")
  guard let d = try? Data(contentsOf: fichier), case .objet(let o)? = try? JSONDecoder().decode(ValeurJSON.self, from: d),
        case .nombre(2)? = o["version"], let r = try? lireReglages(d) else { return nil }
  try enregistrerReglages(r, dossier: dossier)
  return "reglages.json converti de la version 2 à la version 3 : les cinq notifications activées ; la version 2 reste dans reglages.json.bak"
}
