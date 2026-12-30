# Requirements Document

## Introduction

Hoje o assistente sabe do dia da pessoa pelo que está na agenda, no e-mail, no GitHub e nas conversas. Ele não sabe o que ela está fazendo no Mac. Esta especificação cria a **Tela**: a cada minuto, o App olha a janela da frente, entende a atividade com o modelo da Apple neste Mac e aprende a rotina da pessoa. O que ele aprende melhora a Chamada livre, que já existe.

Duas decisões da pessoa, em 30/12/2026, guiam o resto:

- **Ao Claude vão só resumos.** A imagem e o texto da janela nunca saem do Mac.
- **Aprender e sugerir pouco.** As sugestões passam pela Chamada livre, com o limite e as reações dela. Não há aviso novo.

Fica de fora: capturar a tela inteira ou mais de uma janela, OCR, guardar imagens, agir na tela, ouvir áudio e levar o que foi visto às conversas sem um clique da pessoa.

## Glossary

- **App**: o Agente Proativo.
- **Janela da frente**: a janela em uso, do app ativo, na camada das janelas comuns.
- **Olho**: o componente que captura e descreve a Janela da frente neste Mac.
- **Observador**: o componente que decide quando olhar e guarda o que foi visto.
- **Olhada**: uma passada do Observador, a cada minuto por padrão.
- **Leitura**: o resultado de uma Olhada: atividade, assunto, resumo e se há um problema na tela.
- **Bloco**: um tempo seguido no mesmo app, na mesma atividade e no mesmo assunto.
- **Conta por hora**: os minutos por dia, hora, app e atividade, sem assunto nem resumo.
- **Hábito**: o mesmo app na mesma hora, por 15 minutos ou mais, em 3 dias ou mais e em pelo menos 60% dos dias com uso naquela hora. Tem uma atividade quando ela **domina**: toma 60% do tempo no app e se repete por si. Senão, é **misturado** e leva até 3 atividades.
- **App fechado**: o app que o Observador não olha, por escolha da pessoa ou porque guarda senhas.

## Requirements

### Requirement 1: Ligar, pausar e saber que está ligado

**User Story:** Como dono do Mac, quero decidir quando o app olha a minha tela e ver isso sem procurar, para nunca ser observado sem saber.

#### Acceptance Criteria

1. THE App SHALL nascer com a Tela desligada.
2. WHEN a pessoa liga a Tela sem a permissão de Gravação de Tela, THE App SHALL pedir a permissão ao macOS, e a aba Tela SHALL levar aos Ajustes do Sistema enquanto ela faltar.
3. WHILE a Tela está ligada, THE menu da barra SHALL mostrar que ela está ligada, em pausa ou sem permissão, com a pausa de 1 hora a um clique.
4. WHILE a Tela está desligada ou em pausa, THE Observador SHALL não capturar nada nem mandar resumos à Chamada livre.
5. IF o Mac não tem o macOS 27, a Apple Intelligence ligada ou um modelo que entenda imagens, THEN a aba Tela SHALL dizer o que falta.

### Requirement 2: O que nunca é olhado

**User Story:** Como dono do Mac, quero que o app deixe de fora o que é sensível, para não me arrepender de ter ligado.

#### Acceptance Criteria

1. THE Observador SHALL conferir as regras deste requisito em código, antes de cada captura.
2. THE Observador SHALL não olhar com a tela bloqueada, com 3 minutos sem teclado nem mouse ou no Modo Pouca Energia.
3. THE Observador SHALL não olhar o próprio App, gerenciadores de senha nem as Chaves do Mac, e a pessoa SHALL não poder abri-los.
4. WHEN a pessoa fecha um app, THE Observador SHALL parar de olhá-lo e apagar os Blocos e a Conta por hora dele.
5. WHEN o título da janela diz que ela é anônima, THE Observador SHALL não olhá-la. O guia SHALL dizer que nem todo navegador põe isso no título.
6. IF a pessoa desliga, pausa ou fecha o app durante uma Leitura, THEN o Observador SHALL descartá-la.

### Requirement 3: Olhar e entender neste Mac

