# Mudanças

## Não lançado

### Novo

- Conversas com sugestões editáveis, horários nas mensagens, histórico com indicação de resposta em andamento e rolagem horizontal em código e tabelas.
- O Feed destaca títulos e fontes, e os resumos são curtos e informais: 1 ou 2 frases, até 300 caracteres. A publicação de uma notícia exige que o agente leia a página dela.
- **Capas no feed**: cada item mostra a imagem que a página dele indica (`og:image` ou `twitter:image`), inclusive os que já estavam no feed. O app a baixa uma vez, com as travas de `abrir_pagina`, e a guarda menor e sem metadados em `conhecimento/capas-do-feed`. Abrir o Feed não acessa o site.
- **Feed**: o primeiro item da barra lateral mostra notícias, achados e promoções que o assistente procura na internet com base no que sabe de você, por dia, com filtros e o contador de novos. Nasce desligado, em Ajustes › Feed, e precisa do login do ChatGPT. Uma vez por dia (`assistente.feed.horario`, `0 9 * * *`), até `assistente.feed.itensPorVez` itens (5), com **Atualizar agora**, notificação e o endereço `agenteproativo://feed`.
- **O feed aprende com você**: **Me interessa**, **Não me interessa**, **Abrir** e **Conversar sobre isto** mudam os temas e os tipos das próximas vezes, com **O que ele aprendeu** e **Esquecer o que aprendeu**. As reações e o aprendizado só vão ao Claude, na sessão que monta o feed, e nunca ao Gemini nem à OpenAI.
- **Travas do feed**: a sessão só pesquisa, abre páginas e lê a memória, sem e-mail, agenda, pendências, diário, Terminal nem Chrome. O app confere cada item em código: link visto na sessão, promoção com a página aberta, sem repetidos, sem temas silenciados e nada que venha de um texto que parecia dar ordens. `conhecimento/feed.json` tem permissão 0600 e fica protegido na leitura e na escrita.
- **Agenda editável**: as ferramentas `ver_agenda`, `criar_evento`, `mudar_evento` e `apagar_evento` leem e mudam o Calendário do Mac na hora, com códigos `E1`, `E2`… por conversa. Cada mudança passa pelo revisor, que recebe só o que muda e o horário. Evento com convidados pergunta sempre, e convites de outra pessoa não mudam por aqui.
- **Chrome do assistente**: janela própria do Google Chrome com perfil isolado em `~/Library/Application Support/AgenteProativo/navegador` (0700, protegido na leitura e escrita), controlada só por pipe CDP (`--remote-debugging-pipe`, sem porta de rede nem socket). Cinco ferramentas nas conversas (`navegar`, `ver_pagina`, `agir_na_pagina`, `usar_login` e `pedir_controle`), fora das rotinas e da iniciativa, desligável por `assistente.navegador: false`.
- **Aba Logins e `CofreDeLogins`**: cadastro, edição e remoção de logins em Ajustes › Logins, guardados só no Keychain do macOS sem cópia em arquivo. A senha vai direto do Keychain para o campo de senha pelo pipe, só em `https` no Site certo, com `Tarja` por resumo para nunca aparecer nas respostas, logs ou no Revisor.
- **Controle e revisão do navegador**: `RevisorGemini` avalia sites novos (`sobreSite`) e botões (`sobreBotao`, sem valores de campos); o cartão **O Chrome é seu agora** (prazo de 10 minutos, com Devolver, Desistir e Mostrar o Chrome) passa o navegador à pessoa para CAPTCHAs, SMS ou pagamentos.
- O app funciona sem scripts de instalação: ao abrir, acha o Node e instala o conector do Claude. O `config.json` é opcional.
- Ajustes › Conexões junta o Claude, o ChatGPT, o Gemini, o GitHub, o Gmail e o Calendário. Dá para entrar no ChatGPT, colar a chave do Gemini e o token do GitHub e marcar os repositórios numa lista. O app confere cada chave antes de guardar no Keychain.
- Uma conexão nova vale sem reabrir o app, assim que a tarefa ou a resposta em andamento acabar.
- O assistente pesquisa na internet com a sua assinatura do ChatGPT, por uma sessão do Codex que só busca. Precisa do login do ChatGPT, em Ajustes › Conexões.
- Dois arquivos em Markdown (`conhecimento/SOUL.md` e `conhecimento/MEMORIA.md`, permissão 0600, protegidos na leitura e na escrita) guardam a personalidade do assistente e tudo o que ele sabe de você, com edição por tópico sem reescrever o arquivo.
- O **Consolidador** atualiza o `MEMORIA.md` em segundo plano depois que a conversa fica parada (Descanso) ou quando o app abre, usando o Claude dentro do teto do plano, com procedência obrigatória para fatos de leitura, proteção das seções de trabalho e condensação acima de 45.000 caracteres.
- O **Lapidador** ajusta o `SOUL.md` de tempos em tempos (a cada 24h por padrão, configurável em `personalidade.intervaloDaAlmaEmHoras`), só com mensagens da conversa (sem leituras, sem `MEMORIA.md`, sem conversas suspeitas e sem tocar na seção `Fixo`), notificando com o resumo do que mudou.
- Histórico de até 30 versões anteriores por arquivo (`conhecimento/historico/`, 0600), registro de mudanças recentes com **Desfazer** nas abas **Memória** e **Personalidade** e **Voltar a esta versão** na aba **Personalidade**.
- Bloco opcional `personalidade` no `config.json` (`atualizarMemoria`, `mudarAlma`, `intervaloDaAlmaEmHoras`).
- **Pendências e Vigia**: nova aba **Pendências** (`conhecimento/pendencias.json`, 0600, protegido) com os 6 grupos (Para confirmar, Atrasadas, Hoje, Esperando resposta, Próximas e Feitas nos últimos 7 dias) e o **Vigia**, que confere e-mails, agenda e GitHub a cada 30 minutos só em código no Mac, sem motor de IA. Ferramentas `ver_pendencias` e `mudar_pendencia` no chat com nota inline e **Desfazer**.
- **Momentos da Iniciativa**: quatro momentos independentes (todos nascem desligados) em Ajustes › Iniciativa — **Resumo da manhã**, **Preparação de reunião** (com silêncio de série após duas recusas), **Fechamento do dia** (que gera episódio no Diário) e **Revisão da semana** (com acompanhamento de objetivos, horas na agenda, itens para revisar e detecção de padrões repetidos).
- **Memória em camadas e Procedência**: nova seção `"Como se comunica"` no `MEMORIA.md`; **Memórias de projeto** (`conhecimento/projetos/<dono>/<repo>.md`, até 20.000 caracteres, com seções operacionais `Funcionou`, `Falhou` e `Precisou de você` alimentadas automaticamente pelas tarefas do agente e pelo desfecho dos PRs); **Diário de episódios** (`conhecimento/diario.json`, indexado separando trabalho e pessoal); e **Procedência** (`<documento>.procedencia.json`) com Confiança, Data de revisão, Sugestões guardadas, sub-aba **Revisar** e **Ver a procedência de tudo**.
- **Preferências (aprendizado pelas reações)**: botões **Útil** e **Não ajudou** no topo das conversas de chamadas, combinados com abertura, resposta, **Agora não** e silêncio de 24h para ajustar assuntos silenciados, faixas evitadas, limite diário e sugerir desligar Momentos recusados 5 vezes seguidas, com **O que ele aprendeu** e **Esquecer o que aprendeu** em Ajustes › Iniciativa.
- Novos ajustes opcionais no `config.json`: `assistente.iniciativa.manha`, `fimDoDia`, `semana`, `antecedenciaEmMinutos`, `preparacoesPorDia` e `pendencias.seguimentoEmDias`.
- O assistente abre páginas, PDFs e textos pelo app, sem cookies nem login. A rede local e este Mac ficam barrados em código, e o revisor confere cada endereço. Na dúvida, aparece um cartão.
- Antes de o Claude ler uma página ou o resultado de uma busca, o revisor diz se o texto dá ordens a um assistente de IA. Se der, o Claude é avisado para não seguir, e a conversa mostra um aviso.
- Um endereço que leve um trecho dos seus e-mails, da agenda ou da parte pessoal do perfil pergunta sempre.
- O assistente marca lembretes. O que você pediu nasce valendo, com Desfazer; o que foi ideia dele vira um cartão. A aba Rotinas mostra, pausa, edita, renova e apaga.
- O assistente agenda alertas e pesquisas. Na hora, uma sessão do Claude que só lê confere o que você pediu e só avisa se há algo novo. O aviso entra numa conversa da rotina, e o botão Abrir da notificação leva até ela.
- Os alertas e as pesquisas rodam até 24 vezes por dia, somados (`execucoesPorDia`), e esperam quando o plano do Claude ou o do ChatGPT passa de `usoMaximoDoPlano`.
- O assistente toma a iniciativa, se você ligar em Ajustes › Iniciativa. A cada 30 minutos, das 8h às 20h, olha a agenda, os e-mails novos, o que o agente fez e os arquivos que chegaram, e só te chama quando preparou algo, até 3 vezes por dia. "Agora não" faz a sugestão não voltar.
- O endereço `agenteproativo://conversa/ID` abre uma conversa no app. Ele só escolhe o que aparece na tela.
- O Claude do chat sabe a hora, e não só o dia.
- `swift run diagnostico revisor` tem casos de páginas, de textos da internet e de rotinas.

