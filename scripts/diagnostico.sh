#!/bin/bash
# Confere a Apple Intelligence, os logins, o uso do plano, o GitHub e as permissões do app no macOS.
# Não gasta limite do plano nem dinheiro. Com --gemini, faz também uma ou duas perguntas curtas ao Gemini, na sua chave.
# uso: scripts/diagnostico.sh [--gemini]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh
[ $# -eq 0 ] || [ "$*" = "--gemini" ] || { echo "uso: $0 [--gemini]"; exit 1; }

CODIGO=0
swift run --quiet diagnostico "$@" || CODIGO=$?

# As permissões são do app, e não do Terminal: quem responde é ele.
APP=""
for lugar in /Applications "$HOME/Applications" dist; do
  if [ -d "$lugar/AgenteProativo.app" ]; then APP="$lugar/AgenteProativo.app"; break; fi
done
if [ -z "$APP" ]; then
  echo "      Permissões do macOS: instale o app antes, com scripts/empacotar.sh"
elif ! grep -q -- "--conferir-permissoes" "$APP/Contents/MacOS/AgenteProativo"; then
  # Uma versão antiga ignoraria o argumento e abriria um segundo agente.
  echo "      Permissões do macOS: o app em $APP é de uma versão anterior. Compile de novo com scripts/empacotar.sh"
else
  RESPOSTA="$(mktemp)"
  trap 'rm -f "$RESPOSTA"' EXIT
  echo "      Permissões do macOS. Se aparecer uma pergunta na tela, responda para continuar."
  open -n -g -W --stdout "$RESPOSTA" ${AGENTE_PASTA:+--env "AGENTE_PASTA=$AGENTE_PASTA"} "$APP" --args --conferir-permissoes
  cat "$RESPOSTA"
fi
exit "$CODIGO"
