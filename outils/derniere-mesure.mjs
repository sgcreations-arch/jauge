// Contrôle indépendant du menu : la dernière mesure « ok » du module, lue directement dans ses
// fichiers du dossier de Jauge, sans passer par le cache ni par les calculs. N'affiche que son
// instant, et le pourcentage et la remise de chaque jauge.
//   node outils/derniere-mesure.mjs <dossier mesures>
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'

const dossier = process.argv[2]
const fichiers = readdirSync(dossier).filter(f => /^\d{4}-\d{2}-\d{2}\.jsonl$/.test(f)).sort()
let derniere = null
for (const f of fichiers.slice(-2)) {
  for (const ligne of readFileSync(join(dossier, f), 'utf8').split('\n')) {
    if (ligne.trim() === '') continue
    let m
    try { m = JSON.parse(ligne) } catch { continue }
    if (m.etat === 'ok' && (derniere === null || m.t > derniere.t)) derniere = m
  }
}
if (derniere === null) { console.log('aucune mesure ok'); process.exit(1) }
const heure = new Date(derniere.t).toLocaleString('fr-FR', { timeZone: 'Europe/Paris' })
console.log(`dernière mesure du module : ${heure} (heure de Paris)`)
for (const j of derniere.jauges ?? []) console.log(`  ${j.libelle} : ${j.pct} %` + (j.remise ? `, remise ${new Date(j.remise).toLocaleString('fr-FR', { timeZone: 'Europe/Paris' })}` : ''))
