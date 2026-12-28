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

tem_chave() { [ -n "$(security find-generic-password -s AgenteProativo -a gemini -w 2>/dev/null)" ]; }
if tem_chave; then
  echo "A chave do Gemini já está no Keychain."
else
  # Sem um terminal de verdade, o `security` não consegue perguntar e grava uma chave vazia.
  [ -t 0 ] || { echo "Falta a chave do Gemini. Rode este script numa janela do Terminal para digitá-la."; exit 1; }
  echo "Crie uma chave em https://aistudio.google.com/apikey, num projeto com cobrança ativa:"
  echo "no nível gratuito, o Google pode usar o que é enviado para melhorar os produtos dele."
  echo "Cole a chave do Gemini (não aparece na tela):"
  security add-generic-password -U -s AgenteProativo -a gemini -w
  tem_chave || { echo "A chave ficou vazia. Rode de novo e cole a chave nas duas perguntas."; exit 1; }
fi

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
