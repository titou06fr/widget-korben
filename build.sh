#!/bin/zsh
# Compile l'app « Korben Veille » et son widget sans Xcode (outils en ligne de commande),
# signe en local (ad hoc) et installe dans ~/Applications.
set -euo pipefail
cd "${0:A:h}"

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
cp Resources/korben-logo.png Resources/korben-logo-mono.png Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/korben-logo.png Resources/korben-logo-mono.png Resources/AppIcon.icns "$APPEX/Contents/Resources/"

echo "▸ Compilation de l'app"
swiftc -O -parse-as-library -sdk "$SDK" -target "$TARGET" \
  Sources/Shared/*.swift Sources/App/*.swift \
  -o "$APP/Contents/MacOS/KorbenVeille"

echo "▸ Compilation du widget"
swiftc -O -parse-as-library -application-extension -sdk "$SDK" -target "$TARGET" \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/Shared/*.swift Sources/Widget/*.swift \
  -o "$APPEX/Contents/MacOS/KorbenWidget"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$APP_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>KorbenVeille</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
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
  <key>CFBundleShortVersionString</key><string>1.0</string>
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

# Bac à sable + accès réseau sortant (obligatoire pour un widget).
cat > "$BUILD/entitlements.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.network.client</key><true/>
</dict></plist>
EOF

echo "▸ Signature locale"
codesign --force --sign - --entitlements "$BUILD/entitlements.plist" "$APPEX"
codesign --force --sign - --entitlements "$BUILD/entitlements.plist" "$APP"
codesign --verify --deep --strict "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "▸ Installation dans ~/Applications"
  mkdir -p ~/Applications
  pkill -x KorbenVeille 2>/dev/null || true
  rm -rf ~/Applications/"$APP_NAME.app"
  cp -R "$APP" ~/Applications/
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f ~/Applications/"$APP_NAME.app"
  open ~/Applications/"$APP_NAME.app"
fi
echo "✓ Terminé : $APP"
