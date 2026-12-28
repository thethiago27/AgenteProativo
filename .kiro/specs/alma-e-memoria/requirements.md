# Requirements Document

## Introduction

O assistente do Agente Proativo ganha dois arquivos em Markdown que entram no começo de cada conversa:

- **SOUL.md**: a personalidade dele. Diz como ele responde, se porta e age. De tempos em tempos, ele mesmo ajusta o arquivo com o que aprendeu nas conversas.
- **MEMORIA.md**: tudo o que ele sabe da pessoa: fatos, gostos, pessoas, compromissos e como ela trabalha. Toma o lugar do `perfil.json`. Um trabalho em segundo plano o atualiza depois que a conversa fica parada, a partir das mensagens, das respostas e do que o Claude leu (e-mails, agenda, páginas).

O formato segue a ideia do MEMORY.md do Muse e do SOUL.md do OpenClaw: texto que a pessoa lê e edita em qualquer editor. As regras de segurança continuam no código e valem mais que os dois arquivos. As tarefas de repositório continuam como hoje: recebem só a parte de trabalho da memória e nunca o SOUL.md, porque o PR pode ser público.

A especificação parte do estado do código depois das Tasks 1 a 12 do `docs/plano-assistente.md` e da Task 13 em andamento (`ExecutorDeRotina`).

## Glossary

- **App**: o Agente Proativo, o app de barra de menu deste Mac.
- **Assistente**: o Claude nas conversas do App: Conversar…, Perguntar… e as rotinas.
- **SOUL.md**: o arquivo com a personalidade do Assistente, na pasta `conhecimento` do App.
- **MEMORIA.md**: o arquivo com o que o Assistente sabe da pessoa, na pasta `conhecimento` do App. Substitui o `perfil.json`.
- **Tópico**: um item de lista (linha que começa com `- `) do SOUL.md ou do MEMORIA.md, com as linhas de continuação dele.
- **Seção**: o trecho de um dos arquivos que começa num título `## ` e vai até o título seguinte.
- **Seção de trabalho**: as seções do MEMORIA.md de título "Trabalho" e "Trabalho, das suas notas".
- **Seção Fixo**: a seção do SOUL.md de título "Fixo", que só a pessoa muda.
- **Modelo inicial**: o texto com que o App cria um dos arquivos quando ele não existe.
- **Caderno**: o componente do App que lê e muda o MEMORIA.md, um pedido de cada vez.
- **Personalidade**: o componente do App que lê e muda o SOUL.md, um pedido de cada vez.
- **Instrucoes**: o componente do App que monta os prompts enviados ao Claude.
- **Atendente**: o componente do App que cuida das conversas do Conversar….
- **Aprendiz**: o modelo da Apple, no Mac, que anota fatos depois de cada mensagem da pessoa.
- **Agente**: o componente do App que faz as tarefas de repositório.
- **ExecutorDeRotina**: o componente do App que roda os alertas e as pesquisas agendados.
- **Leitura**: o texto que uma ferramenta do App entregou ao Claude numa conversa: e-mails, agenda, páginas, resultados de busca e trechos do índice.
- **Descanso**: o momento em que o Atendente solta o processo do Claude: 10 minutos sem mensagem com a janela Conversar aberta, ou logo depois de ela fechar.
- **Consolidador**: o trabalho em segundo plano que atualiza o MEMORIA.md a partir das conversas.
- **Passada**: uma execução do Consolidador.
- **Marca**: para cada conversa, a data da última mensagem incluída numa Passada que terminou bem.
- **Lapidador**: o trabalho em segundo plano que revisa o SOUL.md.
- **Revisão**: uma execução do Lapidador.
- **Mudança**: acrescentar, trocar ou apagar um Tópico numa Seção.
- **Historico**: o componente do App que guarda as versões anteriores dos dois arquivos e o registro das Mudanças.
- **Janela**: a janela Assistente do App, com abas.
- **Teto do plano**: o `usoMaximoDoPlano` do `config.json`, o mesmo das tarefas do Agente.

## Requirements

### Requirement 1: SOUL.md, a personalidade

**User Story:** Como dono do app, quero um SOUL.md com a personalidade do assistente, para definir como ele responde, se porta e age.

