import type { McpToolResult } from 'claude-code'

import type { Jauge, LigneMesure, ResetAFaire, Resume, ResumeLu } from '../types'

const LONGUEUR_RAISON = 200

/** Une ligne, espaces resserrés, coupée à `max` caractères avec « … ». */
export function court(texte: string, max = LONGUEUR_RAISON): string {
  const t = texte.replace(/\s+/g, ' ').trim()
  return t.length <= max ? t : `${t.slice(0, max - 1)}…`
}

function objet(v: unknown): Record<string, unknown> | null {
  return typeof v === 'object' && v !== null && !Array.isArray(v) ? (v as Record<string, unknown>) : null
}

/** Réponse de `ccd_session_mgmt` / `get_usage` → une ligne de mesure datée `t`. */
export function lireUsage(r: McpToolResult, t: string): LigneMesure {
  const texte = r.content.find(b => b.type === 'text')?.text ?? ''
  if (r.isError) {
    return { t, etat: 'indisponible', raison: court(texte === '' ? 'get_usage a répondu en erreur' : texte) }
  }
  let racine: unknown
  if (r.structuredContent !== undefined) {
    racine = r.structuredContent
  } else {
    try {
      racine = JSON.parse(texte)
    } catch {
      return { t, etat: 'indisponible', raison: 'réponse de get_usage illisible' }
    }
  }
  const plan = objet(objet(racine)?.['plan'])
  if (plan === null) return { t, etat: 'indisponible', raison: 'réponse de get_usage sans « plan »' }
  const note = typeof plan['note'] === 'string' ? plan['note'] : ''
  if (plan['status'] === 'not_applicable') {
    return { t, etat: 'non_applicable', raison: court(note === '' ? 'limites du forfait non applicables ici' : note) }
  }
  if (plan['status'] !== 'ok') {
    return { t, etat: 'indisponible', raison: court(note === '' ? `statut ${String(plan['status'])}` : note) }
  }
  const fenetres = plan['windows']
  if (!Array.isArray(fenetres)) return { t, etat: 'indisponible', raison: 'réponse de get_usage sans « windows »' }
  const jauges: Jauge[] = fenetres.map(f => {
    const o = objet(f) ?? {}
    const pct = o['percentUsed']
    return {
      libelle: typeof o['label'] === 'string' ? o['label'] : '(sans libellé)',
      pct: typeof pct === 'number' && Number.isFinite(pct) ? pct : null,
      remise: typeof o['resetsAt'] === 'string' ? o['resetsAt'] : null,
    }
  })
  const ligne: LigneMesure = { t, etat: 'ok', jauges }
  if (typeof plan['plan'] === 'string') ligne.forfait = plan['plan']
  return ligne
}

/** Un fichier par jour UTC : chacun reste loin du plafond de lecture de 4 Mio. */
export function cheminDuJour(dossier: string, t: string): string {
  return `${dossier}/mesures/${t.slice(0, 10)}.jsonl`
}

/** Le contenu existant, suivi de la ligne ; une fin sans retour à la ligne est réparée. */
export function ajouterA(contenu: string, ligne: LigneMesure): string {
  const base = contenu === '' || contenu.endsWith('\n') ? contenu : `${contenu}\n`
  return `${base}${JSON.stringify(ligne)}\n`
}

/** Contenu de `resume.json` → le résumé, ou « illisible » s'il ne respecte pas le contrat. */
export function lireResume(texte: string): Resume | 'illisible' {
  let v: unknown
  try {
    v = JSON.parse(texte)
  } catch {
    return 'illisible'
  }
  const o = objet(v)
  if (o === null) return 'illisible'
  const nombre = (x: unknown): x is number => typeof x === 'number' && Number.isFinite(x)
  const genere = o['genere_le']
  if (typeof genere !== 'string' || Number.isNaN(Date.parse(genere))) return 'illisible'
  const pct = o['semaine_pct']
  if (!nombre(pct)) return 'illisible'
  const p50 = o['prevision_p50']
  const risque = o['risque']
  if (!(p50 === null || nombre(p50)) || !(risque === null || nombre(risque))) return 'illisible'
  // Exigé, `null` compris : un résumé qui ne le porte pas vient d'une appli d'avant l'étape 4c.
  const r = o['reset_a_faire']
  let reset: ResetAFaire | null = null
  if (r !== null) {
    const ro = objet(r)
    const sorte = ro?.['sorte']
    const vers = ro?.['vers']
    if ((sorte !== 'complet' && sorte !== 'fable') || typeof vers !== 'string' || Number.isNaN(Date.parse(vers))) {
      return 'illisible'
    }
    reset = { sorte, vers }
  }
  return { genere_le: genere, semaine_pct: pct, prevision_p50: p50, risque, reset_a_faire: reset }
}