**User Story:** Como dono do Mac, quero que a imagem não saia daqui, para poder usar isto no trabalho e na vida pessoal.

#### Acceptance Criteria

1. THE Olho SHALL capturar só a Janela da frente, mesmo que outra a cubra.
2. THE Olho SHALL descrever a imagem com o modelo da Apple neste Mac e descartá-la, sem gravá-la e sem devolvê-la a outro componente.
3. THE Olho SHALL mandar ao modelo a imagem, e não o texto extraído dela, porque num teste um texto que dava ordens enganou o modelo quando foi como texto.
4. THE Leitura SHALL ter a atividade de uma lista fechada, o assunto com até 48 letras, o resumo com até 140 e se há um problema na tela, sem segredos conhecidos, e-mails, links completos nem números de 5 dígitos ou mais.
5. WHEN a janela está igual à da Leitura anterior, THE Olho SHALL não chamar o modelo, a não ser depois de 5 minutos ou sem um Bloco para continuar.
6. IF o filtro da Apple recusa a imagem, THEN a Leitura SHALL ter só o app e a atividade.

### Requirement 4: Aprender a rotina

**User Story:** Como dono do Mac, quero que ele perceba os meus hábitos e me mostre o que percebeu, para eu corrigir e aproveitar.

#### Acceptance Criteria

1. THE Observador SHALL juntar Olhadas seguidas iguais num Bloco, sem contar um minuto duas vezes.
2. THE App SHALL achar os Hábitos só com regras em código, juntando horas seguidas e sem repetir por dia da semana o que vale de segunda a sexta. Nos mesmos dias, um app SHALL ter no máximo um Hábito em cada hora.
3. THE aba Tela SHALL mostrar o tempo de hoje por atividade, os Blocos guardados e os Hábitos.
4. WHEN a pessoa toca em Guardar na memória, THE App SHALL pôr o Hábito na seção Rotina do MEMORIA.md. Sem esse toque, ele SHALL ficar fora dela.
5. WHEN a pessoa toca em Esquecer, THE Hábito SHALL não voltar, nem misturado com a atividade esquecida.
6. WHEN nenhuma atividade domina uma hora, THE App SHALL contar o Hábito pelo app, com o tempo de todas as atividades somado.

### Requirement 5: Sugerir pela Chamada livre

**User Story:** Como dono do Mac, quero sugestões que combinem com o que estou fazendo, sem ser interrompido nem gastar o plano à toa.

#### Acceptance Criteria

1. WHILE a Tela e a Chamada livre estão ligadas, THE Panorama SHALL levar o tempo de hoje, o Bloco atual e os Hábitos.
2. THE Panorama SHALL contar como novidade só um problema há 10 minutos na tela e um Hábito novo, uma vez cada um. Outra atividade no mesmo app e nos mesmos dias SHALL não contar como Hábito novo.
3. THE Chamada livre SHALL manter o limite por dia, os horários, o teto do plano e as reações que já tem.
4. WHEN o Panorama leva algo da Tela, THE Assunto criado SHALL nascer marcado como pessoal.
5. THE Instrucoes SHALL dizer ao Claude que os resumos são palpites, que ele não os ponha numa consulta nem num endereço e que não conte à pessoa o que ela fez.
6. THE App SHALL recusar um endereço que leve um trecho dos resumos.

### Requirement 6: O que fica guardado

**User Story:** Como dono do Mac, quero que sobre o mínimo, para um arquivo não virar um registro da minha vida.

#### Acceptance Criteria

1. THE App SHALL guardar a Tela em `conhecimento/tela.json`, com permissão 0600, fora da leitura e da escrita do Assistente e das tarefas, fora do índice e do servidor MCP.
2. THE Observador SHALL guardar os Blocos só de hoje e de ontem e, depois, só a Conta por hora, por 60 dias.
3. THE App SHALL não guardar títulos de janelas.
4. WHEN a pessoa toca em Apagar tudo, THE App SHALL apagar os Blocos, a Conta por hora e os Hábitos esquecidos, e SHALL manter os Apps fechados.
5. IF o arquivo está estragado, THEN o Observador SHALL parar e não gravar por cima.
