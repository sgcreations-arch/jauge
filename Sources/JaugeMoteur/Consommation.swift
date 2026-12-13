import Foundation

/// Une réponse de modèle réduite à ce que les calculs demandent.
public struct ReponseCoutee: Equatable, Sendable {
  public let t: Double
  public let famille: Famille
  public let cout: Double

  public init(t: Double, famille: Famille, cout: Double) {
    self.t = t
    self.famille = famille
    self.cout = cout
  }
}

/// La consommation locale, cumulée : le coût par famille entre deux instants se lit en deux
/// recherches dichotomiques, sans reparcourir les dizaines de milliers de réponses.
public struct Consommation: Sendable {
  private let temps: [Double]
  private let cumuls: [Famille: [Double]]

  public init(_ reponses: [ReponseCoutee]) {
    let tries = reponses.sorted { $0.t < $1.t }
    temps = tries.map(\.t)
    var c: [Famille: [Double]] = [:]
    for f in Famille.allCases {
      var cumul = [0.0]
      cumul.reserveCapacity(tries.count + 1)
      for r in tries { cumul.append(cumul[cumul.count - 1] + (r.famille == f ? r.cout : 0)) }
      c[f] = cumul
    }
    cumuls = c
  }

  /// Le coût par famille des réponses horodatées dans [debut, fin[ ; une famille sans coût
  /// n'y figure pas.
  public func couts(de debut: Double, a fin: Double) -> [Famille: Double] {
    guard fin > debut else { return [:] }
    let i = rang(debut), j = rang(fin)
    var resultat: [Famille: Double] = [:]
    for (f, cumul) in cumuls {
      let v = cumul[j] - cumul[i]
      if v > 0 { resultat[f] = v }
    }
    return resultat
  }

  /// L'instant de la première réponse à `t` ou après ; nil s'il n'y en a pas.
  public func premiereReponse(aPartirDe t: Double) -> Double? {
    let i = rang(t)
    return i < temps.count ? temps[i] : nil
  }

  /// Le nombre de réponses strictement avant `t`.
  private func rang(_ t: Double) -> Int {
    var bas = 0, haut = temps.count
    while bas < haut {
      let milieu = (bas + haut) / 2
      if temps[milieu] < t { bas = milieu + 1 } else { haut = milieu }
    }
    return bas
  }
}
