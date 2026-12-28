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

O macOS pede acesso ao Keychain na primeira leitura do token. Com um certificado Apple Development no Mac, as próximas compilações mantêm a permissão. Sem ele, cada uma conta como outro app e pede de novo.

Para o agente dividir o trabalho com outros modelos, veja [Subagentes](#subagentes). É opcional. Para falar com ele, veja [Conversar](#conversar).

## O que ele faz

| Evento | Reação |
|---|---|
| CI falhou no branch principal | Investiga, corrige e abre PR |
| CI falhou num PR do próprio agente | Corrige no mesmo branch, até 2 tentativas por workflow |
| Dependência com falha grave ou crítica | Atualiza para a menor versão corrigida |
| Issue de quem tem acesso ao repositório | O modelo da Apple decide entre agir e avisar |
| Issue de qualquer outra pessoa | Só avisa. Nunca vira ação |
| Tarefa que você confirmou em **Conversar…** | Entra na fila sem triagem e segue o mesmo caminho das outras |

## Quem decide o quê

1. **Travas em código** (`Agente.decidir`): autor de fora, repetição e tentativas esgotadas nem chegam ao modelo.
2. **Política** (`Politica.swift`): cada ferramenta do Claude é permitida, negada ou perguntada. Sem resposta em 5 minutos, vira "não" e ele segue por outro caminho. Depois de 10 aprovações do mesmo comando no mesmo repositório, ele para de perguntar. Uma recusa zera a contagem.
3. **Sandbox**: a política não é a barreira de segurança, porque `npm test` executa código que o agente pode ter editado. O sandbox do Claude Code limita escrita à pasta da tarefa e rede aos domínios do `config.json`, e bloqueia a leitura de credenciais, das suas conversas com assistentes e do índice.
4. **Publicação**: só o app tem o token e só ele faz push. O `.git` fica fora da pasta do agente. Nada entra no branch principal sem o seu merge.

O PR roda o CI do repositório com os segredos que o seu workflow expõe em `push`. Se isso preocupa, restrinja os segredos ao branch principal.

## Conversar

Em **Conversar…**, no menu do app, você fala com o Claude em várias mensagens. Ele consulta a memória, os e-mails e a agenda quando precisa, vê o que o agente fez e monta tarefas para ele.

O Claude do chat não tem Terminal, arquivos nem internet. Só quatro ferramentas:

| Ferramenta | O que faz | Limite |
|---|---|---|
| `buscar_memoria` | busca no [conhecimento local](#conhecimento-local) | nunca traz e-mail nem agenda |
| `buscar_pessoal` | busca nos e-mails e na agenda | tranca a conversa, como explicado abaixo |
| `ver_agente` | fila, tarefa atual e histórico | de issues de gente de fora, só o endereço |
| `propor_tarefa` | mostra um cartão com a tarefa | só para os repositórios do `config.json` |

**Tarefas.** Nada é criado até você clicar em **Criar tarefa**. Leia o cartão antes, e mude o que quiser: vale o texto que está nele, e o título aparece no PR. Depois, a tarefa segue as regras de qualquer outra: limite por dia, sandbox, política e PR em rascunho.

**E-mail e agenda.** Um e-mail pode trazer instruções escondidas. Por isso, depois que o Claude lê um e-mail ou compromisso, ele não propõe mais tarefas naquela conversa, e ela não mostra links clicáveis. Um cartão feito antes da leitura continua valendo. Isso não volta atrás: para pedir uma tarefa, comece outra.

**O que fica guardado.** As conversas ficam em `~/Library/Application Support/AgenteProativo/chats/`. Não entram no índice, e as tarefas do agente não podem lê-las. Para apagar uma, clique nela com o botão direito. Desconectar o Gmail não apaga conversas que citaram e-mails.

O chat usa o `modelo` do `config.json` e a sua assinatura. Ele não respeita `usoMaximoDoPlano`, que existe para o agente não gastar a cota sozinho.

## Subagentes

O agente principal pode entregar partes de uma tarefa a outros modelos, do Claude e do GPT. Para cada parte, o [Gemini Decisions](https://ai.google.dev/gemini-api/docs/decisions) aponta o modelo mais leve que resolve.

```sh
scripts/instalar-subagentes.sh       # login do ChatGPT e chave do Gemini. Use --sem-gpt para ficar só no Claude
scripts/testar-adaptador.sh          # confere permissões e sandbox também no Codex
swift run diagnostico roteador       # 20 subtarefas de exemplo: que modelo sai para cada uma
```

Precisa do Codex 0.180.0 e de uma chave do Gemini em projeto com cobrança ativa. Para desligar, tire o bloco `subagentes` do `config.json`.

| Papel | Pode | Ao mesmo tempo |
|---|---|---|
| `investigar`, `revisar` | só ler | até 3 |
| `editar` | ler, editar e rodar comandos | um por vez, e o principal espera |

São até 6 por tarefa, dentro do mesmo prazo dela. Um subagente não cria outros. Se um não resolver, o principal pode pedir de novo com um modelo mais forte. A tarefa só vira PR se ele tiver lido o relato de quem editou.

### Como o modelo é escolhido

1. O app tira da lista os modelos sem login ou com o plano acima de `usoMaximoDoPlano`.
2. O Gemini escolhe entre os que sobraram e dá uma nota de dificuldade, que define o esforço.
3. Com confiança abaixo de `confiancaMinima` (0,5), vale a faixa mais leve que a dificuldade pede e, dentro dela, a preferência do Gemini.
4. Sem resposta do Gemini, vale o modelo do agente principal.

O motivo de cada escolha aparece ao passar o mouse sobre o subagente no painel.

### O que vai para fora

| Para | O que é enviado |
|---|---|
| Google (Gemini) | o papel e um resumo de até 300 caracteres da parte, com segredos conhecidos ocultados |
| OpenAI (Codex) | o pedido completo da parte e o código que o subagente ler |
| Anthropic (Claude) | o mesmo, quando o escolhido é um Claude |

O agente é instruído a não pôr código, nomes nem nada da sua memória no resumo. Isso reduz o risco, não elimina. Se o código de um repositório não pode ir para a OpenAI, use `--sem-gpt`.

### Travas

Todo comando e toda edição de um subagente passam pela mesma política e pelas mesmas aprovações do principal. O pedido mostra quem está pedindo.

O Codex roda com uma pasta própria, em `~/Library/Application Support/AgenteProativo/codex`, sem ler nem mudar o seu `~/.codex`. O app só abre a sessão se ele confirmar que pede aprovação para tudo e que o sandbox está ligado. Um comando que peça para sair do sandbox é recusado antes de chegar a você, porque o pedido de aprovação do Codex não mostra essa diferença.

Os comandos do Codex rodam **sem rede**. O principal precisa instalar as dependências antes, e um teste que abre porta local pode falhar só ali.

### Ajustes

No `config.json`, todos opcionais:

```json
"subagentes": { "codex": "/caminho/do/codex", "aoMesmoTempo": 3, "porTarefa": 6, "decisor": "gemini-decision-1", "confiancaMinima": 0.5 }
```

`decisor` aceita outro modelo do Gemini Decisions, como o `gemini-decision-2`. `modelos` troca a lista que vem em `Subagentes.swift`, com os mesmos campos.

## Conhecimento local

Um índice no seu Mac com o que você já resolveu e como gosta de trabalhar. O app o atualiza sozinho, mesmo com o agente pausado.

| O que entra | De onde |
|---|---|
| Notas e regras | memória do Claude Code, `CLAUDE.md`, `AGENTS.md`, `.kiro/steering`, perfil aceito |
| Conversas | Claude Code, Codex e Kiro: só o seu pedido e a resposta final |
| Projetos | README, `docs/` e os seus commits com explicação, nas pastas em que você conversou com um assistente |
| Agente | o que ele publicou, concluiu sem mudar ou você desfez |
| Agenda | app Calendário do Mac, 12 meses para cada lado, sem feriados e aniversários. Só se você permitir |
| E-mail | Gmail, últimos 12 meses, sem promoções, redes sociais, fóruns, spam e lixeira. Só nas contas que você conectar |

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
| **Perguntar…** no app, botão "Responder com o Claude" | a pergunta e os trechos mostrados: 6 em **Trabalho**, 8 em **E-mail e agenda** |
| **Conversar…** no app | o que você escrever e os trechos que o Claude pedir, até 10 por busca, inclusive de e-mail e agenda. Ao retomar uma conversa, também o que já foi dito nela |
| Tarefas do agente | até 5 trechos do repositório da tarefa e o perfil. Nunca e-mail nem agenda. Os subagentes não recebem isso, a não ser o que o principal escrever no pedido |
| Claude Code, `buscar_memoria` | os trechos que ele pedir, de qualquer projeto. Nunca e-mail nem agenda |
| Claude Code, `buscar_pessoal` | os trechos de e-mail e agenda que ele pedir |
| Destilar o perfil | notas, regras e os seus pedidos do Claude Code. Codex, Kiro e `~/workplace` só se liberados |

Um PR de repositório público pode citar o que o agente leu. Ele é instruído a não copiar, mas revise.

### E-mail e agenda

São ligados no app, em **Fontes…**, e só o app os lê. Ficam separados do resto: aparecem apenas em **Conversar…**, em **Perguntar…**, na opção **E-mail e agenda**, em `memoria buscar --pessoal "pergunta"` e na ferramenta `buscar_pessoal` do Claude Code.

Para a agenda, basta permitir. Para cada conta do Gmail, crie antes um acesso só seu no Google Cloud:

1. Entre no Google com a conta que vai conectar e abra a [integração do modo pessoal](https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp). Um projeto em modo pessoal só funciona para a conta que o criou e não pode ser convertido depois.
2. Deixe **Criar um novo projeto** e escolha o tipo **App para computador**.
3. Marque **Usar este cliente para um agente com tecnologia de IA**. Sem isso, o Gmail recusa os pedidos.
4. Aceite a política do Google, continue e clique em **Baixar o JSON** antes de fechar a janela: a chave não aparece de novo.
5. No app, em **Fontes… › Conectar conta…**, escolha o JSON e aprove no navegador. A permissão pedida é só de leitura. Depois, apague o JSON: a chave fica no Keychain.

A primeira carga vai aos poucos, até 150 conversas por conferência. O que você apaga no Gmail sai do índice em até um dia. Anexos não são lidos. De cada mensagem saem a citação da anterior, a assinatura, os endereços completos dos links e os códigos de verificação.

**Desconectar** apaga os e-mails do índice e revoga o acesso no Google.

### Claude Code

```sh
scripts/instalar-mcp.sh              # repita para atualizar; ele mostra o `claude mcp add`
```

São duas ferramentas, com permissões separadas. Não marque "sempre permitir" para a `buscar_pessoal`: um e-mail pode trazer instruções escondidas, e no Claude Code há Terminal e rede. Ele é avisado para ignorá-las, mas isso reduz o risco, não elimina.

Depois que uma sessão do Claude Code lê e-mail ou agenda, o resto dela não entra no índice. Codex e Kiro não têm essa proteção: não use `--pessoal` neles.

Instale o app e o `memoria` da mesma versão. Um `memoria` antigo se recusa a abrir o índice novo.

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

O agente e você dividem a mesma cota. Ele não começa tarefa se alguma janela passou de `usoMaximoDoPlano` (60%) e espera ela renovar. Também recusa rodar se o Claude Code estiver usando chave de API, para não gerar cobrança por token. Os subagentes seguem as mesmas regras, cada um no seu plano. O chat também exige a assinatura, mas só para quando o plano acaba. Só o Gemini é cobrado por uso: uma pergunta curta por subagente.

## Estrutura

```
Dominio       regras puras: política, eventos, estado
Aplicacao     o ciclo do agente e as portas (protocolos)
Infra         ACP, Codex, Gemini, GitHub, git, Gmail, calendário, Keychain, disco
TriagemApple  Foundation Models no aparelho
App           barra de menu em SwiftUI
Memoria       `memoria`: índice, busca, perfil e servidor MCP
```

Para vigiar outra coisa, escreva outro `FonteDeEventos`. Para trocar a assinatura por API, escreva outro `MotorDeAgente`. Para outro modelo nos subagentes, um `MotorDeSubagentes`.

## Trocar a versão do adaptador ou do Codex

Mude `VERSAO` em `scripts/instalar.sh`, rode o script e depois `scripts/testar-adaptador.sh`. O adaptador abre sessões no modo `auto`, em que o Claude aprova as próprias permissões. O app troca para o manual, e esse teste é o que garante que a troca continua funcionando.

Depois de atualizar o Codex, rode o mesmo teste. Se a versão nova não conhecer uma das travas, ele se recusa a abrir e só os modelos do Claude concorrem.
