# Requirements Document

## Introduction

Hoje o assistente só procura a pessoa quando há algo do dia dela: uma reunião, um e-mail, uma pendência. Esta especificação cria o **Feed**, um espaço na janela principal em que o assistente põe, uma vez por dia, notícias, achados e promoções que combinam com os gostos da pessoa. Cada item diz o que é, por que ele achou que ela ia gostar e leva para a página de onde veio.

A pessoa reage a cada item com Me interessa ou Não me interessa. Abrir o link, conversar sobre o item e deixar passar um item que já viu também contam. Uma conta feita em código, no Mac, transforma esses sinais no que o feed aprendeu: os temas que ela quer ver mais, os que quer ver menos e os que não quer ver por um tempo. A curadoria seguinte recebe esse aprendizado e procura mais do que deu certo.

O que não muda: a sessão que monta o feed só pesquisa e lê, com as mesmas travas de endereço e o mesmo revisor das rotinas. Ela não compra, não entra em sites, não usa o Chrome do assistente e não lê e-mails, agenda, pendências nem o diário. O link de cada item é conferido em código, para nenhum item apontar para uma página que a sessão não viu. O que vem da internet continua sendo dado, nunca instrução. O feed nasce desligado e respeita o teto do plano.

Fica de fora: comprar ou reservar algo, uma lista de temas escrita à mão, mudar o MEMORIA.md a partir das reações, ordenar o feed pelo interesse e levar o feed a outros aparelhos.

A especificação parte do estado do código depois da spec `navegador-do-assistente`, toda implementada.

## Glossary

- **App**: o Agente Proativo, o app de barra de menu deste Mac.
- **Assistente**: o Claude nas conversas do App e nas sessões que rodam sozinhas.
- **Agente**: o componente do App que faz as tarefas de repositório e abre PRs em rascunho.
- **Janela principal**: a janela Agente Proativo, com a barra lateral das conversas.
- **Ajustes**: a janela Ajustes do App, com abas.
- **Atendente**: o componente do App que cuida das conversas.
- **Instrucoes**: o componente do App que monta os prompts enviados ao Claude.
- **Iniciativa**: o componente do App que roda os Momentos e a Chamada livre.
- **Rotina**: um lembrete, alerta ou pesquisa que o App roda sozinho na hora marcada.
- **Revisor**: o Gemini Decisions, que confere cada página antes de ela abrir e cada texto da internet antes de o Claude ler.
- **Teto do plano**: o `usoMaximoDoPlano` do `config.json`.
- **Pesquisa**: a busca na internet do Assistente, pela assinatura do ChatGPT. Sem o login do ChatGPT, ela fica desligada.
- **MEMORIA.md**: o arquivo com o que o Assistente sabe da pessoa, com as seções Gostos, Objetivos e Trabalho, entre outras.
- **SOUL.md**: o arquivo com a personalidade do Assistente.
- **Dados pessoais do App**: os e-mails, a agenda, as pendências e o diário de episódios que o App guarda.
- **Feed**: o espaço da Janela principal em que o Assistente põe o que achou para a pessoa.
- **Item**: uma coisa que está no Feed, com Tipo, título, resumo, Porquê, Temas, Link e, numa Promoção, preço.
- **Tipo**: o que um Item é: Notícia, Achado ou Promoção.
- **Notícia**: um fato recente, publicado por um veículo ou site.
- **Achado**: algo que vale conhecer sem ser notícia, como um artigo, uma ferramenta, um projeto, um vídeo, um podcast ou um evento.
- **Promoção**: um produto ou serviço com preço ou condição especial numa loja ou site.
- **Porquê**: a frase de um Item que o liga a um gosto da pessoa.
- **Tema**: um assunto curto de um Item, como "corrida" ou "Swift". O primeiro Tema de um Item é o principal.
- **Chave do tema**: o Tema sem maiúsculas, sem acentos e com espaços simples.
- **Link**: o endereço `https` da página de um Item.
- **Chave do link**: o que identifica um Link. É a mesma para `http://www.site.com/a/` e `site.com/a`.
- **Reação**: Me interessa ou Não me interessa, que a pessoa dá a um Item.
- **Visto**: o Item que já apareceu na tela do Feed.
- **Novo**: o Item que ainda não foi Visto.
- **Ignorado**: o Item Visto há mais de 3 dias, sem Reação, sem ter sido aberto e sem conversa.
- **Sinal**: o que um Item ensina aos Interesses: Me interessa, Não me interessa, Conversou (a pessoa tocou em Conversar sobre isto), Abriu (a pessoa abriu o Link) ou Ignorado.
- **Sinal positivo**: Me interessa, Conversou ou Abriu.
- **Sinal negativo**: Não me interessa ou Ignorado.
- **Interesses**: o componente do App que calcula, a partir dos Sinais, o que o Feed aprendeu.
- **Tema silenciado**: o Tema que os Interesses deixaram de fora do Feed até uma data.
- **Tema em alta**: o Tema com interesse de 0,7 ou mais que não é um Tema silenciado.
- **Tema com pouco interesse**: o Tema com interesse de 0,3 ou menos que não é um Tema silenciado.
- **Descoberta**: um Item sem nenhum Tema em alta.
- **Curadoria**: uma sessão do Claude que roda sozinha para montar o Feed, e as ferramentas dela.
- **Curador**: o componente do App que decide quando roda uma Curadoria e guarda o resultado dela.
- **Mural**: o componente do App que guarda os Itens, as Reações e o estado do Feed, um pedido de cada vez.
- **Horário do feed**: o cron de 5 campos das Curadorias, todo dia às 9h (`0 9 * * *`) por padrão.
- **Tolerância do feed**: quanto tempo depois do Horário do feed uma Curadoria perdida ainda roda: 3 horas.
- **Itens por vez**: quantos Itens uma Curadoria pode pôr no Feed, 5 por padrão.
- **Página aberta**: a página que `abrir_pagina` leu na mesma Curadoria, pelo endereço pedido ou pelo endereço final.
- **Endereço visto**: um endereço que aparece no texto que `pesquisar` ou `abrir_pagina` devolveram na mesma Curadoria, ou o de uma Página aberta.
- **Texto suspeito**: um texto da internet em que o Revisor achou ordens para um assistente de IA.
- **Montar o feed**: o botão da aba Feed que liga o Feed. Nasce desligado.
- **Avisar quando chegarem itens**: o botão da aba Feed que liga a notificação de Itens novos. Nasce ligado.

