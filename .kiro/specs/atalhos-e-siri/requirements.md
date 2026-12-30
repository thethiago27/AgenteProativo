# Requirements Document

## Introduction

Hoje o App só recebe pedidos de fora pelos endereços `agenteproativo://conversa/ID` e `agenteproativo://feed`, que escolhem o que aparece na tela. Para perguntar algo ao assistente, ver as pendências ou pausar o agente, é preciso abrir a janela.

Esta especificação usa o framework App Intents da Apple para pôr o App no Atalhos, na Siri e no Spotlight, com estas Ações:

| Ação | O que faz | Atalho do App |
| --- | --- | --- |
| Perguntar ao Agente Proativo | manda a pergunta à Conversa central e devolve a resposta | sim |
| Abrir assunto | abre um Assunto na janela principal | não |
| Novo assunto | abre a janela pronta para um Assunto novo | sim |
| Abrir o Feed, Abrir o Quadro | abre a janela principal no Feed ou no Quadro | sim |
| Ver pendências | devolve as Pendências abertas e para confirmar | sim |
| Concluir pendência, Adiar pendência | muda uma Pendência no Livro de pendências | não |
| Pausar rotina, Retomar rotina | muda uma Rotina | não |
| Criar lembrete | cria um Lembrete que avisa uma vez | sim |
| Rodar o agente agora, Pausar o agente, Retomar o agente | faz o mesmo que o menu | sim |
| Atualizar o Feed | pede ao Feed uma atualização | sim |

A resposta de Perguntar ao Agente Proativo volta como texto, para encadear em outros atalhos, como Fala, para a Siri ler, e no Cartão da resposta, com Abrir no app e Continuar o assunto. Os Assuntos, as Pendências e as Rotinas viram Entidades que o sistema pode escolher e procurar. Três extras completam a integração: a Busca no Spotlight, que põe os títulos no Spotlight; as Sugestões da Siri, que contam ao macOS o que a pessoa faz no App; e as Anotações de tela, que dizem à Siri do macOS 27 o que é "isto" na janela.

A regra de segurança: uma Mensagem pelos Atalhos aparece na conversa como da pessoa, com a marca "pelos Atalhos", mas não conta como pedido dela. O Porteiro, o Revisor, o Navegador, o Agendador, o Aprendiz da Apple, o Consolidador e o Lapidador a deixam de fora, então o que é arriscado continua pedindo o clique da pessoa no App. Confirmar Cartões, responder a Pedidos de permissão, apagar, os Logins e os ajustes ficam fora das Ações. O que é pessoal fica fora do que vai para o sistema: Assuntos marcados aparecem sem o título, e Pendências pessoais não entram nas sugestões, no Spotlight, nas Doações nem nas Anotações de tela. A Busca no Spotlight e as Sugestões da Siri nascem desligadas, e o Aceite das Ações desliga tudo de uma vez.

O `empacotar.sh` passa a gerar os Metadados das Ações com a Ferramenta de metadados do Xcode, a partir das constantes que o Swift Build já produz para o módulo do App. O App continua sendo compilado pelo SwiftPM, sem projeto do Xcode.

O que não muda: os endereços `agenteproativo://`, o jeito de abrir a janela principal, as regras das mensagens escritas na janela e o que cada componente decide. As Ações chamam os mesmos caminhos que os botões da janela.

Fica de fora: widgets e controles da Central de Controle, que pedem uma extensão que o SwiftPM não monta; Visual Intelligence; App Schemas da Apple Intelligence; filtros de Foco; frases em outras línguas além do português; e rodar as Ações em outro aparelho.

A especificação parte do código depois da spec `trilha-do-app`.

## Glossary

