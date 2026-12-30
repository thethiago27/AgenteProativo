# Requirements Document

## Introduction

Hoje o assistente conversa, prepara e avisa. Tudo o que ele faz vira texto. Esta especificação cria o **Espaço**: um mundo em 3D, dentro da janela principal, que é a casa dele. Ele imagina e constrói ali, e os projetos e o dia da pessoa também aparecem como lugares e objetos.

Três decisões da pessoa, em 30/12/2026, guiam o resto:

- **Um mundo só, que cresce.** Não é uma galeria de cenas: o que ele põe fica, e ela entra para passear e ver o que mudou.
- **Imaginação livre e o dia dela.** Ele cria o que quiser, a partir da personalidade dele, e os projetos e as pendências viram objetos.
- **Sozinho e quando ela pedir.** Uma Visita por dia, dentro do teto do plano, e também na conversa. Nasce desligado.

Fica de fora: importar modelos 3D ou imagens, sons, realidade virtual, andar em primeira pessoa, mostrar o mundo em outros aparelhos e deixar o Claude escrever código que roda no App.

## Glossary

- **App**: o Agente Proativo.
- **Espaço**: a tela da Janela principal que mostra o Mundo.
- **Mundo**: tudo o que está no Espaço e o estado dele, guardados neste Mac.
- **Criação**: uma coisa no Mundo, com código (`C1`), nome, frase, Peças, lugar, giro e Movimento.
- **Peça**: uma forma simples de uma Criação: caixa, esfera, cilindro, cone, pirâmide ou anel, com cor, medidas, posição, giro e material.
- **Movimento**: parado, girar, flutuar, pulsar ou passear.
- **Casa**: a Criação que representa um projeto. Cada projeto conhecido tem uma só.
- **Sinal da casa**: o que o App mostra sobre a Casa conforme o projeto: calmo, trabalhando ou com problema.
- **Praça**: o centro do Mundo, onde nada é construído. As Lanternas ficam nela.
- **Lanterna**: uma Pendência aberta da pessoa, mostrada na Praça.
- **Ambiente**: o céu e o chão do Mundo.
- **Visita**: uma sessão do Claude que roda sozinha para criar no Mundo.
- **Visitante**: o componente que decide quando roda uma Visita.
- **Zelador**: o componente que guarda o Mundo, um pedido de cada vez.
- **Horário da visita**: o cron das Visitas, todo dia às 18h (`0 18 * * *`) por padrão.
- **Novidade**: a Criação feita ou mudada pelo Assistente que a pessoa ainda não viu.

## Requirements

### Requirement 1: Entrar e passear

**User Story:** Como dono do app, quero entrar no mundo do assistente e andar por ele, para ver o que ele imaginou.

#### Acceptance Criteria

1. THE Janela principal SHALL mostrar o Espaço na barra lateral, com o número de Novidades.
2. THE Espaço SHALL mostrar o Mundo em 3D, com sombra, céu e chão, e SHALL deixar a pessoa girar, aproximar e afastar a câmera.
3. WHEN a pessoa toca numa Criação, THE Espaço SHALL levar a câmera até ela e mostrar o nome, a frase e quando foi feita.
4. WHEN a pessoa abre o Espaço com Novidades, THE Espaço SHALL oferecer um passeio por elas, uma de cada vez.
5. WHEN uma Criação aparece no cartão, THE Zelador SHALL marcá-la como vista.
6. WHEN o macOS pede menos movimento, THE Espaço SHALL deixar as Criações paradas e a câmera sem animação.
7. WHILE o Espaço não está na tela, THE App SHALL não desenhar o Mundo.
8. WHEN o App recebe `agenteproativo://espaco`, THE Janela principal SHALL mostrar o Espaço.

### Requirement 2: Os projetos e o dia

**User Story:** Como dono do app, quero ver os meus projetos e pendências como parte do mundo, para saber de relance como as coisas estão.

#### Acceptance Criteria

