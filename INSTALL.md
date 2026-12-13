# Installer Jauge : guide pour un agent (et pour les humains)

Vous êtes un agent qui installe Jauge pour quelqu'un. Ce fichier contient tout ce qu'il faut.

- **Parlez à la personne dans sa langue.**
- **Lancez les commandes vous-même, dans l'ordre**, et montrez celles qui changent son Mac.
- **N'affirmez rien que vous n'avez pas vu.** Si une étape échoue, dites laquelle et citez l'erreur.
- **Demandez avant** d'utiliser `sudo` (Jauge n'en a jamais besoin), de toucher à autre chose que ce qui
  est écrit ici, ou de supprimer quoi que ce soit.

## 1. Ce qu'est Jauge

Une appli de la barre des menus du Mac qui suit le quota de l'abonnement Claude et prévoit la fin de
la semaine ; voir le [README](README.md). Deux pièces : l'appli (`~/Applications/Jauge.app`) et un
module pour l'appli Claude, lu dans le dossier cloné. Tout reste sur le Mac.

## 2. Vérifier le Mac

```sh
sw_vers -productVersion
swift --version
git --version
ls -d "$HOME/Library/Application Support/Claude/claude-code"/*/*/claude.app/Contents/MacOS/claude
```

Il faut : macOS 14 ou plus ; Swift 6 ou plus ; `git` ; au moins une commande `claude` dans l'appli
Claude. Sans Swift, proposez `xcode-select --install` (une fenêtre d'Apple s'ouvre ; c'est à la
personne de l'accepter). Sans l'appli Claude pour Mac, arrêtez-vous : le module ne fonctionne que là.

## 3. Récupérer et installer

Demandez à la personne de quitter Jauge si elle tourne déjà. Puis :

```sh
git clone https://github.com/sgcreations-arch/jauge.git ~/Developer/jauge
~/Developer/jauge/outils/installer.sh
```

Si `~/Developer/jauge` existe déjà et vient de ce dépôt, faites plutôt
`git -C ~/Developer/jauge pull` avant `installer.sh`. Ne déplacez pas le dossier ensuite : Claude y
lit le module.

`installer.sh` se termine par « Fait. » s'il a réussi : l'appli est dans `~/Applications`, macOS n'en
connaît qu'une copie, et Claude lit le module dans le dossier cloné, installé et activé. Sinon il dit
ce qui manque ; lisez-le à la personne.

## 4. Mettre en route

Demandez à la personne de :

1. taper `/reload-plugins` dans Claude ;
2. ouvrir Jauge (`open ~/Applications/Jauge.app`) et accepter les notifications si macOS le demande ;
3. activer, si elle le veut, « Lancement à l'ouverture de session » dans l'onglet Réglages de Jauge.

## 5. Vérifier l'effet

Au plus 5 minutes après `/reload-plugins`, un fichier du jour doit exister :

```sh
ls "$HOME/Library/Application Support/Jauge/mesures/"
```

Et Jauge doit tourner : `pgrep -fl Jauge.app`. La barre des menus montre alors deux pourcentages,
par exemple « 17 % → 29 % ».

Rendez compte en quelques lignes : ce qui est installé, où, et ce qui reste à faire par la personne.

## 6. Désinstaller

Demandez à la personne de quitter Jauge, puis : `~/Developer/jauge/outils/desinstaller.sh`. Ses
données restent dans `~/Library/Application Support/Jauge`, sauf avec `--purge`, qui les met à la
Corbeille : ne l'ajoutez que si elle le demande.
