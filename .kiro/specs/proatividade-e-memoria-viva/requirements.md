# Requirements Document

## Introduction

Hoje a iniciativa olha o que mudou a cada 30 minutos e decide se tem algo útil a oferecer. Esta especificação dá ao assistente duas coisas que faltam:

- **Acompanhar o contexto ao longo do tempo.** Um livro de pendências guarda o que a pessoa ficou de fazer, o que estão devendo a ela, os prazos e os PRs que esperam por ela. Momentos marcados do dia (resumo da manhã, preparação de reuniões, fechamento do dia e revisão da semana) usam esse livro, a agenda e a memória para chegar com algo pronto. O seguimento do que ficou sem resposta, o acompanhamento de objetivos e a detecção de padrões saem do mesmo material.
- **Uma memória que evolui.** Ao lado do MEMORIA.md, que é a camada pessoal, entram um diário de episódios, uma memória por projeto e uma memória operacional, com o que funcionou, falhou ou precisou da pessoa em cada repositório. Cada informação passa a ter origem, data, confiança e data de revisão. A iniciativa aprende com as reações da pessoa que assuntos interessam, em que horários e com que frequência.

O que não muda: o assistente continua sem enviar e-mails, sem aceitar nem fechar PRs e sem mudar nada além do que já muda hoje. As sessões que rodam sozinhas só leem, preparam e avisam. O que vem de e-mail, agenda ou páginas continua sendo dado, nunca instrução, e nunca chega às tarefas de repositório. Tudo o que dá para decidir por regra (perceber pendências, marcar horários, ligar objetivos, achar padrões, aprender com as reações) roda no Mac, sem gastar o plano. Só os Momentos que a pessoa ligar usam o Claude a mais.

Fica de fora: ler anexos, importar listas de tarefas de outros apps, mandar cobranças e detectar repetições fora das conversas com o assistente.

A especificação parte do estado do código depois da spec `alma-e-memoria`, toda implementada.

## Glossary

