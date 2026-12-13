import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { LigneMesure, ResumeLu } from '../types'
import { ajouterLigne } from './ecriture'
import { boutonViolet, cheminDuJour, COULEUR_RESET, court, libelleBouton, lireResume, lireUsage } from './mesure'

const INTERVALLE_MESURE_MS = 300_000
const INTERVALLE_RESUME_MS = 60_000

// Changer l'étiquette `shape` quand la forme d'une valeur change : elle écarte ce
// qu'une version précédente a laissé, qui survit à un rechargement.
const etat = atom({ plugin: 'jauge', key: 'etat' } as const, { derniere: null, erreur: null }, { shape: 'etat-1' })
const resume = atom({ plugin: 'jauge', key: 'resume' } as const, null as ResumeLu, { shape: 'resume-2' })

let mesureEnCours = false

async function dossierJauge($: EngineInterface): Promise<string> {
  const home = await $.env.get('HOME')
  if (home === undefined || home === '') throw new Error('variable HOME absente')
  return `${home}/Library/Application Support/Jauge`
}

function raisonDe(err: unknown): string {
  return court(err instanceof Error ? err.message : String(err))
}

/** Une mesure : `get_usage`, puis une ligne ajoutée au fichier du jour. Un échec est nommé dans l'état. */
async function mesurer($: EngineInterface): Promise<void> {
  if (mesureEnCours) return
  mesureEnCours = true
  try {
    const t = new Date(await $.clock.now()).toISOString()
    let ligne: LigneMesure
    try {
      ligne = lireUsage(await $.mcp.call('ccd_session_mgmt', 'get_usage', {}), t)
    } catch (err) {
      ligne = { t, etat: 'indisponible', raison: `get_usage a échoué : ${raisonDe(err)}` }
    }
    try {
      await ajouterLigne($, cheminDuJour(await dossierJauge($), t), ligne)
      await update($, etat, () => ({ derniere: ligne, erreur: null }))
    } catch (err) {
      await update($, etat, () => ({ derniere: ligne, erreur: `mesure non écrite : ${raisonDe(err)}` }))
    }
  } finally {
    mesureEnCours = false
  }
}

/** Relit `resume.json`, que l'appli écrit ; absent ⇒ null, hors contrat ou illisible ⇒ « illisible ». */
async function rafraichirResume($: EngineInterface): Promise<void> {
  let lu: ResumeLu = null
  try {
    const chemin = `${await dossierJauge($)}/resume.json`
    if (await $.fs.exists(chemin)) lu = lireResume(await $.fs.read(chemin))
  } catch {
    lu = 'illisible'
  }
  await update($, resume, () => lu)
}

/**
 * Un appui sur le bouton. Une erreur en cours se montre en entier : le libellé
 * la coupe à 60 caractères, et le bouton n'a pas d'infobulle. Sinon, la fenêtre
 * de l'appli s'ouvre ; un échec se dit, il ne se tait pas.
 */
async function appuyer($: EngineInterface): Promise<void> {
  const { erreur } = await read($, etat)
  if (erreur !== null) {
    $.ui.toast(`Jauge : ${erreur}`)
    return
  }
  try {
    const r = await $.process.run(['/usr/bin/open', 'jauge://fenetre'])
    if (r.exitCode !== 0) $.ui.toast('Jauge n’est pas installée : l’adresse jauge://fenetre n’ouvre rien.')
  } catch (err) {
    $.ui.toast(`Jauge : la fenêtre ne s’ouvre pas : ${raisonDe(err)}`)
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const r = await next(e)
    void mesurer($)
    void rafraichirResume($)
    $.clock.every(INTERVALLE_MESURE_MS, () => void mesurer($))
    $.clock.every(INTERVALLE_RESUME_MS, () => void rafraichirResume($))
    return r
  })

  // Le moteur signale qu'une jauge a bougé d'un point : mesurer tout de suite.
  on('session.measure', async ($, e, next) => {
    if (e.changed.includes('rateLimits')) void mesurer($)
    return next(e)
  })

  // Le bouton, à droite de la ligne d'aide sous la zone de saisie.
  on('ui.render', { component: 'PromptHint' }, async ($, e, next) => {
    const ligne = await next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const v = await read($, etat)
    const r = await read($, resume)
    const maintenant = await $.clock.now()
    const libelle = libelleBouton(r, v.derniere, v.erreur, maintenant)
    // Un reset à faire : le même texte, en violet (conception 1.1) ; le libellé nomme toujours le bouton.
    return (
      <Box>
        <Box flexGrow={1}>{ligne}</Box>
        {boutonViolet(r, v.erreur, maintenant) ? (
          <Button key="jauge" plain label={libelle} onPress={() => appuyer($)}>
            <Text color={COULEUR_RESET}>{libelle}</Text>
          </Button>
        ) : (
          <Button key="jauge" plain label={libelle} onPress={() => appuyer($)} />
        )}
      </Box>
    )
  })
}