- **App**: o Agente Proativo, o app deste Mac.
- **Painel**: o componente do App que monta os outros e liga a interface a eles.
- **Conversa central**: a conversa única da janela principal, dividida em Assuntos.
- **Assunto**: uma parte da Conversa central, com a própria Sessão do Claude, guardada como uma conversa em `chats/`.
- **Assunto marcado**: um Assunto em que o Claude leu e-mail ou agenda (pessoal) ou recebeu da internet um texto que parecia dar ordens (suspeito).
- **Destino**: o Assunto em que a próxima mensagem escrita na janela vai entrar: automático, Novo assunto ou um Assunto escolhido.
- **Cartão**: um pedido de confirmação numa mensagem da Conversa central, como o de uma tarefa, uma Rotina, um Plano, uma Delegação ou uma Hipótese.
- **Pedido de permissão**: o cartão em que a pessoa aprova ou recusa uma ação do assistente.
- **Atendente**: o componente que guarda os Assuntos, abre as Sessões deles e manda as mensagens ao Claude.
- **Porteiro**: o componente que decide cada ação do assistente no Mac.
- **Revisor**: o componente que confere, pelo Gemini, se uma ação é segura e se a pessoa pediu uma Rotina.
- **Navegador**: o componente que abre páginas para o Claude e trata como da pessoa os endereços que ela escreveu.
- **Agendador**: o componente que guarda as Rotinas e decide quando cada uma roda.
- **Aprendiz da Apple**: o componente que tira das falas da pessoa, com o modelo da Apple, o que ela contou sobre ela.
- **Consolidador**: o componente que atualiza o `MEMORIA.md` com as conversas.
- **Lapidador**: o componente que ajusta o `SOUL.md`.
- **Pendência**: algo que termina, guardado no Livro de pendências: o que a pessoa deve, o que devem a ela, um prazo ou uma revisão.
- **Pendência pessoal**: uma Pendência marcada como pessoal, que as ferramentas do chat deixam de fora por padrão.
- **Livro de pendências**: o componente que guarda as Pendências e aplica as mudanças nelas.
- **Rotina**: um Lembrete, um alerta, uma pesquisa agendada ou um Acompanhamento.
- **Lembrete**: uma Rotina que só notifica, sem usar o Claude.
- **Agente**: o componente que cuida dos repositórios marcados e abre PRs em rascunho.
- **Feed**: a lista de notícias, achados e promoções que o assistente monta.
- **Quadro**: a tela da janela principal com projetos, PRs, objetivos e pendências.
- **Trilha**: o log do App, da spec `trilha-do-app`.
- **Passo**: uma linha da Trilha.
- **Rastro**: o que liga um Passo ao trabalho em que ele aconteceu: a Origem e, quando há, o Assunto.
- **Origem atalho**: a Origem da Trilha dos Passos que as Ações entregam.
- **Ocultação de segredos**: a troca, por `[segredo]`, do que parece credencial num texto (`Segredos.ocultar`).
- **config.json**: o arquivo de ajustes opcional da pasta do App.
- **Ajustes › Geral**: a aba Geral da janela Ajustes do App.
- **Atalhos**: o app Atalhos do macOS.
- **Siri**: a assistente de voz e de texto do macOS.
- **Siri do macOS 27**: a Siri que entende linguagem natural e o que está na tela.
- **Spotlight**: a busca do macOS, que desde o macOS 26 também roda Ações.
- **Sistema**: o macOS, pelo Atalhos, pela Siri ou pelo Spotlight.
- **Ação**: uma ação do App que o Atalhos, a Siri e o Spotlight mostram e rodam (um App Intent), como Perguntar ao Agente Proativo.
- **Atalho do App**: uma Ação que já vem pronta, com frases para a Siri e um lugar no Spotlight, sem a pessoa montar um atalho (um App Shortcut).
- **Fala**: o texto que uma Ação devolve para a Siri ler e para o Spotlight e o Atalhos mostrarem.
- **Entidade**: um Assunto, uma Pendência ou uma Rotina como o Sistema os vê: o identificador, o título e alguns campos.
- **Metadados das Ações**: a pasta `Metadata.appintents` dentro do pacote do App, por onde o macOS conhece as Ações e os Atalhos do App.
- **Ferramenta de metadados**: o `appintentsmetadataprocessor`, que vem com o Xcode.
- **Swift Build**: o sistema de compilação do SwiftPM que produz, para cada módulo, as constantes e a lista de arquivos de que a Ferramenta de metadados precisa.
- **empacotar.sh**: o script `scripts/empacotar.sh`, que compila e monta `dist/AgenteProativo.app`.
- **Ponte das Ações**: o componente do App por onde toda Ação passa: confere o Aceite das Ações, espera o Painel, entrega o Passo à Trilha e traduz os erros.
- **Aceite das Ações**: o botão Aceitar Ações do Atalhos, da Siri e do Spotlight, guardado em `atalhos.ligados`. Nasce ligado.
- **Busca no Spotlight**: o botão Mostrar no Spotlight, guardado em `atalhos.spotlight`. Nasce desligado.
- **Sugestões da Siri**: o botão Sugestões da Siri, guardado em `atalhos.sugestoes`. Nasce desligado.
- **Doação**: o aviso ao macOS de que a pessoa fez, no App, o que uma Ação faz, para a Siri e o Spotlight sugerirem essa Ação depois.
- **Anotação de tela**: o identificador de Entidade que a janela põe num cabeçalho de Assunto ou numa linha de Pendência, para a Siri do macOS 27 saber o que está na tela.
- **Mensagem pelos Atalhos**: uma mensagem que entrou na Conversa central pela Ação Perguntar ao Agente Proativo.
- **Nota dos Atalhos**: o texto que acompanha a Mensagem pelos Atalhos até o Claude: ela chegou pelo Atalhos, pela Siri ou pelo Spotlight, pode trazer texto que a pessoa não escreveu, e o começo da resposta vai aparecer no Sistema.
- **Cartão da resposta**: o cartão interativo que a Ação Perguntar ao Agente Proativo mostra no Sistema, com o começo da resposta e os botões Abrir no app e Continuar o assunto.
- **Resposta pronta**: a notificação de que terminou uma resposta que a Ação deixou de esperar.
- **Guia**: os documentos de `docs/guia`.
- **README**: o `README.md` da raiz do repositório.