- **App**: o Agente Proativo, o app de barra de menu deste Mac.
- **Assistente**: o Claude nas conversas do App e nas sessões que rodam sozinhas.
- **Agente**: o componente do App que faz as tarefas de repositório e abre PRs em rascunho.
- **Janela principal**: a janela Agente Proativo, onde a pessoa conversa com o Assistente.
- **Ajustes**: a janela Ajustes do App, com abas.
- **Atendente**: o componente do App que cuida das conversas.
- **Instrucoes**: o componente do App que monta os prompts enviados ao Claude.
- **Preparo**: as ferramentas de uma sessão que roda sozinha. Elas só leem, pesquisam, sugerem rotinas em cartão e terminam com `avisar` ou `nada_novo`.
- **Iniciativa**: o componente do App que roda os Momentos e a Chamada livre.
- **Consolidador**: o trabalho em segundo plano que atualiza a memória depois das conversas, a partir de um JSON de mudanças pedido ao Claude.
- **Passada**: uma execução do Consolidador.
- **Leitura**: o texto que uma ferramenta do App entregou ao Claude numa conversa: e-mails, agenda, páginas, resultados de busca e trechos do índice.
- **Trancada**: a conversa em que o Claude já leu e-mail ou agenda. Ela não propõe tarefas nem mostra links, e isso não volta atrás.
- **Teto do plano**: o `usoMaximoDoPlano` do `config.json`.
- **Histórico**: as versões anteriores e o registro de mudanças de um arquivo Markdown da memória, com Desfazer.
- **Tópico**: um item de lista (linha que começa com `- `) de um arquivo Markdown da memória, com as linhas de continuação dele.
- **Seção**: o trecho de um arquivo Markdown que começa num título `## ` e vai até o título seguinte.
- **Pendência**: algo que termina. Tem um de quatro tipos: eu devo (o que a pessoa ficou de fazer), me devem (o que ficaram de entregar a ela), prazo (uma data a cumprir) e revisão (um PR que espera por ela).
- **Situação**: o estado de uma Pendência: sugerida (espera a pessoa confirmar), aberta, feita ou descartada. Uma Pendência aberta pode estar adiada até uma data.
- **Livro**: o componente do App que guarda as Pendências, um pedido de cada vez.
- **Vigia**: o componente do App que percebe Pendências nos e-mails, na agenda e no GitHub, só com regras em código.
- **Acompanhar pendências**: o botão da aba Pendências que liga o Vigia. Nasce ligado.
- **Chave de origem**: o que identifica de onde veio uma Pendência do Vigia: a mensagem de e-mail que espera resposta, o PR ou o compromisso.
- **Pedido no e-mail**: uma mensagem com ponto de interrogação ou com uma expressão de pedido da lista do App, como "poderia", "aguardo", "orçamento" ou "por favor".
- **Palavra de prazo**: uma palavra da lista do App que indica uma data a cumprir, como "entrega", "prazo", "vencimento" ou "deadline".
- **Seguimento**: uma Pendência do tipo me devem, junto com há quantos dias ela espera resposta.
- **Pessoal**: a Pendência ou o Episódio que veio de e-mail, da agenda ou de uma conversa Trancada. Só aparece onde e-mail e agenda podem aparecer.
- **Momento**: uma sessão marcada da Iniciativa: resumo da manhã (8h30, de segunda a sexta), preparação de reuniões (antes de cada reunião), fechamento do dia (18h, de segunda a sexta) e revisão da semana (sexta às 17h).
- **Tolerância**: quanto tempo depois do horário um Momento perdido ainda roda: 3 horas no resumo da manhã e no fechamento do dia, 24 horas na revisão da semana.
- **Antecedência**: quanto tempo antes da reunião a preparação roda: 60 minutos.
- **Material**: o que o App junta em código para uma sessão da Iniciativa, antes de chamar o Claude.
- **Chamada**: uma vez em que a Iniciativa chamou a pessoa, com um aviso numa conversa nova.
- **Chamada livre**: a Chamada que a Iniciativa decide fazer a cada intervalo, quando o Panorama tem novidade, como já acontece hoje.
- **Panorama**: o que mudou desde a última Chamada livre, montado em código.
- **Janela da iniciativa**: o horário em que a Chamada livre pode chamar, de `de` a `ate` no `config.json` (8h às 20h).
- **Assunto**: o tema de uma Chamada livre, de uma lista do App: reunião, pendência, e-mail, agenda, agente, arquivos, pesquisa, objetivo, automação ou outro.
- **Reação**: o que a pessoa fez com uma Chamada. Positiva: abrir a conversa, responder nela ou tocar em Útil. Negativa: Agora não, Não ajudou ou não abrir a conversa em 24 horas.
- **Faixa do dia**: manhã (5h às 12h), tarde (12h às 18h) ou noite (18h às 5h).
- **Preferencias**: o componente do App que calcula, a partir das Reações, o que a Iniciativa aprendeu.
- **Episódio**: algo que aconteceu e vale lembrar depois: uma decisão, um combinado, uma reunião, uma conversa ou o resumo de um dia.
- **Diario**: o componente do App que guarda os Episódios.
- **Projeto conhecido**: um repositório `dono/repo` do `config.json` ou de uma pasta em que a pessoa conversou com um assistente.
- **Memória de projeto**: o arquivo Markdown de um Projeto conhecido, com as seções Objetivos, Arquitetura, Decisões, Funcionou, Falhou e Precisou de você.
- **Seções operacionais**: as seções Funcionou, Falhou e Precisou de você de uma Memória de projeto.
- **Caderno**: o componente do App que lê e muda o MEMORIA.md, um pedido de cada vez.
- **CadernoDeProjetos**: o componente do App que lê e muda as Memórias de projeto, um pedido de cada vez.
- **Cadernos**: o Caderno e o CadernoDeProjetos. Uma regra dos Cadernos vale para os dois.
- **MemoriaOperacional**: o componente do App que escreve nas Seções operacionais o que as tarefas do Agente ensinaram.
- **Lição**: a linha "Lição: …" com que o Agente termina o resumo de uma tarefa quando aprendeu algo que vale para a próxima.
- **Procedência**: de onde veio um Tópico (você, conversa, leitura, agente ou sem registro), quando entrou, quando mudou, quando foi confirmado, a Confiança e a Data de revisão.
- **Confiança**: alta, média ou baixa.
- **Data de revisão**: o dia a partir do qual um Tópico pede para ser revisto.
- **Sugestão guardada**: uma mudança que o App não aplicou num Tópico de Confiança alta e que espera a pessoa decidir.
- **Item para revisar**: um Tópico com a Data de revisão vencida, com Confiança baixa ou com uma Sugestão guardada.
- **Objetivo**: um Tópico da seção Objetivos do MEMORIA.md ou de uma Memória de projeto.
- **Padrão**: um grupo de pedidos parecidos que a pessoa repete em dias diferentes.
- **DetectorDePadroes**: o componente do App que procura Padrões, só com regras em código.

## Requirements

### Requirement 1: Livro de pendências

**User Story:** Como dono do app, quero que o assistente acompanhe o que eu fiquei de fazer, o que estão me devendo, os prazos e os PRs que esperam por mim, para nada importante cair no esquecimento.

#### Acceptance Criteria

