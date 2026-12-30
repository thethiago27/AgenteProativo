#!/bin/bash
# Segue e consulta a Trilha do app pelo Terminal.
# uso: scripts/trilha.sh seguir [--origem ORIGEM] [--tipo PREFIXO] [--falhas] [--completa] [--protocolo]
#      scripts/trilha.sh ver IDENTIFICADOR [--protocolo]
#      scripts/trilha.sh dias
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh
exec swift run --quiet trilha "$@"
