# Jauge

Jauge suit le quota de votre abonnement Claude depuis la barre des menus du Mac, et prévoit où
finira votre semaine.

- **Dans la barre des menus** : la semaine en cours et sa fin prévue, par exemple « 17 % → 29 % ».
- **Dans le menu** : chaque limite (semaine, semaine par modèle, 5 heures) avec sa remise à zéro, le
  budget du jour, les resets gratuits et ce qui consomme en ce moment.
- **Dans la fenêtre** : cinq onglets — Semaine, Qui consomme, Resets, Forfait, Réglages.
- **Des notifications** : dépassement prévu, seuils atteints, emballement, resets gratuits, mesure
  perdue ; chacune se règle dans l'onglet Réglages.

L'interface est en français. Jauge est un projet indépendant, sans lien avec Anthropic.

## Comment elle mesure

Deux pièces, toutes deux locales :

- **Un module pour l'appli Claude** (`module/`) : toutes les 5 minutes, il demande à Claude le
  pourcentage de chaque limite (`get_usage`) et l'écrit dans
  `~/Library/Application Support/Jauge/mesures/`.
- **L'appli Jauge** lit ces mesures, et compte les jetons des transcriptions de Claude Code
  (`~/.claude/projects`) dans une base SQLite locale, pour la prévision et l'onglet Qui consomme.

**Ce que Jauge garde** : des nombres et des dates — jetons par réponse, modèle, dossier du projet,
titre de session, pourcentages. **Jamais** le texte des demandes ni des réponses, ni ce que les outils
lisent ou écrivent, ni les identifiants de compte. **Rien ne quitte le Mac** : Jauge n'appelle aucun
service en ligne ; les pourcentages viennent de l'appli Claude elle-même.

## Ce qu'il faut

- macOS 14 ou plus récent ;
- l'**appli Claude pour Mac**, avec son onglet Code : le module ne fonctionne que là, et c'est elle qui
  fournit la commande `claude` utilisée à l'installation ;
- les **outils Swift 6** d'Apple (Xcode 16 ou plus récent, ou ses outils en ligne de commande :
  `xcode-select --install`) ; Jauge est construite avec Swift 6.3 ;
- `git`.

## Installer

Jauge se construit sur votre Mac, à partir de ce dépôt :

```sh
git clone https://github.com/sgcreations-arch/jauge.git ~/Developer/jauge && ~/Developer/jauge/outils/installer.sh
```

`installer.sh` construit l'appli, la place dans `~/Applications`, puis déclare le module à Claude ;
il relit l'effet de chaque étape et dit ce qui manque s'il s'arrête. Ensuite :

1. dans Claude, tapez `/reload-plugins` ;
2. ouvrez Jauge : `open ~/Applications/Jauge.app` ; macOS demande l'accord des notifications ;
3. dans l'onglet Réglages de Jauge, activez « Lancement à l'ouverture de session » si vous le voulez.

**Ne déplacez pas et ne supprimez pas le dossier cloné** : Claude y lit le module.

Un agent peut faire l'installation pour vous : donnez-lui [INSTALL.md](INSTALL.md).

## Mettre à jour

Quittez Jauge (son menu, « Quitter »), puis :

```sh
git -C ~/Developer/jauge pull && ~/Developer/jauge/outils/installer.sh
```

Puis `/reload-plugins` dans Claude, et rouvrez Jauge.

## Désinstaller

Quittez Jauge, puis :

```sh
~/Developer/jauge/outils/desinstaller.sh
```

Il retire le lancement à l'ouverture de session, l'appli et le module. Vos données restent dans
`~/Library/Application Support/Jauge` ; avec `--purge`, elles partent à la Corbeille.

## Développer

```sh
swift test
```

Les tests utilisent des données inventées. Les commentaires du code citent parfois des sections d'un
document de conception (« conception 2.5 », « étape 6c ») qui n'est pas publié.

## Remerciements

Jauge est née de [Cadence](https://github.com/LightZirconite/Cadence), qui suit le même quota sous
Linux et macOS ; elle en est une réécriture indépendante en Swift, pour la barre des menus du Mac.

## Licence

MIT — voir [LICENSE](LICENSE).
