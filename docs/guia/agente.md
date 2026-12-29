[Início](../../README.md) · [Guia](README.md)

# O agente de repositórios

## O que ele faz

| Evento                                      | Reação                                                       |
| ------------------------------------------- | ------------------------------------------------------------ |
| CI falhou no branch principal               | Investiga, corrige e abre PR                                 |
| CI falhou num PR do próprio agente          | Corrige no mesmo branch, até 2 tentativas por workflow       |
| Dependência com falha grave ou crítica      | Atualiza para a menor versão corrigida                       |
| Issue de quem tem acesso ao repositório     | O modelo da Apple decide entre agir e avisar                 |
| Issue de qualquer outra pessoa              | Só avisa. Nunca vira ação                                    |
| Tarefa que você confirmou numa conversa     | Entra na fila sem triagem e segue o mesmo caminho das outras |

## Quem decide o quê

1. **Travas em código** (`Agente.decidir`): autor de fora, repetição e tentativas esgotadas nem chegam ao modelo.
2. **Política** (`Politica.swift`): cada ferramenta do Claude é permitida, negada ou perguntada. Sem resposta em 5 minutos, vira "não" e ele segue por outro caminho. Depois de 10 aprovações do mesmo comando no mesmo repositório, ele para de perguntar. Uma recusa zera a contagem.
3. **Sandbox**: a política não é a barreira de segurança, porque `npm test` executa código que o agente pode ter editado. O sandbox do Claude Code limita escrita à pasta da tarefa e rede aos domínios do `config.json`, e bloqueia a leitura de credenciais, das suas conversas com assistentes e do índice.
4. **Publicação**: só o app tem o token e só ele faz push. O `.git` fica fora da pasta do agente. Nada entra no branch principal sem o seu merge.

O PR roda o CI do repositório com os segredos que o seu workflow expõe em `push`. Se isso preocupa, restrinja os segredos ao branch principal.

## Subagentes

O agente principal pode entregar partes de uma tarefa a outros modelos, do Claude e do GPT. Para cada parte, o [Gemini Decisions](https://ai.google.dev/gemini-api/docs/decisions) aponta o modelo mais leve que resolve.

```sh
scripts/testar-adaptador.sh          # confere permissões e sandbox também no Codex
swift run diagnostico roteador       # 20 subtarefas de exemplo: que modelo sai para cada uma
```

Ligue em **Ajustes** › **Conexões**, no GitHub. Precisa da chave do Gemini. **Incluir os modelos do GPT** é um botão à parte, porque o código que eles lerem vai para a OpenAI: entrar no ChatGPT para pesquisar não os liga.

| Papel                   | Pode                         | Ao mesmo tempo                   |
| ----------------------- | ---------------------------- | -------------------------------- |
| `investigar`, `revisar` | só ler                       | até 3                            |
| `editar`                | ler, editar e rodar comandos | um por vez, e o principal espera |

São até 6 por tarefa, dentro do mesmo prazo dela. Um subagente não cria outros. Se um não resolver, o principal pode pedir de novo com um modelo mais forte. A tarefa só vira PR se ele tiver lido o relato de quem editou.

### Como o modelo é escolhido

1. O app tira da lista os modelos sem login ou com o plano acima de `usoMaximoDoPlano`.
2. O Gemini escolhe entre os que sobraram e dá uma nota de dificuldade, que define o esforço.
3. Com confiança abaixo de `confiancaMinima` (0,5), vale a faixa mais leve que a dificuldade pede e, dentro dela, a preferência do Gemini.
4. Sem resposta do Gemini, vale o modelo do agente principal.

O motivo de cada escolha aparece ao passar o mouse sobre o subagente no painel.

### O que vai para os subagentes

| Para               | O que é enviado                                                                       |
| ------------------ | ------------------------------------------------------------------------------------- |
| Google (Gemini)    | o papel e um resumo de até 300 caracteres da parte, com segredos conhecidos ocultados |
| OpenAI (Codex)     | o pedido completo da parte e o código que o subagente ler                             |
| Anthropic (Claude) | o mesmo, quando o escolhido é um Claude                                               |

O agente é instruído a não pôr código, nomes nem nada da sua memória no resumo. Isso reduz o risco, não elimina. Se o código de um repositório não pode ir para a OpenAI, deixe **Incluir os modelos do GPT** desligado.

### Travas

Todo comando e toda edição de um subagente passam pela mesma política e pelas mesmas aprovações do principal. O pedido mostra quem está pedindo.

O Codex roda com uma pasta própria, em `~/Library/Application Support/AgenteProativo/codex`, sem ler nem mudar o seu `~/.codex`. O app só abre a sessão se ele confirmar que pede aprovação para tudo e que o sandbox está ligado. Um comando que peça para sair do sandbox é recusado antes de chegar a você, porque o pedido de aprovação do Codex não mostra essa diferença.

Os comandos do Codex rodam **sem rede**. O principal precisa instalar as dependências antes, e um teste que abre porta local pode falhar só ali.

### Ajustes

No `config.json`, todos opcionais:

```json
"subagentes": { "ligado": true, "gpt": false, "codex": "/caminho/do/codex", "aoMesmoTempo": 3, "porTarefa": 6, "decisor": "gemini-decision-1", "confiancaMinima": 0.5 }
```

`decisor` aceita outro modelo do Gemini Decisions, como o `gemini-decision-2`. `modelos` troca a lista que vem em `Subagentes.swift`, com os mesmos campos.
