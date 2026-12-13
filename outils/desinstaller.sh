#!/usr/bin/env bash
# Désinstalle Jauge (7a) : retire le lancement à l'ouverture de session par l'appli elle-même,
# l'appli, sa place dans la liste des applis de macOS, puis le module chez Claude ; relit l'effet de
# chaque retrait. Les données restent dans leur dossier, sauf --purge, qui les envoie à la Corbeille.
# Rejouable : ce qui est déjà absent est dit, pas refusé.
#   outils/desinstaller.sh [--purge] [--dossier <dossier>] [--donnees <dossier>]
#
# --dossier remplace ~/Applications et --donnees le dossier des données, pour l'essai ;
# JAUGE_LSREGISTER, CLAUDE_BIN (commun.sh) et JAUGE_TRASH remplacent la liste des applis de macOS,
# la commande claude et /usr/bin/trash, pour l'essai aussi. Sans eux, c'est le vrai Mac.
set -euo pipefail
RACINE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$RACINE/outils/commun.sh"
DEST="$HOME/Applications"
DONNEES="$HOME/Library/Application Support/Jauge"
PURGE=0
usage() { echo "Usage : $0 [--purge] [--dossier <dossier>] [--donnees <dossier>]" >&2; exit 2; }
while (($#)); do
  case $1 in
    --purge) PURGE=1; shift ;;
    --dossier) DEST=${2:-}; [[ -n $DEST ]] || usage; shift 2 ;;
    --donnees) DONNEES=${2:-}; [[ -n $DONNEES ]] || usage; shift 2 ;;
    *) usage ;;
  esac
done
TRASH=${JAUGE_TRASH:-/usr/bin/trash}
CIBLE="$DEST/Jauge.app"
SOURCE="$RACINE/build/Jauge.app"
refus() { echo "Refus : $1 ; rien n'est retiré." >&2; exit 1; }

# Effacer une appli qui tourne la laisserait tourner sans paquet.
for app in "$SOURCE" "$CIBLE"; do
  if pgrep -f "$app/Contents/MacOS/Jauge" >/dev/null; then refus "Jauge tourne depuis $app : quitte-la par son menu"; fi
done
trouver_claude || refus "sans commande claude, le module ne peut pas être retiré"

# 1. Le lancement à l'ouverture de session : seule l'appli peut le retirer, et elle relit l'état.
if [[ -e $CIBLE ]]; then
  "$CIBLE/Contents/MacOS/Jauge" --retirer-lancement || refus "le lancement à l'ouverture de session n'est pas retiré (voir ci-dessus)"
else
  echo "Pas d'appli dans $DEST : aucun lancement à retirer par elle."
fi

# 2. L'appli, et toute copie que macOS connaît encore (une copie construite ouverte, par exemple).
while IFS= read -r chemin; do
  [[ -n $chemin ]] && "$LSREGISTER" -u "$chemin"
done <<<"$(copies_connues)"
if [[ -e $CIBLE ]]; then rm -rf "$CIBLE"; echo "Appli retirée : $CIBLE."; else echo "Appli déjà absente de $DEST."; fi

# 3. Le module chez Claude ; ses données propres gardées, sauf --purge.
AVANT=$(etat_module)
case $AVANT in
  *" | installé | "*)
    if ((PURGE)); then "$CLAUDE" plugin uninstall jauge@jauge --scope user
    else "$CLAUDE" plugin uninstall jauge@jauge --scope user --keep-data; fi ;;
  *) echo "Module déjà désinstallé." ;;
esac
case $AVANT in
  absent | "- | "*) echo "Place de marché « jauge » déjà absente." ;;
  *) "$CLAUDE" plugin marketplace remove jauge ;;
esac

# 4. Les données.
if ((PURGE)); then
  if [[ -e $DONNEES ]]; then "$TRASH" "$DONNEES"; else echo "Dossier des données déjà absent : $DONNEES."; fi
fi

# L'effet, pas l'action : plus d'appli, plus aucune copie connue de macOS, plus de module chez
# Claude ; les données à leur place, ou parties avec --purge.
[[ ! -e $CIBLE ]] || { echo "Erreur : $CIBLE existe encore." >&2; exit 1; }
CONNUES=$(copies_connues)
[[ -z $CONNUES ]] || { echo "Erreur : macOS connaît encore Jauge à ces endroits :" >&2; printf '%s\n' "$CONNUES" >&2; exit 1; }
LU=$(etat_module)
[[ $LU == absent ]] || { echo "Erreur : Claude dit encore du module « $LU »." >&2; exit 1; }
if ((PURGE)); then
  [[ ! -e $DONNEES ]] || { echo "Erreur : $DONNEES existe encore." >&2; exit 1; }
  echo "Jauge désinstallée ; ses données sont dans la Corbeille."
elif [[ -e $DONNEES ]]; then
  echo "Jauge désinstallée ; ses données restent dans $DONNEES."
else
  echo "Jauge désinstallée ; aucun dossier de données n'existait ($DONNEES)."
fi
