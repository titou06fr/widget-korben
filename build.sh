#!/bin/zsh
# Compile l'app « Korben Veille » et son widget sans Xcode (outils en ligne de commande),
# le signe et l'installe dans /Applications.
set -euo pipefail
cd "${0:A:h}"

VERSION="${VERSION:-1.3.2}"   # version affichée de l'app et du widget (VERSION=1.0 ./build.sh pour essayer l'alerte de mise à jour)
APP_NAME="Korben Veille"
APP_ID="local.korbenveille.app"
WIDGET_ID="$APP_ID.widget"
MIN_OS="14.0"
SDK="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
SDK_VER="$(xcrun --show-sdk-version)"
# Numéro de build unique : sans lui, macOS réaffiche ses anciennes images du widget en cache.
BUILD_NUM="$(date +%Y%m%d%H%M%S)"
TARGET="$ARCH-apple-macos$MIN_OS"

BUILD="build"
APP="$BUILD/$APP_NAME.app"
APPEX="$APP/Contents/PlugIns/KorbenWidget.appex"

rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
cp Resources/korben-logo.png Resources/korben-logo-mono.png Resources/menubar-avatar.png Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/korben-logo.png Resources/korben-logo-mono.png Resources/AppIcon.icns "$APPEX/Contents/Resources/"

# Icône au format moderne (Assets.car) : la galerie des widgets ne lit que celui-ci.
# actool est fourni avec Xcode ; sans lui, on garde seulement AppIcon.icns.
if xcrun --find actool >/dev/null 2>&1; then
  echo "▸ Catalogue d'icônes"
  for dest in "$APP/Contents/Resources" "$APPEX/Contents/Resources"; do
    xcrun actool Resources/AppIcon.icon Resources/Assets.xcassets --compile "$dest" --platform macosx \
      --minimum-deployment-target "$MIN_OS" --app-icon AppIcon \
      --output-partial-info-plist "$BUILD/actool-partial.plist" >/dev/null
  done
fi

echo "▸ Compilation de l'app"
swiftc -O -parse-as-library -sdk "$SDK" -target "$TARGET" \
  Sources/Shared/*.swift Sources/App/*.swift \
  -o "$APP/Contents/MacOS/KorbenVeille"

echo "▸ Compilation du widget"
# Valeurs constantes des App Intents (réglages du widget), lues ensuite par appintentsmetadataprocessor.
print -r -- '["AppIntent", "EntityQuery", "AppEntity", "TransientEntity", "AppEnum", "AppShortcutProviding", "AppShortcutsProvider", "AnyResolverProviding", "AppIntentsPackage", "DynamicOptionsProvider", "WidgetConfigurationIntent"]' \
  > "$BUILD/const-protocols.json"
swiftc -O -wmo -parse-as-library -application-extension -sdk "$SDK" -target "$TARGET" \
  -module-name KorbenWidget \
  -emit-const-values-path "$BUILD/KorbenWidget.swiftconstvalues" \
  -Xfrontend -const-gather-protocols-file -Xfrontend "$BUILD/const-protocols.json" \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/Shared/*.swift Sources/Widget/*.swift \
  -o "$APPEX/Contents/MacOS/KorbenWidget"

# Métadonnées App Intents (Metadata.appintents) : sans elles, macOS ne propose pas les réglages.
# L'outil est fourni avec Xcode ; sans lui, le widget s'affiche sans filtre.
if xcrun --find appintentsmetadataprocessor >/dev/null 2>&1; then
  echo "▸ Métadonnées des réglages du widget"
  print -l "$PWD"/Sources/Shared/*.swift "$PWD"/Sources/Widget/*.swift > "$BUILD/widget-sources.txt"
  print -l "$PWD/$BUILD/KorbenWidget.swiftconstvalues" > "$BUILD/widget-constvalues.txt"
  : > "$BUILD/empty-list.txt"
  SWIFTC="$(xcrun --find swiftc)"
  xcrun appintentsmetadataprocessor \
    --toolchain-dir "${SWIFTC:h:h:h}" \
    --module-name KorbenWidget --sdk-root "$SDK" \
    --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
    --platform-family macOS --deployment-target "$MIN_OS" --target-triple "$TARGET" \
    --bundle-identifier "$WIDGET_ID" \
    --output "$APPEX/Contents/Resources" \
    --binary-file "$APPEX/Contents/MacOS/KorbenWidget" \
    --source-file-list "$BUILD/widget-sources.txt" \
    --swift-const-vals-list "$BUILD/widget-constvalues.txt" \
    --metadata-file-list "$BUILD/empty-list.txt" \
    --static-metadata-file-list "$BUILD/empty-list.txt" \
    --compile-time-extraction --deployment-aware-processing --no-app-shortcuts-localization --force
fi

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$APP_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>KorbenVeille</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUM</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>DTPlatformName</key><string>macosx</string>
  <key>DTSDKName</key><string>macosx$SDK_VER</string>
  <key>DTPlatformVersion</key><string>$SDK_VER</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.news</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
</dict></plist>
EOF

cat > "$APPEX/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$WIDGET_ID</string>
  <key>CFBundleName</key><string>KorbenWidget</string>
  <key>CFBundleDisplayName</key><string>Veille Korben</string>
  <key>CFBundleExecutable</key><string>KorbenWidget</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUM</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>DTPlatformName</key><string>macosx</string>
  <key>DTSDKName</key><string>macosx$SDK_VER</string>
  <key>DTPlatformVersion</key><string>$SDK_VER</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
  </dict>
</dict></plist>
EOF

# Bac à sable + accès réseau sortant (obligatoire pour un widget),
# + dossier commun à l'app et au widget (marque-pages, cache) : voir Sources/Shared/SharedStore.swift.
cat > "$BUILD/entitlements.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.network.client</key><true/>
  <key>com.apple.security.temporary-exception.files.home-relative-path.read-write</key>
  <array><string>/Library/Application Support/Korben Veille/</string></array>
</dict></plist>
EOF

# Signature : certificat « Apple Development » s'il existe (gratuit avec un identifiant Apple
# dans Xcode › Réglages › Comptes), sinon signature locale anonyme (ad hoc).
# SIGN=adhoc force la signature anonyme (version publique : le certificat contient nom et e-mail).
SIGN_ID=""
[[ "${SIGN:-}" == "adhoc" ]] || SIGN_ID="$(security find-identity -v -p codesigning | awk '/"Apple Development/ {print $2; exit}')"
if [[ -n "$SIGN_ID" ]]; then
  echo "▸ Signature avec le certificat Apple Development"
else
  echo "▸ Signature locale (ad hoc)"
  SIGN_ID="-"
fi
codesign --force --sign "$SIGN_ID" --entitlements "$BUILD/entitlements.plist" "$APPEX"
codesign --force --sign "$SIGN_ID" --entitlements "$BUILD/entitlements.plist" "$APP"
codesign --verify --deep --strict "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "▸ Installation dans /Applications"
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  pkill -x KorbenVeille 2>/dev/null || true
  rm -rf /Applications/"$APP_NAME.app"
  cp -R "$APP" /Applications/
  "$LSREGISTER" -u "$APP" 2>/dev/null || true
  "$LSREGISTER" -f /Applications/"$APP_NAME.app"
  killall chronod 2>/dev/null || true   # recharge la liste des widgets
  open /Applications/"$APP_NAME.app"
fi
echo "✓ Terminé : $APP"
