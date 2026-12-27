#!/bin/bash
# Prepara o adaptador ACP, a configuração e o token do GitHub.
# uso: scripts/instalar.sh dono/repo [dono/outro-repo ...]
set -euo pipefail

VERSAO="0.120.1" # testada. Antes de trocar, rode scripts/testar-adaptador.sh
PASTA="$HOME/Library/Application Support/AgenteProativo"

[ "$(uname)" = "Darwin" ] || { echo "Este script é para macOS."; exit 1; }
[ $# -gt 0 ] || { echo "uso: $0 dono/repo [dono/outro-repo ...]"; exit 1; }
NODE="$(command -v node)" || { echo "Instale o Node 22 ou mais novo."; exit 1; }
[ "$("$NODE" -p 'process.versions.node.split(".")[0]')" -ge 22 ] || { echo "O adaptador pede Node 22 ou mais novo."; exit 1; }

mkdir -p "$PASTA/adaptador"
npm install --silent --no-fund --no-audit --prefix "$PASTA/adaptador" "@agentclientprotocol/claude-agent-acp@$VERSAO"
echo "Adaptador $VERSAO instalado."

if [ -f "$PASTA/config.json" ]; then
  echo "config.json já existe, mantive como está."
else
  "$NODE" - "$PASTA" "$NODE" "$@" > "$PASTA/config.json" <<'JS'
const [pasta, node, ...repositorios] = process.argv.slice(2)
const bin = require('path').dirname(node)
console.log(JSON.stringify({
  repositorios,
  modelo: 'sonnet',
  intervaloEmMinutos: 10,
  usoMaximoDoPlano: 60,
  limites: { tarefasPorDia: 6, minutosPorTarefa: 20, tentativasPorAssunto: 2 },
  sandbox: true,
  dominiosLiberados: ['registry.npmjs.org', 'pypi.org', 'files.pythonhosted.org', 'repo.packagist.org'],
  adaptador: {
    executavel: node,
    argumentos: [`${pasta}/adaptador/node_modules/@agentclientprotocol/claude-agent-acp/dist/index.js`],
    path: `${bin}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`,
  },
}, null, 2))
JS
  echo "Criei $PASTA/config.json"
fi

if security find-generic-password -s AgenteProativo -a github >/dev/null 2>&1; then
  echo "O token do GitHub já está no Keychain."
else
  echo "Cole o token do GitHub (não aparece na tela):"
  security add-generic-password -U -s AgenteProativo -a github -w
fi
echo "Agora rode: scripts/diagnostico.sh"