#### Acceptance Criteria

1. WHEN o App precisa do SOUL.md e o arquivo não existe, THE Personalidade SHALL criá-lo a partir do Modelo inicial, com as seções "Fixo", "Princípios", "Jeito de falar" e "Limites".
2. THE Personalidade SHALL gravar o SOUL.md na pasta `conhecimento` do App, com permissão 0600 e de forma atômica.
3. IF o SOUL.md não puder ser lido, THEN THE Instrucoes SHALL usar o texto do Modelo inicial que está no código.
4. THE Instrucoes SHALL deixar o tom de voz fora do texto fixo das instruções do Assistente, para ele vir só do SOUL.md.

### Requirement 2: MEMORIA.md no lugar do perfil

**User Story:** Como dono do app, quero que tudo o que o assistente sabe de mim fique num MEMORIA.md, para ler e corrigir num arquivo só.

#### Acceptance Criteria

1. WHEN o App precisa do MEMORIA.md e nem ele nem um perfil antigo existem, THE Caderno SHALL criá-lo a partir do Modelo inicial, com as seções Fatos, Gostos, O que irrita, Rotina, Pessoas importantes, Objetivos, Compromissos, Trabalho e "Trabalho, das suas notas".
2. WHEN o MEMORIA.md não existe e o `perfil.json` existe, THE Caderno SHALL gravar cada item do perfil como um Tópico na Seção da categoria dele.
3. WHEN a migração do `perfil.json` encontra um item de trabalho com origem "destilado", THE Caderno SHALL gravá-lo na Seção "Trabalho, das suas notas".
4. WHEN a migração do `perfil.json` termina, THE Caderno SHALL renomear o `perfil.json` para `perfil.importado.json`.
5. WHEN só o `perfil.md` antigo existe, THE Caderno SHALL gravar os tópicos dele na Seção "Trabalho, das suas notas" e renomeá-lo para `perfil.importado.md`.
6. THE Caderno SHALL gravar o MEMORIA.md na pasta `conhecimento` do App, com permissão 0600 e de forma atômica.
7. WHEN o App muda um Tópico do MEMORIA.md, THE Caderno SHALL manter idêntico, byte a byte, todo o resto do arquivo, inclusive as seções, os comentários e os parágrafos que ele não conhece.
8. THE Caderno SHALL tratar como Seção de trabalho só as seções de título "Trabalho" e "Trabalho, das suas notas".
9. WHEN o App abre uma conversa guardada por uma versão anterior com anotações no perfil, THE Atendente SHALL abri-la sem erro e mostrar as anotações.
10. WHEN a pessoa usa Desfazer numa anotação de uma conversa guardada por uma versão anterior, THE Caderno SHALL procurar o Tópico pelo texto na Seção da categoria da anotação e desfazer nele.

### Requirement 3: Fora do alcance do assistente

**User Story:** Como dono do app, quero que o assistente não consiga ler nem mudar os dois arquivos com as ferramentas do Mac, para uma página ou um e-mail não conseguir reescrever a personalidade dele por esse caminho.

#### Acceptance Criteria

1. THE App SHALL manter o SOUL.md, o MEMORIA.md, as versões guardadas e o estado do Consolidador na lista de leitura protegida da PoliticaDoAssistente e das tarefas.
2. THE App SHALL manter o SOUL.md, o MEMORIA.md, as versões guardadas e o estado do Consolidador na lista de escrita negada do sandbox e da PoliticaDoAssistente.

### Requirement 4: Os dois arquivos entram nas conversas

**User Story:** Como dono do app, quero que o assistente leia a personalidade e a memória no começo de cada conversa, para ele agir do jeito que combinamos e lembrar de mim.

#### Acceptance Criteria

