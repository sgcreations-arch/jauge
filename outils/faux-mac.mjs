// Un faux Mac aux totaux connus, pour éprouver la confrontation jauge-releve / compter-jetons.
// Valeurs inventées. Les totaux attendus sont calculés à la main, pas par un des deux outils.
//   node outils/faux-mac.mjs <dossier>   puis   jauge-releve --racine <dossier>
//                                        et     node outils/compter-jetons.mjs --projets <dossier>/projects
// Les deux sorties TOTAL doivent égaler <dossier>/attendu.txt.
import { existsSync, mkdirSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const racine = process.argv[2]
if (!racine) { console.error('Usage : node outils/faux-mac.mjs <dossier>'); process.exit(2) }
// Le dossier est effacé avant d'être réécrit : seulement s'il est vide ou vient de cet outil.
if (existsSync(racine) && readdirSync(racine).length > 0 && !existsSync(join(racine, 'attendu.txt'))) {
  console.error(`Refus : ${racine} existe et ne vient pas de faux-mac.mjs (pas d'attendu.txt) ; rien n'est effacé.`)
  process.exit(1)
}
rmSync(racine, { recursive: true, force: true })
const ligne = ({ id, req, modele = 'claude-opus-5-5', t, entree, sortie, lecture, ecriture, detail, agent }) => {
  const usage = { input_tokens: entree, output_tokens: sortie, cache_read_input_tokens: lecture, cache_creation_input_tokens: ecriture }
  if (detail) usage.cache_creation = { ephemeral_5m_input_tokens: detail[0], ephemeral_1h_input_tokens: detail[1] }
  const l = { type: 'assistant', timestamp: t, sessionId: 'sess-1', cwd: '/Users/essai/projet', entrypoint: 'claude-desktop',
    message: { id, model: modele, role: 'assistant', content: [{ type: 'text', text: 'bonjour' }], usage } }
  if (req) l.requestId = req
  if (agent) { l.agentId = agent; l.isSidechain = true }
  return JSON.stringify(l)
}
const principal = [
  // m1 écrit trois fois : sortie 201, 4, puis 150 — la plus grande (201) doit gagner, la dernière (150) non.
  ligne({ id: 'm1', req: 'r1', t: '2026-12-06T10:00:00.000Z', entree: 5, sortie: 201, lecture: 100, ecriture: 3, detail: [3, 0] }),
  ligne({ id: 'm1', req: 'r1', t: '2026-12-06T10:00:01.000Z', entree: 5, sortie: 4, lecture: 100, ecriture: 3, detail: [3, 0] }),
  ligne({ id: 'm1', req: 'r1', t: '2026-12-06T10:00:02.000Z', entree: 5, sortie: 150, lecture: 100, ecriture: 3, detail: [3, 0] }),
  ligne({ id: 'm2', req: 'r2', modele: 'claude-haiku-5-5', t: '2026-12-06T10:01:00.000Z', entree: 7, sortie: 9, lecture: 0, ecriture: 0 }),
  ligne({ id: 'ms', modele: '<synthetic>', t: '2026-12-06T10:02:00.000Z', entree: 0, sortie: 0, lecture: 0, ecriture: 0 }),
]
const sousAgent = [
  ligne({ id: 'm3', req: 'r3', t: '2026-12-06T10:03:00.000Z', entree: 1, sortie: 2, lecture: 0, ecriture: 0, detail: [0, 0], agent: 'a1' }),
]
const projet = join(racine, 'projects', '-Users-essai-projet')
mkdirSync(join(projet, 'sess-1', 'subagents'), { recursive: true })
writeFileSync(join(projet, 'sess-1.jsonl'), principal.join('\n') + '\n')
writeFileSync(join(projet, 'sess-1', 'subagents', 'agent-a1.jsonl'), sousAgent.join('\n') + '\n')
// Calculés à la main : opus = m1 (5, 201, 100, 3, 3, 0) + m3 (1, 2, 0, 0, 0, 0) ; haiku = m2, sans détail.
writeFileSync(join(racine, 'attendu.txt'), [
  'TOTAL claude-haiku-5-5 1 7 9 0 0 — —',
  'TOTAL claude-opus-5-5 2 6 203 100 3 3 0',
].join('\n') + '\n')
console.log('faux Mac écrit :', racine)
