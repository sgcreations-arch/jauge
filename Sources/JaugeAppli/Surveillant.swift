import CoreServices
import Foundation

/// Conception 1.2 : une mesure arrivée relance le cycle tout de suite. Le surveillant suit le
/// dossier des mesures par FSEvents, jamais celui où l'appli écrit : sinon chaque cycle en
/// relancerait un autre.
///
/// Mesuré le 08/12/2026 : une ligne ajoutée à un fichier existant est rapportée au niveau du
/// dossier, sans suivi fichier par fichier ; les écritures dans le dossier parent ne le sont pas ;
/// et juste après le départ du flux, FSEvents rapporte parfois une création faite l'instant d'avant
/// — un cycle de plus au lancement, sans conséquence.
public final class Surveillant {
  /// L'action, retenue par le flux tant qu'il vit et rendue quand il disparaît.
  final class Rappel: Sendable {
    let action: @Sendable () -> Void
    init(_ action: @escaping @Sendable () -> Void) { self.action = action }
  }

  private let flux: FSEventStreamRef

  /// nil : le dossier n'existe pas, ou FSEvents refuse de le suivre — le cycle de 60 s reste.
  /// `latence` : le délai pendant lequel FSEvents regroupe les événements avant de prévenir.
  public init?(dossier: URL, latence: Double = 1, action: @escaping @Sendable () -> Void) {
    var estDossier: ObjCBool = false
    guard FileManager.default.fileExists(atPath: dossier.path, isDirectory: &estDossier), estDossier.boolValue else { return nil }
    let rappel = Unmanaged.passRetained(Rappel(action))
    var contexte = FSEventStreamContext(version: 0, info: rappel.toOpaque(), retain: nil,
                                        release: { info in
                                          if let info { Unmanaged<Rappel>.fromOpaque(info).release() }
                                        },
                                        copyDescription: nil)
    let fonction: FSEventStreamCallback = { _, info, _, _, _, _ in
      guard let info else { return }
      Unmanaged<Rappel>.fromOpaque(info).takeUnretainedValue().action()
    }
    guard let f = FSEventStreamCreate(kCFAllocatorDefault, fonction, &contexte, [dossier.path] as CFArray,
                                      FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latence,
                                      FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)) else {
      rappel.release()
      return nil
    }
    FSEventStreamSetDispatchQueue(f, DispatchQueue(label: "fr.sgcreations.jauge.surveillant"))
    guard FSEventStreamStart(f) else {
      FSEventStreamInvalidate(f)
      FSEventStreamRelease(f)
      return nil
    }
    flux = f
  }

  deinit {
    FSEventStreamStop(flux)
    FSEventStreamInvalidate(flux)
    FSEventStreamRelease(flux)
  }
}
