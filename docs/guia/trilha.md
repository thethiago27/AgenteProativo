[Início](../../README.md) · [Guia](README.md)

# A Trilha do app

A **Trilha** é o diário local de tudo o que o Agente Proativo decide e executa neste Mac: sessões do Claude e do Codex, chamadas ao Gemini e aos modelos da Apple, ferramentas, permissões, decisões do Agente, do Porteiro, do Roteador, do Atendente e das rotinas, além de pedidos ao GitHub, ao git, à internet e ao Gmail.

Ela fica em `~/Library/Application Support/AgenteProativo/trilha/` (um arquivo JSON Lines por dia, `AAAA-MM-DD.jsonl`, pasta `0700`, arquivos `0600`), **nunca sai do Mac**, fica dentro das pastas protegidas e fora do Índice e de qualquer modelo.

## Níveis da Trilha

Você escolhe o nível em **Ajustes › Geral › Trilha** (vale na hora e é salvo em `config.json`):

- **Desligada** (`desligada`): não grava nada.
- **Resumo** (`resumo`, padrão): grava cada passo, rastro, categoria, decisão, ferramenta, duração e metadados — sem os textos inteiros de pedidos, pensamentos, respostas nem saídas de ferramentas.
- **Completa** (`completa`): grava tudo do Resumo mais os textos inteiros no campo `conteudo`, sempre passando pela ocultação de segredos e com corte em 100.000 caracteres por texto.

Por padrão, a Trilha guarda os últimos **7 dias** até **500 MB** (limpando automaticamente ao abrir o app, na virada do dia e a cada 10 MB gravados). Você pode apagar tudo em **Ajustes › Geral** ou na própria Janela da Trilha; ao apagar um Assunto na Conversa, todos os passos e mensagens de protocolo daquele Assunto também saem da Trilha.

## Janela da Trilha

Abra a Janela da Trilha de três jeitos:

- Menu **Janela › Trilha** (atalho **⌥⌘T**);
- Botão **Abrir a Trilha** em **Ajustes › Geral › Trilha**;
- Menu do cabeçalho de um Assunto (**Ver na Trilha**), que abre já no dia da última mensagem e filtrado naquele Fio.

Na janela:

- **Barra lateral**: **Tudo** primeiro, seguido dos **Fios do dia** (Assunto, tarefa, Plano, Rotina ou Origem), ordenados do mais recente ao mais antigo.
- **Barra de ferramentas**: seletor de dia, filtros por **Categorias**, **Origens**, **Só falhas**, campo de busca (procura na descrição, nos campos e no conteúdo) e **Apagar a Trilha…**.
- **Lista e detalhe**: mostra os 500 passos mais recentes (com **Mostrar anteriores** no topo), atualiza ao vivo quando o dia escolhido é hoje e exibe no detalhe o tipo, data com milissegundos, duração, rastro com botões de cópia, campos, conteúdo selecionável em largura fixa e **Copiar como JSON**.

## Comando `trilha`

Para investigar pelo Terminal (respeita `AGENTE_PASTA`):

```sh
# Acompanhar hoje ao vivo (últimos 20 passos + novos a cada 500 ms)
scripts/trilha.sh seguir

# Filtrar por origem, prefixo de tipo, só falhas e mostrar campos/conteúdo
scripts/trilha.sh seguir --origem conversa --tipo decisao --completa
scripts/trilha.sh seguir --falhas --completa

# Ver todos os passos de um identificador (Assunto, tarefa, Plano, Rotina, Sessão, Turno ou chamada; >= 8 caracteres)
scripts/trilha.sh ver 9dec448c

# Incluir também o Rastro do protocolo
scripts/trilha.sh seguir --protocolo
scripts/trilha.sh ver 9dec448c --protocolo

# Listar os dias guardados, número de passos e espaço ocupado
scripts/trilha.sh dias
```

## Receitas com `jq`

Cada linha de `trilha/AAAA-MM-DD.jsonl` é um objeto JSON independente:

```sh
HOJE="$HOME/Library/Application Support/AgenteProativo/trilha/$(date +%F).jsonl"

# Todos os passos de um Assunto específico
jq -c 'select(.rastro.conversa == "UUID-DO-ASSUNTO") | {quando, tipo, descricao}' "$HOJE"

# Todas as decisões do Porteiro (ou de qualquer Ponto de decisão)
jq -c 'select(.tipo == "decisao" and .campos.ponto == "porteiro") | {quando, acao: .campos.acao, caminho: .campos.caminho, resultado: .campos.resultado}' "$HOJE"

# Só falhas do dia
jq -c 'select(.falhou == true) | {quando, origem: .rastro.origem, tipo, descricao, campos}' "$HOJE"
```

## Rastro do protocolo

Quando precisar depurar a fundo as mensagens JSON-RPC trocadas com o Adaptador do Claude ou com o Codex, ligue `"protocolo": true` no `config.json` **junto com** o nível `completa`:

- As linhas ficam em `trilha/protocolo/AAAA-MM-DD.jsonl`, com as mesmas permissões `0600` e incluídas na mesma conta de retenção.
- Cada mensagem guarda `processo`, `sentido` (`saiu`/`chegou`), `metodo`, `id`, `json` (`sim` ou `texto solto`), a `sessao` no rastro quando identificável e a linha inteira no `conteudo` (passando pela ocultação de segredos e cortada em 1.000.000 de caracteres).
- Enquanto o nível não for `completa`, nada é gravado no Rastro do protocolo, mesmo com `"protocolo": true`.
- O tráfego do Chrome do assistente nunca entra no Rastro do protocolo.

## Bloco `trilha` no `config.json`

Todos os campos são opcionais:

```json
{
  "trilha": {
    "nivel": "resumo",
    "dias": 7,
    "maximoEmMB": 500,
    "protocolo": false
  }
}
```

| Campo | Valores | Padrão |
| --- | --- | --- |
| `nivel` | `"desligada"`, `"resumo"` ou `"completa"` | `"resumo"` |
| `dias` | inteiro de `1` a `30` (valores fora da faixa vão para o limite mais próximo) | `7` |
| `maximoEmMB` | inteiro de `50` a `5000` (soma da Trilha e do protocolo) | `500` |
| `protocolo` | `true` ou `false` (só grava quando `nivel` é `"completa"`) | `false` |