1. WHEN o Atendente abre uma sessão, THE Instrucoes SHALL incluir o SOUL.md depois das regras fixas, num bloco `<alma>`, dizendo que as regras fixas valem mais.
2. WHEN o Atendente abre uma sessão, THE Instrucoes SHALL incluir o MEMORIA.md no bloco `<perfil>`, marcado como dado.
3. WHEN o Perguntar… pede uma resposta ao Claude, THE Instrucoes SHALL incluir o SOUL.md no bloco `<alma>` e o MEMORIA.md no bloco `<perfil>`.
4. WHEN o ExecutorDeRotina abre uma sessão, THE Instrucoes SHALL incluir o SOUL.md no bloco `<alma>` e o MEMORIA.md no bloco `<perfil>`.
5. WHEN o Agente monta o prompt de uma tarefa de repositório, THE Instrucoes SHALL incluir só os Tópicos das Seções de trabalho, até 15.000 caracteres.
6. WHEN o Agente monta o prompt de uma tarefa de repositório, THE Instrucoes SHALL deixar o SOUL.md de fora.
7. THE Instrucoes SHALL tirar dos dois arquivos os comentários HTML e as Seções sem conteúdo antes de incluí-los num prompt.
8. THE Instrucoes SHALL aplicar `Segredos.ocultar` ao conteúdo dos dois arquivos antes de incluí-los num prompt.
9. THE Instrucoes SHALL remover do conteúdo dos dois arquivos as marcas de bloco, inclusive a marca `alma`.
10. IF o MEMORIA.md, depois de limpo, passar de 60.000 caracteres, THEN THE Instrucoes SHALL incluir só os Tópicos inteiros que cabem, na ordem do arquivo, e avisar no bloco que o resto ficou de fora.
11. IF o SOUL.md, depois de limpo, passar de 6.000 caracteres, THEN THE Instrucoes SHALL incluir só as linhas inteiras que cabem e avisar no bloco que o resto ficou de fora.
12. WHEN o Atendente abre uma sessão nova, THE Atendente SHALL ler os dois arquivos do disco naquele momento.

### Requirement 5: Editar pela janela ou em qualquer editor

**User Story:** Como dono do app, quero ver e editar os dois arquivos na janela Assistente ou no meu editor, para corrigir o que estiver errado.

#### Acceptance Criteria

1. THE Janela SHALL ter as abas Memória e Personalidade, que mostram num editor o texto inteiro do MEMORIA.md e do SOUL.md.
2. WHEN a pessoa salva na Janela e o arquivo no disco não mudou desde que foi aberto no editor, THE Janela SHALL gravar o texto novo.
3. IF a pessoa salva na Janela e o arquivo no disco mudou desde que foi aberto no editor, THEN THE Janela SHALL mostrar que ele mudou, com Recarregar e Sobrescrever, sem gravar.
4. WHEN a pessoa toca em "Abrir no editor", THE Janela SHALL abrir o arquivo no app padrão do Mac para arquivos `.md`.
5. WHEN o App volta para a frente e a pessoa não tem alterações por salvar, THE Janela SHALL reler os dois arquivos do disco.
6. WHEN a pessoa confirma "Apagar memória…", THE Caderno SHALL trocar o MEMORIA.md pelo Modelo inicial, apagar as versões guardadas dele e descartar as Leituras guardadas.
7. WHILE o MEMORIA.md não tem nenhum Tópico, THE Janela SHALL abrir a apresentação na aba Memória.
8. IF um dos arquivos passa do teto do prompt, THEN THE Janela SHALL mostrar quantos caracteres passaram e que o fim fica de fora das conversas.

### Requirement 6: O que já anotava continua anotando

**User Story:** Como dono do app, quero que o "Anotei · Desfazer", a apresentação e o `memoria perfil` continuem funcionando, agora no MEMORIA.md, para não perder o que já existe.

#### Acceptance Criteria

1. WHEN o Aprendiz devolve fatos de uma mensagem, THE Caderno SHALL acrescentar cada fato como Tópico na Seção da categoria dele.
2. WHEN o Caderno acrescenta fatos do Aprendiz, THE Atendente SHALL mostrar na conversa "Anotei: … · Desfazer".
3. WHEN a pessoa usa Desfazer numa anotação e o Tópico ainda tem o texto anotado, THE Caderno SHALL voltar o Tópico ao texto anterior, ou tirá-lo quando ele era novo.
4. IF a pessoa usa Desfazer numa anotação e o Tópico mudou depois dela, THEN THE Caderno SHALL manter o Tópico como está e o Atendente SHALL avisar que ele ficou.
5. WHEN a pessoa responde à apresentação ou marca uma sugestão do Mac, THE Caderno SHALL acrescentar o Tópico na Seção da categoria.
6. WHEN a pessoa roda `memoria perfil aceitar`, THE Caderno SHALL trocar só os Tópicos da Seção "Trabalho, das suas notas" pelos da proposta.
7. THE Caderno SHALL descartar um Tópico novo igual a um que a Seção já tem, sem contar diferenças de maiúsculas, acentos e pontuação final.