1. THE Zelador SHALL dar uma Casa padrão, feita em código, a cada projeto conhecido que não tem uma, num lugar que não muda.
2. THE App SHALL calcular o Sinal da casa em código, com o que já está guardado neste Mac, sem usar o Claude.
3. IF a última tarefa de CI de um projeto falhou, se ela espera pela pessoa ou se um PR acompanhado tem bloqueio, THEN THE Espaço SHALL mostrar a Casa com problema.
4. WHILE o Agente trabalha num projeto ou há PR aberto dele, THE Espaço SHALL mostrar a Casa trabalhando.
5. THE Espaço SHALL mostrar até 12 Lanternas, com as atrasadas em outra cor, e dizer quantas ficaram de fora.
6. THE App SHALL não gravar as Pendências no arquivo do Mundo nem mandá-las à Visita.
7. WHEN a pessoa toca numa Casa ou numa Lanterna, THE Espaço SHALL dizer o motivo do sinal e oferecer o caminho até ele.

### Requirement 3: O que o assistente pode construir

**User Story:** Como dono do app, quero que ele tenha liberdade para imaginar sem conseguir quebrar o mundo nem o app.

#### Acceptance Criteria

1. THE Assistente SHALL construir só com Peças, descritas como dados. THE App SHALL não executar nada que ele escreva.
2. THE Mundo SHALL ter no máximo 60 Criações, sem contar as Casas, e cada Criação de 1 a 40 Peças.
3. THE Mundo SHALL recusar medidas, posições, cores e textos fora dos limites, dizendo o motivo, sem mudar nada.
4. IF o lugar pedido está ocupado, na Praça ou fora do Mundo, THEN THE Mundo SHALL usar a vaga mais próxima e dizer qual foi.
5. THE Mundo SHALL tirar do nome, da frase e do relato os links completos, deixando só o site, as marcas de bloco e os segredos de formato conhecido.
6. THE Assistente SHALL poder redesenhar uma Casa e não SHALL poder tirá-la.

### Requirement 4: Criar sozinho

**User Story:** Como dono do app, quero que ele visite o espaço uma vez por dia, para encontrar algo novo sem pedir.

#### Acceptance Criteria

1. THE Visitas SHALL nascer desligadas.
2. WHILE as Visitas estão ligadas, THE Visitante SHALL rodar uma em cada Horário da visita, com 3 horas de tolerância, depois das Rotinas, da Iniciativa e do Feed, com uma sessão do Claude por vez.
3. IF o plano está no teto, THEN THE Visitante SHALL adiar a Visita dentro da tolerância.
4. THE Visita SHALL oferecer ao Claude só `buscar_memoria`, `ver_espaco`, `criar_no_espaco`, `mudar_no_espaco`, `tirar_do_espaco`, `mudar_ambiente` e `terminar_visita`, sem internet, arquivos, e-mails nem agenda.
5. THE Visita SHALL aceitar até 3 Criações novas, 5 mudanças e 2 retiradas.
6. WHEN uma Visita termina, THE Zelador SHALL guardar de uma vez o que mudou e o relato dela.
7. IF uma Visita é interrompida porque o App fecha, THEN THE Zelador SHALL deixar o Mundo como estava.
8. WHEN uma Visita traz Novidades e o aviso está ligado, THE App SHALL notificar a pessoa.

### Requirement 5: Criar a pedido

**User Story:** Como dono do app, quero pedir coisas na conversa, para ver uma ideia minha no mundo dele.

#### Acceptance Criteria

1. THE Assistente SHALL poder ver, criar, mudar e tirar Criações numa conversa, com as Visitas ligadas ou não.
2. WHEN o Assistente muda o Mundo numa conversa, THE Espaço SHALL mostrar a mudança na hora.
3. THE Espaço SHALL ter um botão que começa um assunto novo sobre o Mundo ou sobre a Criação escolhida.

### Requirement 6: Guardar e desfazer

**User Story:** Como dono do app, quero que o mundo fique só neste Mac e que eu possa tirar o que não gostei.

#### Acceptance Criteria

1. THE Zelador SHALL gravar o Mundo em `conhecimento/mundo.json`, com permissão 0600 e de forma atômica, fora do alcance das ferramentas do Assistente e das tarefas.
2. IF o arquivo não pode ser lido, THEN THE Zelador SHALL recusar gravar por cima dele, e o Espaço SHALL mostrar o erro.
3. WHEN a pessoa tira uma Criação, THE Zelador SHALL guardá-la por 30 dias, e o Espaço SHALL oferecer devolvê-la. O mesmo vale para o que o Assistente tira.
