[Início](../../README.md) · [Guia](README.md)

# Iniciativa e Feed

## Iniciativa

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

Se nada mudou, o Claude nem é chamado. Se mudou, abre uma sessão como a dos alertas, com as mesmas travas: pesquisa, lê, consulta pendências (somente leitura), usa as oito [ferramentas de raciocínio](conversa.md#raciocinar-com-o-que-o-app-guarda) que só leem, prepara e não muda nada. Quase sempre ela termina quieta. Quando tem algo pronto, cria um novo Assunto na Conversa central (sem abrir sessão do Claude até você responder) e notifica, com **Abrir** e **Agora não**. Se leu dado pessoal (e-mail, agenda ou pendência pessoal), só esse Assunto nasce marcado. Uma rotina que ele sugerir vem como cartão ali, e nada existe até você confirmar.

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

## Feed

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

**O que essa sessão pode.** Só pesquisar (até 12 vezes), abrir páginas (até 15), consultar a memória, publicar itens e terminar sem nada. Ela não tem e-mail, agenda, pendências, diário, Terminal, arquivos nem o Chrome do assistente, e não compra nem assina nada. As páginas passam pelas mesmas travas e pelo [revisor](assistente.md#revisor): o que numa conversa viraria um cartão, ali é não.

**O que entra.** O Claude propõe, e o app confere em código. Só entra um item cujo link apareceu nas pesquisas ou nas páginas daquela sessão, e notícias e promoções exigem a leitura da página. Ficam de fora os links de um texto que parecia dar ordens ao assistente, os repetidos e os temas silenciados. O preço de uma promoção vem com a hora em que a página foi lida: confira antes de comprar.

`horario` é um cron de 5 campos, e `itensPorVez` vai de 1 a 10. Um cron errado aparece como erro na aba Feed e deixa o feed parado, sem afetar o resto. Os itens ficam em `conhecimento/feed.json`, que só você lê e o assistente não alcança. Saem depois de 90 dias, ou de um ano se você marcou **Me interessa**.
