# Agente Proativo

App de barra de menu para macOS que cuida dos seus repositórios sem você pedir. Ele observa o GitHub, decide o que merece ação, usa o Claude da sua assinatura para corrigir e abre um PR em rascunho.

## Colocar para rodar

Precisa de macOS 26, Xcode 26 (só as Command Line Tools não bastam), Node 22 e do Claude Code já logado na sua conta.

1. Crie um token [fine-grained](https://github.com/settings/personal-access-tokens/new) só para os repositórios que o agente vai cuidar:
   - leitura e escrita: Contents, Pull requests
   - leitura: Actions, Issues, Dependabot alerts
   - não marque Workflows, para o GitHub barrar mudança na automação
2. Rode no Terminal:

   ```sh
   scripts/instalar.sh dono/repo dono/outro-repo
   scripts/diagnostico.sh             # confere triagem, login, uso do plano e GitHub, sem gastar limite
   scripts/testar-adaptador.sh        # confere permissões e sandbox no seu Mac
   scripts/empacotar.sh && open dist/AgenteProativo.app
   ```

O macOS pede acesso ao Keychain na primeira leitura do token. Cada nova compilação conta como outro app e pede de novo.

## O que ele faz

| Evento | Reação |
|---|---|
| CI falhou no branch principal | Investiga, corrige e abre PR |
| CI falhou num PR do próprio agente | Corrige no mesmo branch, até 2 tentativas por workflow |
| Dependência com falha grave ou crítica | Atualiza para a menor versão corrigida |
| Issue de quem tem acesso ao repositório | O modelo da Apple decide entre agir e avisar |
| Issue de qualquer outra pessoa | Só avisa. Nunca vira ação |

## Quem decide o quê

1. **Travas em código** (`Agente.decidir`): autor de fora, repetição e tentativas esgotadas nem chegam ao modelo.
2. **Política** (`Politica.swift`): cada ferramenta do Claude é permitida, negada ou perguntada. Sem resposta em 5 minutos, vira "não" e ele segue por outro caminho. Depois de 10 aprovações do mesmo comando no mesmo repositório, ele para de perguntar. Uma recusa zera a contagem.
3. **Sandbox**: a política não é a barreira de segurança, porque `npm test` executa código que o agente pode ter editado. O sandbox do Claude Code limita escrita à pasta da tarefa e rede aos domínios do `config.json`, e bloqueia a leitura de credenciais, das suas conversas com assistentes e do índice.
4. **Publicação**: só o app tem o token e só ele faz push. O `.git` fica fora da pasta do agente. Nada entra no branch principal sem o seu merge.

O PR roda o CI do repositório com os segredos que o seu workflow expõe em `push`. Se isso preocupa, restrinja os segredos ao branch principal.

## Conhecimento local

Um índice no seu Mac com o que você já resolveu e como gosta de trabalhar. O app o atualiza sozinho, mesmo com o agente pausado.

| O que entra | De onde |
|---|---|
| Notas e regras | memória do Claude Code, `CLAUDE.md`, `AGENTS.md`, `.kiro/steering`, perfil aceito |
| Conversas | Claude Code, Codex e Kiro: só o seu pedido e a resposta final |
| Projetos | README, `docs/` e os seus commits com explicação, nas pastas em que você conversou com um assistente |
| Agente | o que ele publicou, concluiu sem mudar ou você desfez |

Segredos com formato conhecido são apagados antes de gravar. A filtragem é por padrão de texto e pode deixar passar algo.

```sh
scripts/instalar-modelo.sh           # uma vez: busca por significado (precisa do uv; baixa ~490 MB)
swift run memoria indexar            # só relê o que mudou
swift run memoria buscar "pergunta"
swift run memoria avaliar            # mede a busca com as perguntas de avaliacao.json
```

A busca combina palavras com significado, pelo [multilingual-e5-small](https://huggingface.co/intfloat/multilingual-e5-small) (licença MIT) convertido para Core ML. Sem o modelo, funciona só por palavras. Ela sempre devolve o que achou de mais parecido, mesmo quando nada responde.

### Onde ele é usado, e o que vai para o Claude

| Uso | O que é enviado |
|---|---|
| Buscar (CLI ou janela) | nada |
| **Perguntar…** no app, botão "Responder com o Claude" | a pergunta e os 6 trechos mostrados, de qualquer fonte |
| Tarefas do agente | até 5 trechos do repositório da tarefa, de qualquer fonte, e o perfil |
| Claude Code (MCP) | os trechos que ele pedir, de qualquer projeto e fonte |
| Destilar o perfil | notas, regras e os seus pedidos do Claude Code. Codex, Kiro e `~/workplace` só se liberados |

Um PR de repositório público pode citar o que o agente leu. Ele é instruído a não copiar, mas revise.

### Claude Code

```sh
scripts/instalar-mcp.sh              # repita para atualizar; ele mostra o `claude mcp add`
```

### Perfil

```sh
swift run memoria perfil previa      # mostra o que seria enviado, sem enviar
swift run memoria perfil             # gera perfil.proposto.md, usando o seu plano
swift run memoria perfil aceitar     # só então o agente passa a usar
```

Cada item cita de onde saiu. Leia e edite a proposta antes de aceitar. Não há geração automática.

### Ajustes e o que fica guardado

Fica em `~/Library/Application Support/AgenteProativo/conhecimento/`. No `config.json`:

```json
"conhecimento": { "pastasExcluidas": ["~/trabalho"], "liberadosNoPerfil": ["codex", "kiro", "workplace"] }
```

Os assistentes apagam conversas antigas, e o índice as mantém. Por isso, apagar o arquivo de uma conversa não a tira do índice. Para tirar um projeto, ponha a pasta em `pastasExcluidas`. Para apagar tudo, saia do app e apague a pasta `conhecimento`, que também guarda o perfil.

## Limites do plano

O agente e você dividem a mesma cota. Ele não começa tarefa se alguma janela passou de `usoMaximoDoPlano` (60%) e espera ela renovar. Também recusa rodar se o Claude Code estiver usando chave de API, para não gerar cobrança por token.

## Estrutura

```
Dominio       regras puras: política, eventos, estado
Aplicacao     o ciclo do agente e as portas (protocolos)
Infra         ACP, GitHub, git, Keychain, disco
TriagemApple  Foundation Models no aparelho
App           barra de menu em SwiftUI
Memoria       `memoria`: índice, busca, perfil e servidor MCP
```

Para vigiar outra coisa, escreva outro `FonteDeEventos`. Para trocar a assinatura por API, escreva outro `MotorDeAgente`.

## Trocar a versão do adaptador

Mude `VERSAO` em `scripts/instalar.sh`, rode o script e depois `scripts/testar-adaptador.sh`. O adaptador abre sessões no modo `auto`, em que o Claude aprova as próprias permissões. O app troca para o manual, e esse teste é o que garante que a troca continua funcionando.