## Requirements

### Requirement 1: As Ações chegam ao macOS no pacote do App

**User Story:** Como dono do app, quero que o `empacotar.sh` monte um app que o Atalhos, a Siri e o Spotlight reconheçam, para usar as Ações sem trocar o SwiftPM pelo Xcode.

#### Acceptance Criteria

1. THE empacotar.sh SHALL compilar o App com o Swift Build.
2. WHEN a compilação termina, THE empacotar.sh SHALL gerar os Metadados das Ações com a Ferramenta de metadados, a partir das constantes e da lista de arquivos que o Swift Build produziu para o módulo do App.
3. THE empacotar.sh SHALL gravar os Metadados das Ações em `Contents/Resources` do pacote antes de assinar o pacote.
4. IF a Ferramenta de metadados, as constantes ou a lista de arquivos do módulo do App não existem, THEN THE empacotar.sh SHALL parar com uma mensagem que diz o que faltou e como resolver, sem deixar um pacote pela metade em `dist`.
5. IF a Ferramenta de metadados falha ou os Metadados das Ações saem sem nenhuma Ação ou sem nenhum Atalho do App, THEN THE empacotar.sh SHALL parar com o motivo, sem deixar um pacote pela metade em `dist`.
6. WHEN o empacotar.sh termina, THE empacotar.sh SHALL mostrar quantas Ações e quantos Atalhos do App entraram nos Metadados das Ações.

### Requirement 2: Toda Ação passa pela Ponte das Ações

**User Story:** Como dono do app, quero que as Ações esperem o app ficar pronto e obedeçam a um botão que desliga todas, para elas nunca rodarem pela metade nem quando eu não quero.

#### Acceptance Criteria

1. WHEN o Sistema abre o App para rodar uma Ação que não abre janela, THE App SHALL abrir só na barra de menu, sem a janela principal.
2. WHILE o Painel não terminou de montar os componentes, THE Ponte das Ações SHALL esperar até 30 segundos antes de rodar a Ação.
3. IF o Painel não termina de montar os componentes em 30 segundos, THEN THE Ponte das Ações SHALL encerrar a Ação com o erro "O Agente Proativo ainda está abrindo. Tente de novo daqui a pouco."
4. IF o componente de que a Ação precisa não existe depois da montagem, THEN THE Ponte das Ações SHALL encerrar a Ação com um erro que diz o que ligar e em que lugar dos Ajustes.
5. WHERE o `config.json` não tem `atalhos.ligados`, THE Ponte das Ações SHALL aceitar as Ações.
6. WHILE o Aceite das Ações está desligado, THE Ponte das Ações SHALL encerrar cada Ação com o erro "As Ações do Agente Proativo estão desligadas em Ajustes › Geral › Atalhos e Siri.", sem mudar nada no App.
7. IF uma Ação falha, THEN THE Ponte das Ações SHALL devolver ao Sistema o motivo numa frase em português.

### Requirement 3: Perguntar ao Agente Proativo

**User Story:** Como dono do app, quero perguntar ao assistente pelo Atalhos, pela Siri e pelo Spotlight e receber a resposta ali, para usar a memória e as ferramentas dele sem abrir a janela e para encadear a resposta em outros atalhos.

#### Acceptance Criteria

1. THE App SHALL oferecer a Ação Perguntar ao Agente Proativo, que recebe a pergunta e, se a pessoa quiser, o Assunto em que continuar.
2. THE App SHALL rodar a Ação Perguntar ao Agente Proativo sem abrir janela.
3. WHEN a Ação Perguntar ao Agente Proativo recebe uma pergunta sem Assunto, THE App SHALL mandar a pergunta como a primeira mensagem de um Assunto novo da Conversa central.
4. WHEN a Ação Perguntar ao Agente Proativo recebe uma pergunta com um Assunto, THE App SHALL mandar a pergunta como a próxima mensagem desse Assunto.
5. THE App SHALL responder à pergunta da Ação com o mesmo modelo, as mesmas ferramentas e as mesmas travas de uma mensagem escrita na janela.
6. WHEN a Ação Perguntar ao Agente Proativo manda a pergunta, THE App SHALL manter o rascunho do campo de mensagem, a tela aberta e o Destino da janela principal.
7. WHEN a resposta termina, THE App SHALL devolver ao Sistema, como valor da Ação, o texto inteiro da resposta sem as marcas de citação e com a Ocultação de segredos.
8. WHEN a resposta termina, THE App SHALL devolver ao Sistema uma Fala em texto simples com até 500 caracteres do começo da resposta.
9. IF a resposta não cabe na Fala, THEN THE App SHALL terminar a Fala com "A resposta inteira está no app."
10. IF a resposta traz Cartões esperando a pessoa, THEN THE App SHALL dizer na Fala quantos Cartões esperam por ela no App.
11. IF a pergunta fica vazia depois de tirar os espaços, THEN THE App SHALL encerrar a Ação com o erro "Escreva a pergunta.", sem mandar nada.
12. IF a pergunta passa de 12.000 caracteres, THEN THE App SHALL encerrar a Ação com o erro "A pergunta passou de 12.000 caracteres.", sem mandar nada.
13. IF a Conversa central está respondendo outra mensagem, THEN THE App SHALL encerrar a Ação com o erro "O assistente está respondendo outra mensagem. Tente de novo quando ele terminar.", sem mandar nada.
14. IF o Assunto escolhido não existe mais, THEN THE App SHALL encerrar a Ação com o erro "Esse assunto não existe mais.", sem mandar nada.
15. IF a resposta termina com um aviso, THEN THE App SHALL encerrar a Ação com o texto desse aviso como erro.