1. THE Livro SHALL guardar cada Pendência com tipo, título, detalhe, pessoas, projeto, prazo, Situação, Chave de origem e Procedência.
2. THE Livro SHALL gravar as Pendências em `conhecimento/pendencias.json`, com permissão 0600 e de forma atômica.
3. THE Livro SHALL tirar dos títulos e dos detalhes os endereços completos de links e os segredos de formato conhecido antes de gravar.
4. WHEN a pessoa marca uma Pendência como feita, THE Livro SHALL mudar a Situação para feita e guardar a data.
5. WHEN a pessoa adia uma Pendência até uma data, THE Livro SHALL deixá-la fora dos Momentos e das Chamadas até essa data.
6. WHEN a pessoa descarta uma Pendência, THE Livro SHALL mudar a Situação para descartada.
7. WHEN a pessoa reabre uma Pendência feita ou descartada, THE Livro SHALL mudar a Situação para aberta.
8. WHEN a pessoa confirma uma Pendência sugerida, THE Livro SHALL mudar a Situação para aberta, com Confiança alta.
9. WHEN a pessoa edita o título, o detalhe ou o prazo de uma Pendência, THE Livro SHALL guardar o texto novo com origem "você" e Confiança alta.
10. THE Livro SHALL apagar as Pendências que estão feitas ou descartadas há mais de 90 dias.
11. IF o `pendencias.json` existe e não pode ser lido, THEN THE Livro SHALL recusar gravar por cima dele e mostrar o erro na aba Pendências.
12. THE Ajustes SHALL ter a aba Pendências, com as Pendências nos grupos Para confirmar, Atrasadas, Hoje, Esperando resposta, Próximas e Feitas nos últimos 7 dias.
13. THE Ajustes SHALL oferecer em cada Pendência da aba as ações que a Situação dela permite, entre Confirmar, Feita, Adiar, Descartar, Reabrir e Editar.
14. THE Ajustes SHALL mostrar em cada Pendência a origem, a data em que ela entrou e, num Seguimento, há quantos dias ela espera.

### Requirement 2: Pendências que o app percebe sozinho

**User Story:** Como dono do app, quero que o app perceba sozinho as pendências nos meus e-mails, na agenda e no GitHub, sem gastar o meu plano, para o livro não depender de eu lembrar de anotar.

#### Acceptance Criteria

1. WHILE Acompanhar pendências está ligado, THE Vigia SHALL conferir as fontes a cada 30 minutos.
2. WHEN a pessoa toca em Conferir agora na aba Pendências, THE Vigia SHALL conferir as fontes.
3. THE Vigia SHALL conferir as fontes no Mac, sem usar o Claude, o Gemini nem a OpenAI.
4. WHEN a última mensagem de uma conversa de e-mail é da pessoa, tem um Pedido no e-mail e tem entre `seguimentoEmDias` e 30 dias, THE Vigia SHALL abrir uma Pendência do tipo me devem ligada a essa mensagem.
5. WHEN a última mensagem de uma conversa de e-mail em que a pessoa já escreveu é de outra pessoa, tem um Pedido no e-mail e tem entre `seguimentoEmDias` e 30 dias, THE Vigia SHALL abrir uma Pendência do tipo eu devo ligada a essa mensagem.
6. WHEN chega uma mensagem de outra pessoa numa conversa de e-mail com uma Pendência aberta do tipo me devem, THE Vigia SHALL marcar a Pendência como feita, com o motivo "chegou resposta".
7. WHEN a pessoa escreve numa conversa de e-mail com uma Pendência aberta do tipo eu devo, THE Vigia SHALL marcar a Pendência como feita, com o motivo "você respondeu".
8. WHILE um PR em rascunho aberto pelo Agente está aberto no GitHub, THE Vigia SHALL manter para ele uma Pendência aberta do tipo revisão.
9. WHEN o GitHub mostra que a revisão da pessoa foi pedida num PR aberto de um repositório do `config.json`, THE Vigia SHALL abrir uma Pendência do tipo revisão para esse PR.
10. WHEN o PR de uma Pendência do tipo revisão é aceito, fechado ou deixa de pedir a revisão da pessoa, THE Vigia SHALL marcar a Pendência como feita, com o motivo.
11. WHEN um compromisso dos próximos 14 dias tem uma Palavra de prazo no título, THE Vigia SHALL abrir uma Pendência do tipo prazo, com a data do compromisso.
12. WHEN o compromisso de uma Pendência aberta do tipo prazo sai da agenda antes da data dele, THE Vigia SHALL descartar a Pendência, com o motivo "saiu da agenda".
13. THE Vigia SHALL manter no máximo uma Pendência por Chave de origem.
14. IF a pessoa descartou uma Pendência aberta pelo Vigia, THEN THE Vigia SHALL deixar de abrir outra com a mesma Chave de origem.
15. THE Vigia SHALL marcar como Pessoal toda Pendência que veio de e-mail ou da agenda.
16. IF uma fonte falha numa conferência, THEN THE Vigia SHALL manter como estão as Pendências daquela fonte e conferir as outras.
17. WHEN o Vigia abre uma Pendência, THE Iniciativa SHALL tratá-la uma vez como novidade no Panorama da Chamada livre.
18. WHERE `pendencias.seguimentoEmDias` está no `config.json`, THE Vigia SHALL usar esse número no lugar de 3.

### Requirement 3: Pendências nas conversas

**User Story:** Como dono do app, quero que o que eu combino nas conversas vire pendência e que eu possa ver e mudar as pendências conversando, para não ter de abrir a aba toda vez.

#### Acceptance Criteria

