import { expect, test } from 'claude-code/testing'
import type { McpToolResult } from 'claude-code'

import { ajouterA, boutonViolet, cheminDuJour, libelleBouton, lireResume, lireUsage, texteHeure } from '../hooks/mesure'

const T = '2026-12-06T15:04:12.000Z'

const reponse = (corps: unknown, isError = false): McpToolResult => ({
  content: [{ type: 'text', text: typeof corps === 'string' ? corps : JSON.stringify(corps) }],
  isError,
})

// Forme constatée le 06/12/2026 par un appel réel à get_usage ; valeurs inventées.
const USAGE_OK = {
  plan: {
    status: 'ok',
    plan: 'Max',
    windows: [
      { label: '5-hour limit', percentUsed: 13, resetsAt: '2026-12-06T19:00:00.358Z', resetsIn: '3h 56m' },
      { label: 'Weekly · all models', percentUsed: 14, resetsAt: '2026-12-09T00:00:00.358Z', resetsIn: '2d 8h' },
      { label: 'Weekly · Fable', percentUsed: 0, resetsAt: '2026-12-09T00:00:00.000Z', resetsIn: '2d 8h' },
    ],
    extraUsage: { enabled: false, currency: 'USD' },
  },
  context: { session: 'self', status: 'ok' },
}

test('M1 — une réponse ok devient une ligne avec chaque jauge, son % et sa remise à zéro', async () => {
  expect(lireUsage(reponse(USAGE_OK), T)).toEqual({
    t: T,
    etat: 'ok',
    forfait: 'Max',
    jauges: [
      { libelle: '5-hour limit', pct: 13, remise: '2026-12-06T19:00:00.358Z' },
      { libelle: 'Weekly · all models', pct: 14, remise: '2026-12-09T00:00:00.358Z' },
      { libelle: 'Weekly · Fable', pct: 0, remise: '2026-12-09T00:00:00.000Z' },
    ],
  })
})

test('M2 — « not_applicable » est nommé, sans jauges', async () => {
  const l = lireUsage(reponse({ plan: { status: 'not_applicable', note: 'clé d’API' } }), T)
  expect(l).toEqual({ t: T, etat: 'non_applicable', raison: 'clé d’API' })
})

test('M3 — « unavailable » et une erreur de l’outil donnent « indisponible » avec la raison reçue', async () => {
  expect(lireUsage(reponse({ plan: { status: 'unavailable', note: 'réessaie plus tard' } }), T)).toEqual({
    t: T, etat: 'indisponible', raison: 'réessaie plus tard',
  })
  expect(lireUsage(reponse('serveur absent', true), T)).toEqual({ t: T, etat: 'indisponible', raison: 'serveur absent' })
})

test('M4 — une réponse illisible, ou sans « plan », ou sans « windows », est nommée et non devinée', async () => {
  expect(lireUsage(reponse('pas du json'), T).raison).toBe('réponse de get_usage illisible')
  expect(lireUsage(reponse({ autre: 1 }), T).raison).toBe('réponse de get_usage sans « plan »')
  expect(lireUsage(reponse({ plan: { status: 'ok' } }), T).raison).toBe('réponse de get_usage sans « windows »')
})

test('M5 — une jauge au % ou à la remise illisibles est gardée, avec null, jamais écartée', async () => {
  const l = lireUsage(reponse({ plan: { status: 'ok', windows: [{ label: 'Weekly · Nouveau', percentUsed: 'x' }] } }), T)
  expect(l.etat).toBe('ok')
  expect(l.forfait).toBeUndefined()
  expect(l.jauges).toEqual([{ libelle: 'Weekly · Nouveau', pct: null, remise: null }])
})

test('M6 — le fichier est celui du jour UTC de la mesure', async () => {
  expect(cheminDuJour('/D', '2026-12-06T23:59:59.000Z')).toBe('/D/mesures/2026-12-06.jsonl')
  expect(cheminDuJour('/D', '2026-12-07T00:00:00.000Z')).toBe('/D/mesures/2026-12-07.jsonl')
})

test('M7 — ajouter une ligne ne touche pas aux lignes d’avant, et répare une fin sans retour à la ligne', async () => {
  const l = { t: T, etat: 'indisponible', raison: 'x' } as const
  const json = JSON.stringify(l)
  expect(ajouterA('', l)).toBe(`${json}\n`)
  expect(ajouterA('a\n', l)).toBe(`a\n${json}\n`)
  expect(ajouterA('a', l)).toBe(`a\n${json}\n`)
})

test('M8 — le bouton montre la prévision quand l’appli tourne, sinon la dernière mesure, et dit pourquoi', async () => {
  const now = Date.parse('2026-12-06T15:10:00Z')
  const frais = { genere_le: '2026-12-06T15:05:00Z', semaine_pct: 14, prevision_p50: 31, risque: 0.02, reset_a_faire: null }
  const ok = lireUsage(reponse(USAGE_OK), T)

  expect(libelleBouton(frais, ok, null, now)).toBe('Quota 14 % → 31 %')
  expect(libelleBouton({ ...frais, risque: 0.6 }, ok, null, now)).toBe('Quota 14 % → 31 % ⚠')
  expect(libelleBouton({ ...frais, prevision_p50: null, risque: null }, ok, null, now)).toBe('Quota 14 %')
  // Résumé vieux de plus de 10 minutes : l'appli ne tourne pas.
  expect(libelleBouton({ ...frais, genere_le: '2026-12-06T14:59:00Z' }, ok, null, now)).toBe('Quota 14 % · Jauge ne tourne pas')
  expect(libelleBouton(null, ok, null, now)).toBe('Quota 14 % · Jauge ne tourne pas')
  expect(libelleBouton(null, null, null, now)).toBe('Quota : en attente de mesure')
  expect(libelleBouton(null, { t: T, etat: 'indisponible', raison: 'serveur absent' }, null, now)).toBe('Quota indisponible : serveur absent')
  expect(libelleBouton('illisible', ok, null, now)).toBe('Jauge : résumé illisible')
  expect(libelleBouton(frais, ok, 'mesure non écrite : EACCES', now)).toBe('Jauge : mesure non écrite : EACCES')
})

