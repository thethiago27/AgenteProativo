#!/bin/bash
# Compila e monta dist/AgenteProativo.app
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh

swift build -c release --product AgenteProativo
APP="dist/AgenteProativo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/AgenteProativo" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.thethiago27.agente-proativo</string>
  <key>CFBundleName</key><string>Agente Proativo</string>
  <key>CFBundleExecutable</key><string>AgenteProativo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Pronto: $APP. Mova para /Applications antes de ligar \"Abrir no login\"."