1. WHEN uma Passada encontra nas conversas algo que a pessoa ficou de fazer, algo que ficaram de entregar a ela ou um prazo, THE Consolidador SHALL abrir a Pendência a partir do JSON da Passada.
2. WHEN uma Passada encontra nas conversas que uma Pendência aberta foi resolvida, THE Consolidador SHALL marcá-la como feita.
3. THE Consolidador SHALL enviar ao Claude as Pendências abertas, cada uma com um número curto, para ele concluir uma delas ou não repetir uma que já existe.
4. IF uma Pendência proposta veio de uma Leitura ou de uma conversa Trancada, THEN THE Consolidador SHALL gravá-la sugerida, Pessoal e com Confiança baixa.
5. THE Consolidador SHALL aceitar até 10 Pendências por Passada, cada título em uma linha de até 160 caracteres e cada detalhe com até 1.000.
6. WHEN o Assistente usa `ver_pendencias`, THE Atendente SHALL entregar as Pendências abertas que não são Pessoais.
7. WHEN o Assistente usa `ver_pendencias` pedindo também as Pessoais e há alguma, THE Atendente SHALL entregá-las e deixar a conversa Trancada.
8. WHEN o Assistente abre, conclui, adia ou descarta uma Pendência com `mudar_pendencia`, THE Atendente SHALL mostrar na conversa o que mudou, com Desfazer.
9. IF o Assistente abre uma Pendência numa conversa Trancada ou que leu texto suspeito, THEN THE Atendente SHALL gravá-la sugerida.
10. THE Preparo SHALL oferecer `ver_pendencias` às sessões que rodam sozinhas e deixar `mudar_pendencia` de fora delas.

### Requirement 4: Momentos do dia

**User Story:** Como dono do app, quero escolher momentos do dia em que o assistente me procura com algo pronto, para receber o que preciso na hora certa sem pedir.

#### Acceptance Criteria

1. THE Ajustes SHALL mostrar na aba Iniciativa um botão para cada Momento, todos desligados ao nascer.
2. WHEN chega o horário de um Momento ligado, THE Iniciativa SHALL rodar uma sessão do Momento, uma vez por horário.
3. IF o App estava fechado ou o Mac dormindo no horário de um Momento, THEN THE Iniciativa SHALL rodar o Momento ao voltar só dentro da Tolerância dele.
4. THE Iniciativa SHALL montar em código, sem usar o Claude, o Material de cada Momento.
5. IF o Material de um Momento está vazio, THEN THE Iniciativa SHALL terminar sem abrir o Claude e guardar o motivo.
6. THE Iniciativa SHALL rodar uma sessão do Claude por vez, com as rotinas na frente, os Momentos em seguida e a Chamada livre por último.
7. IF o plano está no Teto do plano, THEN THE Iniciativa SHALL adiar o Momento até o plano renovar, dentro da Tolerância dele.
8. THE Iniciativa SHALL abrir as sessões dos Momentos com o Preparo, com as mesmas travas das rotinas.
9. WHEN um Momento termina com um aviso, THE Iniciativa SHALL entregá-lo numa conversa nova, com notificação, Abrir e Agora não, e registrar a Chamada com o Momento dela.
10. IF o Material de um Momento tem compromisso, e-mail ou Pendência Pessoal, THEN THE Atendente SHALL criar Trancada a conversa do aviso.
11. THE Iniciativa SHALL deixar as Chamadas dos Momentos fora da conta de `chamadasPorDia`.
12. WHERE `manha`, `fimDoDia` ou `semana` estão no bloco `assistente.iniciativa` do `config.json`, como cron de 5 campos, THE Iniciativa SHALL usar esses horários no lugar dos padrões.
13. WHEN o App abre um `iniciativa.json` de uma versão anterior, THE Iniciativa SHALL lê-lo sem erro, com os Momentos desligados.

### Requirement 5: Resumo da manhã

**User Story:** Como dono do app, quero um resumo curto no começo do dia, como "Você tem três reuniões, dois PRs pendentes e uma entrega hoje.", para saber logo o que pede atenção.

#### Acceptance Criteria

1. THE Iniciativa SHALL montar o Material do resumo da manhã com os compromissos do dia, as Pendências que vencem hoje ou estão atrasadas, os Seguimentos, as Pendências do tipo revisão e o que o Agente fez desde o resumo anterior.
2. THE Iniciativa SHALL contar em código as reuniões do dia, os PRs que esperam a pessoa e as entregas do dia, e mandar esses números no Material.
3. THE Instrucoes SHALL pedir que o resumo comece com uma frase com essas contagens e siga pelo que pede atenção primeiro.
4. WHILE o Material do resumo da manhã não está vazio, THE Preparo SHALL exigir que a sessão termine com `avisar`.

### Requirement 6: Preparação de reuniões

**User Story:** Como dono do app, quero que, antes de uma reunião, o assistente junte as decisões anteriores, os e-mails relacionados e as pendências com aquelas pessoas, para eu chegar preparado.