export const RESUME_FRAIS_MS = 600_000
const LIBELLE_SEMAINE = 'Weekly · all models'
const LONGUEUR_BOUTON = 60

/** Le résumé, s'il a été écrit il y a moins de 10 min : au-delà, l'appli ne tourne pas. */
function resumeFrais(resume: ResumeLu, maintenantMs: number): Resume | null {
  if (resume === null || resume === 'illisible') return null
  return maintenantMs - Date.parse(resume.genere_le) <= RESUME_FRAIS_MS ? resume : null
}

/** Le violet du thème (clé `merged`), qui suit le thème clair ou sombre (conception 1.1). */
export const COULEUR_RESET = 'merged'
const NOM_RESET = { complet: 'reset complet', fable: 'reset Fable' } as const

/** « 9 h 05 », « 16 h » : l'heure comme l'écrit le menu de l'appli ; `decalage`, en minutes, celui de `getTimezoneOffset`. */
export function texteHeure(t: number, decalage: number): string {
  const local = new Date(t - decalage * 60_000)
  const h = local.getUTCHours()
  const m = local.getUTCMinutes()
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, '0')}`
}

/** Le décalage du Mac à l'instant `t` : l'heure d'été y est comprise. */
export const decalageDuMac = (t: number): number => new Date(t).getTimezoneOffset()

/** Le bouton se colore quand l'appli tourne, qu'un reset est à faire, et qu'aucune erreur n'est en cours. */
export function boutonViolet(resume: ResumeLu, erreur: string | null, maintenantMs: number): boolean {
  return erreur === null && (resumeFrais(resume, maintenantMs)?.reset_a_faire ?? null) !== null
}

/** Ce que dit le bouton : la prévision si l'appli tourne, et le reset à faire ; sinon la dernière mesure et pourquoi. */
export function libelleBouton(
  resume: ResumeLu,
  derniere: LigneMesure | null,
  erreur: string | null,
  maintenantMs: number,
  decalage: (t: number) => number = decalageDuMac,
): string {
  if (erreur !== null) return court(`Jauge : ${erreur}`, LONGUEUR_BOUTON)
  if (resume === 'illisible') return 'Jauge : résumé illisible'
  const frais = resumeFrais(resume, maintenantMs)
  if (frais !== null) {
    const vers = frais.prevision_p50 === null ? '' : ` → ${Math.round(frais.prevision_p50)} %`
    const alerte = frais.risque !== null && frais.risque > 0.5 ? ' ⚠' : ''
    const r = frais.reset_a_faire
    const t = r === null ? 0 : Date.parse(r.vers)
    const reset = r === null ? '' : ` · ${NOM_RESET[r.sorte]} vers ${texteHeure(t, decalage(t))}`
    return `Quota ${Math.round(frais.semaine_pct)} %${vers}${alerte}${reset}`
  }
  if (derniere === null) return 'Quota : en attente de mesure'
  if (derniere.etat !== 'ok') return court(`Quota indisponible : ${derniere.raison ?? derniere.etat}`, LONGUEUR_BOUTON)
  const semaine = derniere.jauges?.find(j => j.libelle === LIBELLE_SEMAINE)
  if (semaine === undefined || semaine.pct === null) return 'Quota : jauge de la semaine absente'
  return `Quota ${Math.round(semaine.pct)} % · Jauge ne tourne pas`
}
