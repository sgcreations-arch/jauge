// Contre-épreuve : chaque panne, réintroduite seule sur une copie du paquet, doit faire
// tomber au moins un test ; le témoin (aucune panne) doit tout passer. Ancre comptée :
// exactement une correspondance, sinon arrêt (règle 10). La copie garde son .build, pour
// que chaque passage ne recompile que ce qui change.
//   node outils/contre-epreuve.mjs <pannes.json> <dossier de copie>
// pannes.json : [{ "nom": "…", "fichier": "Sources/…", "remplacements": [["avant", "après"], …] }]
// Des pannes toutes sous module/ sont éprouvées par « claude plugin test » (la commande de
// $CLAUDE_BIN, sinon la plus récente que l'app Claude embarque), les autres par « swift test » ;
// un fichier qui mêle les deux est refusé.
import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const DEPOT = fileURLToPath(new URL('..', import.meta.url))
const [fichierPannes, copie] = process.argv.slice(2)
if (!fichierPannes || !copie) {
  console.error('Usage : node outils/contre-epreuve.mjs <pannes.json> <dossier de copie>')
  process.exit(2)
}
mkdirSync(copie, { recursive: true })
const pannes = JSON.parse(readFileSync(fichierPannes, 'utf8'))
const duModule = pannes.filter(p => p.fichier.startsWith('module/')).length
if (duModule !== 0 && duModule !== pannes.length) {
  console.error('Pannes mêlées : toutes sous module/, ou aucune.')
  process.exit(2)
}
const module = duModule !== 0
function commandeClaude() {
  if (process.env.CLAUDE_BIN) return process.env.CLAUDE_BIN
  const base = join(process.env.HOME ?? '', 'Library/Application Support/Claude/claude-code')
  const trouvees = readdirSync(base).flatMap(v => readdirSync(join(base, v)).map(h => join(base, v, h, 'claude.app/Contents/MacOS/claude')))
    .filter(c => existsSync(c))
  trouvees.sort((a, b) => a.localeCompare(b, undefined, { numeric: true }))
  if (trouvees.length === 0) {
    console.error('Aucune commande claude trouvée ; poser CLAUDE_BIN.')
    process.exit(2)
  }
  return trouvees[trouvees.length - 1]
}
const [commande, args] = module
  ? [commandeClaude(), ['plugin', 'test', join(copie, 'module')]]
  : ['swift', ['test', '--package-path', copie]]
for (const p of [...pannes, { nom: 'témoin — aucune panne', fichier: null, remplacements: [] }]) {
  execFileSync('rsync', ['-a', '--delete', '--exclude', '.build', '--exclude', '.git', DEPOT, `${copie}/`])
  for (const [avant, apres] of p.remplacements) {
    const f = join(copie, p.fichier)
    const s = readFileSync(f, 'utf8')
    const n = s.split(avant).length - 1
    if (n !== 1) {
      console.error(`ANCRE ${n === 0 ? 'INTROUVABLE' : `AMBIGUË (${n})`} — ${p.nom}`)
      process.exit(1)
    }
    writeFileSync(f, s.split(avant).join(apres))
  }
  let sortie
  let code = 0
  try {
    sortie = execFileSync(commande, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
  } catch (e) {
    sortie = `${e.stdout ?? ''}${e.stderr ?? ''}`
    code = e.status ?? 1
  }
  // Le symbole devant « Test » change selon le terminal : on lit le nom affiché, pas le symbole.
  // swift test : « Test "RJ6 — …" failed after » ; claude plugin test : « (fail) M10 — … », et un
  // fichier qui ne se charge pas : « (fail) the file did not load », nommé « chargement ».
  const echecs = [...new Set(sortie.split('\n').flatMap(l => {
    if (/ failed after /.test(l)) return [l.match(/Test "([A-Z]{2}\d+)/)?.[1]]
    if (/^\(fail\) the file did not load/.test(l)) return ['chargement']
    return [l.match(/^\(fail\) ([A-Z]{1,2}\d+) /)?.[1]]
  }).filter(Boolean))]
  const temoin = p.fichier === null
  const etat = code === 0
    ? (temoin ? 'tout passe' : 'NE MORD PAS — aucun test ne tombe')
    : echecs.length > 0 ? `échecs : ${echecs.join(' ')}`
    : /error:/.test(sortie) ? 'NE COMPILE PAS' : `échec sans test nommé (code ${code})`
  console.log(`== ${p.nom}\n   ${etat}`)
}