## Requirements

### Requirement 1: O Feed na janela principal

**User Story:** Como dono do app, quero um espaço na janela principal com o que o assistente achou para mim, para ver notícias, achados e promoções sem precisar pedir.

#### Acceptance Criteria

1. THE Janela principal SHALL mostrar o Feed como o primeiro item da barra lateral, acima das conversas.
2. WHILE o Feed tem Itens Novos, THE Janela principal SHALL mostrar ao lado do Feed, na barra lateral, quantos são.
3. WHEN a pessoa escolhe o Feed na barra lateral, THE Janela principal SHALL mostrar os Itens do mais novo para o mais antigo, agrupados pelo dia em que chegaram.
4. THE Janela principal SHALL mostrar os Itens que chegaram na mesma Curadoria na ordem em que ela os aceitou.
5. THE Janela principal SHALL mostrar em cada Item o Tipo, o título, o resumo, o Porquê, os Temas, o site do Link e quando ele chegou.
6. THE Janela principal SHALL mostrar em cada Promoção o preço, quando houver, e a data e a hora em que a Página aberta foi lida.
7. THE Janela principal SHALL mostrar os textos dos Itens como texto simples, sem formatar Markdown nem criar links.
8. WHEN um Item aparece na tela do Feed pela primeira vez, THE Mural SHALL marcá-lo como Visto, com a data.
9. WHEN a pessoa escolhe um filtro do Feed, THE Janela principal SHALL mostrar só os Itens desse filtro: Tudo, Notícias, Achados, Promoções ou Me interessaram.
10. WHILE o Feed está desligado, THE Janela principal SHALL mostrar no lugar dos Itens o que o Feed faz, o que ele usa e um botão que abre Ajustes › Feed.
11. WHILE o Feed está ligado e não tem Itens, THE Janela principal SHALL mostrar quando será a próxima Curadoria.
12. WHILE uma Curadoria está rodando, THE Janela principal SHALL mostrar no Feed que ela está em andamento.
13. WHILE o Feed está ligado e nenhuma Curadoria está rodando, THE Janela principal SHALL oferecer no Feed o botão Atualizar agora.
14. WHEN o App recebe o endereço `agenteproativo://feed`, THE Janela principal SHALL mostrar o Feed.