### Requirement 4: Quando a resposta precisa da pessoa ou demora

**User Story:** Como dono do app, quero que uma resposta que precisa da minha permissão, ou que a Siri desistiu de esperar, continue no app, para eu não perder o que o assistente estava fazendo.

#### Acceptance Criteria

1. WHEN um Pedido de permissão do Assunto da Ação aparece antes do fim da resposta, THE App SHALL pedir ao Sistema para continuar a Ação com o App na frente.
2. WHEN o Sistema traz o App para a frente para continuar a Ação, THE App SHALL abrir o Assunto da Ação na janela principal.
3. WHILE a Ação continua com o App na frente, THE App SHALL esperar o fim da resposta e devolver o resultado como numa resposta sem Pedido de permissão.
4. IF o Sistema não pode trazer o App para a frente, THEN THE App SHALL encerrar a Ação com o erro "O assistente precisa da sua permissão no app para continuar. A resposta segue no Assunto “<título>”."
5. IF a pessoa recusa continuar com o App na frente, THEN THE App SHALL encerrar a Ação e deixar a resposta seguir na Conversa central.
6. WHERE o macOS informa por que a Ação foi cancelada, WHEN a pessoa cancela a Ação antes do fim da resposta, THE App SHALL interromper a resposta como o botão Parar da janela.
7. IF o Sistema para de esperar a Ação antes do fim da resposta por outro motivo, THEN THE App SHALL deixar a resposta seguir na Conversa central.
8. WHEN termina uma resposta que a Ação deixou de esperar, THE App SHALL marcar a resposta como não vista.
9. WHEN termina uma resposta que a Ação deixou de esperar, THE App SHALL mandar a notificação Resposta pronta com o título do Assunto.
10. WHEN a pessoa abre a notificação Resposta pronta, THE App SHALL abrir o Assunto na janela principal.

### Requirement 5: Uma Mensagem pelos Atalhos não é pedido da pessoa

**User Story:** Como dono do app, quero que o que chega pela Siri ou pelo Atalhos fique marcado e não valha como pedido meu, para um texto que eu não escrevi não liberar ações nem mudar a minha memória.

#### Acceptance Criteria

1. THE App SHALL guardar a pergunta da Ação como mensagem da pessoa com a marca pelos Atalhos.
2. THE App SHALL mostrar "pelos Atalhos" junto da hora no balão de cada Mensagem pelos Atalhos.
3. THE App SHALL mostrar a origem Atalhos no cabeçalho do Assunto cuja primeira mensagem é uma Mensagem pelos Atalhos.
4. THE Atendente SHALL deixar as Mensagens pelos Atalhos fora das mensagens da pessoa que o Porteiro, o Revisor, o Navegador e o Agendador recebem para decidir.
5. THE Atendente SHALL deixar as Mensagens pelos Atalhos fora das falas que o Aprendiz da Apple lê.
6. THE Consolidador SHALL deixar as Mensagens pelos Atalhos fora das mensagens da pessoa em que ancora as mudanças na memória, nas memórias de projeto, nas Pendências e nos Episódios.
7. THE Lapidador SHALL deixar as Mensagens pelos Atalhos fora das falas da pessoa que ele lê.
8. WHEN o Atendente manda uma Mensagem pelos Atalhos ao Claude, THE Atendente SHALL juntar a ela a Nota dos Atalhos.
9. WHEN o Atendente monta a retomada de um Assunto, THE Atendente SHALL escrever cada Mensagem pelos Atalhos com o rótulo "Pessoa (pelos Atalhos):".
10. THE App SHALL abrir as conversas guardadas antes desta versão com todas as mensagens da pessoa sem a marca pelos Atalhos.

### Requirement 6: Abrir o App no lugar certo

**User Story:** Como dono do app, quero abrir um Assunto, um assunto novo, o Feed ou o Quadro pelo Spotlight, pela Siri ou por um atalho, para chegar direto ao que eu quero.

#### Acceptance Criteria