#### Acceptance Criteria

1. WHEN falta a Antecedência para começar um compromisso com ao menos um participante além da pessoa, THE Iniciativa SHALL rodar a preparação dessa reunião, uma vez por ocorrência.
2. THE Iniciativa SHALL deixar sem preparação os compromissos de dia inteiro e os que começam fora da Janela da iniciativa.
3. THE Iniciativa SHALL montar o Material da preparação com o compromisso e com os Episódios e as Pendências que citam as mesmas pessoas, o mesmo título ou o mesmo projeto.
4. THE Instrucoes SHALL pedir que a preparação traga as decisões anteriores, os e-mails relacionados e as pendências, e termine com `nada_novo` quando não houver nada útil.
5. THE Iniciativa SHALL rodar no máximo `preparacoesPorDia` preparações por dia, 4 por padrão.
6. IF a pessoa respondeu Agora não ou Não ajudou a duas preparações seguidas de reuniões com o mesmo título, THEN THE Iniciativa SHALL deixar de preparar reuniões com esse título por 30 dias.
7. WHERE `antecedenciaEmMinutos` está no bloco `assistente.iniciativa` do `config.json`, THE Iniciativa SHALL usar esse número no lugar de 60.

### Requirement 7: Seguimento

**User Story:** Como dono do app, quero ser lembrado do que pedi e não recebi, como "Você pediu esse orçamento há cinco dias e ainda não recebeu resposta.", para cobrar na hora certa.

#### Acceptance Criteria

1. THE Livro SHALL calcular, para cada Pendência do tipo me devem, há quantos dias ela espera resposta.
2. WHEN uma Pendência do tipo me devem passa de `seguimentoEmDias` dias de espera, THE Iniciativa SHALL tratá-la uma vez como novidade no Panorama da Chamada livre.
3. THE Iniciativa SHALL incluir os Seguimentos no Material do resumo da manhã e do fechamento do dia.
4. THE Instrucoes SHALL pedir que um Seguimento diga o que foi pedido, a quem e há quantos dias, e ofereça escrever a cobrança na conversa.
5. THE Instrucoes SHALL proibir que o Assistente diga que enviou, cobrou ou respondeu algo.

### Requirement 8: Fechamento do dia

**User Story:** Como dono do app, quero um fechamento no fim do dia com entregas, decisões e pendências para amanhã, para encerrar o dia sabendo o que ficou.

#### Acceptance Criteria

1. THE Iniciativa SHALL montar o Material do fechamento com os compromissos de hoje, o que o Agente fez hoje, as Pendências feitas hoje, as que vencem amanhã, as atrasadas e os Episódios de hoje.
2. THE Instrucoes SHALL pedir que o fechamento resuma as entregas, as decisões e as pendências para amanhã.
3. WHILE o Material do fechamento não está vazio, THE Preparo SHALL exigir que a sessão termine com `avisar`.
4. WHEN o fechamento do dia termina com um aviso, THE Diario SHALL guardar um Episódio do dia com o texto do aviso, Pessoal quando a conversa do aviso nasce Trancada.

### Requirement 9: Acompanhamento de objetivos

**User Story:** Como dono do app, quero que o assistente acompanhe os meus objetivos e diga, uma vez por semana, o que está atrasando cada um, para eu agir antes de perder o prazo.

#### Acceptance Criteria

1. THE Iniciativa SHALL montar o Material da revisão da semana com os Objetivos do MEMORIA.md e das Memórias de projeto, cada um com a Procedência dele.
2. THE Iniciativa SHALL ligar a cada Objetivo, em código, as Pendências e os Episódios com ao menos duas palavras em comum com ele.
3. THE Iniciativa SHALL marcar como parado o Objetivo sem Pendência feita, Episódio ou tarefa do Agente ligados a ele nos últimos 14 dias.
4. THE Iniciativa SHALL incluir no Material as horas em compromissos da semana, somadas por título, e as Pendências abertas, feitas e atrasadas na semana.
5. THE Instrucoes SHALL pedir que a revisão diga, para cada Objetivo em risco, o que o está atrasando e um próximo passo.
6. THE Iniciativa SHALL incluir no Material quantos Itens para revisar a memória tem.

### Requirement 10: Detecção de padrões

**User Story:** Como dono do app, quero que o assistente perceba o que eu peço sempre e ofereça uma rotina para isso, para eu parar de repetir o mesmo pedido.

#### Acceptance Criteria

1. THE DetectorDePadroes SHALL procurar pedidos parecidos nas primeiras mensagens da pessoa nas conversas dos últimos 60 dias.
2. THE DetectorDePadroes SHALL tratar como Padrão um grupo de ao menos 3 pedidos parecidos, em ao menos 3 dias diferentes, que se repetem num mesmo dia da semana ou nos dias úteis.
3. THE DetectorDePadroes SHALL sugerir para cada Padrão um horário em cron de 5 campos, no dia da semana e na hora mais comuns do grupo.
4. THE DetectorDePadroes SHALL deixar de fora o Padrão parecido com uma rotina ativa.
5. THE DetectorDePadroes SHALL procurar os Padrões no Mac, sem usar o Claude.
6. WHEN a revisão da semana roda, THE Iniciativa SHALL incluir no Material até 3 Padrões, para o Assistente sugerir rotinas em cartão.
7. WHEN um Padrão vai no Material de uma revisão da semana, THE Iniciativa SHALL deixar de incluí-lo nas revisões seguintes.

