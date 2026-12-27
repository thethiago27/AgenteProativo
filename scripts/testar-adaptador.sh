#!/bin/bash
# Testa o adaptador instalado contra um modelo falso. Não gasta limite do plano.
# Rode sempre que mudar a versão do adaptador ou do Claude Code.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh

PASTA="${AGENTE_PASTA:-$HOME/Library/Application Support/AgenteProativo}"
export AGENTE_ADAPTADOR="${AGENTE_ADAPTADOR:-$PASTA/adaptador/node_modules/@agentclientprotocol/claude-agent-acp/dist/index.js}"
export AGENTE_NODE="${AGENTE_NODE:-$(command -v node)}"
swift test --filter MotorACPTests