1. THE App SHALL trazer o App para a frente antes de rodar as Ações Abrir assunto, Novo assunto, Abrir o Feed e Abrir o Quadro.
2. WHEN a Ação Abrir assunto roda, THE App SHALL abrir a janela principal na Conversa central com o Assunto escolhido como Destino.
3. WHEN a Ação Novo assunto roda, THE App SHALL abrir a janela principal na Conversa central com o Destino Novo assunto e o cursor no campo de mensagem.
4. WHEN a Ação Abrir o Feed roda, THE App SHALL abrir a janela principal no Feed.
5. WHEN a Ação Abrir o Quadro roda, THE App SHALL abrir a janela principal no Quadro.
6. IF o Assunto escolhido não existe mais, THEN THE App SHALL encerrar a Ação Abrir assunto com o erro "Esse assunto não existe mais."

### Requirement 7: Assuntos, Pendências e Rotinas como Entidades

**User Story:** Como dono do app, quero escolher um Assunto, uma Pendência ou uma Rotina no Atalhos e na Siri, para agir sobre ela sem abrir a janela e sem expor o que é pessoal.

#### Acceptance Criteria

1. THE App SHALL oferecer ao Sistema os Assuntos, as Pendências e as Rotinas como Entidades, cada uma com o identificador que já tem no App.
2. THE App SHALL mostrar cada Assunto marcado nas Entidades como "Assunto marcado de <data e hora da criação>", sem o título.
3. WHEN o Sistema pede sugestões de Assuntos, THE App SHALL devolver os 20 Assuntos com a mensagem mais recente.
4. WHEN o Sistema procura Entidades por um texto, THE App SHALL devolver até 20 Entidades cujo título contém o texto, sem diferença de maiúsculas e de acentos, da mais recente para a mais antiga.
5. WHEN o Sistema procura Assuntos por um texto, THE App SHALL deixar os Assuntos marcados de fora.
6. WHEN o Sistema procura Pendências por um texto ou pede sugestões delas, THE App SHALL devolver só as Pendências abertas ou para confirmar que não são pessoais.
7. WHEN o Sistema procura Rotinas por um texto ou pede sugestões delas, THE App SHALL devolver só as Rotinas que não estão encerradas.
8. WHEN o Sistema pede Entidades por identificadores, THE App SHALL devolver as que ainda existem no App, inclusive Pendências pessoais e Assuntos marcados.
9. WHEN o Sistema pede Entidades por identificadores, THE App SHALL deixar de fora os identificadores que não existem mais no App.

### Requirement 8: Pendências pelas Ações

**User Story:** Como dono do app, quero ver, concluir e adiar pendências pela Siri e pelo Atalhos, para cuidar delas quando lembro, longe da janela.

#### Acceptance Criteria

1. WHEN a Ação Ver pendências roda, THE App SHALL devolver até 50 Pendências abertas e para confirmar, nesta ordem de grupo: para confirmar, atrasadas, de hoje, esperando resposta e próximas.
2. WHILE a opção Incluir pessoais da Ação Ver pendências está desligada, THE App SHALL deixar as Pendências pessoais fora do que a Ação devolve.
3. WHEN a Ação Ver pendências roda, THE App SHALL devolver uma Fala com quantas Pendências há em cada grupo que não está vazio.
4. IF não há Pendência para devolver, THEN THE App SHALL devolver a Fala "Nenhuma pendência aberta."
5. WHEN a Ação Concluir pendência roda, THE App SHALL concluir a Pendência no Livro de pendências como o Concluir da aba Pendências.
6. WHEN a Ação Adiar pendência roda, THE App SHALL adiar a Pendência até a data escolhida como o Adiar da aba Pendências.
7. IF a data escolhida em Adiar pendência não está no futuro, THEN THE App SHALL encerrar a Ação com o erro "Escolha uma data no futuro.", sem mudar a Pendência.
8. IF o Livro de pendências recusa a mudança, THEN THE App SHALL encerrar a Ação com o motivo que o Livro de pendências deu.
9. WHEN a Ação Concluir pendência ou Adiar pendência termina, THE App SHALL devolver uma Fala com o título da Pendência e o que mudou.

### Requirement 9: Rotinas e Lembretes pelas Ações

**User Story:** Como dono do app, quero criar um lembrete e pausar ou retomar uma rotina pelo Atalhos e pela Siri, para não precisar abrir a aba Rotinas.

#### Acceptance Criteria

1. WHEN a Ação Pausar rotina roda, THE App SHALL pausar a Rotina como o Pausar da aba Rotinas.
2. WHEN a Ação Retomar rotina roda, THE App SHALL retomar a Rotina como o Retomar da aba Rotinas.
3. IF a Rotina já está na situação que a Ação pede, THEN THE App SHALL devolver uma Fala que diz isso, sem mudar a Rotina.
4. WHEN a Ação Criar lembrete roda, THE App SHALL criar um Lembrete que avisa uma vez, no minuto da data e da hora escolhidas, com o texto como notificação.
5. THE App SHALL usar como título do Lembrete criado por uma Ação a primeira linha do texto, cortada em 120 caracteres.
6. IF o texto do lembrete fica vazio ou passa de 1.000 caracteres, THEN THE App SHALL encerrar a Ação com o motivo da validação das Rotinas, sem criar nada.
7. IF a data do lembrete não está no futuro, THEN THE App SHALL encerrar a Ação com o erro "Esse horário já passou.", sem criar nada.
8. IF o Agendador recusa o Lembrete, THEN THE App SHALL encerrar a Ação com o motivo do Agendador, sem criar nada.
9. WHEN o Lembrete é criado, THE App SHALL devolver a Rotina criada e uma Fala com a data e a hora em que ele vai avisar.

