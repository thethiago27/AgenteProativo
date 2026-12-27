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
3. **Sandbox**: a política não é a barreira de segurança, porque `npm test` executa código que o agente pode ter editado. O sandbox do Claude Code limita escrita à pasta da tarefa e rede aos domínios do `config.json`.
4. **Publicação**: só o app tem o token e só ele faz push. O `.git` fica fora da pasta do agente. Nada entra no branch principal sem o seu merge.

O PR roda o CI do repositório com os segredos que o seu workflow expõe em `push`. Se isso preocupa, restrinja os segredos ao branch principal.

## Limites do plano

O agente e você dividem a mesma cota. Ele não começa tarefa se alguma janela passou de `usoMaximoDoPlano` (60%) e espera ela renovar. Também recusa rodar se o Claude Code estiver usando chave de API, para não gerar cobrança por token.

## Estrutura

```
Dominio       regras puras: política, eventos, estado
Aplicacao     o ciclo do agente e as portas (protocolos)
Infra         ACP, GitHub, git, Keychain, disco
TriagemApple  Foundation Models no aparelho
App           barra de menu em SwiftUI
```

Para vigiar outra coisa, escreva outro `FonteDeEventos`. Para trocar a assinatura por API, escreva outro `MotorDeAgente`.

## Trocar a versão do adaptador

Mude `VERSAO` em `scripts/instalar.sh`, rode o script e depois `scripts/testar-adaptador.sh`. O adaptador abre sessões no modo `auto`, em que o Claude aprova as próprias permissões. O app troca para o manual, e esse teste é o que garante que a troca continua funcionando.
