#!/usr/bin/env bash
# Installe Jauge : construit l'appli depuis un arbre propre, la déplace dans ~/Applications à la
# place de l'ancienne — une seule copie déclare jauge:// —, l'annonce à macOS et relit l'effet
# (6c) ; puis déclare le module à Claude et relit ce que Claude en dit (7a). Ne lance rien.
#   outils/installer.sh [--dossier <dossier>]
#
# --dossier remplace ~/Applications, pour l'essai ; JAUGE_LSREGISTER et CLAUDE_BIN remplacent la
# liste des applis de macOS et la commande claude (commun.sh), pour l'essai aussi. Sans eux, c'est
# le vrai Mac.
set -euo pipefail
RACINE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$RACINE/outils/commun.sh"
DEST="$HOME/Applications"
case "${1:-}" in
  '') ;;
  --dossier) DEST=${2:?Usage : $0 [--dossier <dossier>]} ;;
  *) echo "Usage : $0 [--dossier <dossier>]" >&2; exit 2 ;;
esac
SOURCE="$RACINE/build/Jauge.app"
CIBLE="$DEST/Jauge.app"
ANCIENNE="$DEST/Jauge-ancienne.app"
refus() { echo "Refus : $1 ; rien n'est installé." >&2; exit 1; }

# Seule une version committée s'installe : la version affichée dit alors ce qui tourne.
[[ -z $(git -C "$RACINE" status --porcelain) ]] || refus "l'arbre de $RACINE n'est pas propre"
# Remplacer une appli qui tourne la ferait tuer par macOS au lancement suivant.
for app in "$SOURCE" "$CIBLE"; do
  if pgrep -f "$app/Contents/MacOS/Jauge" >/dev/null; then refus "Jauge tourne depuis $app : quitte-la par son menu"; fi
done
# La commande claude est cherchée avant de toucher à quoi que ce soit.
trouver_claude || refus "sans commande claude, le module ne peut pas être déclaré"

"$RACINE/outils/construire.sh"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$SOURCE/Contents/Info.plist")

# macOS oublie la copie construite avant qu'elle parte, puis l'ancienne installée ; la nouvelle
# prend sa place d'un geste, et l'ancienne n'est effacée qu'ensuite. Chacune n'est oubliée que si
# macOS la connaît (oublier_si_connue, commun.sh).
oublier_si_connue "$SOURCE"
mkdir -p "$DEST"
rm -rf "$ANCIENNE"
if [[ -e $CIBLE ]]; then
  oublier_si_connue "$CIBLE"
  mv "$CIBLE" "$ANCIENNE"
fi
mv "$SOURCE" "$CIBLE"
rm -rf "$ANCIENNE"
"$LSREGISTER" -f "$CIBLE"

# L'effet, pas l'action : la copie construite est partie, l'installée porte la version construite
# et sa signature tient, et macOS ne connaît plus qu'elle pour fr.sgcreations.jauge.
[[ ! -e $SOURCE ]] || { echo "Erreur : $SOURCE existe encore." >&2; exit 1; }
LUE=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$CIBLE/Contents/Info.plist")
[[ $LUE == "$VERSION" ]] || { echo "Erreur : $CIBLE porte la version $LUE, pas $VERSION." >&2; exit 1; }
codesign --verify --strict "$CIBLE"
CONNUES=$(copies_connues)
if [[ $CONNUES != "$CIBLE" ]]; then
  echo "Erreur : macOS connaît Jauge à ces endroits, et il n'en faut qu'un, $CIBLE :" >&2
  printf '%s\n' "${CONNUES:-(aucun)}" >&2
  exit 1
fi
echo "Jauge installée : $CIBLE, version $VERSION ; seule copie connue de macOS."

# Le module, avec la même commande claude ; il relit lui-même ce que Claude en dit.
CLAUDE_BIN=$CLAUDE "$RACINE/outils/installer-module.sh" \
  || { echo "Erreur : l'appli est installée, mais le module n'est pas déclaré (voir ci-dessus)." >&2; exit 1; }
echo "Fait. Jauge ne se lance pas d'elle-même : open \"$CIBLE\". Dans Claude : /reload-plugins."