### Requirement 10: O Agente e o Feed pelas Ações

**User Story:** Como dono do app, quero rodar, pausar e retomar o agente e atualizar o Feed pela Siri e pelo Atalhos, para controlar o app de qualquer lugar do Mac.

#### Acceptance Criteria

1. WHEN a Ação Rodar o agente agora roda, THE App SHALL fazer o mesmo que o Rodar agora do menu.
2. IF o Agente está pausado, THEN THE App SHALL encerrar a Ação Rodar o agente agora com o erro "O agente está pausado. Retome antes de rodar."
3. WHEN a Ação Pausar o agente roda, THE App SHALL pausar o Agente como o Pausar do menu.
4. WHEN a Ação Retomar o agente roda, THE App SHALL retomar o Agente como o Retomar do menu.
5. IF o Agente já está na situação que a Ação pede, THEN THE App SHALL devolver uma Fala que diz isso, sem mudar o Agente.
6. WHEN a Ação Atualizar o Feed roda, THE App SHALL pedir ao Feed uma atualização agora, como o Atualizar do Feed.
7. IF o Feed está desligado ou sem a pesquisa na internet, THEN THE App SHALL encerrar a Ação Atualizar o Feed com o motivo e o lugar dos Ajustes que resolve.
8. IF o Feed já está se atualizando, THEN THE App SHALL devolver a Fala "O Feed já está se atualizando.", sem pedir outra atualização.

### Requirement 11: O que continua só na janela

**User Story:** Como dono do app, quero que o que hoje pede o meu clique continue pedindo, para a Siri e os atalhos não virarem um caminho por fora das travas.

#### Acceptance Criteria

1. THE App SHALL deixar fora das Ações confirmar, descartar e editar Cartões.
2. THE App SHALL deixar fora das Ações responder a Pedidos de permissão.
3. THE App SHALL deixar fora das Ações apagar Assuntos, Pendências, Rotinas, a memória e a Trilha, menos o Desfazer de Criar lembrete, que apaga o Lembrete que a própria Ação criou.
4. THE App SHALL deixar fora das Ações os Logins, as conexões e os ajustes.

### Requirement 12: Desfazer o que uma Ação mudou

**User Story:** Como dono do app, quero desfazer o que uma Ação mudou quando o macOS oferece Desfazer, para corrigir um pedido que a Siri entendeu errado.

#### Acceptance Criteria

1. WHERE o Sistema oferece Desfazer depois de uma Ação, WHEN a pessoa escolhe Desfazer depois de Concluir pendência ou Adiar pendência, THE App SHALL voltar a Pendência ao que era antes da Ação, como o Desfazer da conversa.
2. IF a Pendência mudou depois da Ação, THEN THE App SHALL manter a Pendência como está ao Desfazer.
3. WHERE o Sistema oferece Desfazer depois de uma Ação, WHEN a pessoa escolhe Desfazer depois de Pausar rotina ou Retomar rotina, THE App SHALL voltar a Rotina à situação de antes da Ação.
4. WHERE o Sistema oferece Desfazer depois de uma Ação, WHEN a pessoa escolhe Desfazer depois de Criar lembrete, THE App SHALL apagar o Lembrete criado.
5. WHERE o Sistema oferece Desfazer depois de uma Ação, WHEN a pessoa escolhe Desfazer depois de Pausar o agente ou Retomar o agente, THE App SHALL voltar o Agente à situação de antes da Ação.

### Requirement 13: O Cartão da resposta

**User Story:** Como dono do app, quero ver a resposta num cartão com botões, para abrir o Assunto ou continuar a conversa sem procurar nada.

#### Acceptance Criteria

1. WHEN a resposta da Ação Perguntar ao Agente Proativo termina, THE App SHALL mostrar o Cartão da resposta com o título do Assunto, até 1.200 caracteres do começo da resposta, quantos Cartões esperam a pessoa e os botões Abrir no app e Continuar o assunto.
2. WHEN a pessoa escolhe Abrir no app no Cartão da resposta, THE App SHALL abrir o Assunto na janela principal.
3. WHEN a pessoa escolhe Continuar o assunto no Cartão da resposta, THE App SHALL pedir a próxima pergunta e rodar a Ação Perguntar ao Agente Proativo no mesmo Assunto.
4. THE App SHALL montar o Cartão da resposta só lendo o Assunto, sem mudar nada no App.
5. IF o Assunto do Cartão da resposta não existe mais, THEN THE App SHALL mostrar no Cartão da resposta "Esse assunto não existe mais.", sem os botões.
6. THE App SHALL deixar o Cartão da resposta fora da lista de Ações do Atalhos.

