import { expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

import { ajouterLigne, type Disque } from '../hooks/ecriture'

const LIGNE = { t: '2026-12-06T15:04:12.000Z', etat: 'indisponible', raison: 'essai' } as const
const CHEMIN = '/D/mesures/2026-12-06.jsonl'
type Ecrit = { path: string; text: string; ifVersion?: number }

// Le `$` d'un test est celui du moteur, pas celui d'un module : `ajouterLigne`
// reçoit donc ici un faux disque, qui tient la règle de `$.fs.write` avec
// `ifVersion` — une écriture manquée n'écrit rien.

test('E1 — une autre session écrit entre la lecture et l’écriture : on relit et on garde ses lignes', async () => {
  let contenu = 'a\n'
  let version = 7
  let autreSessionAPasser = true
  const ecrits: Ecrit[] = []
  const pauses: number[] = []
  const d: Disque = {
    fs: {
      exists: async () => true,
      stat: async () => ({ version }),
      read: async () => contenu,
      write: async (path, text, { ifVersion }) => {
        ecrits.push({ path, text, ifVersion })
        if (autreSessionAPasser) {
          // L'autre session passe : sa ligne arrive, la version bouge, notre écriture est manquée.
          autreSessionAPasser = false
          contenu = 'a\nb\n'
          version = 8
          return { isSet: false }
        }
        if (ifVersion !== version) return { isSet: false }
        contenu = text
        version += 1
        return { isSet: true }
      },
    },
    clock: { sleep: async ms => { pauses.push(ms) } },
  }

  await ajouterLigne(d, CHEMIN, LIGNE)

  expect(ecrits.map(e => e.ifVersion)).toEqual([7, 8])
  expect(ecrits.map(e => e.path)).toEqual([CHEMIN, CHEMIN])
  expect(contenu).toBe(`a\nb\n${JSON.stringify(LIGNE)}\n`)
  expect(pauses).toEqual([50])
})

test('E2 — cinq essais perdus : l’échec est nommé, et aucun essai n’écrit sans condition', async () => {
  const ecrits: Ecrit[] = []
  const pauses: number[] = []
  const d: Disque = {
    fs: {
      exists: async () => false,
      stat: async () => { throw new Error('stat inattendu : le fichier est absent') },
      read: async () => { throw new Error('read inattendu : le fichier est absent') },
      write: async (path, text, { ifVersion }) => {
        ecrits.push({ path, text, ifVersion })
        return { isSet: false }
      },
    },
    clock: { sleep: async ms => { pauses.push(ms) } },
  }

  const resultat = await ajouterLigne(d, CHEMIN, LIGNE).then(() => 'écrit', (err: Error) => err.message)

  expect(resultat).toBe('5 essais d’écriture perdus face à d’autres sessions')
  expect(ecrits.map(e => e.ifVersion)).toEqual([0, 0, 0, 0, 0])
  expect(pauses).toEqual([50, 100, 150, 200])
})

test('E3 — un fichier sans version : refus nommé, et rien n’est écrit', async () => {
  const ecrits: Ecrit[] = []
  const d: Disque = {
    fs: {
      exists: async () => true,
      stat: async () => ({}),
      read: async () => 'a\n',
      write: async (path, text, { ifVersion }) => {
        ecrits.push({ path, text, ifVersion })
        return { isSet: true }
      },
    },
    clock: { sleep: async () => {} },
  }

  const resultat = await ajouterLigne(d, CHEMIN, LIGNE).then(() => 'écrit', (err: Error) => err.message)

  expect(resultat).toBe(`${CHEMIN} : le disque ne donne pas de version, l’écriture sûre est impossible`)
  expect(ecrits).toEqual([])
})

const DEBUT = Date.parse('2026-12-06T15:04:12Z')
const FICHIER = '/Users/essai/Library/Application Support/Jauge/mesures/2026-12-06.jsonl'
const USAGE = {
  plan: {
    status: 'ok',
    plan: 'Max',
    windows: [
      { label: '5-hour limit', percentUsed: 13, resetsAt: '2026-12-06T19:00:00.358Z' },
      { label: 'Weekly · all models', percentUsed: 14, resetsAt: '2026-12-09T00:00:00.358Z' },
      { label: 'Weekly · Fable', percentUsed: 0, resetsAt: '2026-12-09T00:00:00.000Z' },
    ],
  },
}
const OK = { content: [{ type: 'text', text: JSON.stringify(USAGE) }], isError: false }
const OUVRIR = { cwd: '/', surface: 'desktop', isInteractive: true } as const
const INDICE = {
  plugin: 'jauge',
  component: 'PromptHint',
  props: { isDraft: false, isWorking: false, hint: 'Entrée pour envoyer' },
} as const

test('R1 — à l’ouverture de session, la mesure de get_usage est écrite dans le fichier du jour', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  const appels: string[] = []
  const ecrits: Ecrit[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', (_, e) => {
    appels.push(`${e.server}/${e.tool}`)
    return { value: OK }
  })
  on('fs.exists', () => ({ value: false }))
  on('fs.write', (_, e) => {
    ecrits.push(e)
    return { value: { isSet: true, version: 1 } }
  })

  await $.session.start(OUVRIR)
  await horloge.settle()

  expect(appels).toEqual(['ccd_session_mgmt/get_usage'])
  expect(ecrits).toHaveLength(1)
  expect(ecrits[0]?.path).toBe(FICHIER)
  expect(ecrits[0]?.ifVersion).toBe(0)
  const ligne = JSON.parse(ecrits[0]?.text ?? '')
  expect(ligne.etat).toBe('ok')
  expect(ligne.jauges.map((j: { pct: number }) => j.pct)).toEqual([13, 14, 0])
})

