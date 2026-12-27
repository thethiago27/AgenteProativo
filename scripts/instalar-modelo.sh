#!/bin/bash
# Instala o modelo da busca por significado: baixa o multilingual-e5-small e converte para Core ML.
# Precisa do uv (brew install uv) e do Xcode. Baixa cerca de 490 MB de modelo, mais PyTorch e coremltools,
# que só ficam numa pasta temporária.
# uso: scripts/instalar-modelo.sh [pasta-com-os-pesos-ja-baixados]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/_xcode.sh

DESTINO="${AGENTE_PASTA:-$HOME/Library/Application Support/AgenteProativo}/modelos/e5-small"
command -v uv >/dev/null || { echo "Instale o uv: brew install uv"; exit 1; }

TEMPORARIA="$(mktemp -d)"
trap 'rm -rf "$TEMPORARIA"' EXIT

uv venv --quiet --python 3.11 "$TEMPORARIA/venv"
VIRTUAL_ENV="$TEMPORARIA/venv" uv pip install --quiet \
  "torch==2.7.0" "coremltools==9.0" "numpy<2.4" "transformers==4.47.1" "huggingface_hub<1" safetensors
PYTHON="$TEMPORARIA/venv/bin/python"

PESOS="${1:-}"
if [ -z "$PESOS" ]; then
  PESOS="$TEMPORARIA/pesos"
  mkdir "$PESOS"
  "$PYTHON" -I tools/e5/baixar.py "$PESOS"
fi

HF_HUB_OFFLINE=1 "$PYTHON" -I tools/e5/converter.py "$PESOS" "$TEMPORARIA/saida"
xcrun coremlcompiler compile "$TEMPORARIA/saida/e5.mlpackage" "$TEMPORARIA/saida" >/dev/null
rm -rf "$TEMPORARIA/saida/e5.mlpackage"

mkdir -p "$(dirname "$DESTINO")"
rm -rf "$DESTINO"
mv "$TEMPORARIA/saida" "$DESTINO"
echo "Modelo instalado em $DESTINO"
echo "Agora rode: swift run memoria indexar"