### Requirement 14: Atalhos do App e frases da Siri

**User Story:** Como dono do app, quero falar com a Siri em português e achar as Ações no Spotlight sem montar nada, para usar o app de qualquer lugar do Mac.

#### Acceptance Criteria

1. THE App SHALL oferecer como Atalhos do App as Ações Perguntar ao Agente Proativo, Novo assunto, Abrir o Feed, Abrir o Quadro, Ver pendências, Criar lembrete, Rodar o agente agora, Pausar o agente, Retomar o agente e Atualizar o Feed.
2. THE App SHALL escrever cada frase dos Atalhos do App em português, com o nome do App.
3. THE App SHALL deixar os títulos de Assuntos, Pendências e Rotinas fora das frases dos Atalhos do App.
4. WHEN a pessoa diz à Siri uma frase de Perguntar ao Agente Proativo sem a pergunta, THE App SHALL pedir a pergunta com "O que você quer perguntar?"
5. WHEN a pessoa diz à Siri uma frase de Criar lembrete sem o texto, THE App SHALL pedir o texto com "Do que eu devo lembrar você?"
6. WHEN a pessoa diz à Siri uma frase de Criar lembrete sem a data, THE App SHALL pedir a data com "Quando devo lembrar você?"

### Requirement 15: Busca no Spotlight

**User Story:** Como dono do app, quero achar meus Assuntos, pendências e rotinas no Spotlight, se eu ligar, para chegar a eles sem abrir o app antes.

#### Acceptance Criteria

1. WHERE o `config.json` não tem `atalhos.spotlight`, THE App SHALL deixar a Busca no Spotlight desligada.
2. WHILE a Busca no Spotlight e o Aceite das Ações estão ligados, THE App SHALL manter no índice do Spotlight cada Assunto não marcado, cada Pendência aberta ou para confirmar que não é pessoal e cada Rotina não encerrada que não leu e-mail nem agenda.
3. THE App SHALL pôr no índice do Spotlight só o título e uma linha com o tipo e a data de cada item, sem o texto das mensagens, o detalhe das Pendências e o texto das Rotinas.
4. WHILE a Busca no Spotlight está ligada, WHEN um item deixa de poder ir ao índice do Spotlight, THE App SHALL tirá-lo do índice em até 10 segundos.
5. WHILE a Busca no Spotlight está ligada, WHEN um item passa a poder ir ao índice do Spotlight ou muda o título ou a linha, THE App SHALL atualizá-lo no índice em até 10 segundos.
6. WHEN a pessoa desliga a Busca no Spotlight ou o Aceite das Ações, THE App SHALL apagar do índice do Spotlight todos os itens do App.
7. WHEN o App abre com a Busca no Spotlight ou o Aceite das Ações desligado, THE App SHALL apagar do índice do Spotlight todos os itens do App.
8. WHEN a pessoa abre um Assunto nos resultados do Spotlight, THE App SHALL abrir o Assunto na janela principal.
9. WHEN a pessoa abre uma Pendência ou uma Rotina nos resultados do Spotlight, THE App SHALL abrir a janela Ajustes na aba Pendências ou na aba Rotinas.
10. WHERE o macOS pede ao App para refazer o índice do Spotlight, THE App SHALL refazê-lo com as regras desta seção.
11. IF atualizar o índice do Spotlight falha, THEN THE App SHALL mostrar o motivo na seção Atalhos e Siri de Ajustes › Geral e tentar de novo na mudança seguinte.

### Requirement 16: Sugestões da Siri

**User Story:** Como dono do app, quero que a Siri e o Spotlight aprendam o que eu faço no app, se eu ligar, para eles sugerirem as Ações certas na hora certa.

#### Acceptance Criteria

