// Comptage indépendant des jetons des transcriptions, pour confronter jauge-releve (règle 1 :
// attester l'effet). La même règle, écrite une seconde fois et autrement : réponses de modèle
// portant un usage, <synthetic> écarté, une réponse par (message.id, requestId), le maximum
// de chaque champ, la première date. N'affiche que des nombres et des noms de modèle.
//   node outils/compter-jetons.mjs [--avant <date ISO>] [--projets <dossier>]
// `--projets` lit un autre dossier que ~/.claude/projects : celui d'un faux Mac, aux totaux connus.
import { readdirSync, readFileSync } from 'node:fs'
import { userInfo } from 'node:os'
import { join } from 'node:path'

const i = process.argv.indexOf('--avant')
const avant = i > 0 ? Date.parse(process.argv[i + 1]) : Infinity
if (Number.isNaN(avant)) {
  console.error('--avant illisible')
  process.exit(2)
}
const plusGrand = (a, b) => (a === null ? b : b === null ? a : Math.max(a, b))
const reponses = new Map()
let ecartees = 0
const lire = f => {
  const texte = readFileSync(f, 'utf8')
  for (const brut of texte.slice(0, texte.lastIndexOf('\n') + 1).split('\n')) {
    if (!brut.includes('"usage"')) continue
    let l
    try { l = JSON.parse(brut) } catch { continue }
    const m = l.message
    const u = m?.usage
    if (l.type !== 'assistant' || !u || m.model === '<synthetic>') continue
    const nombres = [u.input_tokens, u.output_tokens, u.cache_read_input_tokens, u.cache_creation_input_tokens]
    if (typeof m.id !== 'string' || typeof m.model !== 'string' || typeof l.sessionId !== 'string'
        || Number.isNaN(Date.parse(l.timestamp)) || !nombres.every(Number.isInteger)) { ecartees++; continue }
    const r = {
      modele: m.model, t: Date.parse(l.timestamp), e: u.input_tokens, s: u.output_tokens,
      lc: u.cache_read_input_tokens, ec: u.cache_creation_input_tokens,
      e5: u.cache_creation?.ephemeral_5m_input_tokens ?? null, e1: u.cache_creation?.ephemeral_1h_input_tokens ?? null,
    }
    const cle = `${m.id}\u0000${l.requestId ?? ''}`
    const a = reponses.get(cle)
    reponses.set(cle, a === undefined ? r : {
      modele: a.modele, t: Math.min(a.t, r.t), e: Math.max(a.e, r.e), s: Math.max(a.s, r.s),
      lc: Math.max(a.lc, r.lc), ec: Math.max(a.ec, r.ec), e5: plusGrand(a.e5, r.e5), e1: plusGrand(a.e1, r.e1),
    })
  }
}
const marcher = d => {
  for (const n of readdirSync(d, { withFileTypes: true })) {
    const p = join(d, n.name)
    if (n.isDirectory()) marcher(p)
    else if (n.name.endsWith('.jsonl')) lire(p)
  }
}
// Le dossier personnel vient du compte, pas de la variable HOME : comme jauge-releve (règle 5).
const p = process.argv.indexOf('--projets')
marcher(p > 0 ? process.argv[p + 1] : join(userInfo().homedir, '.claude/projects'))

const totaux = new Map()
for (const r of reponses.values()) {
  if (!(r.t < avant)) continue
  const t = totaux.get(r.modele) ?? { n: 0, e: 0, s: 0, lc: 0, ec: 0, e5: null, e1: null }
  t.n++; t.e += r.e; t.s += r.s; t.lc += r.lc; t.ec += r.ec
  if (r.e5 !== null) t.e5 = (t.e5 ?? 0) + r.e5
  if (r.e1 !== null) t.e1 = (t.e1 ?? 0) + r.e1
  totaux.set(r.modele, t)
}
const n = v => (v === null ? '—' : String(v))
for (const [modele, t] of [...totaux].sort((a, b) => (a[0] < b[0] ? -1 : 1))) {
  console.log(`TOTAL ${modele} ${t.n} ${t.e} ${t.s} ${t.lc} ${t.ec} ${n(t.e5)} ${n(t.e1)}`)
}
// Sur la sortie d'erreur : la comparaison des TOTAL n'en est pas troublée, mais rien n'est tu.
console.error(`lignes de réponse écartées (champ manquant) : ${ecartees}`)
