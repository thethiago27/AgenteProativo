#!/bin/bash
# Compila e monta dist/AgenteProativo.app
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh

swift build -c release --product AgenteProativo
APP="dist/AgenteProativo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN="$(swift build -c release --show-bin-path)"
cp "$BIN/AgenteProativo" "$APP/Contents/MacOS/"
# Os arquivos das dependências. A biblioteca os procura em Contents/Resources e encerra o app se faltarem.
for pacote in "$BIN"/*.bundle; do
  if [ -e "$pacote" ]; then cp -R "$pacote" "$APP/Contents/Resources/"; fi
done
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.thethiago27.agente-proativo</string>
  <key>CFBundleName</key><string>Agente Proativo</string>
  <key>CFBundleExecutable</key><string>AgenteProativo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>CFBundleLocalizations</key><array><string>pt-BR</string></array>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>io.github.thethiago27.agente-proativo</string>
      <key>CFBundleURLSchemes</key><array><string>agenteproativo</string></array>
    </dict>
  </array>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>Para você perguntar sobre os seus compromissos e pedir ao assistente que crie, mude ou apague eventos. A agenda fica num índice só neste Mac.</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Para o assistente saber o nome do que acabou de chegar, quando você liga a iniciativa, e ler o que você pedir.</string>
  <key>NSDesktopFolderUsageDescription</key>
  <string>Para o assistente saber o nome do que acabou de chegar, quando você liga a iniciativa, e ler o que você pedir.</string>
</dict>
</plist>
PLIST
# Com uma identidade fixa, o macOS reconhece a próxima compilação como o mesmo app e mantém as permissões
# (calendário, Keychain). Sem certificado, a assinatura é avulsa e ele pergunta de novo a cada versão.
IDENTIDADE="$(security find-identity -v -p codesigning | awk '/"Apple Development/ { print $2; exit }')"
codesign --force --sign "${IDENTIDADE:--}" "$APP"
[ -n "$IDENTIDADE" ] || echo "Sem certificado Apple Development: o macOS vai pedir as permissões a cada compilação."
echo "Pronto: $APP. Mova para /Applications antes de ligar \"Abrir no login\"."
