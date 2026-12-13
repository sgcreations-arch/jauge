// Contrat des valeurs du module, et des fichiers qu'il partage avec l'appli Jauge
// (conception, section 1.4).

export type Jauge = { libelle: string; pct: number | null; remise: string | null }

export type LigneMesure = {
  t: string
  etat: 'ok' | 'indisponible' | 'non_applicable'
  forfait?: string
  jauges?: Jauge[]
  raison?: string
}

/** Un reset déclaré à faire dans moins d'1 h, ou dont l'heure est passée (conception 2.5, étape 4c). */
export type ResetAFaire = { sorte: 'complet' | 'fable'; vers: string }

export type Resume = {
  genere_le: string
  semaine_pct: number
  prevision_p50: number | null
  risque: number | null
  reset_a_faire: ResetAFaire | null
}

/** `null` : pas de résumé (l'appli ne l'a pas encore écrit). */
export type ResumeLu = Resume | 'illisible' | null

export type EtatModule = { derniere: LigneMesure | null; erreur: string | null }

// `Shaped<…>` : les deux valeurs portent une étiquette de forme (`shape` de
// `atom`), qui écarte ce qu'une version précédente du module a laissé.
declare module 'claude-code' {
  interface PluginState {
    jauge: { etat: Shaped<EtatModule>; resume: Shaped<ResumeLu> }
  }
}
