// Confronte un resume.json écrit par l'appli aux VRAIES fonctions du module (module/hooks/mesure.ts) :
// lireResume doit l'accepter, et libelleBouton dire « Quota … » tant qu'il est frais, puis
// « … Jauge ne tourne pas » au-delà de 10 min ; boutonViolet dire si un reset à faire le colore.
// Node lit le TypeScript du module tel quel.
//   node outils/verifier-resume.mjs <resume.json>
import { readFileSync } from 'node:fs'
import { fileURLToPath, pathToFileURL } from 'node:url'

const fichier = process.argv[2]
if (!fichier) {
  console.error('Usage : node outils/verifier-resume.mjs <resume.json>')
  process.exit(2)
}
const module = fileURLToPath(new URL('../module/hooks/mesure.ts', import.meta.url))
const { boutonViolet, lireResume, libelleBouton, RESUME_FRAIS_MS } = await import(pathToFileURL(module).href)
const lu = lireResume(readFileSync(fichier, 'utf8'))
if (lu === 'illisible') {
  console.log('ÉCHEC : lireResume rend « illisible »')
  process.exit(1)
}
console.log('lireResume :', JSON.stringify(lu))
const t = Date.parse(lu.genere_le)
const derniere = { t: lu.genere_le, etat: 'ok', jauges: [{ libelle: 'Weekly · all models', pct: lu.semaine_pct, remise: null }] }
console.log('bouton à +1 min :', libelleBouton(lu, derniere, null, t + 60_000))
console.log('violet à +1 min :', boutonViolet(lu, null, t + 60_000) ? 'oui' : 'non')
console.log('bouton à +11 min :', libelleBouton(lu, derniere, null, t + RESUME_FRAIS_MS + 60_000))