### Requirement 2: Reagir e usar os itens

**User Story:** Como dono do app, quero dizer o que me interessa e o que não, abrir o link e conversar sobre um item, para o assistente acertar mais nas próximas vezes.

#### Acceptance Criteria

1. THE Janela principal SHALL mostrar em cada Item os botões Me interessa, Não me interessa, Abrir e Conversar sobre isto, com a Reação do Item marcada.
2. WHEN a pessoa toca em Me interessa num Item que não tem essa Reação, THE Mural SHALL guardar no Item a Reação Me interessa, com a data.
3. WHEN a pessoa toca em Não me interessa num Item que não tem essa Reação, THE Mural SHALL guardar no Item a Reação Não me interessa, com a data.
4. WHEN a pessoa toca na Reação que o Item já tem, THE Mural SHALL tirar a Reação do Item.
5. THE Mural SHALL guardar em cada Item no máximo uma Reação, a última que a pessoa deu.
6. WHEN a pessoa toca em Abrir num Item, THE App SHALL abrir o Link no navegador padrão do Mac.
7. WHEN a pessoa toca em Abrir num Item que nunca foi aberto, THE Mural SHALL guardar no Item a data em que ele foi aberto.
8. WHEN a pessoa toca em Conversar sobre isto num Item que não tem conversa ou cuja conversa foi apagada, THE Atendente SHALL criar uma conversa nova, que começa com uma mensagem do Assistente com o título, o resumo, o Porquê e o Link do Item.
9. WHEN o Atendente cria a conversa de um Item, THE Mural SHALL guardar no Item a conversa e a data.
10. WHEN o Atendente cria a conversa de um Item, THE Janela principal SHALL mostrar a conversa, com o campo de mensagem pronto para escrever.
11. WHEN a pessoa toca em Conversar sobre isto num Item cuja conversa ainda existe, THE Janela principal SHALL mostrar essa conversa.

### Requirement 3: O que o feed aprende com as reações

**User Story:** Como dono do app, quero que as minhas reações alimentem o algoritmo do feed, para ele trazer mais do que me interessa e menos do que não.

#### Acceptance Criteria

1. THE Interesses SHALL calcular um interesse entre 0 e 1 para cada Tema e para cada Tipo a partir dos Sinais dos Itens que chegaram nos últimos 90 dias.
2. THE Interesses SHALL usar de cada Item só o Sinal mais forte, nesta ordem: Me interessa, Não me interessa, Conversou, Abriu e Ignorado.
3. THE Interesses SHALL contar Me interessa, Conversou e Abriu como Sinais positivos, com pesos nessa ordem, do maior para o menor.
4. THE Interesses SHALL contar Não me interessa e Ignorado como Sinais negativos, com Ignorado pesando menos que qualquer outro Sinal.
5. THE Interesses SHALL dar ao Sinal de um Item mais antigo um peso menor ou igual ao do mesmo Sinal num Item mais novo, com meia-vida de 30 dias.
6. THE Interesses SHALL tratar como um só os Temas com a mesma Chave do tema.
7. IF um Tema recebeu ao menos 3 Não me interessa e nenhum Sinal positivo nos Itens dos últimos 30 dias, THEN THE Interesses SHALL silenciá-lo até 30 dias depois do último Não me interessa.
8. THE Interesses SHALL fazer as contas no Mac, em código, sem usar o Claude, o Gemini nem a OpenAI.
9. WHEN a pessoa toca em Esquecer o que aprendeu, THE Mural SHALL guardar a data e a hora.
10. WHILE o Mural tem a data de Esquecer o que aprendeu, THE Interesses SHALL deixar de contar os Sinais dos Itens que chegaram até essa data.
11. THE Ajustes SHALL mostrar na aba Feed, em português, cada Tema em alta, cada Tema com pouco interesse, cada Tema silenciado e cada Tipo com interesse de 0,7 ou mais ou de 0,3 ou menos, com o motivo.
12. THE Instrucoes SHALL incluir no pedido de cada Curadoria, marcados como dado, os Temas em alta, os Temas com pouco interesse, os Temas silenciados com a data de fim e os Tipos com interesse de 0,7 ou mais ou de 0,3 ou menos.
13. THE Instrucoes SHALL incluir no pedido de cada Curadoria, marcados como dado, o título e os Temas dos 10 Itens mais novos com Me interessa e dos 5 mais novos com Não me interessa.