### Requirement 7: A memória se atualiza depois das conversas

**User Story:** Como dono do app, quero que um trabalho em segundo plano atualize o MEMORIA.md depois que eu paro de conversar, a partir das conversas e do que o Claude leu, para ele lembrar do que importa sem eu precisar pedir.

#### Acceptance Criteria

1. WHEN o Atendente entra em Descanso, THE Consolidador SHALL rodar uma Passada sobre as conversas com mensagens depois da Marca delas.
2. WHEN o App abre, THE Consolidador SHALL rodar uma Passada sobre as conversas com mensagens depois da Marca delas.
3. WHILE uma Passada está rodando, THE Consolidador SHALL deixar um novo pedido de Passada esperando o fim dela.
4. THE Consolidador SHALL enviar ao Claude o MEMORIA.md atual com os Tópicos numerados, a data de hoje, as mensagens novas da pessoa e do Assistente, as decisões tomadas nos cartões e as Leituras guardadas daquelas conversas.
5. THE Atendente SHALL guardar as Leituras de cada conversa só na memória do App, até 30.000 caracteres por conversa, descartando as mais antigas primeiro.
6. WHEN uma Passada termina bem, THE Atendente SHALL descartar as Leituras que ela usou.
7. IF a conversa tem `leuSuspeito`, THEN THE Consolidador SHALL enviar dela só as mensagens da pessoa.
8. THE Consolidador SHALL usar um motor com o Teto do plano, sem ferramentas, numa pasta vazia.
9. IF o plano está no Teto do plano, THEN THE Consolidador SHALL manter as conversas pendentes para o próximo Descanso ou a próxima abertura do App.
10. THE Consolidador SHALL aplicar só as Mudanças da resposta, sem reescrever o arquivo.
11. IF a resposta do Claude não segue o formato JSON combinado, THEN THE Consolidador SHALL descartá-la e manter as conversas pendentes.
12. IF as mesmas mensagens falham em 3 Passadas seguidas, THEN THE Consolidador SHALL avançar a Marca dessas conversas e mostrar a falha na aba Memória.
13. WHEN uma Mudança vem de uma Leitura, THE Consolidador SHALL terminar o texto dela com "Isso veio de <de onde>, registrado em <data>."
14. IF uma Mudança marcada como dita pela pessoa não tem nenhuma palavra das mensagens da pessoa na Passada, THEN THE Consolidador SHALL tratá-la como vinda de uma Leitura.
15. IF uma Mudança vinda de uma Leitura mexe numa Seção de trabalho, THEN THE Consolidador SHALL descartá-la.
16. THE Consolidador SHALL descartar toda Mudança na Seção "Trabalho, das suas notas".
17. THE Consolidador SHALL aplicar até 20 Mudanças por Passada, cada uma numa linha de até 800 caracteres, depois de `Segredos.ocultar`.
18. IF o Tópico de uma troca ou remoção não está mais no arquivo na hora de aplicar, THEN THE Consolidador SHALL pular essa Mudança.
19. THE Consolidador SHALL instruir o Claude a apagar os Tópicos que a pessoa pediu para esquecer.
20. WHILE o MEMORIA.md passa de 45.000 caracteres, THE Consolidador SHALL pedir ao Claude, na Passada, que junte Tópicos parecidos e tire os vencidos.
21. WHEN uma Passada termina bem, THE Consolidador SHALL gravar a Marca de cada conversa que ela incluiu.
22. WHERE `personalidade.atualizarMemoria` é falso no `config.json`, THE Consolidador SHALL deixar de rodar Passadas.

### Requirement 8: A personalidade muda sozinha

