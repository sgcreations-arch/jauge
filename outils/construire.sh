#!/usr/bin/env bash
# Construit build/Jauge.app depuis ce dépôt : binaire de version publiée, catalogue validé en
# ressource, signature locale (« - »). Rejouable sans risque ; n'installe rien et ne lance rien.
#   outils/construire.sh
#
# La version (CFBundleVersion) est le sha court du commit construit, suivi de « +modifs » si
# l'arbre n'est pas propre : le panneau l'affiche, et il dit donc ce qui tourne vraiment.
# Le paquet est assemblé à côté puis mis en place d'un coup : un binaire signé réécrit sur place
# peut être tué par macOS au lancement suivant (signature gardée en cache).
set -euo pipefail
RACINE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$RACINE"

swift build -c release --product Jauge
BINAIRE="$(swift build -c release --show-bin-path)/Jauge"
VERSION=$(git rev-parse --short=7 HEAD)
[[ -z $(git status --porcelain) ]] || VERSION="$VERSION+modifs"

APP="$RACINE/build/Jauge.app"
CHANTIER="$RACINE/build/Jauge-construction.app"
rm -rf "$CHANTIER"
mkdir -p "$CHANTIER/Contents/MacOS" "$CHANTIER/Contents/Resources"
cp "$BINAIRE" "$CHANTIER/Contents/MacOS/Jauge"
cp "$RACINE/Donnees/catalogue-forfaits.json" "$CHANTIER/Contents/Resources/catalogue-forfaits.json"
cp "$RACINE/Donnees/AppIcon.icns" "$CHANTIER/Contents/Resources/AppIcon.icns"
cat > "$CHANTIER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>fr.sgcreations.jauge</string>
  <key>CFBundleName</key><string>Jauge</string>
  <key>CFBundleExecutable</key><string>Jauge</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>0.4</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>fr.sgcreations.jauge</string>
      <key>CFBundleURLSchemes</key><array><string>jauge</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST
codesign --force --sign - "$CHANTIER"
codesign --verify --strict "$CHANTIER"
rm -rf "$APP"
mv "$CHANTIER" "$APP"

# L'effet, pas l'action : relire le paquet mis en place.
LUE=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Contents/Info.plist")
[[ $LUE == "$VERSION" ]] || { echo "Erreur : le paquet porte la version $LUE, pas $VERSION." >&2; exit 1; }
SCHEMA=$(/usr/libexec/PlistBuddy -c "Print CFBundleURLTypes:0:CFBundleURLSchemes:0" "$APP/Contents/Info.plist")
[[ $SCHEMA == "jauge" ]] || { echo "Erreur : le paquet ne déclare pas l'adresse jauge://." >&2; exit 1; }
cmp -s "$RACINE/Donnees/catalogue-forfaits.json" "$APP/Contents/Resources/catalogue-forfaits.json" \
  || { echo "Erreur : le catalogue du paquet diffère de Donnees/catalogue-forfaits.json." >&2; exit 1; }
ICONE=$(/usr/libexec/PlistBuddy -c "Print CFBundleIconFile" "$APP/Contents/Info.plist")
[[ $ICONE == "AppIcon" ]] || { echo "Erreur : le paquet ne déclare pas son icône." >&2; exit 1; }
cmp -s "$RACINE/Donnees/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns" \
  || { echo "Erreur : l'icône du paquet diffère de Donnees/AppIcon.icns." >&2; exit 1; }
codesign --verify --strict "$APP"
echo "Jauge.app construite : $APP, version $VERSION, signature vérifiée."
