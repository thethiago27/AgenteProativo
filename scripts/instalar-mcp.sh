#!/bin/bash
# Compila o `memoria` e o copia para um lugar estável, para o Claude Code usar como servidor MCP.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh

DESTINO="${AGENTE_PASTA:-$HOME/Library/Application Support/AgenteProativo}/bin"
swift build -c release --product memoria
BIN="$(swift build -c release --show-bin-path)"
mkdir -p "$DESTINO"
# Troca por renomeação: um servidor em uso continua com o arquivo antigo.
cp "$BIN/memoria" "$DESTINO/memoria.novo"
mv -f "$DESTINO/memoria.novo" "$DESTINO/memoria"
for pacote in "$BIN"/*.bundle; do
  if [ -e "$pacote" ]; then rm -rf "$DESTINO/$(basename "$pacote")"; cp -R "$pacote" "$DESTINO/"; fi
done

echo "Instalado em $DESTINO/memoria"
echo "Para o Claude Code enxergar a memória em todos os projetos, rode uma vez:"
echo "  claude mcp add --scope user memoria -- \"$DESTINO/memoria\" mcp"