### Requirement 11: Memória episódica

**User Story:** Como dono do app, quero que o assistente lembre do que aconteceu, das reuniões e das conversas que importam, para ele recuperar decisões antigas quando eu precisar.

#### Acceptance Criteria

1. THE Diario SHALL guardar cada Episódio com tipo, data, título, resumo, pessoas, projeto, decisões e Procedência.
2. THE Diario SHALL gravar os Episódios em `conhecimento/diario.json`, com permissão 0600 e de forma atômica.
3. WHEN uma Passada encontra nas conversas uma decisão, um combinado ou um acontecimento que vale lembrar depois, THE Consolidador SHALL guardar um Episódio a partir do JSON da Passada.
4. THE Consolidador SHALL aceitar até 5 Episódios por Passada, cada resumo com até 1.500 caracteres e até 10 decisões.
5. IF um Episódio veio de uma Leitura ou de uma conversa Trancada, THEN THE Diario SHALL guardá-lo Pessoal, com Confiança baixa.
6. THE App SHALL indexar os Episódios Pessoais com o tipo `episodioPessoal`, que só a busca nos e-mails e na agenda encontra.
7. THE App SHALL indexar os outros Episódios com o tipo `episodio`, no escopo do projeto deles.
8. THE Diario SHALL manter os Episódios dos últimos 365 dias, até 2.000, apagando os mais antigos primeiro.
9. WHEN a pessoa corrige um Episódio, THE Diario SHALL guardar o texto novo com origem "você" e Confiança alta.
10. WHEN a pessoa esquece um Episódio, THE Diario SHALL apagá-lo.
11. WHEN um Episódio é apagado, THE App SHALL tirá-lo do índice na conferência seguinte.

### Requirement 12: Memória de projetos

**User Story:** Como dono do app, quero que o assistente guarde, por projeto, os objetivos, a arquitetura e as decisões, para ele e o agente não começarem do zero em cada conversa e tarefa.

#### Acceptance Criteria

1. THE CadernoDeProjetos SHALL guardar a Memória de projeto de cada Projeto conhecido em `conhecimento/projetos/<dono>/<repo>.md`, com permissão 0600 e de forma atômica.
2. WHEN o App precisa da Memória de um Projeto conhecido e o arquivo não existe, THE CadernoDeProjetos SHALL criá-lo com as seções Objetivos, Arquitetura, Decisões, Funcionou, Falhou e Precisou de você.
3. THE CadernoDeProjetos SHALL mudar as Memórias de projeto por Tópico, mantendo o resto do arquivo byte a byte, com versões e Desfazer no Histórico.
4. WHEN uma Passada encontra nas mensagens da pessoa um objetivo, uma decisão ou algo da arquitetura de um Projeto conhecido, THE Consolidador SHALL propor a mudança no JSON da Passada.
5. THE Consolidador SHALL enviar ao Claude, com os Tópicos numerados, as Memórias dos até 3 Projetos conhecidos cujo nome aparece nas conversas da Passada.
6. IF uma mudança de projeto é de um projeto que não foi enviado ao Claude na Passada, THEN THE Consolidador SHALL descartá-la.
7. IF uma mudança de projeto veio de uma Leitura ou não tem palavra das mensagens da pessoa, THEN THE Consolidador SHALL descartá-la.
8. THE Consolidador SHALL descartar toda mudança nas Seções operacionais.
9. IF uma mudança deixaria uma Memória de projeto com mais de 20.000 caracteres, THEN THE CadernoDeProjetos SHALL descartá-la.
10. WHILE uma Memória de projeto passa de 15.000 caracteres, THE Consolidador SHALL pedir ao Claude, na Passada que a envia, que junte os Tópicos parecidos dela.
11. WHEN o Agente monta o prompt de uma tarefa, THE Instrucoes SHALL incluir a Memória do projeto do repositório da tarefa, até 8.000 caracteres, cortada em Tópicos inteiros.
12. THE Instrucoes SHALL deixar as Memórias dos outros projetos fora do prompt de uma tarefa.
13. THE App SHALL indexar cada Memória de projeto com o tipo `memoria`, no escopo do repositório dela.

### Requirement 13: Memória operacional

**User Story:** Como dono do app, quero que o agente lembre do que funcionou, falhou ou precisou de mim em cada repositório, para não repetir o mesmo erro.

#### Acceptance Criteria