test('R2 — une nouvelle mesure part toutes les 5 minutes, pas avant', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  let appels = 0
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => {
    appels += 1
    return { value: OK }
  })
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ value: { isSet: true, version: 1 } }))

  await $.session.start(OUVRIR)
  await horloge.settle()
  await horloge.advance(299_000)
  expect(appels).toBe(1)
  await horloge.advance(1_000)
  expect(appels).toBe(2)
})

test('R3 — get_usage qui échoue donne une ligne « indisponible » avec la raison, jamais un silence', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  const ecrits: Ecrit[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  // Un hook de test qui lève est sauté ; c'est `{ deny }` qui fait rejeter l'appel du module.
  on('mcp.call', () => ({ deny: 'serveur absent' }))
  on('fs.exists', () => ({ value: false }))
  on('fs.write', (_, e) => {
    ecrits.push(e)
    return { value: { isSet: true, version: 1 } }
  })

  await $.session.start(OUVRIR)
  await horloge.settle()

  const ligne = JSON.parse(ecrits[0]?.text ?? '')
  expect(ligne.etat).toBe('indisponible')
  // Le moteur préfixe la raison d'un refus par le module et l'appel refusé.
  expect(ligne.raison).toBe('get_usage a échoué : jauge: $.mcp.call: serveur absent')
})

test('R4 — une écriture refusée est nommée sur le bouton, pas avalée', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => ({ value: OK }))
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ deny: 'EACCES : écriture refusée' }))

  await $.session.start(OUVRIR)
  await horloge.settle()

  const ui = await $.ui.mount({ ...INDICE, surface: 'desktop' })
  const bouton = await ui.find({ type: 'Button', key: 'jauge' })
  // Libellé coupé à 60 caractères ; le message entier s'obtient en appuyant (B3).
  expect(bouton?.props['label']).toBe('Jauge : mesure non écrite : jauge: $.fs.write: EACCES : écr…')
  await ui.unmount()
})

test('R5 — une jauge qui bouge déclenche une mesure ; un contexte qui bouge seul, non', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  let appels = 0
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.measure', (_, e) => ({ changed: e.changed }))
  on('mcp.call', () => {
    appels += 1
    return { value: OK }
  })
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ value: { isSet: true, version: 1 } }))
  const mesure = { context: { window: 200_000 }, rateLimits: [{ kind: 'weekly', percentUsed: 15 }] }

  await $.session.start(OUVRIR)
  await horloge.settle()
  expect(appels).toBe(1)

  await $.session.measure({ ...mesure, changed: ['context'] })
  await horloge.settle()
  expect(appels).toBe(1)

  await $.session.measure({ ...mesure, changed: ['rateLimits'] })
  await horloge.settle()
  expect(appels).toBe(2)
})

test('B1 — le bouton affiche la dernière mesure, sur chaque surface', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => ({ value: OK }))
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ value: { isSet: true, version: 1 } }))
  await $.session.start(OUVRIR)
  await horloge.settle()

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...INDICE, surface })
    const bouton = await ui.find({ type: 'Button', key: 'jauge' })
    expect(bouton?.props['label']).toBe('Quota 14 % · Jauge ne tourne pas')
    await ui.unmount()
  }
})

