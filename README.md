# Agente Proativo

App para macOS que cuida dos seus repositórios sem você pedir. Ele observa o GitHub, decide o que merece ação, usa o Claude da sua assinatura para corrigir e abre um PR em rascunho. Também é um [assistente](#assistente) com quem você conversa.

## Colocar para rodar

Precisa de macOS 26, Xcode 26 (só as Command Line Tools não bastam), Node 22 ou mais novo e do Claude Code já logado na sua conta.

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

Para o agente dividir o trabalho com outros modelos, veja [Subagentes](#subagentes). É opcional. Para falar com ele, veja [Conversar](#conversar).

### Conexões

Tudo o que o app usa de fora fica em **Ajustes** › **Conexões**. Só o Claude é obrigatório. Uma mudança vale na hora, ou assim que a tarefa ou a resposta em andamento acabar.

| Conexão                | O que fazer                                                                                              | Sem ela                                                      |
| ---------------------- | -------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| Claude                 | nada, se o Claude Code já entrou na sua conta                                                            | nada funciona                                                |
| ChatGPT                | **Entrar…**, no navegador. Se o Mac não tiver o Codex, o app o instala na pasta dele                     | o assistente não [pesquisa](#internet), mas abre páginas     |
| Gemini                 | cole uma [chave](https://aistudio.google.com/apikey) de um projeto com cobrança ativa                    | toda mudança nova e toda página perguntam a você             |
| GitHub                 | **Criar** abre o GitHub com as permissões certas. Escolha os repositórios lá, cole o token e marque-os na lista | o agente de repositórios fica parado                  |
| Gmail e Calendário     | veja [E-mail e agenda](#e-mail-e-agenda)                                                                 | o assistente não lê e-mails nem compromissos                 |

O app confere cada chave antes de guardar e só a guarda no Keychain. O token do GitHub é um [fine-grained](https://github.com/settings/personal-access-tokens/new), com leitura e escrita em Contents e Pull requests e só leitura em Actions, Issues e Dependabot alerts. Não marque Workflows, para o GitHub barrar mudança na automação. Ele vence em até um ano.

O botão **Deixar o assistente usar o Mac e a internet** vem ligado. O que ele libera está em [Assistente](#assistente).

## As telas

- **Agente Proativo** é a janela principal, onde você vê o [Feed](#feed), [conversa](#conversar) e acompanha o [Quadro](#quadro). Ela abre junto com o app e quando você clica nele no Dock.
- **Ajustes** (⌘,) junta as [conexões](#conexões), os logins, as [pendências](#pendências-e-vigia), a [memória em camadas com lições e a personalidade](#memória-e-personalidade), o que está no [índice](#o-que-está-guardado), a [iniciativa e os momentos](#iniciativa), o [feed](#feed), as [rotinas e acompanhamentos](#rotinas), os [especialistas](#planos-e-especialistas) e as [permissões](#permissões).
- O **ícone na barra de menu** mostra o que o agente faz agora, os pedidos de aprovação, os subagentes e o histórico. É lá que ficam **Pausar** e **Rodar agora**.

Fechar as janelas não para o agente: ele sai do Dock e continua na barra de menu. No login, abre só ali. Para encerrar, use **Sair**, no ícone, ou ⌘Q.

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

## Conversar

Na janela principal, a barra lateral mostra o **Feed**, a **Conversa** (com o contador de avisos não vistos) e o **Quadro**. Tudo o que chega vira mensagem numa **Conversa central** única, em ordem cronológica com separadores por dia (**Hoje**, **Ontem** ou a data): o que você escreve, os avisos da [iniciativa](#iniciativa), das [rotinas e acompanhamentos](#rotinas), dos [planos e especialistas](#planos-e-especialistas) e os itens do [Feed](#feed) sobre os quais você quis conversar. As conversas guardadas de versões anteriores entram automaticamente, sem migração.

Por dentro, a Conversa central se divide em **Assuntos** — cada um com o próprio cabeçalho (origem, título e data/hora da primeira mensagem), as próprias marcas e a própria sessão do Claude. A lista mostra as 150 mensagens mais novas de cada vez, com **Mostrar anteriores** no começo para carregar mais 150 por vez.

- **Destino.** Junto do campo de mensagem aparece para onde a próxima mensagem vai: **Continuando: título** ou **Novo assunto**. No modo automático, mensagens enviadas em menos de 60 minutos após a última continuam o Assunto atual; passado esse tempo (ou sem mensagens), começam um Assunto novo.
- **Novo assunto (⌘N) e Responder.** **Novo assunto** na barra de ferramentas força a próxima mensagem a começar um Assunto novo — e, com o campo vazio, mostra as sugestões prontas acima do campo (você pode editar antes de enviar). **Responder** no cabeçalho de qualquer Assunto define aquele Assunto como Destino. O botão **×** junto do campo volta ao destino automático, e enviar uma mensagem também volta ao automático.

Na janela principal, você fala com o Claude em várias mensagens. Ele usa a personalidade e a memória do seu [SOUL.md e MEMORIA.md](#memória-e-personalidade), consulta o índice local, os e-mails e a agenda quando precisa, vê o que o agente fez e monta tarefas para ele. As respostas aparecem formatadas: negrito, listas, links, blocos de código e tabelas (role na horizontal em código ou tabelas largas).

Com o [assistente](#assistente) desligado, o Claude do chat não tem Terminal, arquivos nem internet. Só estas ferramentas:

| Ferramenta       | O que faz                                          | Limite                                    |
| ---------------- | -------------------------------------------------- | ----------------------------------------- |
| `buscar_memoria` | busca no [conhecimento local](#conhecimento-local) | nunca traz e-mail, agenda nem diário pessoal |
| `buscar_pessoal` | busca nos e-mails, na agenda e no diário pessoal   | marca só o Assunto da sessão, como explicado abaixo |
| `ver_assunto`    | lê mensagens de outro Assunto pelo código (`A1`…)  | só quando você se referir a ele; Assunto marcado marca o atual também |
| `ver_pendencias` | lista pendências abertas no Livro do app           | pessoais ficam de fora por padrão; pedir pessoais marca o Assunto |
| `mudar_pendencia`| abre, conclui, adia ou descarta uma pendência      | mostra nota com **Desfazer**              |
| `ver_agente`     | fila, tarefa atual e histórico                     | de issues de gente de fora, só o endereço |
| `propor_tarefa`  | mostra um cartão com a tarefa                      | só para os repositórios do `config.json`  |

### Consumo de tokens na Conversa central

Para que uma conversa única não reenvie o histórico inteiro a cada mensagem:

- **Retomada enxuta.** Ao abrir uma sessão nova, o Claude recebe só as mensagens do Assunto atual, até **12.000 caracteres** (as mais antigas saem primeiro), e um **Índice de assuntos** curto com os até 10 outros Assuntos mais recentes (até 1.500 caracteres), cada um com código (`A1`, `A2`…), data, hora, origem e título. Assuntos marcados como pessoais ou suspeitos mostram só `(marcado)` no lugar do título.
- **`ver_assunto`.** O Claude só lê um Assunto anterior quando você se refere a ele, chamando `ver_assunto` pelo código do índice. Se o Assunto lido for pessoal ou suspeito, o Assunto atual recebe a mesma marca (e é gravado antes da entrega), sem entrar nas Leituras do Consolidador. `ver_assunto` fica de fora das rotinas, da iniciativa e do feed.
- **Teto da sessão.** O app acompanha o tamanho real do contexto pelo aviso `usage_update` do adaptador (com uma estimativa de caracteres ÷ 3 como reserva). Depois de ao menos uma resposta, quando o contexto chega a **60.000 tokens** e cresceu pelo menos um quarto do teto desde a primeira resposta, a sessão é trocada por uma nova com a mesma Retomada enxuta — preservando recados, vestígios pessoais e códigos das pendências (`P1`…). Avisos das rotinas e da iniciativa não abrem sessão até você responder.

Os três limites mudam no bloco opcional `conversa` do `config.json`:

```json
"conversa": { "novoAssuntoEmMinutos": 60, "caracteresAoRetomar": 12000, "tokensPorSessao": 60000 }
```

Faixas aceitas: `novoAssuntoEmMinutos` de 10 a 1.440, `caracteresAoRetomar` de 2.000 a 24.000 e `tokensPorSessao` de 20.000 a 150.000.

**Tarefas.** Nada é criado até você clicar em **Criar tarefa**. Leia o cartão antes, e mude o que quiser: vale o texto que está nele, e o título aparece no PR. Depois, a tarefa segue as regras de qualquer outra: limite por dia, sandbox, política e PR em rascunho.

**E-mail e agenda.** Um e-mail pode trazer instruções escondidas. Depois que o Claude lê um e-mail ou compromisso, só o Assunto daquela sessão fica marcado, e isso não volta atrás: a memória trata o que sai dele como pessoal. As ferramentas e os links continuam os mesmos. Ele ainda propõe tarefas, que só existem quando você confirma no cartão, e o que muda algo segue o [revisor](#revisor), que só considera as suas mensagens daquele Assunto.

**O que fica guardado.** Cada Assunto fica em `~/Library/Application Support/AgenteProativo/chats/` (um JSON por Assunto). Não entram no índice, e as tarefas do agente não podem lê-los. Para apagar um, clique com o botão direito no cabeçalho do Assunto e escolha **Apagar assunto…** (desabilitado enquanto ele responde). Desconectar o Gmail não apaga Assuntos que citaram e-mails.

O chat usa o `modelo` do `config.json` e a sua assinatura. Ele não respeita `usoMaximoDoPlano`, que existe para o agente não gastar a cota sozinho.

## Assistente

A conversa alcança o Mac e a internet, cria [rotinas](#rotinas) e, se você quiser, [toma a iniciativa](#iniciativa) e [monta um feed](#feed). A personalidade e o que ele sabe de você ficam em [SOUL.md e MEMORIA.md](#memória-e-personalidade). Vem ligado: para desligar, use o botão em **Ajustes** › **Conexões**. Aí o chat fica como acima.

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
  "feed": { "horario": "0 9 * * *", "itensPorVez": 5 }
},
"conversa": { "novoAssuntoEmMinutos": 60, "caracteresAoRetomar": 12000, "tokensPorSessao": 60000 },
"pendencias": { "seguimentoEmDias": 3 },
"licoes": { "exposicoesEmDias": 90 }
```

### O Mac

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

### Internet

O Claude não alcança a internet sozinho. Ele pede ao app, que tem duas ferramentas:

| Ferramenta     | O que faz                                                                              | Como fica                                                             |
| -------------- | -------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| `pesquisar`    | busca com a sua assinatura do ChatGPT, pelo Codex, e traz títulos, endereços e trechos | livre. Segredos com formato conhecido saem da consulta                |
| `abrir_pagina` | lê uma página, um PDF ou um texto, até 5 MB, e entrega os primeiros 30.000 caracteres  | o [revisor](#revisor) confere cada endereço e, na dúvida, pede a você |

A pesquisa precisa do login do ChatGPT, em **Ajustes** › **Conexões**. Sem ele, `pesquisar` não aparece, e o Claude ainda abre as páginas que você indicar. Ela gasta a cota do ChatGPT e não respeita o `usoMaximoDoPlano`, porque quem pede é você. Numa [rotina](#rotinas) e na [iniciativa](#iniciativa), que rodam sozinhas, respeita.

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

### Chrome do assistente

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

### Agenda

Com a permissão do Calendário, a conversa lê e muda a agenda deste Mac na hora, sem esperar o índice:

| Ferramenta      | O que faz                                                                                  |
| --------------- | ------------------------------------------------------------------------------------------ |
| `ver_agenda`    | lista os eventos de até 62 dias, com um código (`E1`, `E2`…) que vale na conversa inteira |
| `criar_evento`  | cria um evento, sem convidados, no calendário padrão ou no que você disser                |
| `mudar_evento`  | muda título, horário, local, notas ou calendário; num evento que se repete, só esta vez ou daqui em diante |
| `apagar_evento` | apaga um evento; num evento que se repete, só esta vez ou daqui em diante                 |

Ler a agenda marca a conversa, como `buscar_pessoal`. Criar, mudar e apagar passam pelo [revisor](#revisor), que só recebe o que muda e o horário, nunca o título, o local nem as notas. Se ele achar que você não pediu, aparece um cartão. Um evento com convidados pergunta sempre, porque mudar ou apagar pode mandar aviso para eles. Convites que outra pessoa organizou e calendários só de leitura não mudam por aqui. Nenhuma aprovação vira molde: cada mudança na agenda é conferida de novo. O app não desfaz: para voltar atrás, use o app Calendário.

### Rotinas

Peça numa conversa, e o Claude agenda com `criar_rotina` ou `acompanhar`:

| Tipo           | Exemplo                                                    | O que faz na hora                                       | Usa o seu plano |
| -------------- | ---------------------------------------------------------- | ------------------------------------------------------- | --------------- |
| Lembrete       | "me lembre amanhã às 9h de pagar o boleto"                 | só notifica                                             | não             |
| Acompanhamento | "me avise quando o PR #42 estiver pronto para revisão"     | confere em código no Mac e só avisa quando muda         | não (só na Análise opcional) |
| Alerta         | "me avise quando sair o Swift 7; olhe duas vezes por dia"  | confere se aconteceu e só avisa quando acontecer        | a cada vez      |
| Pesquisa       | "toda sexta de manhã, me traga as novidades do Swift"      | traz o que há de novo e, se não houver nada, fica quieta | a cada vez      |

- **Se você pediu**, o [revisor](#revisor) confere e a rotina já fica criada: a conversa mostra "Criei: …", com **Desfazer**.
- **Se a ideia foi dele**, ou o revisor ficou em dúvida, aparece um cartão editável (com justificativa, origem, aviso se veio de conteúdo externo, custo estimado, frequência e validade), e nada existe até você confirmar. Recusar uma sugestão vinda de padrões repetidos das suas conversas impede que o mesmo padrão volte por 30 dias. Numa conversa que leu e-mail ou agenda, o revisor recebe só o tipo e o horário da rotina, sem o título nem o texto, que podem ter vindo de lá.

**Acompanhamentos (`acompanhar`).** Rodam em código neste Mac sem gastar o plano do Claude na Verificação. Cobrem sete fontes: **PR** no GitHub (`prontoParaRevisao`, com leitura condicional `If-None-Match` e nunca gravando no GitHub), **release** no GitHub (`releases/latest`), **feed RSS/Atom**, **Trecho** de página pública, **preço** em página pública (sem cookies nem login, pelas travas de `EnderecoDaWeb`), **e-mail** (apenas se a conversa puder ler pessoal; envia só tipo e horário ao Revisor) e **reunião** (segue a ocorrência mesmo se ela for adiada ou adiantada, e acaba quando a reunião começa). Sem internet, a Verificação espera a conexão voltar e não conta como erro. Quando uma mudança pede resumo mais rico, uma **Análise** opcional do Claude roda até o limite `assistente.acompanhamentos.analises` (10 por monitor, dentro do teto 24h de `execucoesPorDia` e `usoMaximoDoPlano`); sem cota ou com o limite esgotado, o aviso sai direto em código.

Os limites dos Acompanhamentos mudam em `"assistente": { "acompanhamentos": { "errosSeguidos": 3, "analises": 10, "esperaPelosChecksEmMinutos": 15 } }` (faixas aceitas: `errosSeguidos` de 1 a 10, `analises` de 0 a 50 e `esperaPelosChecksEmMinutos` de 5 a 60).

Uma rotina roda uma vez e some, ou se repete, com no mínimo 30 minutos entre uma vez e outra. O que se repete expira em 30 dias, a menos que você diga até quando vale, e uma notificação avisa quando expirar. Cabem 20 rotinas ativas.

**Alertas e pesquisas** abrem uma sessão do Claude que só prepara. Ela pesquisa, abre páginas, consulta a memória, os e-mails e a agenda e termina com um aviso ou com nada. Não há Terminal nem arquivos, ela não propõe tarefas e não pergunta nada a você: o que numa conversa viraria um cartão, ali é não. Uma página só abre se o revisor achar segura, então sem a chave do Gemini nenhuma abre.

O aviso chega como notificação e entra na Conversa central como um novo Assunto "Rotina: título", com a fonte (sem abrir sessão do Claude até você responder). **Abrir** leva até ele já selecionado como Destino, e dá para responder ali. Se a rotina leu e-mail, agenda ou um texto suspeito, só aquele Assunto fica marcado como os outros. Um aviso igual ao último não sai.

Para não gastar a sua cota:

- as rotinas que usam IA (alertas, pesquisas e Análises de acompanhamentos) rodam uma de cada vez, até `execucoesPorDia` somadas em 24 horas (24). As que sobram esperam uma vaga;
- com o plano do Claude ou o do ChatGPT acima de `usoMaximoDoPlano`, a execução com IA espera ele renovar (as verificações em código dos acompanhamentos continuam rodando normalmente).

As rotinas rodam com o app aberto. Se o app estava fechado ou o Mac dormindo, a que passou da hora roda quando voltarem, uma vez só, e o lembrete diz para quando era. Se as notificações do app estiverem desligadas nos Ajustes do Sistema, a lista mostra esse motivo.

A aba **Rotinas**, em **Ajustes**, mostra o horário, a próxima vez e a última, com o motivo de uma falha ou de não ter avisado. Para cada **Acompanhamento**, mostra também Alvo, Critério, última Leitura completa, próxima Verificação, última mudança, Motivo do silêncio, Condições abertas, contadores (verificações, respostas 304, análises e entregas) e estados distintos (ativo, pausado, espera da fonte, erro passageiro, parado ou concluído), com **Testar**, **Executar agora**, **Histórico**, **Editar** (sem trocar Alvo nem Critério), **Pausar**, **Recomeçar**, **Tentar de novo** e **Apagar** — e só **Histórico** e **Apagar** quando concluído. Nela, o horário do que se repete é um [cron](https://pt.wikipedia.org/wiki/Crontab) de 5 campos, com a leitura em português embaixo. As rotinas ficam em `rotinas.json` e os monitores em `acompanhamentos/<id>.json` (0600), na pasta do app, que o assistente não lê nem altera.

### Quadro

O terceiro item da barra lateral (depois do **Feed** e da **Conversa**) é o **Quadro**. Abrir o Quadro lê **apenas os arquivos já guardados neste Mac**, sem consultar a internet nem gastar o plano do Claude. Ele reúne quatro seções independentes:

- **Projetos**: repositórios conhecidos e estado das tarefas do agente;
- **PRs**: PRs abertos do agente (guardados pelo Vigia) e PRs acompanhados;
- **Pendências**: resumo das pendências abertas no Livro;
- **Objetivos**: metas do `MEMORIA.md` e **Planos** em andamento (com ações inline para aprovar etapa, retomar, pausar ou cancelar).

Cada seção mostra sua **Fonte**, a última atualização válida, a marca **Atrasado** com o motivo caso a última atualização daquela fonte tenha falhado, e um botão **Atualizar** que delega a atualização apenas a quem cuida daquela Fonte — a falha de uma seção nunca apaga os últimos dados válidos nem bloqueia as outras.

### Planos e Especialistas

- **Planos (`planejar`)**: para metas de várias etapas em um repositório, o Claude mostra um **Cartão de plano** na conversa. Nada roda até você confirmar. Cada etapa tem **Critérios de aceite** verificados em código por evidências objetivas (PR aberto, checks/CI, testes passando e aprovação humana), nunca apenas pelo relato do modelo. Toda etapa abre PR estritamente em **rascunho** (`draft: true`, sem jamais publicar pronto) e carrega uma marca determinística para reconciliar o estado ao reiniciar o app sem duplicar tarefas. Uma etapa que depende de outra no mesmo repositório começa do trabalho dela, mesmo antes do merge; se os dois não se juntam, ela para e diz o motivo. Se o CI ainda não começou, o app espera `esperaPelosChecksEmMinutos` antes de reprovar. **Pausar** e **Cancelar** tiram da fila o que não começou, e o que já está rodando termina. Os planos ficam em `conhecimento/planos.json` (0600, podados 90 dias após encerrados).
- **Especialistas (Ajustes › Especialistas e `delegar`)**: cadastre **Perfis de especialista** com nome, especialidade, ferramentas somente leitura permitidas (`buscar_memoria`, `buscar_pessoal`, `ver_agente`, `ver_pendencias`, `pesquisar`, `abrir_pagina`), projetos permitidos e limites de orçamento (0–12 buscas, 0–15 páginas e 1–10 minutos). A ferramenta `delegar` só aparece quando existe pelo menos um especialista cadastrado e exige confirmação no **Cartão de delegação**, mostrando o **escopo efetivo** (sempre a interseção entre o perfil e o que a conversa atual pode acessar; escopo vazio é recusado). A execução roda um **Pesquisador** e um **Conferente** independentes (ambos somente leitura e contabilizados no teto de 24h) e entrega o relatório em um Assunto `"Especialista: nome"`. Quando Pesquisador e Conferente divergem em algum fato, cada **Divergência** aparece no relatório com botão **Resolver** inline. Se o Conferente não responde no formato esperado, o relatório diz que nada foi conferido. Um especialista sem projetos não vê nada de projeto, e o Assunto do relatório fica marcado se a pergunta ou a pesquisa passou por e-mail, agenda ou pendências pessoais. Os perfis ficam em `conhecimento/especialistas.json` (0600).

### Pendências e Vigia

A aba **Pendências**, em **Ajustes**, acompanha compromissos que têm fim: o que você ficou de fazer (`Eu devo`), o que ficaram de te devolver (`Me devem`), prazos (`Prazo`) e PRs esperando revisão (`Revisão`). Os itens aparecem em seis grupos: **Para confirmar**, **Atrasadas**, **Hoje**, **Esperando resposta** (com os dias úteis de espera), **Próximas** e **Feitas nos últimos 7 dias**, com ações próprias para cada situação (**Confirmar**, **Feita**, **Adiar**, **Editar**, **Descartar** e **Reabrir**).

- **Vigia.** A cada 30 minutos (ou quando você clica em **Conferir agora**), ele confere os e-mails no índice, a agenda dos próximos 14 dias e os PRs no GitHub usando **só regras em código neste Mac**, sem chamar nenhum motor de IA. Quando a outra parte responde um e-mail ou um PR é fechado/aceito, a pendência fecha sozinha; quando você descarta uma, a mesma chave nunca reabre.
- **Nas conversas e no Consolidador.** Você pode pedir no chat para anotar, concluir ou adiar pendências (`ver_pendencias` / `mudar_pendencia`), sempre com uma nota inline e **Desfazer**. O Consolidador também percebe pendências novas ou resolvidas; quando vêm de uma leitura (e-mail, página) ou de uma conversa que leu e-mail, agenda ou um texto suspeito, nascem em **Para confirmar** (sugeridas), marcadas como pessoais e com confiança baixa.
- **Privacidade e desligamento.** As pendências ficam em `conhecimento/pendencias.json` (permissão 0600, protegido na leitura e na escrita) e são podadas 90 dias após concluídas ou descartadas. **Acompanhar pendências** nasce ligado, mas o Vigia só roda com o assistente ligado em **Conexões**. O prazo para um e-mail sem resposta virar seguimento muda em `"pendencias": { "seguimentoEmDias": 3 }`.

### Iniciativa

O assistente pode te ajudar em **Momentos** marcados e em **Chamadas livres** sem você pedir. Todos nascem desligados: ligue cada um em **Ajustes** › **Iniciativa**.

**Momentos** (cada um com seu botão e horário em português; não consomem o limite diário da Chamada livre):

- **Resumo da manhã** (`30 8 * * 1-5`, tolerância de 3h): junta agenda do dia, pendências que vencem hoje ou atrasadas, seguimentos, PRs aguardando revisão e entregas do agente desde o último resumo, abrindo com as contagens exatas.
- **Preparação de reunião** (até `antecedenciaEmMinutos` = 60 min antes, até `preparacoesPorDia` = 4 por dia): para reuniões com participantes dentro da janela da iniciativa, reúne episódios anteriores, pendências e e-mails ligados. Duas recusas seguidas (**Agora não** ou **Não ajudou**) silenciam aquela série de reuniões por 30 dias.
- **Fechamento do dia** (`0 18 * * 1-5`, tolerância de 3h): reúne entregas, decisões, pendências feitas hoje e o que vence amanhã; quando envia um aviso, guarda um episódio `dia` no Diário.
- **Revisão da semana** (`0 17 * * 5`, tolerância de 24h): cruza objetivos com pendências, episódios e tarefas (marcando objetivos parados há 14 dias), soma horas por título na agenda, aponta quantos itens aguardam revisão e sugere até 3 padrões repetidos nas suas conversas que podem virar rotina.

Se o Material de um Momento está vazio, o horário é gasto sem chamar o Claude. Se o plano passar do teto, a ocorrência espera renovar dentro da tolerância.

**Chamada livre.** A cada 30 minutos, das 8h às 20h, o app monta em código um panorama do que mudou:

- a agenda das próximas 12 horas. Uma reunião conta como novidade quando aparece e de novo quando faltam 2 horas;
- os e-mails que chegaram, até 15, com o começo de cada um. Os que você enviou ficam de fora;
- pendências novas abertas pelo Vigia e seguimentos que passaram de `seguimentoEmDias`;
- o que o agente fez nos repositórios, sem o texto de quem é de fora;
- o nome dos arquivos novos em Downloads e na Mesa. Nenhum é aberto;
- as rotinas que já existem e o que ele já te disse.

Se nada mudou, o Claude nem é chamado. Se mudou, abre uma sessão como a dos alertas, com as mesmas travas: pesquisa, lê, consulta pendências (somente leitura), prepara e não muda nada. Quase sempre ela termina quieta. Quando tem algo pronto, cria um novo Assunto na Conversa central (sem abrir sessão do Claude até você responder) e notifica, com **Abrir** e **Agora não**. Se leu dado pessoal (e-mail, agenda ou pendência pessoal), só esse Assunto nasce marcado. Uma rotina que ele sugerir vem como cartão ali, e nada existe até você confirmar.

**O que ele aprendeu (Preferências).** No cabeçalho do Assunto de cada chamada na Conversa central aparecem os botões **Útil** e **Não ajudou**. Junto com ver o aviso na tela, responder, **Agora não** e ignorar por 24 horas, essas reações calculam em código no Mac (com meia-vida de 30 dias nos últimos 60 dias):

- assuntos silenciados por 14 dias quando você recusa 3 vezes seguidas sem sinal positivo;
- faixas do dia evitadas na Chamada livre (manhã, tarde ou noite) quando você recusa 4 vezes seguidas com interesse abaixo de 0,25;
- limite diário ajustado automaticamente de acordo com o quanto você aproveita as chamadas;
- aviso para desligar um Momento recusado 5 vezes seguidas.

A seção **O que ele aprendeu** explica cada ajuste em português e traz **Esquecer o que aprendeu**, que zera o histórico de preferências a partir dali. Nada dessas preferências vai para o Gemini nem para a OpenAI.

Para não gastar a sua cota nem a sua atenção:

- são até `chamadasPorDia` chamadas livres por dia (3, ajustável pelas Preferências). Depois da última, ele não pensa mais até o dia seguinte;
- com o plano do Claude acima de `usoMaximoDoPlano`, espera ele renovar;
- as rotinas, a iniciativa (Momentos e Chamada livre) e o [feed](#feed) usam o Claude um de cada vez, nesta ordem, dormindo até o próximo horário devido.

O intervalo mínimo é de 10 minutos. Com `de` maior que `ate`, como `"22:00"` e `"02:00"`, vale a noite. Um cron errado nos Momentos aparece como erro na aba Iniciativa e deixa os Momentos parados. Tudo fica em `iniciativa.json`, na pasta do app, que o assistente não lê nem altera.

### Feed

O primeiro item da barra lateral é o **Feed**: notícias, achados e promoções que o assistente procura na internet com a sua cara. Nasce desligado. Ligue em **Ajustes** › **Feed** › **Montar o feed**. Ele precisa do assistente ligado e do login do ChatGPT, que faz a pesquisa.

Uma vez por dia, às 9h, uma sessão do Claude lê o que sabe de você, pesquisa e põe até 5 itens no feed. Se o Mac estava dormindo ou o app fechado, ela roda ao voltar, até 3 horas depois. **Atualizar agora** monta outra leva sem tirar a do dia seguinte. Cada vez usa o seu plano do Claude e a cota do ChatGPT: com o plano acima de `usoMaximoDoPlano`, ela espera, dentro das mesmas 3 horas.

O resumo é curto e informal, como quem conta a novidade para um amigo: 1 ou 2 frases, com até 300 caracteres. O app recusa um maior, e o Claude encurta. Nas notícias, ele precisa abrir a matéria antes de resumir. Se ela estiver bloqueada ou incompleta, ele é orientado a buscar outra fonte ou pular a notícia. Itens antigos com um resumo longo mostram só o primeiro parágrafo.

**A capa.** Quando um item chega, o app lê a página dele e baixa a imagem que ela indica para compartilhar (`og:image` ou `twitter:image`), sem cookies e com as mesmas travas de `abrir_pagina`. O Claude não participa. A imagem fica guardada neste Mac, em `conhecimento/capas-do-feed`, menor e sem metadados, e sai junto com o item. Abrir o Feed só lê do disco. Sem uma imagem que sirva, o item aparece só com o texto. Se o site não responder, o app tenta de novo na próxima vez que abrir, por até 30 dias.

| Em cada item | O que acontece |
| --- | --- |
| **Me interessa** e **Não me interessa** | ensinam o feed. Tocar de novo tira a reação |
| **Ver fonte** | abre a página no seu navegador. Conta como um interesse mais fraco |
| **Acompanhar** | cria um Acompanhamento compatível com o item (release, RSS/Atom, Trecho, preço ou pesquisa de novidades do tema com aviso de custo), com prévia de Fonte, condição, frequência, validade e destino. Separado de Conversar sobre isto; apagar o Acompanhamento preserva o item no Feed |
| **Conversar sobre isto** | cria (ou retoma) um Assunto na Conversa central que já começa com o item, selecionado como Destino |

**O que ele aprende.** Os temas e os tipos sobem ou descem com as suas reações, e o que é mais antigo pesa menos. Três **Não me interessa** num tema em 30 dias, sem nada a favor, tiram o tema do feed por 30 dias. A aba **Feed** mostra cada tema em alta, em baixa ou silenciado, com o motivo, e **Esquecer o que aprendeu** recomeça a conta sem apagar os itens.

**O que essa sessão pode.** Só pesquisar (até 12 vezes), abrir páginas (até 15), consultar a memória, publicar itens e terminar sem nada. Ela não tem e-mail, agenda, pendências, diário, Terminal, arquivos nem o Chrome do assistente, e não compra nem assina nada. As páginas passam pelas mesmas travas e pelo [revisor](#revisor): o que numa conversa viraria um cartão, ali é não.

**O que entra.** O Claude propõe, e o app confere em código. Só entra um item cujo link apareceu nas pesquisas ou nas páginas daquela sessão, e notícias e promoções exigem a leitura da página. Ficam de fora os links de um texto que parecia dar ordens ao assistente, os repetidos e os temas silenciados. O preço de uma promoção vem com a hora em que a página foi lida: confira antes de comprar.

`horario` é um cron de 5 campos, e `itensPorVez` vai de 1 a 10. Um cron errado aparece como erro na aba Feed e deixa o feed parado, sem afetar o resto. Os itens ficam em `conhecimento/feed.json`, que só você lê e o assistente não alcança. Saem depois de 90 dias, ou de um ano se você marcou **Me interessa**.

### Permissões

Uma aprovação basta para o mesmo molde: o programa, a operação com as opções e as pastas que ela toca. Aprovar `brew install jq` libera `brew install wget`. Mover de `~/Downloads` para `~/Documents` libera mover outros arquivos entre as mesmas pastas, e editar um arquivo em `~/Documents` libera editar outros ali. Em `~/Library`, onde ficam os dados de todos os apps, o molde desce um nível, como `~/Library/Preferences`.

Só mexer em arquivos (`mv`, `cp`, `mkdir`, `tar`…) e instalar ou remover pacotes (`brew`, `npm`, `pip`…) viram molde. Não viram:

- o que pergunta sempre, da tabela acima, que também não passa pelo revisor;
- comandos compostos, com `;`, `>`, `&&` ou `$(...)`, em que não dá para saber tudo o que roda;
- o que roda um código escrito na hora ou muda o Mac de mil jeitos, como `python3`, `sh`, `make`, `npm run` e `defaults write`.

Os dois últimos vão ao revisor toda vez.

A aba **Permissões**, em **Ajustes**, mostra cada molde, desde quando vale e quantas vezes passou sem perguntar. **Esquecer** e **Esquecer tudo** fazem ele voltar a perguntar. O histórico fica em `aprovacoes.json`, na pasta do app, que o assistente não lê nem altera.

### Revisor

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

### Como desligar cada parte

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
| O acompanhamento de pendências | **Acompanhar pendências**, em **Ajustes** › **Pendências**                                                                 |
| Uma rotina                   | **Pausar** ou **Apagar**, em **Ajustes** › **Rotinas**                                                                       |
| O que ele faz sem perguntar  | **Esquecer tudo**, em **Ajustes** › **Permissões**. O que o revisor achar seguro ainda passa: sem a chave do Gemini, nem isso |
| O que ele sabe de você       | edite ou use **Apagar memória…**, em **Ajustes** › **Memória**                                                               |
| Atualização automática da memória | ponha `"personalidade": { "atualizarMemoria": false }` no `config.json`                                                 |
| Ajuste automático da personalidade | ponha `"personalidade": { "mudarAlma": false }` no `config.json`                                                       |
| O Gmail                      | **Desconectar**, em **Ajustes** › **Conexões**                                                                              |
| A agenda, as pastas e avisos | Ajustes do Sistema do macOS, em Privacidade e Segurança ou em Notificações                                                   |

## O que vai para fora

Tudo fica neste Mac, menos o que está aqui. As seções de cada parte trazem os detalhes.

| Para                         | O quê                                                                                                                                                                                  | Quando                                                                               |
| ---------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Anthropic (Claude)           | o que você escreve, `SOUL.md`, `MEMORIA.md`, preferências e tudo o que o Claude ler para responder: memória, memórias de projeto (e Lições selecionadas ou orientações de Gatilhos, sempre como dado consultivo), pendências, episódios, e-mails, agenda, arquivos, saída de comandos e páginas. Nas tarefas, o código, só as seções de trabalho do `MEMORIA.md` e só a memória e Lições do próprio projeto (nunca `SOUL.md`, pendências, episódios pessoais nem preferências). Em Análises de Acompanhamentos, só o resumo estruturado da mudança (nunca logs brutos de CI). Em delegações de Especialistas, só o que cabe no escopo efetivo (interseção somente leitura). Na consolidação, as conversas novas, leituras, até 40 pendências abertas e até 3 memórias de projetos citados. No feed, `SOUL.md`, `MEMORIA.md`, os títulos dos itens recentes, as suas reações e o que ele aprendeu com elas | nas conversas, nas tarefas, nos alertas, nas pesquisas agendadas, nas Análises opcionais de acompanhamentos, nas delegações de Especialistas, nos Momentos, na Chamada livre, no feed, no Consolidador e no Lapidador |
| Google (Gemini Decisions)    | a ação e as suas mensagens (ou uma frase fixa nos Momentos, na iniciativa e no feed), para o [revisor](#revisor) (incluindo cada Site novo e os rótulos de cada Botão clicado, sem valores de campos; em rotinas/acompanhamentos após leitura de e-mail ou agenda, apenas tipo e horário), o texto que chega da internet — **inclusive o texto das páginas lidas por `ver_pagina` no Chrome do assistente, mesmo em sites logados** — e o resumo de cada parte dos [subagentes](#o-que-vai-para-os-subagentes). Nunca recebe senhas, `MEMORIA.md`, `SOUL.md`, pendências, diário, memórias de projeto, `exposicoes.json`, `especialistas.json`, `planos.json`, preferências nem as reações e o aprendizado do feed | com a chave do Gemini, quando algo precisa ser conferido ou uma parte é distribuída  |
| OpenAI (Codex)               | o texto de cada pesquisa e, nos subagentes do GPT, o pedido e o código que eles lerem. No feed e em Especialistas com `pesquisar`, só o texto das pesquisas. Nunca recebe `MEMORIA.md`, `SOUL.md`, pendências, diário, memórias de projeto, preferências nem as reações e o aprendizado do feed | com o login do ChatGPT                                                               |
| O site de uma página         | o endereço pedido e o seu IP, sem cookies nem login no `abrir_pagina` e nos Acompanhamentos públicos (RSS/Atom, Trecho e preço, com cabeçalhos condicionais `If-None-Match` / `If-Modified-Since`); no Chrome do assistente, o que você ou o assistente abrir e preencher com os cookies do perfil próprio | quando ele abre uma página, usa o Chrome do assistente, verifica um Acompanhamento público ou busca a capa de um item do feed |
| GitHub                       | os branches e os PRs em rascunho das tarefas e etapas de Planos; leitura condicional (`If-None-Match`) de status de PRs, checks, revisões pedidas e `releases/latest` pelo Vigia e pelos Acompanhamentos (zero escritas em acompanhamentos); leitura sob demanda e limitada em bytes de logs de jobs em Planos com critério `testesPassaram` (nunca gravados em disco nem enviados a modelos) | quando uma tarefa termina com mudanças, um Plano verifica evidências ou o Vigia e os Acompanhamentos conferem o GitHub |
| Google (Gmail)               | só pedidos de leitura                                                                                                                                                                  | nas contas que você conectar                                                         |

O índice, o Vigia, a triagem, o aprendizado rápido do perfil, as preferências, a conta dos interesses do feed e os lembretes rodam no próprio Mac.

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

## Conhecimento local

Um índice no seu Mac com o que você já resolveu e como gosta de trabalhar. O app o atualiza sozinho, mesmo com o agente pausado.

| O que entra    | De onde                                                                                                        |
| -------------- | -------------------------------------------------------------------------------------------------------------- |
| Notas e regras | memória do Claude Code, `CLAUDE.md`, `AGENTS.md`, `.kiro/steering`, a parte de trabalho do perfil              |
| Conversas      | Claude Code, Codex e Kiro: só o seu pedido e a resposta final                                                  |
| Projetos       | README, `docs/` e os seus commits com explicação, nas pastas em que você conversou com um assistente           |
| Agente         | o que ele publicou, concluiu sem mudar ou você desfez                                                          |
| Agenda         | app Calendário do Mac, 12 meses para cada lado, sem feriados e aniversários. Só se você permitir               |
| E-mail         | Gmail, da semana antes da conexão em diante, sem promoções, redes, fóruns, spam, lixeira. Só contas conectadas |

Segredos com formato conhecido são apagados antes de gravar. A filtragem é por padrão de texto e pode deixar passar algo.

```sh
scripts/instalar-modelo.sh           # uma vez: busca por significado (precisa do uv; baixa ~490 MB)
swift run memoria indexar            # só relê o que mudou
swift run memoria buscar "pergunta"
swift run memoria avaliar            # mede a busca com as perguntas de avaliacao.json
```

A busca combina palavras com significado, pelo [multilingual-e5-small](https://huggingface.co/intfloat/multilingual-e5-small) (licença MIT) convertido para Core ML. Sem o modelo, funciona só por palavras. Ela sempre devolve o que achou de mais parecido, mesmo quando nada responde.

### O que está guardado

A aba **Índice**, em **Ajustes**, mostra quantas coisas há de cada tipo e a lista delas, da mais nova para a mais antiga, com a data, o projeto e o arquivo de origem. Os e-mails e a agenda aparecem só com o título e a data. Ela não mostra o texto nem tem busca: quem consulta o conteúdo é o modelo, quando você conversa. **Conferir agora** relê o que mudou.

### Onde ele é usado, e o que vai para o Claude

| Uso                                                   | O que é enviado                                                                                                                                                                                                                           |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `memoria buscar`, no Terminal                         | nada                                                                                                                                                                                                                                      |
| Conversas no app                                      | o que você escrever, o perfil e os trechos que o Claude pedir, até 10 por busca, inclusive de e-mail e agenda. Ao retomar um Assunto, também o que já foi dito nele (até o Limite da retomada) e o Índice de assuntos. Com o [assistente](#internet), as páginas e os resultados de busca |
| Tarefas do agente                                     | até 5 trechos do repositório da tarefa e a parte de trabalho do perfil. Nunca e-mail nem agenda. Os subagentes não recebem isso, a não ser o que o principal escrever no pedido                                                           |
| Claude Code, `buscar_memoria`                         | os trechos que ele pedir, de qualquer projeto. Nunca e-mail nem agenda                                                                                                                                                                    |
| Claude Code, `buscar_pessoal`                         | os trechos de e-mail e agenda que ele pedir                                                                                                                                                                                               |
| Destilar o perfil                                     | notas, regras e os seus pedidos do Claude Code. Codex, Kiro e `~/workplace` só se liberados                                                                                                                                               |

Um PR de repositório público pode citar o que o agente leu. Ele é instruído a não copiar, mas revise.

### E-mail e agenda

São ligados no app, em **Ajustes** › **Conexões**, e só o app os lê. Ficam separados do resto: chegam apenas às conversas, às rotinas e à iniciativa, ao `memoria buscar --pessoal "pergunta"` e à ferramenta `buscar_pessoal` do Claude Code.

Para a agenda, basta permitir. Para cada conta do Gmail, crie antes um acesso só seu no Google Cloud:

1. Entre no Google com a conta que vai conectar e abra a [integração do modo pessoal](https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp). Um projeto em modo pessoal só funciona para a conta que o criou e não pode ser convertido depois.
2. Deixe **Criar um novo projeto** e escolha o tipo **App para computador**.
3. Marque **Usar este cliente para um agente com tecnologia de IA**. Sem isso, o Gmail recusa os pedidos.
4. Aceite a política do Google, continue e clique em **Baixar o JSON** antes de fechar a janela: a chave não aparece de novo.
5. No app, em **Ajustes** › **Conexões** › **Escolher o JSON…**, escolha o arquivo e aprove no navegador. A permissão pedida é só de leitura. Depois, apague o JSON: a chave fica no Keychain.

Entram os e-mails da semana anterior à conexão e todos os que chegarem depois, sem prazo. Numa conversa mais antiga que recebe resposta, entram só as mensagens desse período. A primeira carga vai aos poucos, até 150 conversas por conferência. O que você apaga no Gmail sai do índice em até um dia. Anexos não são lidos. De cada mensagem saem a citação da anterior, a assinatura, os endereços completos dos links e os códigos de verificação.

Se a leitura de uma conta falhar, por exemplo pelo limite diário do Google ou porque o Keychain não liberou o acesso, o motivo aparece embaixo dela em **Ajustes** › **Conexões**, com **Conectar de novo**. O que já estava no índice fica.

**Desconectar** apaga os e-mails do índice e revoga o acesso no Google.

### Claude Code

```sh
scripts/instalar-mcp.sh              # repita para atualizar; ele mostra o `claude mcp add`
```

São duas ferramentas, com permissões separadas. Não marque "sempre permitir" para a `buscar_pessoal`: um e-mail pode trazer instruções escondidas, e no Claude Code há Terminal e rede. Ele é avisado para ignorá-las, mas isso reduz o risco, não elimina.

Depois que uma sessão do Claude Code lê e-mail ou agenda, o resto dela não entra no índice. Codex e Kiro não têm essa proteção: não use `--pessoal` neles.

Instale o app e o `memoria` da mesma versão. Um `memoria` antigo se recusa a abrir o índice novo.

### Memória e Personalidade

Os arquivos de memória e personalidade ficam em `~/Library/Application Support/AgenteProativo/conhecimento/` (permissão 0600, fora do alcance das ferramentas do assistente e do sandbox):

- **`MEMORIA.md` (aba Memória › Você)**: o que o assistente sabe de você — Fatos, Gostos, O que irrita, Como se comunica, Rotina, Pessoas importantes, Objetivos, Compromissos, Trabalho e "Trabalho, das suas notas". Substitui o `perfil.json`.
- **`projetos/<dono>/<repo>.md` (aba Memória › Projetos)**: memória separada por repositório (até 20.000 caracteres; até 8.000 entram nas tarefas daquele projeto). Guarda Objetivos, Arquitetura e Decisões (mudados só com a sua palavra) e as seções operacionais **Funcionou**, **Falhou** e **Precisou de você** (até 20 tópicos por seção), alimentadas automaticamente pelas lições das tarefas do agente, pelas recusas em aprovações, pelo **Desfazer** e pelo desfecho dos PRs no GitHub. Cada **Lição** tem identidade própria (`id` e revisão), classificação de **Aplicação** (`Permanente`, `Contextual` ou `Não classificada`), **Gatilho** opcional (ferramenta, campo e prefixo/conteúdo — nasce sempre em **Desligado**, podendo ir para **Observação** ou **Apresentação**, que devolve orientação consultiva antes de ferramentas do app sem nunca liberar ações nem inspecionar segredos), histórico das últimas **Exposições** (`correspondência`, `inclusão`, `envio confirmado`, `reensino` e `resultado` mostrado sempre como **relação a investigar**, nunca causalidade) e a lista explícita de **Canais sem cobertura**. As exposições ficam em `conhecimento/exposicoes.json` (0600, podadas após `licoes.exposicoesEmDias`, padrão 90 dias, faixa de 7 a 365).
- **`diario.json` (aba Memória › Diário)**: memória episódica com data (decisões, combinados, reuniões, conversas e fechamentos do dia), guardada por 365 dias (até 2.000 itens) e indexada no índice local separando episódios de trabalho e episódios pessoais. Você pode **Corrigir** ou **Esquecer** qualquer episódio.
- **Procedência e Revisar (`MEMORIA.procedencia.json` e `<repo>.procedencia.json`)**: todo tópico tem origem, datas, **Confiança** (baixa, média ou alta) e data de revisão. Uma leitura nunca sobrescreve um tópico de Confiança alta — vira uma **Sugestão guardada**. A sub-aba **Revisar** reúne tudo o que venceu, tem confiança baixa ou tem sugestões guardadas, com **Confirmar**, **Corrigir**, **Esquecer**, **Aceitar** e **Recusar**, além do botão **Ver a procedência de tudo**. Se o arquivo `.procedencia.json` corromper, ele é renomeado para `.estragado` e reconstruído a partir do Markdown.
- **`SOUL.md` (aba Personalidade)**: a personalidade do assistente — Fixo, Princípios, Jeito de falar e Limites. As regras de segurança do app sempre valem mais do que o `SOUL.md`. A seção **Fixo** só você muda.

Em **Ajustes** › **Memória** e **Ajustes** › **Personalidade**, você vê e edita os arquivos inteiros, abre no seu editor padrão com **Abrir no editor**, acompanha as mudanças recentes com **Desfazer** e, na aba Personalidade, pode voltar a qualquer uma das últimas 30 versões (**Voltar a esta versão**). Se o arquivo mudou no disco enquanto você editava, salvar oferece **Recarregar** ou **Sobrescrever** sem perder nada. Todas as mudanças automáticas mexem por tópico e preservam o resto do arquivo byte a byte.

**Apresentação.** Enquanto o `MEMORIA.md` não tem nenhum tópico, a aba Memória começa com cinco perguntas curtas e sugestões da agenda e das notas. Para repetir, use **Refazer apresentação**. **Apagar memória…** volta ao modelo inicial, limpa o histórico de versões e descarta as leituras em memória.

**Aprender nas conversas e Consolidador.** Depois de cada resposta, o modelo da Apple anota fatos rápidos no próprio Mac ("Anotei: … · Desfazer"). Depois que a conversa fica parada (Descanso) ou quando o app abre, o **Consolidador** pede ao Claude (respeitando `usoMaximoDoPlano`, sem ferramentas) mudanças em JSON para atualizar `MEMORIA.md`, até 3 memórias de projetos citados, o Livro de pendências (recebendo até 40 abertas) e o Diário de episódios. Fatos de leitura nunca vão para projetos nem sobrescrevem tópicos de Confiança alta, e pendências/episódios vindos de leitura ou de uma conversa marcada nascem marcados como pessoais e com confiança baixa. Acima de 45.000 caracteres no `MEMORIA.md` (ou 15.000 em um projeto), ele pede para condensar tópicos parecidos e remover vencidos.

**Lapidador (personalidade).** Depois de uma passada do Consolidador, se passaram pelo menos 24 horas (configurável) e há conversas novas sem texto suspeito, o **Lapidador** revisa o `SOUL.md` só com as suas mensagens e respostas do assistente — sem leituras nem `MEMORIA.md`, sem tocar na seção **Fixo** e descartando a revisão inteira se o arquivo passaria de 6.000 caracteres. Quando muda algo, chega uma notificação com o resumo.

| Vai para                        | O quê                                                                                                                               |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Conversas, rotinas e iniciativa | `SOUL.md` (até 6.000 caracteres), `MEMORIA.md` (até 60.000 caracteres), preferências e o que for consultado de projetos, diário e pendências |
| Tarefas do agente e índice      | só as seções de trabalho do `MEMORIA.md` (até 15.000 caracteres) e a memória do próprio projeto (até 8.000 caracteres); nunca `SOUL.md`, pendências, episódios pessoais nem preferências |
| Gemini (revisor) e OpenAI (busca) | nada — nem `MEMORIA.md`, `SOUL.md`, pendências, diário, memórias de projeto nem preferências saem para eles                       |

Ajustes opcionais no `config.json`:

```json
"personalidade": { "atualizarMemoria": true, "mudarAlma": true, "intervaloDaAlmaEmHoras": 24 }
```

A seção `"Trabalho, das suas notas"` pode sair das suas notas e conversas com o Claude Code:

```sh
swift run memoria perfil previa      # mostra o que seria enviado, sem enviar
swift run memoria perfil             # gera perfil.proposto.md, usando o seu plano
swift run memoria perfil aceitar     # troca só os tópicos de "Trabalho, das suas notas"
```

Na primeira leitura, um `perfil.json` ou `perfil.md` de versões anteriores é migrado automaticamente para `MEMORIA.md` e renomeado para `perfil.importado.json` / `perfil.importado.md`.

### Ajustes e o que fica guardado

Fica em `~/Library/Application Support/AgenteProativo/conhecimento/`. No `config.json`:

```json
"conhecimento": { "pastasExcluidas": ["~/trabalho"], "liberadosNoPerfil": ["codex", "kiro", "workplace"] }
```

Os assistentes apagam conversas antigas, e o índice as mantém. Por isso, apagar o arquivo de uma conversa não a tira do índice. Para tirar um projeto, ponha a pasta em `pastasExcluidas`. Para apagar tudo, saia do app e apague a pasta `conhecimento`, que também guarda o perfil.

## Limites do plano

O agente e você dividem a mesma cota. Ele não começa tarefa se alguma janela passou de `usoMaximoDoPlano` (60%) e espera ela renovar. Também recusa rodar se o Claude Code estiver usando chave de API, para não gerar cobrança por token. Os subagentes seguem as mesmas regras, cada um no seu plano. Os alertas, as pesquisas agendadas e o feed também esperam. O chat também exige a assinatura, mas só para quando o plano acaba. Só o Gemini é cobrado por uso: uma pergunta curta por subagente e, com o assistente, uma por mudança nova, por página, por texto da internet e por rotina criada.

## Estrutura

```
Dominio       regras puras: política, eventos, estado
Aplicacao     o ciclo do agente e as portas (protocolos)
Infra         ACP, Codex, Gemini, GitHub, git, Gmail, calendário, páginas da internet, Keychain, disco
TriagemApple  Foundation Models no aparelho
App           janelas e barra de menu em SwiftUI
Memoria       `memoria`: índice, busca, perfil e servidor MCP
```

Para vigiar outra coisa, escreva outro `FonteDeEventos`. Para trocar a assinatura por API, escreva outro `MotorDeAgente`. Para outro modelo nos subagentes, um `MotorDeSubagentes`. Para outro buscador no chat, um `BuscaNaWeb`.

## Trocar a versão do adaptador ou do Codex

Mude a versão em `PacoteNpm`, no `Programas.swift`, compile e abra o app, que instala a nova. Depois rode `scripts/testar-adaptador.sh`. O adaptador abre sessões no modo `auto`, em que o Claude aprova as próprias permissões. O app troca para o manual, e esse teste é o que garante que a troca continua funcionando.

Depois de atualizar o Codex, rode o mesmo teste. Se a versão nova não conhecer uma das travas, ele se recusa a abrir e só os modelos do Claude concorrem.