1. THE Instrucoes SHALL pedir ao Agente que termine o resumo com uma linha "Lição: …", de até 300 caracteres, quando aprendeu algo que vale para a próxima tarefa no repositório.
2. WHEN uma tarefa termina publicada ou sem mudança e o resumo tem uma Lição, THE MemoriaOperacional SHALL acrescentar a Lição à seção Funcionou da Memória do projeto, com Confiança média.
3. WHEN uma tarefa termina com falha e o resumo tem uma Lição, THE MemoriaOperacional SHALL acrescentar a Lição à seção Falhou da Memória do projeto, com Confiança média.
4. WHEN a pessoa recusa uma ação durante uma tarefa, THE MemoriaOperacional SHALL acrescentar à seção Precisou de você a ação recusada e o título da tarefa, uma vez por tarefa.
5. WHEN a pessoa desfaz um PR do Agente, THE MemoriaOperacional SHALL acrescentar à seção Falhou o título da tarefa, com "você desfez".
6. WHEN um PR do Agente é fechado sem ser aceito, THE MemoriaOperacional SHALL acrescentar à seção Falhou o título da tarefa, com "fechado sem aceitar".
7. WHEN um PR do Agente é aceito, THE MemoriaOperacional SHALL subir para alta a Confiança da Lição da tarefa dele.
8. THE MemoriaOperacional SHALL manter em cada Seção operacional os 20 Tópicos mais novos, apagando o mais antigo com registro no Histórico.
9. THE MemoriaOperacional SHALL gravar cada Lição em uma linha, sem links e depois de `Segredos.ocultar`.
10. THE MemoriaOperacional SHALL escrever só nas Seções operacionais.

### Requirement 14: Procedência de cada informação

**User Story:** Como dono do app, quero saber de onde veio cada coisa que o assistente sabe, desde quando, com quanta certeza e quando rever, para confiar no que ele usa.

#### Acceptance Criteria

1. THE Cadernos SHALL guardar para cada Tópico a Procedência: origem, data de registro, data da última mudança, data da confirmação, Confiança e Data de revisão.
2. THE Cadernos SHALL guardar a Procedência num arquivo ao lado do documento, com permissão 0600, sem mudar o texto do documento.
3. THE Cadernos SHALL dar Confiança alta ao que a pessoa escreveu, confirmou ou restaurou com Desfazer.
4. THE Cadernos SHALL dar Confiança média ao que o Aprendiz ou o Consolidador tiraram das mensagens da pessoa e ao que veio do trabalho do Agente.
5. THE Cadernos SHALL dar Confiança baixa ao que veio de uma Leitura.
6. THE Cadernos SHALL calcular a Data de revisão pela Confiança: 30 dias depois do registro na baixa, 120 na média e, na alta, 180 dias só nas seções Compromissos, Rotina e Objetivos.
7. WHEN a pessoa muda um arquivo fora do App, THE Cadernos SHALL dar a origem "você" e Confiança alta a cada Tópico com texto novo e manter a Procedência dos Tópicos com o mesmo texto, mesmo que tenham mudado de seção.
8. IF o App é interrompido entre gravar o documento e gravar a Procedência, THEN THE Cadernos SHALL manter a origem verdadeira de cada Tópico que o App escreveu.
9. IF uma mudança vinda de uma Leitura quer trocar ou apagar um Tópico de Confiança alta, THEN THE Cadernos SHALL manter o Tópico e guardar a mudança como Sugestão guardada.
10. WHEN o Caderno cria a Procedência pela primeira vez para um MEMORIA.md existente, THE Caderno SHALL dar a origem "leitura", com Confiança baixa e a data do final, a cada Tópico que termina com "Isso veio de …, registrado em …".
11. WHEN o Caderno cria a Procedência pela primeira vez para um MEMORIA.md existente, THE Caderno SHALL dar a origem "sem registro" e Confiança média aos outros Tópicos.

### Requirement 15: As camadas na aba Memória e a revisão

**User Story:** Como dono do app, quero ver as camadas da memória num lugar só e revisar o que está vencido ou incerto, para corrigir antes que o assistente use algo errado.

#### Acceptance Criteria

1. THE Ajustes SHALL dividir a aba Memória em Você (MEMORIA.md), Projetos, Diário e Revisar.
2. THE Ajustes SHALL mostrar em Projetos a lista de Projetos conhecidos e, para cada Memória de projeto, o editor, Abrir no editor e as mudanças recentes com Desfazer.
3. THE Ajustes SHALL mostrar em Diário os Episódios, do mais novo para o mais antigo, com Corrigir e Esquecer.
4. THE Ajustes SHALL mostrar em Revisar os Itens para revisar do MEMORIA.md e das Memórias de projeto, cada um com a origem, a data e a Confiança.
5. WHEN a pessoa confirma um Item para revisar, THE Cadernos SHALL dar Confiança alta ao Tópico, guardar a data da confirmação e recalcular a Data de revisão.
6. WHEN a pessoa corrige um Item para revisar, THE Cadernos SHALL trocar o texto do Tópico, com origem "você" e Confiança alta.
7. WHEN a pessoa esquece um Item para revisar, THE Cadernos SHALL apagar o Tópico, com registro no Histórico.
8. WHEN a pessoa aceita uma Sugestão guardada, THE Cadernos SHALL aplicar a mudança dela, com origem "você" e Confiança alta.
9. WHEN a pessoa recusa uma Sugestão guardada, THE Cadernos SHALL descartá-la.
10. WHEN a pessoa pede a procedência de tudo, THE Ajustes SHALL listar todos os Tópicos do arquivo aberto, cada um com a Procedência dele.
11. THE Caderno SHALL incluir a seção "Como se comunica", para as preferências de comunicação e o jeito de escrever da pessoa, no Modelo inicial do MEMORIA.md e nas seções que o Consolidador pode mudar.

