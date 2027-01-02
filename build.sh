#!/bin/zsh
# 앱을 다시 만들 때 실행: ./build.sh
# To share the app with others: ./build.sh --release
#   Ad-hoc signed, so no certificate name or email goes in. Leaves out the widget, which needs a team ID.
set -euo pipefail
RELEASE=0; [ "${1:-}" = "--release" ] && RELEASE=1
cd "${0:A:h}"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
APP="$TMP/Pocket.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macosx26.0 Words.swift Theme.swift Mark.swift Share.swift Core.swift ImageSecret.swift SecretTrees.swift Quick.swift ImageTricks.swift Row.swift Settings.swift Welcome.swift Updates.swift App.swift -o "$APP/Contents/MacOS/Pocket"
# 아이콘: AppIcon.icon은 Icon Composer로 열어 고칠 수 있다. 밝은 것과 어두운 것이 함께 들어 있다.
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx --target-device mac \
  --minimum-deployment-target 26.0 --output-partial-info-plist "$TMP/icon.plist" --output-format human-readable-text > "$TMP/icon.log" || { cat "$TMP/icon.log"; exit 1; }
[ -f "$APP/Contents/Resources/Assets.car" ] || { cat "$TMP/icon.log"; exit 1; }
# 위젯
W="$APP/Contents/PlugIns/PocketWidget.appex"
mkdir -p "$W/Contents/MacOS"
xcrun swiftc -swift-version 5 -O -parse-as-library -application-extension -target arm64-apple-macosx26.0 Words.swift Theme.swift Mark.swift Share.swift widget/Widget.swift \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$W/Contents/MacOS/PocketWidget"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Pocket</string>
<key>CFBundleIdentifier</key><string>local.pocket</string>
<key>CFBundleName</key><string>Pocket</string>
<key>CFBundleDisplayName</key><string>Pocket</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>es</string><string>pt-BR</string><string>ja</string><string>id</string><string>de</string><string>fr</string><string>ru</string><string>it</string><string>ko</string><string>zh-Hant</string></array>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.2.2</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Converts files you put on the shelf.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Converts files you put on the shelf.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Converts files you put on the shelf.</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>local.pocket</string><key>CFBundleURLSchemes</key><array><string>local-pocket</string></array></dict></array>
</dict></plist>
PLIST
cat > "$W/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PocketWidget</string>
<key>CFBundleIdentifier</key><string>local.pocket.widget</string>
<key>CFBundleName</key><string>PocketWidget</string>
<key>CFBundleDisplayName</key><string>Pocket</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>es</string><string>pt-BR</string><string>ja</string><string>id</string><string>de</string><string>fr</string><string>ru</string><string>it</string><string>ko</string><string>zh-Hant</string></array>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>1.2.2</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict></plist>
PLIST
# 번역: languages 폴더를 앱과 위젯에 똑같이 넣는다. 영어는 소스에 있는 글자 그대로다.
mkdir -p "$W/Contents/Resources"
for p in "$APP" "$W"; do for d in languages/*.lproj; do ditto "$d" "$p/Contents/Resources/${d:t}"; done; done
if [ "$RELEASE" = 1 ]; then
  rm -rf "$APP/Contents/PlugIns"
  codesign --force --options runtime --timestamp=none --sign - "$APP"
  codesign --verify --deep --strict "$APP"
  rm -rf ./dist; mkdir -p ./dist
  ditto -c -k --keepParent "$APP" ./dist/Pocket.zip
  echo "Done: $PWD/dist/Pocket.zip"
  exit 0
fi
# 늘 같은 서명을 써야 앱을 새로 만들어도 macOS 권한이 유지된다. 서명이 없으면 멈춘다.
SIGN=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
[ -n "$SIGN" ] || { echo "No Apple Development certificate found. Add one in Xcode › Settings › Accounts."; exit 1; }
# 앱과 위젯이 Keep Awake 상태와 고른 언어만 나누는 자리. 이름은 서명한 팀 번호로 시작해야 한다.
TEAM=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | awk '/organizationalUnitName/ {print $3}')
[ -n "$TEAM" ] || { echo "Could not read the team ID from the certificate."; exit 1; }
GROUP="$TEAM.local.pocket"
for p in "$APP" "$W"; do plutil -insert PocketGroup -string "$GROUP" "$p/Contents/Info.plist"; done
GROUPS_XML="<key>com.apple.security.application-groups</key><array><string>$GROUP</string></array>"
HEAD='<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'
echo "$HEAD$GROUPS_XML</dict></plist>" > "$TMP/app.entitlements"
echo "$HEAD<key>com.apple.security.app-sandbox</key><true/>$GROUPS_XML</dict></plist>" > "$TMP/widget.entitlements"
codesign --force --options runtime --timestamp=none --entitlements "$TMP/widget.entitlements" --sign "$SIGN" "$W"
codesign --force --options runtime --timestamp=none --entitlements "$TMP/app.entitlements" --sign "$SIGN" "$APP"
codesign --verify --deep --strict "$APP"
rm -rf "./Pocket.app"
ditto "$APP" "./Pocket.app"
echo "Done: $PWD/Pocket.app"
