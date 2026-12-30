#!/bin/bash
# Testa o adaptador do Claude e o Codex instalados contra modelos falsos. Não gasta limite dos planos.
# Rode sempre que mudar a versão do adaptador, do Claude Code ou do Codex.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh

PASTA="${AGENTE_PASTA:-$HOME/Library/Application Support/AgenteProativo}"
export AGENTE_ADAPTADOR="${AGENTE_ADAPTADOR:-$PASTA/adaptador/node_modules/@agentclientprotocol/claude-agent-acp/dist/index.js}"
[ -f "$AGENTE_ADAPTADOR" ] || { echo "O adaptador ainda não está instalado. Abra o app uma vez: ele instala."; exit 1; }
export AGENTE_NODE="${AGENTE_NODE:-$(command -v node)}"
export AGENTE_CODEX="${AGENTE_CODEX:-$(command -v codex || true)}"
if [ -z "$AGENTE_CODEX" ]; then
  unset AGENTE_CODEX
  echo "Sem o codex no PATH: só o adaptador do Claude será testado."
fi
swift test --filter 'MotorACPTests|ConversaACPTests|AssistenteACPTests|MotorCodexTests|BuscaCodexTests|NavegadorInfraTests|TrilhaACPTests'
