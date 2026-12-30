[Início](../../README.md) · [Guia](README.md)

# Instalação e conexões

## Colocar para rodar

Precisa de macOS 26, Xcode 26 (só as Command Line Tools não bastam; a [Tela](iniciativa.md#tela) pede o macOS 27 e o Xcode 27), Node 22 ou mais novo e do Claude Code já logado na sua conta.

```sh
scripts/empacotar.sh && open dist/AgenteProativo.app
```

Na primeira vez, o app instala o conector do Claude na pasta dele, o que leva alguns minutos, e abre **Ajustes** › [**Conexões**](#conexões). Você já pode conversar: o resto liga ali, quando quiser.

Para conferir tudo pelo Terminal:

```sh
scripts/diagnostico.sh             # Apple Intelligence, logins, uso do plano, GitHub e as permissões do macOS
scripts/testar-adaptador.sh        # permissões e sandbox no seu Mac
```

O macOS pode pedir acesso ao Keychain quando o app lê uma chave. Com um certificado Apple Development no Mac, as próximas compilações mantêm a permissão. Sem ele, cada uma conta como outro app e pede de novo.

O diagnóstico não gasta limite do plano nem dinheiro. Com `--gemini`, faz também uma ou duas perguntas curtas ao Gemini, na sua chave.

Para o agente dividir o trabalho com outros modelos, veja [Subagentes](agente.md#subagentes). É opcional. Para falar com ele, veja [Conversar](conversa.md#conversar).

### Conexões

Tudo o que o app usa de fora fica em **Ajustes** › **Conexões**. Só o Claude é obrigatório. Uma mudança vale na hora, ou assim que a tarefa ou a resposta em andamento acabar.

| Conexão                | O que fazer                                                                                              | Sem ela                                                      |
| ---------------------- | -------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| Claude                 | nada, se o Claude Code já entrou na sua conta                                                            | nada funciona                                                |
| ChatGPT                | **Entrar…**, no navegador. Se o Mac não tiver o Codex, o app o instala na pasta dele                     | o assistente não [pesquisa](assistente.md#internet), mas abre páginas     |
| Gemini                 | cole uma [chave](https://aistudio.google.com/apikey) de um projeto com cobrança ativa                    | toda mudança nova e toda página perguntam a você             |
| GitHub                 | **Criar** abre o GitHub com as permissões certas. Escolha os repositórios lá, cole o token e marque-os na lista | o agente de repositórios fica parado                  |
| Gmail e Calendário     | veja [E-mail e agenda](memoria.md#e-mail-e-agenda)                                                                 | o assistente não lê e-mails nem compromissos                 |

O app confere cada chave antes de guardar e só a guarda no Keychain. O token do GitHub é um [fine-grained](https://github.com/settings/personal-access-tokens/new), com leitura e escrita em Contents e Pull requests e só leitura em Actions, Issues e Dependabot alerts. Não marque Workflows, para o GitHub barrar mudança na automação. Ele vence em até um ano.

O botão **Deixar o assistente usar o Mac e a internet** vem ligado. O que ele libera está em [Assistente](assistente.md#assistente).

## As telas

- **Agente Proativo** é a janela principal, onde você vê o [Feed](iniciativa.md#feed), passeia pelo [Espaço](espaco.md), [conversa](conversa.md#conversar) e acompanha o [Quadro](rotinas.md#quadro). Ela abre junto com o app e quando você clica nele no Dock.
- **Ajustes** (⌘,) junta as [conexões](#conexões), os logins, as [pendências](rotinas.md#pendências-e-vigia), a [memória em camadas com lições e a personalidade](memoria.md#memória-e-personalidade), o que está no [índice](memoria.md#o-que-está-guardado), a [iniciativa e os momentos](iniciativa.md#iniciativa), o que ele aprende com a [tela](iniciativa.md#tela), o [feed](iniciativa.md#feed), as visitas ao [Espaço](espaco.md), as [rotinas e acompanhamentos](rotinas.md#rotinas), os [especialistas](rotinas.md#planos-e-especialistas) e as [permissões](assistente.md#permissões).
- O **ícone na barra de menu** mostra o que o agente faz agora, os pedidos de aprovação, os subagentes e o histórico. É lá que ficam **Pausar** e **Rodar agora**.

Fechar as janelas não para o agente: ele sai do Dock e continua na barra de menu. No login, abre só ali. Para encerrar, use **Sair**, no ícone, ou ⌘Q.

## Limites do plano

O agente e você dividem a mesma cota. Ele não começa tarefa se alguma janela passou de `usoMaximoDoPlano` (60%) e espera ela renovar. Também recusa rodar se o Claude Code estiver usando chave de API, para não gerar cobrança por token. Os subagentes seguem as mesmas regras, cada um no seu plano. Os alertas, as pesquisas agendadas e o feed também esperam. O chat também exige a assinatura, mas só para quando o plano acaba. Só o Gemini é cobrado por uso: uma pergunta curta por subagente e, com o assistente, uma por mudança nova, por página, por texto da internet e por rotina criada.