test('M9 — un résumé hors contrat est « illisible », jamais lu à moitié', async () => {
  expect(lireResume('{"genere_le":"2026-12-06T15:05:00Z","semaine_pct":14,"prevision_p50":null,"risque":null,"reset_a_faire":null}')).toEqual({
    genere_le: '2026-12-06T15:05:00Z', semaine_pct: 14, prevision_p50: null, risque: null, reset_a_faire: null,
  })
  expect(lireResume('pas du json')).toBe('illisible')
  expect(lireResume('{"genere_le":"hier","semaine_pct":14,"prevision_p50":null,"risque":null}')).toBe('illisible')
  expect(lireResume('{"genere_le":"2026-12-06T15:05:00Z","semaine_pct":"14","prevision_p50":null,"risque":null}')).toBe('illisible')
  expect(lireResume('{"genere_le":"2026-12-06T15:05:00Z","semaine_pct":14}')).toBe('illisible')
})

// Étape 4c : un reset à faire colore le bouton en violet et le nomme (conception 1.1, 1.4).
const AVEC_RESET = {
  genere_le: '2026-12-09T14:19:00Z', semaine_pct: 62, prevision_p50: 104, risque: 0.6,
  reset_a_faire: { sorte: 'fable', vers: '2026-12-09T14:49:00Z' },
} as const
const MAINTENANT = Date.parse('2026-12-09T14:20:00Z')
const PARIS_HIVER = () => -60

test('M10 — un reset à faire est nommé sur le bouton, à l’heure du Mac, après le ⚠ du risque', async () => {
  expect(libelleBouton(AVEC_RESET, null, null, MAINTENANT, PARIS_HIVER)).toBe('Quota 62 % → 104 % ⚠ · reset Fable vers 15 h 49')
  const complet = { ...AVEC_RESET, risque: 0.02, reset_a_faire: { sorte: 'complet', vers: '2026-12-09T15:00:00Z' } } as const
  expect(libelleBouton(complet, null, null, MAINTENANT, PARIS_HIVER)).toBe('Quota 62 % → 104 % · reset complet vers 16 h')
  expect(libelleBouton({ ...AVEC_RESET, prevision_p50: null, risque: null }, null, null, MAINTENANT, () => 0))
    .toBe('Quota 62 % · reset Fable vers 14 h 49')
  // Sans reset à faire, le libellé ne change pas (M8).
  expect(libelleBouton({ ...AVEC_RESET, reset_a_faire: null }, null, null, MAINTENANT, PARIS_HIVER)).toBe('Quota 62 % → 104 % ⚠')
})

test('M11 — le violet : un résumé frais qui porte un reset à faire, et aucune erreur en cours', async () => {
  expect(boutonViolet(AVEC_RESET, null, MAINTENANT)).toBe(true)
  expect(boutonViolet({ ...AVEC_RESET, reset_a_faire: null }, null, MAINTENANT)).toBe(false)
  // Plus de 10 min : l'appli ne tourne pas, le reset n'est plus sûr ; le libellé ne le nomme plus non plus.
  const vieux = { ...AVEC_RESET, genere_le: '2026-12-09T14:09:00Z' }
  expect(boutonViolet(vieux, null, MAINTENANT)).toBe(false)
  expect(libelleBouton(vieux, null, null, MAINTENANT, PARIS_HIVER)).toBe('Quota : en attente de mesure')
  expect(boutonViolet(AVEC_RESET, 'mesure non écrite : EACCES', MAINTENANT)).toBe(false)
  expect(boutonViolet('illisible', null, MAINTENANT)).toBe(false)
  expect(boutonViolet(null, null, MAINTENANT)).toBe(false)
})

test('M12 — reset_a_faire est exigé : absent, d’une sorte inconnue ou à l’heure illisible, le résumé est « illisible »', async () => {
  const base = '"genere_le":"2026-12-09T14:19:00Z","semaine_pct":62,"prevision_p50":104,"risque":0.6'
  expect(lireResume(`{${base},"reset_a_faire":{"sorte":"fable","vers":"2026-12-09T14:49:00Z"}}`)).toEqual(AVEC_RESET)
  expect(lireResume(`{${base}}`)).toBe('illisible')
  expect(lireResume(`{${base},"reset_a_faire":{"sorte":"partiel","vers":"2026-12-09T14:49:00Z"}}`)).toBe('illisible')
  expect(lireResume(`{${base},"reset_a_faire":{"sorte":"fable","vers":"vers 15 h"}}`)).toBe('illisible')
  expect(lireResume(`{${base},"reset_a_faire":{"sorte":"fable"}}`)).toBe('illisible')
  expect(lireResume(`{${base},"reset_a_faire":"fable"}`)).toBe('illisible')
})

test('M13 — l’heure s’écrit comme dans le menu de l’appli : « 9 h 05 », « 16 h », et suit l’heure d’été', async () => {
  expect(texteHeure(Date.parse('2026-12-09T08:05:00Z'), -60)).toBe('9 h 05')
  expect(texteHeure(Date.parse('2026-12-09T15:00:59Z'), -60)).toBe('16 h')
  expect(texteHeure(Date.parse('2026-12-09T23:30:00Z'), -60)).toBe('0 h 30')
  expect(texteHeure(Date.parse('2027-07-01T13:00:00Z'), -120)).toBe('15 h')
})
