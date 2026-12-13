import type { LigneMesure } from '../types'
import { ajouterA } from './mesure'

export const ESSAIS_ECRITURE = 5

/**
 * Ce qu'`ajouterLigne` prend du `$` d'un module, et rien d'autre.
 *
 * Le module lui passe son propre `$`. Un test, lui, ne tient pas le `$` d'un
 * module (le sien est celui du moteur, aux appels d'une autre forme) : il passe
 * un faux disque de cette forme.
 */
export type Disque = {
  fs: {
    exists(path: string): Promise<boolean>
    stat(path: string): Promise<{ version?: number }>
    read(path: string): Promise<string>
    write(path: string, data: string, options: { ifVersion: number }): Promise<{ isSet: boolean }>
  }
  clock: { sleep(ms: number): Promise<void> }
}

/**
 * Ajoute `ligne` au fichier `chemin`, sans perdre ce qu'une autre session y a mis.
 *
 * `$.fs` n'a pas d'ajout en fin de fichier : on lit, on ajoute, et l'on n'écrit
 * que si le fichier est encore à la version lue (0 : encore absent). Une autre
 * session passée entre-temps fait manquer l'écriture, sans rien écrire ; on relit
 * alors, et l'on réessaie, jusqu'à ESSAIS_ECRITURE fois. Au-delà, l'échec est
 * nommé : une mesure perdue se dit, elle ne se tait pas.
 */
export async function ajouterLigne(d: Disque, chemin: string, ligne: LigneMesure): Promise<void> {
  for (let essai = 1; essai <= ESSAIS_ECRITURE; essai++) {
    let version = 0
    let contenu = ''
    if (await d.fs.exists(chemin)) {
      const lu = (await d.fs.stat(chemin)).version
      // Sans version, aucune écriture conditionnelle n'est possible : écrire quand
      // même pourrait effacer la ligne d'une autre session. On refuse, en le disant.
      if (lu === undefined) throw new Error(`${chemin} : le disque ne donne pas de version, l’écriture sûre est impossible`)
      version = lu
      contenu = await d.fs.read(chemin)
    }
    const r = await d.fs.write(chemin, ajouterA(contenu, ligne), { ifVersion: version })
    if (r.isSet) return
    if (essai < ESSAIS_ECRITURE) await d.clock.sleep(50 * essai)
  }
  throw new Error(`${ESSAIS_ECRITURE} essais d’écriture perdus face à d’autres sessions`)
}
