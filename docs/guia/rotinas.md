[Início](../../README.md) · [Guia](README.md)

# Rotinas, Quadro, planos e pendências

## Rotinas

Peça numa conversa, e o Claude agenda com `criar_rotina` ou `acompanhar`:

| Tipo           | Exemplo                                                    | O que faz na hora                                       | Usa o seu plano |
| -------------- | ---------------------------------------------------------- | ------------------------------------------------------- | --------------- |
| Lembrete       | "me lembre amanhã às 9h de pagar o boleto"                 | só notifica                                             | não             |
| Acompanhamento | "me avise quando o PR #42 estiver pronto para revisão"     | confere em código no Mac e só avisa quando muda         | não (só na Análise opcional) |
| Alerta         | "me avise quando sair o Swift 7; olhe duas vezes por dia"  | confere se aconteceu e só avisa quando acontecer        | a cada vez      |
| Pesquisa       | "toda sexta de manhã, me traga as novidades do Swift"      | traz o que há de novo e, se não houver nada, fica quieta | a cada vez      |

- **Se você pediu**, o [revisor](assistente.md#revisor) confere e a rotina já fica criada: a conversa mostra "Criei: …", com **Desfazer**.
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

## Quadro

O terceiro item da barra lateral (depois do **Feed** e da **Conversa**) é o **Quadro**. Abrir o Quadro lê **apenas os arquivos já guardados neste Mac**, sem consultar a internet nem gastar o plano do Claude. Ele reúne quatro seções independentes:

- **Projetos**: repositórios conhecidos e estado das tarefas do agente;
- **PRs**: PRs abertos do agente (guardados pelo Vigia) e PRs acompanhados;
- **Pendências**: resumo das pendências abertas no Livro;
- **Objetivos**: metas do `MEMORIA.md` e **Planos** em andamento (com ações inline para aprovar etapa, retomar, pausar ou cancelar).

Cada seção mostra sua **Fonte**, a última atualização válida, a marca **Atrasado** com o motivo caso a última atualização daquela fonte tenha falhado, e um botão **Atualizar** que delega a atualização apenas a quem cuida daquela Fonte — a falha de uma seção nunca apaga os últimos dados válidos nem bloqueia as outras.

## Planos e Especialistas

- **Planos (`planejar`)**: para metas de várias etapas em um repositório, o Claude mostra um **Cartão de plano** na conversa. Nada roda até você confirmar. Cada etapa tem **Critérios de aceite** verificados em código por evidências objetivas (PR aberto, checks/CI, testes passando e aprovação humana), nunca apenas pelo relato do modelo. Toda etapa abre PR estritamente em **rascunho** (`draft: true`, sem jamais publicar pronto) e carrega uma marca determinística para reconciliar o estado ao reiniciar o app sem duplicar tarefas. Uma etapa que depende de outra no mesmo repositório começa do trabalho dela, mesmo antes do merge; se os dois não se juntam, ela para e diz o motivo. Se o CI ainda não começou, o app espera `esperaPelosChecksEmMinutos` antes de reprovar. **Pausar** e **Cancelar** tiram da fila o que não começou, e o que já está rodando termina. Os planos ficam em `conhecimento/planos.json` (0600, podados 90 dias após encerrados).
- **Especialistas (Ajustes › Especialistas e `delegar`)**: cadastre **Perfis de especialista** com nome, especialidade, ferramentas somente leitura permitidas (`buscar_memoria`, `buscar_pessoal`, `ver_agente`, `ver_pendencias`, `pesquisar`, `abrir_pagina` e **Investigar a memória**, que dá as oito [ferramentas de raciocínio](conversa.md#raciocinar-com-o-que-o-app-guarda) que só leem, dentro dos projetos permitidos), projetos permitidos e limites de orçamento (0–12 buscas, 0–15 páginas e 1–10 minutos). A ferramenta `delegar` só aparece quando existe pelo menos um especialista cadastrado e exige confirmação no **Cartão de delegação**, mostrando o **escopo efetivo** (sempre a interseção entre o perfil e o que a conversa atual pode acessar; escopo vazio é recusado). A execução roda um **Pesquisador** e um **Conferente** independentes (ambos somente leitura e contabilizados no teto de 24h) e entrega o relatório em um Assunto `"Especialista: nome"`. Quando Pesquisador e Conferente divergem em algum fato, cada **Divergência** aparece no relatório com botão **Resolver** inline. Se o Conferente não responde no formato esperado, o relatório diz que nada foi conferido. Um especialista sem projetos não vê nada de projeto, e o Assunto do relatório fica marcado se a pergunta ou a pesquisa passou por e-mail, agenda ou pendências pessoais. Os perfis ficam em `conhecimento/especialistas.json` (0600).

## Pendências e Vigia

A aba **Pendências**, em **Ajustes**, acompanha compromissos que têm fim: o que você ficou de fazer (`Eu devo`), o que ficaram de te devolver (`Me devem`), prazos (`Prazo`) e PRs esperando revisão (`Revisão`). Os itens aparecem em seis grupos: **Para confirmar**, **Atrasadas**, **Hoje**, **Esperando resposta** (com os dias úteis de espera), **Próximas** e **Feitas nos últimos 7 dias**, com ações próprias para cada situação (**Confirmar**, **Feita**, **Adiar**, **Editar**, **Descartar** e **Reabrir**).

- **Vigia.** A cada 30 minutos (ou quando você clica em **Conferir agora**), ele confere os e-mails no índice, a agenda dos próximos 14 dias e os PRs no GitHub usando **só regras em código neste Mac**, sem chamar nenhum motor de IA. Quando a outra parte responde um e-mail ou um PR é fechado/aceito, a pendência fecha sozinha; quando você descarta uma, a mesma chave nunca reabre.
- **Nas conversas e no Consolidador.** Você pode pedir no chat para anotar, concluir ou adiar pendências (`ver_pendencias` / `mudar_pendencia`), sempre com uma nota inline e **Desfazer**. O Consolidador também percebe pendências novas ou resolvidas; quando vêm de uma leitura (e-mail, página) ou de uma conversa que leu e-mail, agenda ou um texto suspeito, nascem em **Para confirmar** (sugeridas), marcadas como pessoais e com confiança baixa.
- **Privacidade e desligamento.** As pendências ficam em `conhecimento/pendencias.json` (permissão 0600, protegido na leitura e na escrita) e são podadas 90 dias após concluídas ou descartadas. **Acompanhar pendências** nasce ligado, mas o Vigia só roda com o assistente ligado em **Conexões**. O prazo para um e-mail sem resposta virar seguimento muda em `"pendencias": { "seguimentoEmDias": 3 }`.