### Requirement 4: Quando o feed é montado

**User Story:** Como dono do app, quero que o assistente monte o feed uma vez por dia, dentro do plano que eu combinei, para receber novidades sem me preocupar com a cota.

#### Acceptance Criteria

1. WHILE o Feed está ligado, THE Curador SHALL rodar uma Curadoria em cada ocorrência do Horário do feed, uma vez por ocorrência.
2. IF o App estava fechado ou o Mac dormindo no Horário do feed, THEN THE Curador SHALL rodar a Curadoria ao voltar só dentro da Tolerância do feed.
3. WHEN a pessoa toca em Atualizar agora, THE Curador SHALL rodar uma Curadoria na vez seguinte, sem gastar a próxima ocorrência do Horário do feed.
4. WHEN a pessoa liga o Feed sem nenhum Item no Mural, THE Curador SHALL rodar uma Curadoria na vez seguinte.
5. THE Curador SHALL rodar as Curadorias na mesma vez das Rotinas e da Iniciativa, depois delas, com uma sessão do Claude por vez.
6. IF o plano está no Teto do plano, THEN THE Curador SHALL adiar a Curadoria até o plano renovar, dentro da Tolerância do feed.
7. IF a cota da Pesquisa acaba no meio de uma Curadoria que não aceitou nenhum Item, THEN THE Curador SHALL dar a ocorrência por encerrada, com o motivo.
8. IF uma Curadoria do Horário do feed falha sem ter aceitado nenhum Item, THEN THE Curador SHALL tentar de novo na vez seguinte, até 2 tentativas por ocorrência.
9. WHILE a Pesquisa está desligada, THE Curador SHALL deixar de rodar Curadorias.
10. WHILE o Assistente está desligado em Ajustes › Conexões, THE Curador SHALL deixar de rodar Curadorias.
11. THE Curador SHALL guardar quando rodou a última Curadoria, quantos Itens ela trouxe e o motivo ou a falha.

### Requirement 5: O que a curadoria pode fazer

**User Story:** Como dono do app, quero que a sessão que monta o feed só pesquise e leia, com as mesmas travas das outras sessões, para o feed não vazar dados nem fazer nada em meu nome.

#### Acceptance Criteria