### Mudou

- O Gmail não entra mais no índice com os últimos 12 meses: entram os e-mails da semana anterior à conexão e todos os que chegarem depois, sem prazo. Nas contas já conectadas, o ponto de partida é uma semana antes desta versão, e os e-mails mais antigos saem do índice na passada seguinte. Numa conversa antiga que recebe resposta, só entram as mensagens a partir do ponto de partida.
- Ler um e-mail, a agenda ou um texto suspeito da internet não tranca mais a conversa. O Claude continua propondo tarefas (só existem quando você confirma no cartão), uma pendência anotada nasce aberta, e as mudanças, as páginas, as rotinas e o Chrome do assistente seguem o revisor e os moldes como em qualquer conversa. Os links das respostas também voltam, e a faixa "Esta conversa leu e-mail ou agenda" sai. Fica só a pergunta para um endereço ou campo que leve um trecho pessoal. Depois de ler e-mail ou agenda, o revisor recebe uma rotina sem o título nem o texto.
- **O assistente vem ligado**, também para quem já usava o app sem o bloco `assistente` no `config.json`. Ele lê arquivos do Mac sem perguntar, menos as pastas protegidas. Para desligar, use o botão em Ajustes › Conexões.
- Saíram `scripts/instalar.sh`, `scripts/instalar-assistente.sh` e `scripts/instalar-subagentes.sh`. O que eles gravaram continua valendo.
- Os subagentes do GPT têm um botão próprio. Entrar no ChatGPT para pesquisar não manda código para a OpenAI.
- Quando falta a internet ou o Mac, o assistente diz onde ligar.
- O `perfil.json` foi substituído pelo `MEMORIA.md` (com migração automática para `perfil.importado.json`/`perfil.importado.md` e suporte a conversas antigas com anotações). Em **Ajustes**, a aba **Perfil** virou **Memória**, nasceu a aba **Personalidade** (`SOUL.md`) e a aba do índice passou a se chamar **Índice**.
- O tom de voz saiu do texto fixo das instruções e passou a vir do `SOUL.md`, sempre depois das regras de segurança. As tarefas de repositório continuam recebendo só as seções de trabalho do `MEMORIA.md` e nunca o `SOUL.md`.
- A conversa é a janela principal: abre com o app e pelo Dock. Com uma janela aberta, o app aparece no Dock e tem menus. No login, abre só na barra de menu.
- As janelas Assistente e Fontes viraram uma só, Ajustes (⌘,), com as abas Geral, Conexões, Pendências, Memória (Você, Projetos, Diário e Revisar), Personalidade, Índice, Iniciativa, Feed, Rotinas e Permissões.
- A aba Índice mostra o que está indexado, por tipo, sem o texto.
- A janela Perguntar saiu: quem consulta a memória é o Claude, quando você conversa.
- Os menus e os textos do sistema aparecem em português.
- O assistente procura arquivos com `grep`, `find` e `mdfind`, e não mais com as buscas do Claude Code.
- `scripts/diagnostico.sh` confere também a Apple Intelligence, a chave do Gemini, o login do ChatGPT e as permissões de avisos, de agenda e de pastas. Com `--gemini`, faz uma ou duas perguntas ao Gemini.