**User Story:** Como dono do app, quero que o assistente ajuste o próprio SOUL.md de tempos em tempos, com o que aprendeu sobre como eu gosto que ele aja, para ele melhorar sem eu reescrever o arquivo.

#### Acceptance Criteria

1. WHEN uma Passada termina, a última Revisão tem pelo menos 24 horas e há conversas novas desde ela, THE Lapidador SHALL rodar uma Revisão.
2. WHERE `personalidade.intervaloDaAlmaEmHoras` está no `config.json`, THE Lapidador SHALL usar esse intervalo no lugar de 24 horas.
3. THE Lapidador SHALL enviar ao Claude o SOUL.md atual com as linhas numeradas, as mensagens da pessoa e as respostas do Assistente das conversas desde a última Revisão.
4. THE Lapidador SHALL deixar de fora as Leituras e o MEMORIA.md.
5. IF uma conversa tem `leuSuspeito`, THEN THE Lapidador SHALL deixá-la de fora da Revisão.
6. THE Lapidador SHALL descartar toda Mudança na Seção Fixo.
7. THE Lapidador SHALL aplicar até 5 Mudanças por Revisão, cada uma numa linha de até 300 caracteres, depois de `Segredos.ocultar`.
8. IF as Mudanças deixariam o SOUL.md com mais de 6.000 caracteres, THEN THE Lapidador SHALL descartar a Revisão inteira.
9. THE Lapidador SHALL instruir o Claude a mudar só o jeito de responder, se portar e agir, e nunca permissões, ferramentas ou regras de segurança.
10. WHEN uma Revisão aplica Mudanças, THE App SHALL mostrar uma notificação com o resumo do que mudou.
11. WHEN uma Revisão termina bem, com ou sem Mudanças, THE Lapidador SHALL gravar a data dela.
12. IF o plano está no Teto do plano ou a resposta não segue o formato JSON combinado, THEN THE Lapidador SHALL manter a data da Revisão anterior.
13. WHERE `personalidade.mudarAlma` é falso no `config.json`, THE Lapidador SHALL deixar de rodar Revisões.

### Requirement 9: Histórico e Desfazer

**User Story:** Como dono do app, quero ver o que mudou nos dois arquivos e desfazer, para confiar no que muda sozinho.

#### Acceptance Criteria

1. WHEN o App vai gravar o SOUL.md ou o MEMORIA.md, THE Historico SHALL guardar uma cópia da versão anterior.
2. THE Historico SHALL manter as 30 versões mais recentes de cada arquivo, com permissão 0600.
3. WHEN uma Passada, uma Revisão, o Aprendiz ou a Janela mudam um dos arquivos, THE Historico SHALL registrar quem mudou, quando, as conversas de origem e o texto de antes e de depois de cada Mudança.
4. THE Janela SHALL mostrar em cada aba as Mudanças registradas mais recentes do arquivo dela, com Desfazer.
5. WHEN a pessoa desfaz um registro, THE App SHALL reverter cada Tópico que ainda tem o texto de depois e manter os outros.
6. WHEN um Desfazer mantém Tópicos que mudaram depois, THE Janela SHALL dizer quantos ficaram.
7. WHEN a pessoa escolhe "Voltar a esta versão" na aba Personalidade, THE Personalidade SHALL guardar a versão atual no Historico e gravar a escolhida.

### Requirement 10: O que sai do Mac

**User Story:** Como dono do app, quero saber para onde vai o que está nos dois arquivos, para manter a privacidade que o app já tem.

#### Acceptance Criteria

1. THE App SHALL enviar o SOUL.md, o MEMORIA.md, as Leituras e as conversas usadas pelo Consolidador e pelo Lapidador só à Anthropic, pelo Claude.
2. THE App SHALL deixar o SOUL.md e o MEMORIA.md fora do que vai ao revisor (Gemini) e à busca (OpenAI).
3. THE Atendente SHALL contar os Tópicos das Seções que não são de trabalho como trechos pessoais na trava de vazamento de endereços.
4. THE App SHALL indexar só os Tópicos das Seções de trabalho, com o tipo `.estilo` e o título "Perfil de trabalho".