1. WHERE o `config.json` não tem `atalhos.sugestoes`, THE App SHALL deixar as Sugestões da Siri desligadas.
2. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa abre na janela um Assunto não marcado, THE App SHALL fazer a Doação da Ação Abrir assunto com esse Assunto.
3. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa abre o Feed ou o Quadro na janela, THE App SHALL fazer a Doação da Ação Abrir o Feed ou Abrir o Quadro.
4. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa começa um Novo assunto na janela, THE App SHALL fazer a Doação da Ação Novo assunto.
5. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa conclui ou adia na aba Pendências uma Pendência que não é pessoal, THE App SHALL fazer a Doação da Ação Concluir pendência ou Adiar pendência com essa Pendência.
6. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa pausa ou retoma na aba Rotinas uma Rotina que não leu e-mail nem agenda, THE App SHALL fazer a Doação da Ação Pausar rotina ou Retomar rotina com essa Rotina.
7. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa roda, pausa ou retoma o Agente no menu, THE App SHALL fazer a Doação da Ação que faz o mesmo.
8. WHILE as Sugestões da Siri e o Aceite das Ações estão ligados, WHEN a pessoa atualiza o Feed na janela, THE App SHALL fazer a Doação da Ação Atualizar o Feed.
9. THE App SHALL fazer cada Doação só depois de a ação da pessoa dar certo.
10. THE App SHALL deixar o texto das mensagens e dos Lembretes fora das Doações.
11. WHEN um Assunto fica marcado ou é apagado, THE App SHALL apagar as Doações que citam esse Assunto.
12. WHEN uma Pendência vira pessoal, é concluída ou é descartada, THE App SHALL apagar as Doações que citam essa Pendência.
13. WHEN uma Rotina é apagada ou passa a ter lido e-mail ou agenda, THE App SHALL apagar as Doações que citam essa Rotina.
14. WHEN a pessoa desliga as Sugestões da Siri ou o Aceite das Ações, THE App SHALL apagar todas as Doações do App.
15. IF uma Doação falha, THEN THE App SHALL seguir sem avisar a pessoa.

### Requirement 17: A Siri do macOS 27 entende a tela

**User Story:** Como dono do app, quero pedir à Siri algo sobre "este assunto" ou "esta pendência" com a janela aberta, para ela saber do que eu estou falando.

#### Acceptance Criteria

1. WHILE o Aceite das Ações está ligado, THE App SHALL pôr a Anotação de tela do Assunto no cabeçalho de cada Assunto não marcado da janela principal.
2. WHILE o Aceite das Ações está ligado, THE App SHALL pôr a Anotação de tela da Pendência em cada linha da aba Pendências com uma Pendência que não é pessoal.
3. THE App SHALL deixar sem Anotação de tela os cabeçalhos de Assuntos marcados e as linhas de Pendências pessoais.

### Requirement 18: A seção Atalhos e Siri

**User Story:** Como dono do app, quero ligar e desligar as Ações, o Spotlight e as sugestões num lugar só, para decidir o que o macOS fica sabendo do app.

#### Acceptance Criteria

1. THE App SHALL mostrar na seção Atalhos e Siri de Ajustes › Geral os botões Aceitar Ações do Atalhos, da Siri e do Spotlight, Mostrar no Spotlight e Sugestões da Siri, cada um com uma frase sobre o que faz.
2. WHEN a pessoa muda um botão da seção Atalhos e Siri, THE App SHALL gravar a escolha no bloco `atalhos` do `config.json`, sem mudar os outros campos do arquivo.
3. WHEN a pessoa muda um botão da seção Atalhos e Siri, THE App SHALL aplicar a escolha sem reabrir o App.
4. WHILE o Aceite das Ações está desligado, THE App SHALL mostrar Mostrar no Spotlight e Sugestões da Siri desligados e sem poder mudar.
5. IF o bloco `atalhos` do `config.json` tem um valor que não é verdadeiro nem falso, THEN THE App SHALL usar o padrão daquele botão e dizer na seção Atalhos e Siri qual campo não vale.

### Requirement 19: As Ações na Trilha

**User Story:** Como dono do app, quero ver na Trilha cada Ação que rodou, para saber o que veio do Atalhos, da Siri ou do Spotlight e o que o app fez com isso.

#### Acceptance Criteria

1. WHEN uma Ação termina, THE Ponte das Ações SHALL entregar à Trilha um Passo `pessoa.acao` com a Origem atalho, o nome da Ação, o resultado (feita, recusada ou falhou), o motivo quando ela não foi feita e a duração.
2. WHEN uma Ação age sobre um Assunto, THE Ponte das Ações SHALL pôr o Assunto no Rastro do Passo.
3. WHEN o Atendente recebe uma Mensagem pelos Atalhos, THE Atendente SHALL entregar o Passo `pessoa.mensagem` com o Campo `via` igual a `atalhos`.

### Requirement 20: O Guia

**User Story:** Como dono do app, quero que o guia explique as Ações e o que vai para a Apple, para usar e desligar cada parte sabendo o que acontece.

#### Acceptance Criteria

1. THE Guia SHALL ter a página Atalhos, Siri e Spotlight, com cada Ação, as frases dos Atalhos do App, os três botões da seção Atalhos e Siri, o que continua só na janela e o que fazer quando as Ações não aparecem.
2. THE Guia SHALL listar em O que vai para fora o que a Apple recebe pelas Ações, pela Busca no Spotlight, pelas Sugestões da Siri e pelas Anotações de tela.
3. THE Guia SHALL dizer em Conversar que uma Mensagem pelos Atalhos não conta como pedido da pessoa.
4. THE Guia SHALL dizer em Desenvolvimento como o empacotar.sh gera os Metadados das Ações.
5. THE README SHALL mostrar Atalhos e Siri na tabela O que ele faz, com o link para a página Atalhos, Siri e Spotlight do Guia.