1. THE Curadoria SHALL oferecer ao Claude só `pesquisar`, `abrir_pagina`, `buscar_memoria`, `publicar_no_feed` e `nada_novo`.
2. IF o Claude chama numa Curadoria uma ferramenta fora dessa lista, THEN THE Curadoria SHALL recusar a chamada.
3. THE Curadoria SHALL abrir as páginas pelas travas de endereço do App e pelo Revisor, recusando o que numa conversa viraria um cartão.
4. THE Curador SHALL mandar ao Revisor, como intenção de cada Curadoria, só uma frase fixa do App.
5. THE Curadoria SHALL aceitar no máximo 12 chamadas de `pesquisar` e 15 de `abrir_pagina` em cada Curadoria.
6. THE Instrucoes SHALL montar o pedido de cada Curadoria com o MEMORIA.md, o SOUL.md, o título e o site dos Itens que chegaram nos últimos 30 dias e os Itens por vez.
7. THE Instrucoes SHALL pedir que cada consulta leve só o tema, em palavras genéricas, sem nomes de pessoas, contatos, endereços nem trechos copiados do MEMORIA.md.
8. THE Instrucoes SHALL pedir uma Descoberta em cada Curadoria com 3 ou mais Itens por vez.
9. THE Instrucoes SHALL proibir que o Assistente diga que comprou, reservou, assinou ou se inscreveu em algo.
10. WHEN uma Curadoria termina, THE Mural SHALL guardar de uma vez, como Novos, os Itens que ela aceitou.
11. IF uma Curadoria cai depois de aceitar Itens, THEN THE Mural SHALL guardar os Itens aceitos.
12. IF o App fecha no meio de uma Curadoria, THEN THE Curador SHALL descartar os Itens dela.
13. IF uma Curadoria recebeu um Texto suspeito, THEN THE Ajustes SHALL mostrar na aba Feed, junto da última Curadoria, que um texto da internet parecia dar ordens ao Assistente e que os Itens dele ficaram de fora.

### Requirement 6: Que itens entram

**User Story:** Como dono do app, quero que cada item tenha um link de verdade, seja novo e respeite o que eu já disse que não quero, para confiar no que aparece no feed.

#### Acceptance Criteria

1. THE Curadoria SHALL aceitar no máximo Itens por vez Itens em cada Curadoria.
2. THE Curadoria SHALL aceitar um Item só com Tipo, título em uma linha com até 120 caracteres, resumo com até 300, Porquê com até 200, de 1 a 3 Temas com até 40 caracteres cada e um Link.
3. THE Curadoria SHALL aceitar preço só numa Promoção, em uma linha com até 40 caracteres.
4. THE Curadoria SHALL tirar do título, do resumo, do Porquê, dos Temas e do preço os endereços completos, as marcas de bloco e os segredos de formato conhecido.
5. THE Curadoria SHALL guardar o Link de cada Item em `https`, sem âncora, depois das travas de endereço do App.
6. IF o Link de um Item não é um Endereço visto, THEN THE Curadoria SHALL recusar o Item.
7. IF um Item é uma Promoção e o Link dele não é o de uma Página aberta, THEN THE Curadoria SHALL recusar o Item.
8. IF o Link de um Item apareceu num Texto suspeito, THEN THE Curadoria SHALL recusar o Item.
9. IF a Chave do link de um Item é a de um Item do Mural, a de um Item aceito na mesma Curadoria ou a de um Item que saiu do Mural nos últimos 180 dias, THEN THE Curadoria SHALL recusar o Item.
10. IF o título de um Item é igual, sem contar maiúsculas, acentos, espaços e pontuação, ao de um Item que chegou nos últimos 30 dias ou ao de um Item aceito na mesma Curadoria, THEN THE Curadoria SHALL recusar o Item.
11. IF um Item tem um Tema silenciado, THEN THE Curadoria SHALL recusar o Item.
12. IF dois Itens aceitos na mesma Curadoria já têm o primeiro Tema de um Item como primeiro Tema, THEN THE Curadoria SHALL recusar o Item.
13. WHEN a Curadoria recusa um Item, THE Curadoria SHALL devolver ao Claude o motivo, para ele procurar outro.

### Requirement 7: Guardar o feed

**User Story:** Como dono do app, quero que o feed fique só neste Mac e não cresça sem fim, para manter a privacidade e o app leve.

#### Acceptance Criteria

1. THE Mural SHALL gravar os Itens, as Reações, os Sinais e o estado do Feed em `feed.json`, na pasta do App, com permissão 0600 e de forma atômica.
2. IF o `feed.json` existe e não pode ser lido, THEN THE Mural SHALL recusar gravar por cima dele.
3. IF o `feed.json` existe e não pode ser lido, THEN THE Ajustes SHALL mostrar o erro na aba Feed.
4. THE Mural SHALL apagar os Itens sem Me interessa que chegaram há mais de 90 dias.
5. THE Mural SHALL apagar os Itens com Me interessa que chegaram há mais de 365 dias.
6. IF o Mural passaria de 1.000 Itens, THEN THE Mural SHALL apagar os mais antigos, começando pelos sem Me interessa.
7. WHEN o Mural apaga um Item, THE Mural SHALL guardar a Chave do link dele por 180 dias.
8. THE App SHALL manter o `feed.json` fora do alcance das ferramentas do Assistente, das Curadorias e das tarefas do Agente.