### Corrigido

- As tabelas nas respostas das conversas apareciam como texto cru, com as barras e a linha `|---|`. Agora aparecem como tabela, com cabeçalho, alinhamento por coluna e negrito, código e links dentro das células. Um `---` sozinho na linha vira uma linha divisória.
- O Chrome do assistente não via o conteúdo de sites feitos em React ou Ember, como o LinkedIn: as notificações, a lista de vagas e os botões de candidatura não chegavam, só o título da aba e o que ficava fora do app. Esses sites põem um ouvinte de clique no contêiner do app e em cada cartão, e o retrato tratava o contêiner como um botão sem nome e não lia o que havia dentro. Agora ele lê, e o contêiner só aparece como botão quando não há outro botão, link ou campo dentro dele.
- Cada caixa de texto aparecia três vezes em `ver_pagina`, duas delas como campos vazios fantasmas (o editor interno do campo), e o `<label>` de um campo aparecia como um botão a mais.
- O assistente não conseguia desmarcar caixas estilizadas, como o "Seguir empresa" no fim de uma candidatura do LinkedIn: o `input` fica escondido e o clique era recusado com "algo o cobre", ou caía no contêiner em volta sem mudar nada. Agora o clique vai pelo `<label>` do campo quando o próprio campo não pode ser clicado.
- O Chrome do assistente podia sair logo ao abrir, com "Remote debugging pipe file descriptors are not open", quando o app tinha poucos arquivos abertos: os pipes de controle caíam nos descritores 3 e 4 e se perdiam na passagem para o Chrome.
- Uma memória grande chegava cortada: as conversas recebiam só os primeiros 16.000 caracteres do `MEMORIA.md`, e as tarefas e o índice, 2.000 da parte de trabalho. Agora são 60.000 e 15.000. O Consolidador só pede para juntar tópicos acima de 45.000.
- Trocar ou apagar uma chave, e desconectar o Gmail, falhava quando ela tinha sido gravada pelo Terminal ou por outra compilação do app.
- As buscas do Claude Code liam pastas protegidas quando o assistente procurava na pasta pessoal inteira, como as conversas com assistentes. Elas saíram, e as do Terminal são barradas pelo sandbox.
- Um programa rodado pelo assistente podia ler o `config.json` e os logs do app. Agora a pasta do app inteira fica fechada, também para as tarefas, e ele não escreve no próprio app.
- As conversas, o estado do agente e os logs novos do app só podem ser lidos pela sua conta do Mac.
- O projeto volta a compilar com o SDK atual: um nome repetido em `ConversaInicial.swift` e um parâmetro de `GenerationOptions` em `AprendizApple.swift`.
