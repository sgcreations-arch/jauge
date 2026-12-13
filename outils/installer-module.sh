#!/usr/bin/env bash
# Déclare le module Jauge à Claude (portée utilisateur), puis relit ce que Claude en dit. Rejouable
# sans risque.
#   outils/installer-module.sh [--dry-run]
#
# La commande claude : voir trouver_claude (commun.sh). La validation, première étape, arrête tout
# avec une commande trop ancienne.
#
# Le module reste lu dans ce dépôt (place de marché locale, source « ./ ») : après une
# modification, /reload-plugins dans Claude suffit.
set -euo pipefail
RACINE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MODULE="$RACINE/module"
source "$RACINE/outils/commun.sh"

DRY=0
case "${1:-}" in
  '') ;;
  --dry-run) DRY=1 ;;
  *) echo "Usage : $0 [--dry-run]" >&2; exit 2 ;;
esac
run() { if ((DRY)); then printf '[simulation] %s\n' "$*"; else "$@"; fi; }

trouver_claude
echo "Commande claude : $CLAUDE ($("$CLAUDE" --version 2>&1 | head -n 1))"

# Lecture seule, donc jouée aussi en simulation : elle atteste que cette commande accepte le module.
"$CLAUDE" plugin validate "$MODULE"

AVANT=$(etat_module)
case $AVANT in
  absent | "- | "*) run "$CLAUDE" plugin marketplace add "$MODULE" ;;
  *) run "$CLAUDE" plugin marketplace update jauge ;;
esac
case $AVANT in
  *" | installé | "*) echo "Module déjà installé : dans Claude, /reload-plugins relit $MODULE." ;;
  *) run "$CLAUDE" plugin install jauge@jauge --scope user ;;
esac

if ((DRY)); then echo "Simulation : rien n'est changé, donc rien n'est relu."; exit 0; fi
# L'effet, pas l'action : Claude lit le module dans ce dépôt, installé et activé pour ce compte.
ATTENDU="$MODULE | $MODULE | installé | activé | user"
LU=$(etat_module)
if [[ $LU != "$ATTENDU" ]]; then
  echo "Erreur : Claude dit du module « $LU », et il faut « $ATTENDU »." >&2
  exit 1
fi
echo "Module déclaré : Claude le lit dans $MODULE, installé et activé. Dans Claude : /reload-plugins (ou une nouvelle session)."
