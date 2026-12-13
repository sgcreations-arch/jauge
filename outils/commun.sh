# Ce que installer.sh, installer-module.sh et desinstaller.sh partagent (7a) : une seule écriture
# de chaque règle. Se lit par « source », ne s'exécute pas.
#
# JAUGE_LSREGISTER, CLAUDE_BIN : pour l'essai, une fausse liste des applis de macOS et une fausse
# commande claude. Sans eux, ce sont les vraies.

LSREGISTER=${JAUGE_LSREGISTER:-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister}

# Les chemins où macOS connaît fr.sgcreations.jauge, un par ligne, triés.
copies_connues() {
  "$LSREGISTER" -dump | awk '
    /^-{10,}/ { if (id && chemin != "") print chemin; id = 0; chemin = ""; next }
    /^path:/ { sub(/^path:[ \t]+/, ""); sub(/ \(0x[0-9a-f]+\)$/, ""); chemin = $0 }
    /^identifier:[ \t]+fr\.sgcreations\.jauge$/ { id = 1 }
    END { if (id && chemin != "") print chemin }' | sort -u
}

# Fait oublier une copie à macOS, seulement s'il la connaît : lsregister -u sur une appli qu'il
# n'a pas encore enregistrée répond -10814 et le code 1. Mesuré le 13/12/2026 : une copie tout
# juste construite n'est pas encore enregistrée, macOS le fait quelques instants plus tard. Une
# copie enregistrée entre cette lecture et le déplacement reste nommée par la vérification finale.
oublier_si_connue() {
  local connues
  connues=$(copies_connues)
  if grep -qxF "$1" <<<"$connues"; then "$LSREGISTER" -u "$1"; fi
}

# La commande claude, dans CLAUDE : $CLAUDE_BIN si elle est posée, sinon la plus récente que l'app
# Claude embarque. Celle du terminal (Homebrew) peut être trop ancienne : la 2.1.245 ne connaît pas
# « session.start » et refuse le module.
trouver_claude() {
  if [[ -n ${CLAUDE_BIN:-} ]]; then
    CLAUDE=$CLAUDE_BIN
  else
    CLAUDE=$(ls -d "$HOME/Library/Application Support/Claude/claude-code"/*/*/claude.app/Contents/MacOS/claude 2>/dev/null | sort -V | tail -n 1 || true)
  fi
  [[ -n $CLAUDE && -x $CLAUDE ]] || { echo "Erreur : aucune commande claude trouvée ; poser CLAUDE_BIN." >&2; return 1; }
}

# Ce que Claude dit du module, en une ligne : « absent », ou « <place de marché> | <dossier lu> |
# <installé> | <activé> | <portée> ». Lu en entier avant d'être trié : avec pipefail, un grep -q en bout
# de tube peut faire passer la commande pour un échec. JavaScript de macOS : aucun Node requis.
etat_module() {
  local marches plugins
  marches=$("$CLAUDE" plugin marketplace list --json)
  plugins=$("$CLAUDE" plugin list --json)
  osascript -l JavaScript -e '
    function run(a) {
      const m = JSON.parse(a[0]).find(x => x.name === "jauge")
      const p = JSON.parse(a[1]).find(x => x.id === "jauge@jauge")
      if (!m && !p) return "absent"
      return [m ? m.path : "-", p ? p.readFromFolder || "-" : "-", p ? "installé" : "non-installé",
              p && p.enabled ? "activé" : "désactivé", p ? p.scope : "-"].join(" | ")
    }' "$marches" "$plugins"
}
