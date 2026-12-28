#!/bin/bash
# Liga o assistente nas conversas: a chave do Gemini, que o revisor usa, e o bloco `assistente` no config.json.
# Pode ser repetido: o que você já ajustou no bloco fica como está.
# uso: scripts/instalar-assistente.sh
set -euo pipefail

PASTA="${AGENTE_PASTA:-$HOME/Library/Application Support/AgenteProativo}"

[ "$(uname)" = "Darwin" ] || { echo "Este script é para macOS."; exit 1; }
[ -f "$PASTA/config.json" ] || { echo "Rode antes: scripts/instalar.sh dono/repo"; exit 1; }
NODE="$(command -v node)" || { echo "Instale o Node 22 ou mais novo."; exit 1; }

source "$(dirname "$0")/_chaves.sh"
# O revisor confere no Gemini Decisions cada mudança no Mac de um jeito que você ainda não aprovou.
pedir_chave_do_gemini

"$NODE" - "$PASTA/config.json" <<'JS'
const fs = require('fs')
const [arquivo] = process.argv.slice(2)
const config = JSON.parse(fs.readFileSync(arquivo, 'utf8'))
config.assistente = config.assistente ?? {}
if (config.sandbox === false) console.log('Aviso: com "sandbox": false no config.json, o assistente não alcança o Mac.')
fs.writeFileSync(`${arquivo}.novo`, JSON.stringify(config, null, 2) + '\n', { mode: fs.statSync(arquivo).mode })
fs.renameSync(`${arquivo}.novo`, arquivo)
JS
echo "Assistente ligado em $PASTA/config.json"
echo "Reabra o app. Para calibrar o revisor: swift run diagnostico revisor (uma pergunta ao Gemini por caso, na sua chave)."
