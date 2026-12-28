# Chaves de API no Keychain, para os scripts de instalação. Nunca em arquivo nem em variável de ambiente.
# uso: source scripts/_chaves.sh; pedir_chave conta "Nome" "linha de ajuda" ...

tem_chave() { [ -n "$(security find-generic-password -s AgenteProativo -a "$1" -w 2>/dev/null)" ]; }

# Pergunta a chave só se ela ainda não estiver lá. As linhas depois do nome explicam onde criar.
pedir_chave() {
  local conta="$1" nome="$2"
  shift 2
  if tem_chave "$conta"; then
    echo "A chave do $nome já está no Keychain."
    return
  fi
  # Sem um terminal de verdade, o `security` não consegue perguntar e grava uma chave vazia.
  [ -t 0 ] || { echo "Falta a chave do $nome. Rode este script numa janela do Terminal para digitá-la."; exit 1; }
  printf '%s\n' "$@"
  echo "Cole a chave do $nome (não aparece na tela):"
  security add-generic-password -U -s AgenteProativo -a "$conta" -w
  tem_chave "$conta" || { echo "A chave ficou vazia. Rode de novo e cole a chave nas duas perguntas."; exit 1; }
}

pedir_chave_do_gemini() {
  pedir_chave gemini Gemini \
    "Crie uma chave em https://aistudio.google.com/apikey, num projeto com cobrança ativa:" \
    "no nível gratuito, o Google pode usar o que é enviado para melhorar os produtos dele."
}