### Requirement 16: Aprender com as reações

**User Story:** Como dono do app, quero que o assistente aprenda que assuntos me interessam, em que horários e com que frequência, para ele me chamar menos à toa e mais quando vale.

#### Acceptance Criteria

1. THE Iniciativa SHALL guardar em cada Chamada o Momento, o Assunto, quando a pessoa abriu a conversa, quando respondeu nela, a avaliação dela e se ela respondeu Agora não.
2. WHEN a sessão de uma Chamada livre termina com `avisar`, THE Preparo SHALL guardar o Assunto que o Assistente escolheu e usar "outro" quando ele faltar ou não estiver na lista do App.
3. THE Janela principal SHALL mostrar na conversa de uma Chamada os botões Útil e Não ajudou.
4. THE Preferencias SHALL calcular o interesse em cada Assunto, em cada Faixa do dia e em cada Momento a partir das Reações das Chamadas dos últimos 60 dias, com as mais antigas pesando menos.
5. THE Preferencias SHALL contar como Reação positiva abrir a conversa, responder nela e Útil.
6. THE Preferencias SHALL contar como Reação negativa Agora não, Não ajudou e não abrir a conversa em 24 horas, esta com o menor peso.
7. IF um Assunto recebeu ao menos 3 respostas Agora não ou Não ajudou e nenhuma Reação positiva nos últimos 30 dias, THEN THE Iniciativa SHALL deixar de fazer Chamadas livres sobre ele até 30 dias depois da última dessas respostas.
8. IF uma Faixa do dia recebeu ao menos 4 respostas Agora não ou Não ajudou e tem interesse abaixo de 0,3 nos últimos 60 dias, THEN THE Iniciativa SHALL deixar de começar Chamadas livres nela.
9. IF menos de 20% das Chamadas livres dos últimos 14 dias tiveram Reação positiva, sendo ao menos 5 Chamadas, THEN THE Iniciativa SHALL limitar as Chamadas livres do dia à metade de `chamadasPorDia`, arredondada para cima.
10. THE Instrucoes SHALL incluir nas sessões da Iniciativa, marcado como dado, um bloco com o que as Preferencias aprenderam.
11. WHEN a pessoa responde Agora não a uma Chamada livre, THE Iniciativa SHALL continuar barrando outra Chamada livre com o mesmo título.
12. THE Ajustes SHALL mostrar na aba Iniciativa o que as Preferencias aprenderam, com o motivo de cada Assunto silenciado e de cada limite reduzido.
13. WHEN a pessoa toca em Esquecer o que aprendeu, THE Preferencias SHALL deixar de contar as Reações anteriores a esse momento.
14. IF a pessoa respondeu Agora não ou Não ajudou a um Momento 5 vezes seguidas, THEN THE Ajustes SHALL sugerir na aba Iniciativa que ela desligue esse Momento.

### Requirement 17: Privacidade e proteção

**User Story:** Como dono do app, quero que as camadas novas sigam as mesmas travas do resto, para a memória crescer sem abrir caminho para vazar dados ou receber ordens de terceiros.

#### Acceptance Criteria

1. THE App SHALL manter o `pendencias.json`, o `diario.json`, a pasta `projetos` e os arquivos de Procedência na lista de leitura protegida e na lista de escrita negada.
2. THE App SHALL enviar as Pendências, os Episódios, as Memórias de projeto e o que as Preferencias aprenderam só à Anthropic, pelo Claude.
3. THE App SHALL deixar as Pendências, os Episódios, as Memórias de projeto e o que as Preferencias aprenderam fora do que vai ao revisor (Gemini) e à busca (OpenAI).
4. THE Instrucoes SHALL deixar as Pendências, os Episódios Pessoais e o que as Preferencias aprenderam fora do prompt das tarefas de repositório.
5. THE App SHALL contar os títulos e os detalhes das Pendências Pessoais e o texto dos Episódios Pessoais que uma sessão recebe como trechos pessoais na trava de vazamento de endereços.
6. THE Iniciativa SHALL mandar ao revisor, como intenção de cada Momento, só uma frase fixa do App.
7. WHILE o assistente está desligado em Ajustes › Conexões, THE App SHALL deixar de rodar o Vigia, os Momentos e a Chamada livre.