### Requirement 8: Ligar, desligar e ajustar

**User Story:** Como dono do app, quero ligar o feed quando quiser, ver quando ele roda e mudar o horário e a quantidade, para controlar quanto do plano ele usa.

#### Acceptance Criteria

1. THE Ajustes SHALL ter a aba Feed, com o botão Montar o feed, desligado ao nascer.
2. WHILE o Assistente está desligado em Ajustes › Conexões, THE Ajustes SHALL deixar Montar o feed desabilitado, com o motivo.
3. WHILE a Pesquisa está desligada, THE Ajustes SHALL mostrar na aba Feed que o Feed precisa do login do ChatGPT, em Ajustes › Conexões.
4. THE Ajustes SHALL mostrar na aba Feed o Horário do feed em português, os Itens por vez e que cada Curadoria usa o plano do Claude e a Pesquisa.
5. THE Ajustes SHALL mostrar na aba Feed quando foi a última Curadoria, quantos Itens ela trouxe, o motivo ou a falha e quando será a próxima.
6. THE Ajustes SHALL ter na aba Feed o botão Atualizar agora.
7. WHILE uma Curadoria está rodando ou o Feed está desligado, THE Ajustes SHALL deixar Atualizar agora desabilitado.
8. WHEN a pessoa desliga o Feed, THE Curador SHALL deixar de rodar Curadorias.
9. WHEN a pessoa desliga o Feed, THE Mural SHALL manter os Itens e as Reações.
10. WHERE `assistente.feed.horario` está no `config.json`, THE Curador SHALL usar esse cron de 5 campos no lugar de `0 9 * * *`.
11. WHERE `assistente.feed.itensPorVez` está no `config.json`, THE Curador SHALL usar esse número, limitado de 1 a 10, no lugar de 5.
12. IF `assistente.feed.horario` não é um cron válido, THEN THE Ajustes SHALL mostrar o erro na aba Feed.
13. IF `assistente.feed.horario` não é um cron válido, THEN THE Curador SHALL deixar de rodar Curadorias.

### Requirement 9: Aviso de itens novos

**User Story:** Como dono do app, quero ser avisado quando chegarem itens novos, para não precisar abrir o feed para saber.

#### Acceptance Criteria

1. THE Ajustes SHALL ter na aba Feed o botão Avisar quando chegarem itens, ligado ao nascer.
2. WHILE Avisar quando chegarem itens está ligado, WHEN uma Curadoria guarda ao menos um Item, THE App SHALL mandar uma notificação com quantos Itens chegaram e o título de até 3 deles.
3. WHEN a pessoa clica na notificação do Feed ou em Abrir nela, THE Janela principal SHALL mostrar o Feed.
4. IF o macOS não mostra a notificação de uma Curadoria que guardou Itens, THEN THE Ajustes SHALL mostrar na aba Feed que os Itens chegaram sem notificação, porque as notificações do App estão desligadas nos Ajustes do Sistema.

### Requirement 10: Privacidade

**User Story:** Como dono do app, quero saber o que o feed manda para fora e que ele não use o que é só meu, para manter a privacidade que o app já tem.

#### Acceptance Criteria

1. THE Curadoria SHALL deixar os Dados pessoais do App fora do alcance do Claude.
2. THE App SHALL mandar à OpenAI, de cada Curadoria, só o texto das consultas de `pesquisar`.
3. THE App SHALL deixar as Reações, os Sinais e o que os Interesses aprenderam fora do que vai ao Revisor e à OpenAI.
4. THE Instrucoes SHALL deixar as Reações, os Sinais e o que os Interesses aprenderam fora dos prompts das conversas, das Rotinas, da Iniciativa e das tarefas do Agente.
