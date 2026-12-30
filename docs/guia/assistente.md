[Início](../../README.md) · [Guia](README.md)

# Assistente

A conversa alcança o Mac e a internet, cria [rotinas](rotinas.md#rotinas) e, se você quiser, [toma a iniciativa](iniciativa.md#iniciativa), [aprende com a tela](iniciativa.md#tela), [monta um feed](iniciativa.md#feed) e [visita o Espaço](espaco.md). A personalidade e o que ele sabe de você ficam em [SOUL.md e MEMORIA.md](memoria.md#memória-e-personalidade). Vem ligado: para desligar, use o botão em **Ajustes** › **Conexões**. Aí o chat fica só com as ferramentas de [Conversar](conversa.md#conversar).

Antes de sugerir algo que apaga, envia ou muda um evento com convidados, ele pode usar `simular_acao`, que diz o que aconteceria sem fazer nada. Ela e as outras nove estão em [Raciocinar com o que o app guarda](conversa.md#raciocinar-com-o-que-o-app-guarda).

Os ajustes finos ficam no `config.json`, que você cria em `~/Library/Application Support/AgenteProativo` se ele não existir. Todos são opcionais:

```json
"assistente": {
  "revisor": { "modelo": "gemini-decision-2", "limiar": 0.8 },
  "iniciativa": {
    "intervaloEmMinutos": 30, "de": "08:00", "ate": "20:00", "chamadasPorDia": 3,
    "manha": "30 8 * * 1-5", "fimDoDia": "0 18 * * 1-5", "semana": "0 17 * * 5",
    "antecedenciaEmMinutos": 60, "preparacoesPorDia": 4
  },
  "rotinas": { "intervaloMinimoEmMinutos": 30, "execucoesPorDia": 24, "expiraEmDias": 30 },
  "acompanhamentos": { "errosSeguidos": 3, "analises": 10, "esperaPelosChecksEmMinutos": 15 },
  "feed": { "horario": "0 9 * * *", "itensPorVez": 5 },
  "espaco": { "horario": "0 18 * * *" },
  "tela": { "intervaloEmMinutos": 1 }
},
"conversa": { "novoAssuntoEmMinutos": 60, "caracteresAoRetomar": 12000, "tokensPorSessao": 60000 },
"pendencias": { "seguimentoEmDias": 3 },
"licoes": { "exposicoesEmDias": 90 }
```

## O Mac

Ele olha sem pedir: lê arquivos, lista pastas e roda comandos que só leem, como `ls`, `cat`, `grep`, `find`, `mdfind` e `git log`. Fica de fora, em código, o que guarda credenciais ou conversas: `~/.ssh`, `~/.aws`, o Keychain, os históricos do Terminal, os navegadores, o Mail e o Mensagens, as conversas com assistentes e a pasta inteira do app, com o `config.json` e os logs.

Um arquivo com cara de segredo, como `.env` ou `.pem`, ele não abre pelo nome. Mas uma busca no conteúdo de uma pasta, como `grep -r`, ainda pode trazer linhas de um deles. Barrar isso no sandbox quebraria os programas que leem esses arquivos para funcionar. Se um projeto tem segredos assim, não peça buscas nele.

Para mudar, apagar, instalar ou enviar algo, ele passa pelo [revisor](#revisor) e, se o revisor não liberar, pede a você: aparece um cartão na conversa, com o motivo, **Permitir** e **Recusar**. Se a janela não estiver na frente, chega uma notificação. Sem resposta em 5 minutos, é não. Para apagar, ele usa a Lixeira, de onde dá para recuperar, com um cartão só para todos os arquivos.

| O que ele pede                                                                                                                                                                                        | Como fica                                                                 |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| Olhar: ler, listar, procurar, `git log`                                                                                                                                                               | livre                                                                     |
| Mudar: mover, criar, editar, instalar com `brew`, `npm` ou `pip`                                                                                                                                      | o revisor confere e, na dúvida, pergunta. Uma aprovação vale para o molde |
| Apagar sem a Lixeira (`rm`), enviar (`curl`, `scp`, `git push`), abrir apps, rodar fora do sandbox, mexer no que roda sozinho (`.zshrc`, LaunchAgents, `brew services`, `git config`, ganchos do git) | pergunta sempre                                                           |
| `sudo`, `security`, `dd`, `diskutil`, mexer nas pastas protegidas ou na pasta do app                                                                                                                  | nunca, nem com a sua aprovação                                            |

Os comandos rodam no sandbox do Claude Code. Eles gravam na pasta pessoal e no Homebrew, nunca nas pastas protegidas, na do app nem no que roda sozinho (`.zshrc` e os outros arquivos do shell, `.gitconfig`, LaunchAgents): esses só mudam pelo Edit, com cartão. A rede só alcança os domínios dos instaladores. Um comando que tente outro domínio vira um cartão com o domínio. O sandbox barra a leitura das pastas protegidas mesmo num comando que a política deixa passar. Com `"sandbox": false` no `config.json`, o assistente não alcança o Mac nem a internet.

## Internet

O Claude não alcança a internet sozinho. Ele pede ao app, que tem duas ferramentas:

| Ferramenta     | O que faz                                                                              | Como fica                                                             |
| -------------- | -------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| `pesquisar`    | busca com a sua assinatura do ChatGPT, pelo Codex, e traz títulos, endereços e trechos | livre. Segredos com formato conhecido saem da consulta                |
| `abrir_pagina` | lê uma página, um PDF ou um texto, até 5 MB, e entrega os primeiros 30.000 caracteres  | o [revisor](#revisor) confere cada endereço e, na dúvida, pede a você |

A pesquisa precisa do login do ChatGPT, em **Ajustes** › **Conexões**. Sem ele, `pesquisar` não aparece, e o Claude ainda abre as páginas que você indicar. Ela gasta a cota do ChatGPT e não respeita o `usoMaximoDoPlano`, porque quem pede é você. Numa [rotina](rotinas.md#rotinas) e na [iniciativa](iniciativa.md#iniciativa), que rodam sozinhas, respeita.

Fica barrado em código, sem depender do revisor:

- o que não é `http` nem `https`. O `http` vira `https`, então um site que só tem `http` não abre;
- este Mac e a rede local: `localhost`, `.local`, nomes sem ponto e IPs privados, escritos de qualquer jeito, também quando um nome público aponta para eles;
- um endereço com usuário e senha ou com mais de 2.000 caracteres;
- uma consulta com um endereço dentro, que o GPT poderia abrir por fora destas travas.

Cada redirecionamento passa de novo por essas travas, mas não volta ao revisor. As páginas abrem sem cookies, sem login e sem rodar JavaScript: um site que dependa disso vem vazio.

Uma página nunca vira molde: cada endereço é conferido.

**O que chega.** Uma página pode trazer instruções escondidas. Antes de o Claude ler uma página ou o resultado de uma busca, o revisor diz se o texto dá ordens a um assistente de IA. Se der:

- o Claude recebe o texto com um aviso para não seguir nada dele e contar a você;
- só o Assunto daquela sessão fica marcado, e isso não volta atrás: aparece um aviso no cabeçalho do Assunto, e o Lapidador deixa só esse Assunto de fora. As ferramentas e os links não mudam: o que muda algo continua passando pelo revisor e pelos moldes, como em qualquer Assunto.

Um texto que o filtro do Gemini bloqueia também marca. Sem a chave ou sem rede, ninguém confere: o Claude recebe o texto com esse aviso, e a conversa não é marcada. O revisor também pode errar, por isso o que leva dados para fora tem a trava em código logo abaixo.

**O que sai.** O app guarda na memória, enquanto a conversa está aberta, os e-mails, os compromissos, a parte pessoal do perfil que o Claude leu e os e-mails dos logins cadastrados. Um endereço ou texto de campo que leve 12 letras seguidas de um deles pergunta sempre, mesmo que o revisor ache seguro. Isso pega a cópia, com ou sem acento e espaço, mas não um resumo nem um texto codificado, que ficam para o revisor.

## Chrome do assistente

Quando o assistente está ligado em **Ajustes** › **Conexões**, `assistente.navegador` não é `false` no `config.json` e o Google Chrome está instalado no Mac, as conversas ganham um Chrome só do assistente — uma janela visível, com um perfil próprio em `~/Library/Application Support/AgenteProativo/navegador` (permissão 0700, protegido na leitura e na escrita do Terminal).

O app controla o Chrome **só por um par de pipes** (`--remote-debugging-pipe`, descritores 3 e 4): nenhuma porta TCP é aberta e nenhum arquivo de socket ou `DevToolsActivePort` é criado. Gerenciador de senhas, preenchimento automático, login na conta do Chrome e sincronização ficam desligados, assim como downloads, uploads (escolha de arquivo), notificações, localização, câmera, microfone e acesso à rede local. Cada conversa tem sua própria aba, que fecha quando a conversa é apagada; o Chrome fecha quando o app encerra. As rotinas e a iniciativa nunca recebem o Chrome do assistente.

| Ferramenta       | O que faz                                                                                                  |
| ---------------- | ---------------------------------------------------------------------------------------------------------- |
| `navegar`        | abre um endereço no Chrome do assistente (com as mesmas travas de rede local e `https` do `abrir_pagina`)  |
| `ver_pagina`     | entrega só o texto da aba (incluindo quadros) com códigos curtos (`e1`, `e2`…) nos links, campos e botões  |
| `agir_na_pagina` | clica, preenche ou rola, na ordem (até 10 ações, com no máximo um clique ou Enter, na última posição)      |
| `usar_login`     | entra no site aberto com um login de **Ajustes** › **Logins**, enviando a senha do Keychain direto no pipe |
| `pedir_controle` | traz o Chrome para a frente e espera até 10 minutos você resolver um CAPTCHA, SMS ou pagamento             |

**O que `ver_pagina` mostra.** Cada link, campo e botão aparece uma vez, com o nome que tem na tela. Em sites feitos em React ou Ember, como o LinkedIn, cartões e avisos inteiros reagem ao clique: o texto de dentro deles aparece, e o cartão só vira botão quando não há outro botão, link ou campo dentro dele. O `<label>` de um campo não aparece à parte. Caixas de marcar estilizadas, com a caixa de verdade escondida, são clicadas pelo rótulo.

**Quem libera cada ação.** Qualquer endereço ou texto de campo com Vestígios (12 letras/números pessoais) pergunta num cartão em qualquer conversa. Fora isso, ter lido e-mail, agenda ou um texto suspeito não muda nada: a tabela vale para todas as conversas. Sites e cliques nunca viram molde.

| Ação                                               | Como fica          |
| -------------------------------------------------- | ------------------ |
| `ver_pagina`, rolar                                | livre              |
| Abrir página de Site liberado (`navegar` ou Link)  | livre              |
| Abrir Site novo (`navegar` ou Link)                | Revisor → Cartão   |
| Agir numa página de Site ainda não liberado        | Revisor → Cartão   |
| Preencher um Campo                                 | livre              |
| Clicar num Botão ou Enter                          | Revisor → Cartão   |
| `usar_login`, primeiro uso (sem molde)             | Cartão (vira molde)|
| `usar_login`, já aprovado (com molde)              | livre              |
| `pedir_controle`                                   | cartão de controle |

**Aba Logins e aviso do Keychain.** Em **Ajustes** › **Logins**, você cadastra nome, site (`https`, sem IP, porta ou endereço local), e-mail/usuário e senha. Tudo fica só no Keychain do macOS, sem cópia em arquivo. Listar os logins não lê as senhas. O Claude vê o nome, o site e o e-mail, mas **nunca a senha** — ela só sai do Keychain quando a página e o quadro do campo estão em `https` no Site exato do login (`www.` opcional), é tarjada como `••••` de qualquer resposta ou texto enviado ao revisor e nunca entra em logs ou Leituras. Em compilações sem certificado Apple Development, o macOS trata cada nova compilação como outro app e pode mostrar o aviso do Keychain no primeiro `usar_login` depois de compilar.

**Login no Google.** O Google não aceita entrar numa conta pelo Chrome do assistente (Gmail, YouTube ou o botão **Continuar com o Google** de outros sites) e responde "Tente usar outro navegador". O canal de controle faz o Chrome se declarar controlado por automação, e o Google recusa o login de propósito. Para e-mails, conecte o Gmail em **Ajustes** › **Conexões**. Nos outros sites, entre com e-mail e senha de **Ajustes** › **Logins**.

Os cookies com validade ("lembrar de mim") continuam no perfil em `~/Library/Application Support/AgenteProativo/navegador` depois que o app fecha. Cookies de sessão acabam quando o Chrome fecha.

## Agenda

Com a permissão do Calendário, a conversa lê e muda a agenda deste Mac na hora, sem esperar o índice:

| Ferramenta      | O que faz                                                                                  |
| --------------- | ------------------------------------------------------------------------------------------ |
| `ver_agenda`    | lista os eventos de até 62 dias, com um código (`E1`, `E2`…) que vale na conversa inteira |
| `criar_evento`  | cria um evento, sem convidados, no calendário padrão ou no que você disser                |
| `mudar_evento`  | muda título, horário, local, notas ou calendário; num evento que se repete, só esta vez ou daqui em diante |
| `apagar_evento` | apaga um evento; num evento que se repete, só esta vez ou daqui em diante                 |

Ler a agenda marca a conversa, como `buscar_pessoal`. Criar, mudar e apagar passam pelo [revisor](#revisor), que só recebe o que muda e o horário, nunca o título, o local nem as notas. Se ele achar que você não pediu, aparece um cartão. Um evento com convidados pergunta sempre, porque mudar ou apagar pode mandar aviso para eles. Convites que outra pessoa organizou e calendários só de leitura não mudam por aqui. Nenhuma aprovação vira molde: cada mudança na agenda é conferida de novo. O app não desfaz: para voltar atrás, use o app Calendário.

## Permissões

Uma aprovação basta para o mesmo molde: o programa, a operação com as opções e as pastas que ela toca. Aprovar `brew install jq` libera `brew install wget`. Mover de `~/Downloads` para `~/Documents` libera mover outros arquivos entre as mesmas pastas, e editar um arquivo em `~/Documents` libera editar outros ali. Em `~/Library`, onde ficam os dados de todos os apps, o molde desce um nível, como `~/Library/Preferences`.

Só mexer em arquivos (`mv`, `cp`, `mkdir`, `tar`…) e instalar ou remover pacotes (`brew`, `npm`, `pip`…) viram molde. Não viram:

- o que pergunta sempre, da tabela de [O Mac](#o-mac), que também não passa pelo revisor;
- comandos compostos, com `;`, `>`, `&&` ou `$(...)`, em que não dá para saber tudo o que roda;
- o que roda um código escrito na hora ou muda o Mac de mil jeitos, como `python3`, `sh`, `make`, `npm run` e `defaults write`.

Os dois últimos vão ao revisor toda vez.

A aba **Permissões**, em **Ajustes**, mostra cada molde, desde quando vale e quantas vezes passou sem perguntar. **Esquecer** e **Esquecer tudo** fazem ele voltar a perguntar. O histórico fica em `aprovacoes.json`, na pasta do app, que o assistente não lê nem altera.

## Revisor

Uma mudança de molde novo vai ao [Gemini Decisions](https://ai.google.dev/gemini-api/docs/decisions) antes de chegar a você. Ele responde duas perguntas: as suas mensagens pedem esta mudança, com estes alvos? E o pior que ela pode fazer é apagar, tirar dados do Mac, enfraquecer a segurança ou nada disso? Para uma página, as perguntas são outras: abrir ajuda no que você pediu? E o endereço leva dados para fora, dispara uma ação ou parece golpe? Se as duas respostas passam do `limiar`, ela roda sem cartão, mas não vira molde: quem libera de vez é você. Senão, vem o cartão, com o motivo. Sem a chave, sem rede ou com o Gemini fora do ar, também.

O revisor lê só as suas mensagens, nunca as respostas do Claude nem o que ele leu. Assim, um pedido escondido num e-mail ou num arquivo não consegue convencer o revisor. Ele não recebe o histórico de aprovações: no [estudo da Anthropic](https://www.anthropic.com/engineering/claude-code-auto-mode) sobre um revisor parecido, a maioria das ações perigosas que passaram foi liberada porque algo parecido já tinha sido aprovado. O que pergunta sempre e o que já tem molde não passam por ele.

| Para o Google (Gemini Decisions) | O quê                                                                                                                                                                     |
| -------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| a ação                           | o comando, o arquivo ou o endereço da página, com `~` no lugar da sua pasta pessoal, sem o comentário do fim e sem segredos                                               |
| a intenção                       | as suas mensagens desta conversa, das mais novas para as mais antigas, até 2.000 caracteres, sem segredos. Numa rotina, o pedido que a criou. Na iniciativa, nas rotinas que ela sugeriu e no feed, uma frase fixa do app |
| o que chega da internet          | o texto da página ou os resultados da busca, até 30.000 caracteres, com o endereço                                                                                        |
| uma rotina nova                  | o tipo, o título, o texto, o horário e a data de hoje. Numa conversa que leu e-mail ou agenda, só o tipo, o horário e a data de hoje                                   |
| uma mudança na agenda            | criar, mudar ou apagar, o horário do evento e o que muda nele (título, local, notas), sem o texto de nenhum deles                                                         |
| os sinais                        | se a conversa leu e-mail ou agenda, se algum alvo fica fora da pasta pessoal e, numa página, de onde veio o endereço: de você, de uma busca, de outra página ou do Claude |

| Para a OpenAI (pesquisa) | O quê                                                           |
| ------------------------ | --------------------------------------------------------------- |
| a consulta               | o texto que o Claude escreveu para a busca, até 400 caracteres  |
| as instruções            | um texto fixo do app, sem a sua pasta, o seu nome ou o seu fuso |

O Claude é instruído a não pôr na consulta nem num endereço nada do perfil, dos e-mails, da agenda ou dos arquivos. Num endereço, há também a trava dos trechos pessoais, [explicada acima](#internet). Numa consulta, só a instrução: o app oculta apenas segredos com formato conhecido.

Nunca vão e-mails, o texto da agenda, arquivos, o perfil nem as respostas do Claude. Da agenda, só o horário de um evento que o assistente vai criar, mudar ou apagar. Use uma chave de um projeto com cobrança ativa: no nível gratuito, o Google pode usar o que recebe para melhorar os produtos dele. O `swift run diagnostico revisor` roda os casos de `Sources/Diagnostico/casos-do-revisor.json` e mostra, para cada limiar, quantas mudanças passariam sem dever e quantas perguntariam sem precisar. No fim, mostra os textos da internet que ele acharia suspeitos. Ele faz uma pergunta ao Gemini por caso, na sua chave.

Na primeira vez que ele ler a Mesa, os Documentos ou os Downloads, o macOS pergunta se o Agente Proativo pode. Com a iniciativa ligada, isso acontece logo na primeira passada. Se você negar, ela segue sem os arquivos.

A conversa nunca fica guardada no Claude Code, só no app.

## Como desligar cada parte

Depois de mudar o `config.json`, reabra o app.

| Para desligar                | Faça                                                                                                                         |
| ---------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| O assistente inteiro         | o botão em **Ajustes** › **Conexões**. As rotinas param, e a conversa volta a ter só as ferramentas do chat sem Mac nem internet |
| Só a pesquisa na internet    | **Sair**, no ChatGPT, em **Ajustes** › **Conexões**. Os subagentes do GPT desligam junto, e ele ainda abre páginas            |
| O Chrome do assistente       | ponha `"assistente": { "navegador": false }` no `config.json`                                                                |
| O Mac ou as páginas          | não há um botão para cada um: os dois vêm com o assistente                                                           |
| A iniciativa e os momentos   | cada Momento e a Chamada livre têm seu próprio botão em **Ajustes** › **Iniciativa**                                         |
| O aprendizado das reações    | **Esquecer o que aprendeu**, em **Ajustes** › **Iniciativa**                                                                 |
| O feed                       | **Montar o feed**, em **Ajustes** › **Feed**. Os itens e as reações ficam guardados. Para ele esquecer os seus gostos, **Esquecer o que aprendeu** |
| As visitas ao Espaço         | **Deixar o assistente visitar o Espaço sozinho**, em **Ajustes** › **Espaço**. O mundo fica guardado, e você ainda pode pedir algo numa conversa |
| O acompanhamento de pendências | **Acompanhar pendências**, em **Ajustes** › **Pendências**                                                                 |
| Uma rotina                   | **Pausar** ou **Apagar**, em **Ajustes** › **Rotinas**                                                                       |
| O que ele faz sem perguntar  | **Esquecer tudo**, em **Ajustes** › **Permissões**. O que o revisor achar seguro ainda passa: sem a chave do Gemini, nem isso |
| O que ele sabe de você       | edite ou use **Apagar memória…**, em **Ajustes** › **Memória**                                                               |
| Atualização automática da memória | ponha `"personalidade": { "atualizarMemoria": false }` no `config.json`                                                 |
| Ajuste automático da personalidade | ponha `"personalidade": { "mudarAlma": false }` no `config.json`                                                       |
| O Gmail                      | **Desconectar**, em **Ajustes** › **Conexões**                                                                              |
| A agenda, as pastas e avisos | Ajustes do Sistema do macOS, em Privacidade e Segurança ou em Notificações                                                   |