test('B2 — le bouton ouvre la fenêtre de Jauge, et dit quand elle n’est pas installée', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  const lances: (readonly string[])[] = []
  const toasts: string[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => ({ value: OK }))
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ value: { isSet: true, version: 1 } }))
  on('process.run', (_, e) => {
    lances.push(e.argv)
    return { value: { exitCode: 1, stdout: '', stderr: 'no application', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.toast', (_, e) => {
    toasts.push(e.text ?? '')
    return { value: undefined }
  })
  await $.session.start(OUVRIR)
  await horloge.settle()

  const ui = await $.ui.mount({ ...INDICE, surface: 'desktop' })
  await ui.press({ key: 'jauge' })

  expect(lances).toEqual([['/usr/bin/open', 'jauge://fenetre']])
  expect(toasts).toEqual(['Jauge n’est pas installée : l’adresse jauge://fenetre n’ouvre rien.'])
  await ui.unmount()
})

test('B3 — avec une erreur en cours, le bouton montre le message entier au lieu d’ouvrir la fenêtre', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  const lances: (readonly string[])[] = []
  const toasts: string[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => ({ value: OK }))
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ deny: 'EACCES : écriture refusée' }))
  on('process.run', (_, e) => {
    lances.push(e.argv)
    return { value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.toast', (_, e) => {
    toasts.push(e.text ?? '')
    return { value: undefined }
  })
  await $.session.start(OUVRIR)
  await horloge.settle()

  const ui = await $.ui.mount({ ...INDICE, surface: 'desktop' })
  await ui.press({ key: 'jauge' })

  expect(toasts).toEqual(['Jauge : mesure non écrite : jauge: $.fs.write: EACCES : écriture refusée'])
  expect(lances).toEqual([])
  await ui.unmount()
})

test('B4 — un lancement de « open » refusé est nommé, pas avalé', async ($, on) => {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  const toasts: string[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => ({ value: OK }))
  on('fs.exists', () => ({ value: false }))
  on('fs.write', () => ({ value: { isSet: true, version: 1 } }))
  on('process.run', () => ({ deny: 'refusé par une règle' }))
  on('ui.toast', (_, e) => {
    toasts.push(e.text ?? '')
    return { value: undefined }
  })
  await $.session.start(OUVRIR)
  await horloge.settle()

  const ui = await $.ui.mount({ ...INDICE, surface: 'desktop' })
  await ui.press({ key: 'jauge' })

  expect(toasts).toEqual(['Jauge : la fenêtre ne s’ouvre pas : jauge: $.process.run: refusé par une règle'])
  await ui.unmount()
})

// Étape 4c : le bouton, monté sur chaque surface, avec un vrai resume.json lu par le module.
const RESUME = '/Users/essai/Library/Application Support/Jauge/resume.json'
const resumeAvec = (reset: unknown) => JSON.stringify({
  genere_le: '2026-12-06T15:04:00Z', semaine_pct: 62, prevision_p50: 104, risque: 0.02, reset_a_faire: reset,
})

async function boutonAvecResume($: Parameters<TestBody>[0], on: Parameters<TestBody>[1], texte: string) {
  const horloge = mock.clock(on, { now: DEBUT })
  mock.env(on, { HOME: '/Users/essai' })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('mcp.call', () => ({ value: OK }))
  on('fs.exists', (_, e) => ({ value: e.path === RESUME }))
  on('fs.read', () => ({ value: texte }))
  on('fs.write', () => ({ value: { isSet: true, version: 1 } }))
  await $.session.start(OUVRIR)
  await horloge.settle()
}

test('B5 — un reset à faire : le bouton le nomme et se colore en violet, sur chaque surface', async ($, on) => {
  await boutonAvecResume($, on, resumeAvec({ sorte: 'fable', vers: '2026-12-06T15:49:00Z' }))
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...INDICE, surface })
    const bouton = await ui.find({ type: 'Button', key: 'jauge' })
    expect(String(bouton?.props['label'])).toMatch(/^Quota 62 % → 104 % · reset Fable vers \d{1,2} h( \d\d)?$/)
    const texte = await ui.find({ type: 'Text', text: /reset Fable/ })
    expect(texte?.props['color']).toBe('merged')
    expect(texte?.text).toBe(bouton?.props['label'])
    await ui.unmount()
  }
})

test('B6 — aucun reset à faire : le bouton garde son libellé, sans couleur', async ($, on) => {
  await boutonAvecResume($, on, resumeAvec(null))
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...INDICE, surface })
    const bouton = await ui.find({ type: 'Button', key: 'jauge' })
    expect(bouton?.props['label']).toBe('Quota 62 % → 104 %')
    expect(await ui.find({ type: 'Text', text: /Quota/ })).toBeUndefined()
    await ui.unmount()
  }
})
