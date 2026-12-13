#!/usr/bin/env bash
# Confronte les jetons de la base de l'appli (7b) au comptage indépendant des transcriptions
# (compter-jetons.mjs), par modèle, pour les réponses horodatées avant une borne. La base est lue
# sur un instantané pris en lecture seule : rien n'y est écrit. Ne sort que des nombres et des noms
# de modèle.
#   outils/confronter-jetons.sh --avant <date ISO> [--base <jauge.sqlite>] [--projets <dossier>]
#
# --base et --projets lisent un faux Mac (faux-mac.mjs, jauge-releve --racine), pour l'essai. Sans
# eux : la base de Jauge et ~/.claude/projects. La borne n'a pas de valeur par défaut : la base n'a
# que ce que l'appli a relevé à son dernier cycle, et la borne doit précéder ce cycle.
set -euo pipefail
RACINE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BASE="$HOME/Library/Application Support/Jauge/jauge.sqlite"
AVANT=''
PROJETS=()
usage() { echo "Usage : $0 --avant <date ISO> [--base <jauge.sqlite>] [--projets <dossier>]" >&2; exit 2; }
while (($#)); do
  case $1 in
    --avant) AVANT=${2:-}; shift 2 || usage ;;
    --base) BASE=${2:-}; shift 2 || usage ;;
    --projets) PROJETS=(--projets "${2:-}"); shift 2 || usage ;;
    *) usage ;;
  esac
done
[[ -n $AVANT ]] || usage
# La borne est lue comme compter-jetons la lit : Date.parse.
BORNE=$(node -e 'const t = Date.parse(process.argv[1]); if (Number.isNaN(t)) process.exit(1); console.log(t / 1000)' "$AVANT") \
  || { echo "Erreur : --avant illisible : $AVANT" >&2; exit 2; }
[[ -f $BASE ]] || { echo "Erreur : pas de base à $BASE" >&2; exit 1; }

TEMP=$(mktemp -d)
trap 'rm -rf "$TEMP"' EXIT
sqlite3 -readonly "$BASE" ".backup '$TEMP/base.sqlite'"
DERNIERE=$(sqlite3 "$TEMP/base.sqlite" "SELECT ifnull(strftime('%Y-%m-%dT%H:%M:%SZ', max(horodatage), 'unixepoch'), 'aucune') FROM reponses")
echo "Borne : $AVANT ; dernière réponse de la base : $DERNIERE."

sqlite3 -separator ' ' "$TEMP/base.sqlite" "
  SELECT 'TOTAL', modele, count(*), sum(entree), sum(sortie), sum(lecture_cache), sum(ecriture_cache),
         ifnull(sum(ecriture_5m), '—'), ifnull(sum(ecriture_1h), '—')
  FROM reponses WHERE horodatage < $BORNE GROUP BY modele ORDER BY modele" > "$TEMP/base.txt"
[[ -s $TEMP/base.txt ]] || { echo "Erreur : aucune réponse avant la borne dans la base ; rien n'est confronté." >&2; exit 1; }
node "$RACINE/outils/compter-jetons.mjs" --avant "$AVANT" ${PROJETS[@]+"${PROJETS[@]}"} > "$TEMP/compte.txt"

if diff "$TEMP/base.txt" "$TEMP/compte.txt" > "$TEMP/ecart.txt"; then
  cat "$TEMP/base.txt"
  echo "Identiques : $(wc -l < "$TEMP/base.txt" | tr -d ' ') modèle(s), la base de l'appli et le comptage indépendant."
else
  echo "DIFFÉRENTS — « < » la base de l'appli, « > » le comptage indépendant :" >&2
  cat "$TEMP/ecart.txt" >&2
  exit 1
fi
