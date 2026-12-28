#!/bin/bash
# Liga os subagentes: login do ChatGPT só deles, chave do Gemini e o bloco no config.json. Pode ser repetido.
# uso: scripts/instalar-subagentes.sh [--sem-gpt]
set -euo pipefail

VERSAO="0.180.0" # testada. Antes de trocar, rode scripts/testar-adaptador.sh
PASTA="$HOME/Library/Application Support/AgenteProativo"

[ "$(uname)" = "Darwin" ] || { echo "Este script é para macOS."; exit 1; }
[ -f "$PASTA/config.json" ] || { echo "Rode antes: scripts/instalar.sh dono/repo"; exit 1; }
NODE="$(command -v node)" || { echo "Instale o Node 22 ou mais novo."; exit 1; }

CODEX=""
if [ "${1:-}" != "--sem-gpt" ]; then
  CODEX="$(command -v codex)" || { echo "Instale o Codex (npm install -g @openai/codex@$VERSAO) ou use --sem-gpt."; exit 1; }
  ATUAL="$("$CODEX" --version | awk '{ print $NF }')"
  [ "$ATUAL" = "$VERSAO" ] || echo "Aviso: testei com o Codex $VERSAO e o seu é $ATUAL. Rode scripts/testar-adaptador.sh."

  # Uma pasta só dos subagentes: o seu ~/.codex não é lido nem alterado.
  mkdir -p "$PASTA/codex"
  chmod 700 "$PASTA/codex"
  if CODEX_HOME="$PASTA/codex" "$CODEX" login status 2>&1 | grep -q "ChatGPT"; then
    echo "Os subagentes já entraram no ChatGPT."
  else
    echo "Vou abrir o navegador. Entre com a conta do ChatGPT que os subagentes vão usar."
    CODEX_HOME="$PASTA/codex" "$CODEX" login
  fi
fi

source "$(dirname "$0")/_chaves.sh"
pedir_chave_do_gemini

"$NODE" - "$PASTA/config.json" "$CODEX" <<'JS'
const fs = require('fs')
const [arquivo, codex] = process.argv.slice(2)
const config = JSON.parse(fs.readFileSync(arquivo, 'utf8'))
const { codex: _, ...ajustes } = config.subagentes ?? { aoMesmoTempo: 3, porTarefa: 6 }
config.subagentes = codex ? { codex, ...ajustes } : ajustes
fs.writeFileSync(`${arquivo}.novo`, JSON.stringify(config, null, 2) + '\n', { mode: fs.statSync(arquivo).mode })
fs.renameSync(`${arquivo}.novo`, arquivo)
JS
echo "Subagentes ligados em $PASTA/config.json"
echo "Agora rode: scripts/diagnostico.sh, e reabra o app."
