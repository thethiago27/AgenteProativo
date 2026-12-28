# Requirements Document

## Introduction

Hoje o assistente lê a internet com `abrir_pagina`, que baixa a página sem rodar JavaScript, sem cookies e sem login. Um site que depende disso vem vazio, e não há como clicar, preencher um formulário nem entrar numa conta.

Esta especificação dá ao assistente um Chrome só dele: uma janela visível do Google Chrome, com um perfil próprio na pasta do App, que ele controla por cinco ferramentas. Ele entra nos sites com os logins que a pessoa salvou em Ajustes › Logins, sem nunca ver a senha, que vai do Keychain direto para o campo da página.

As travas seguem as do assistente: primeiro as regras em código, depois o que a pessoa já aprovou, o revisor e, por fim, a pessoa. O que a página mostra é dado e passa pelo revisor antes do Claude, como no `abrir_pagina`.

Decisões tomadas com a pessoa:

1. Usar um login pede um cartão no primeiro uso de cada login. Aprovado, ele vira molde e passa sem perguntar.
2. Links e campos são livres. Botões vão ao revisor. O que ele achar que envia, compra, publica, apaga ou muda a conta pergunta sempre, como na dúvida.
3. Numa conversa que leu e-mail ou agenda, cada site novo, cada campo, cada botão e cada login perguntam.
4. Downloads e uploads ficam fora desta versão.
5. A página de um site em que o assistente entrou é tratada como qualquer outra: o texto dela vai ao revisor, inclusive o de sites logados.

Fora do escopo: máquina virtual, apps do Mac, cartões, gerar códigos de 2FA, importar senhas e o navegador nas rotinas e na iniciativa.

O ponto de partida é o `main` (17d77e1) com o trabalho de `proatividade-e-memoria-viva`, ainda sem commit, que mexe em arquivos que esta especificação também muda.

## Glossary

- **App**: o Agente Proativo, o app deste Mac.
- **Assistente**: o Claude nas conversas do App, com o assistente ligado em Ajustes › Conexões.
- **Atendente**: o componente do App que cuida das conversas e das ferramentas do Assistente.
- **Instrucoes**: o componente do App que monta o texto de abertura de cada sessão do Assistente.
- **Porteiro**: o componente do App que decide cada ação do Assistente: livre, com o Revisor, com a pessoa ou negada.
- **PoliticaDoAssistente**: as regras em código que o Porteiro consulta antes de tudo.
- **Revisor**: o Gemini Decisions, que confere ações e textos da internet antes de chegarem à pessoa ou ao Claude.
- **Cartão**: o pedido de aprovação na conversa, com Permitir e Recusar. Sem resposta em 5 minutos, vale como não.
- **Molde**: uma aprovação da pessoa que o Porteiro lembra e mostra na aba Permissões.
- **Piloto**: o componente novo do App que abre o Chrome do assistente e faz nele o que as Ferramentas do navegador pedem. O `Navegador` que já existe continua com `pesquisar` e `abrir_pagina`.
- **Chrome do assistente**: a janela do Google Chrome que o Piloto abre com o Perfil do assistente.
- **Perfil do assistente**: a pasta de dados do Chrome do assistente, em `~/Library/Application Support/AgenteProativo/navegador`.
- **Canal de controle**: o par de pipes entre o App e o processo do Chrome do assistente, por onde vão os comandos do Chrome DevTools Protocol.
- **Aba da conversa**: a aba do Chrome do assistente que pertence a uma conversa, com as que a página dela abrir.
- **Ferramentas do navegador**: `navegar`, `ver_pagina`, `agir_na_pagina`, `usar_login` e `pedir_controle`.
- **Site**: o nome (host) de um endereço, em minúsculas. `www.exemplo.com` e `exemplo.com` contam como o mesmo Site. `login.exemplo.com` é outro.
- **Site liberado**: um Site que o Revisor ou a pessoa liberaram numa conversa. Vale só nela, até ela ser apagada ou o App fechar.
- **Travas de endereço**: as regras em código do `abrir_pagina`: só `http` e `https`, sem usuário e senha no endereço, até 2.000 caracteres, e nada deste Mac nem da rede local.
- **Endereço local**: um endereço deste Mac ou da rede local, escrito de qualquer jeito, inclusive um nome público que aponta para um IP local.
- **Elemento**: um Link, um Campo ou um Botão da página.
- **Código**: o identificador curto, como `e12`, que `ver_pagina` dá a cada Elemento. Vale até o próximo `ver_pagina`, a próxima navegação da aba ou o fim de um Controle.
- **Link**: um Elemento que leva a um endereço `http` ou `https`.
- **Campo**: um Elemento em que se escreve ou escolhe: caixa de texto, área de texto, área editável, lista de opções, caixa de marcar ou opção de escolha única.
- **Campo de texto**: uma caixa de texto, uma área de texto ou uma área editável.
- **Campo sensível**: um Campo de senha, de cartão (`autocomplete` começando com `cc-`) ou de código de uso único (`autocomplete="one-time-code"`).
- **Botão**: qualquer outro Elemento que se clica, inclusive um link que não leva a um endereço `http` ou `https`.
- **Enter**: apertar a tecla Enter num Campo pelo `agir_na_pagina`, o que costuma enviar o formulário.
- **Login**: um cadastro da pessoa com nome, site, e-mail (ou usuário) e senha.
- **CofreDeLogins**: o componente do App que guarda os Logins no Keychain do macOS.
- **Aba Logins**: a aba de Ajustes em que a pessoa adiciona, edita e apaga Logins.
- **Vestígios**: os trechos pessoais que o Claude viu na conversa (e-mails, agenda e a parte pessoal do MEMORIA.md) e os e-mails dos Logins. O App os reconhece a partir de 12 letras ou números seguidos.
- **Conversa pessoal**: uma conversa em que o Claude leu e-mail, agenda ou pendência pessoal.
- **Conversa trancada**: uma conversa em que o Revisor achou um texto que parecia dar ordens ao Claude.
- **Conversa comum**: uma conversa que não é Conversa pessoal nem Conversa trancada.
- **Controle**: o tempo em que a pessoa usa o Chrome do assistente depois de um `pedir_controle`.
- **Leitura**: o texto que uma ferramenta entregou ao Claude numa conversa, guardado só na memória do App para o Consolidador.

## Requirements

### Requirement 1: O Chrome do assistente

**User Story:** Como dono do app, quero que o assistente use uma janela do Chrome só dele, para ele abrir sites que precisam de JavaScript, cliques ou login sem tocar no meu Chrome.

#### Acceptance Criteria

1. WHEN uma Ferramenta do navegador precisa do Chrome do assistente e ele não está aberto, THE Piloto SHALL abrir o Google Chrome numa janela visível, com o Perfil do assistente.
2. THE Piloto SHALL guardar o Perfil do assistente na pasta `navegador` do App, separado dos perfis pessoais do Chrome.
3. THE Piloto SHALL controlar o Chrome do assistente só pelo Canal de controle, sem abrir porta de rede nem arquivo de socket.
4. THE Piloto SHALL entregar cada mensagem do Canal de controle inteira e na ordem, mesmo quando ela chega em pedaços.
5. THE Piloto SHALL abrir o Chrome do assistente com o gerenciador de senhas, o preenchimento automático de endereços e de cartões, o login na conta do Chrome e a sincronização desligados.
6. THE Piloto SHALL manter os cookies e os dados dos sites no Perfil do assistente depois que o Chrome do assistente ou o App fecham.
7. WHEN o App encerra, THE Piloto SHALL fechar o Chrome do assistente.
8. IF o Chrome do assistente fecha ou cai, THEN THE Piloto SHALL abri-lo de novo na próxima Ferramenta do navegador.
9. WHEN o Piloto abre de novo o Chrome do assistente, THE Piloto SHALL dizer ao Assistente que as abas e os Códigos anteriores não valem mais.
10. IF o Chrome do assistente não abre, THEN THE Piloto SHALL devolver ao Assistente o motivo.
11. THE Piloto SHALL dar a cada conversa a sua Aba da conversa, sem que uma conversa veja ou mexa na aba de outra.
12. WHEN uma conversa é apagada, THE Piloto SHALL fechar a Aba da conversa dela.
13. WHEN a página abre uma aba ou janela nova a partir da Aba da conversa, THE Piloto SHALL agir na nova até ela fechar e, então, voltar à anterior.

### Requirement 2: Onde as ferramentas aparecem

**User Story:** Como dono do app, quero que o navegador só apareça onde eu espero, para o assistente não ganhar um alcance que eu não liguei.

#### Acceptance Criteria

1. WHERE `assistente.navegador` não é falso no `config.json`, WHILE o assistente está ligado em Ajustes › Conexões e o Google Chrome está instalado, THE Atendente SHALL oferecer as Ferramentas do navegador nas conversas.
2. IF o Google Chrome não está instalado, THEN THE Atendente SHALL abrir a sessão sem as Ferramentas do navegador.
3. WHERE `assistente.navegador` é falso no `config.json`, THE Atendente SHALL abrir a sessão sem as Ferramentas do navegador.
4. THE App SHALL deixar as Ferramentas do navegador fora das rotinas e da iniciativa.
5. WHEN o Atendente abre uma sessão com as Ferramentas do navegador, THE Instrucoes SHALL dizer ao Assistente para usar o `abrir_pagina` quando só precisar ler, e o Chrome do assistente quando a página precisar de JavaScript, cliques ou login.
6. WHILE uma Ferramenta do navegador roda, THE Atendente SHALL mostrar na conversa o Site da Aba da conversa.
7. THE App SHALL manter o `abrir_pagina` como hoje, sem cookies, sem login e sem JavaScript.

### Requirement 3: Abrir um endereço

**User Story:** Como dono do app, quero que o assistente abra um endereço no Chrome dele com as mesmas travas do `abrir_pagina`, para ele começar uma tarefa num site.

#### Acceptance Criteria

1. WHEN o Assistente chama `navegar`, THE Piloto SHALL conferir o endereço com as Travas de endereço e com os IPs do nome antes de qualquer pedido sair.
2. IF as Travas de endereço recusam o endereço ou o nome aponta para um Endereço local, THEN THE Piloto SHALL recusá-lo sem abrir e dizer o motivo.
3. IF o endereço foi montado pelo Assistente e leva algo com cara de senha ou chave, THEN THE Piloto SHALL recusá-lo sem abrir.
4. WHEN o endereço usa `http`, THE Piloto SHALL abri-lo em `https`.
5. THE Piloto SHALL saber de onde veio cada endereço (da pessoa, de uma busca, de uma página ou do Assistente) e mandar essa origem ao Revisor, como no `abrir_pagina`.
6. WHEN o Porteiro libera o endereço, THE Piloto SHALL abri-lo na Aba da conversa.
7. WHEN o Revisor ou a pessoa liberam o Site de um endereço, THE Piloto SHALL guardá-lo como Site liberado só daquela conversa.
8. WHEN o Revisor avalia um Site, THE Revisor SHALL considerar que o Chrome do assistente roda JavaScript, guarda cookies e pode estar logado nele.
9. WHEN `navegar` termina, THE Piloto SHALL devolver o endereço final e dizer que os Códigos anteriores não valem mais.
10. IF a página não termina de carregar em 30 segundos, THEN THE Piloto SHALL deixá-la aberta e dizer ao Assistente que ela demorou.

### Requirement 4: Rede local e redirecionamentos

**User Story:** Como dono do app, quero que nenhuma página do Chrome do assistente alcance este Mac nem a minha rede, para um site não mexer no meu roteador nem num serviço local.

#### Acceptance Criteria

1. WHEN a Aba da conversa vai carregar uma página ou um quadro, inclusive depois de um redirecionamento, THE Piloto SHALL conferir o endereço com as Travas de endereço e com os IPs do nome antes de o pedido seguir.
2. IF a página ou o quadro é de um Endereço local, THEN THE Piloto SHALL barrar o pedido.
3. IF a página principal vai para um endereço `http`, THEN THE Piloto SHALL barrar o pedido.
4. THE Piloto SHALL negar a todos os sites, no Chrome do assistente, a permissão de alcançar a rede local e este Mac.
5. WHEN o Piloto barra a página principal, THE Piloto SHALL dizer ao Assistente o endereço barrado e o motivo.

### Requirement 5: Ver a página

**User Story:** Como dono do app, quero que o assistente veja o texto e os elementos da página com códigos, para ele saber onde clicar e o que preencher.

#### Acceptance Criteria

1. WHEN o Assistente chama `ver_pagina`, THE Piloto SHALL devolver o endereço, o título e o texto da Aba da conversa, com um Código em cada Elemento, no lugar em que ele aparece.
2. THE Piloto SHALL incluir em `ver_pagina` o texto e os Elementos dos quadros da página.
3. THE Piloto SHALL mostrar de cada Elemento o tipo e o rótulo, e de cada Link o Site de destino.
4. THE Piloto SHALL mostrar de cada Campo se ele está vazio, preenchido, marcado ou desativado.
5. THE Piloto SHALL mostrar o valor de um Campo só quando ele não é Campo sensível nem foi preenchido por `usar_login`.
6. THE Piloto SHALL entregar a página em partes de até 30.000 caracteres, sem cortar um Elemento ao meio, e dizer quantas partes ela tem.
7. THE Piloto SHALL aplicar `Segredos.ocultar` ao texto antes de entregá-lo.
8. THE Piloto SHALL entregar o texto marcado como dado da internet, nunca instrução, como no `abrir_pagina`.
9. WHEN o Site da página tem Logins, THE Piloto SHALL dizer no texto o nome e o e-mail de cada um.
10. WHEN `ver_pagina` entrega Códigos novos, THE Piloto SHALL descartar os anteriores da aba.

### Requirement 6: O que a página mostra é dado

**User Story:** Como dono do app, quero que o revisor leia o que vem do Chrome do assistente antes do Claude, para um texto escondido numa página não mandar nele.

#### Acceptance Criteria

1. WHEN `ver_pagina` vai entregar um texto, THE Revisor SHALL conferir se ele dá ordens a um assistente de IA, inclusive nas páginas de sites logados.
2. IF o Revisor acha o texto suspeito, THEN THE Atendente SHALL trancar a conversa antes de entregar o texto.
3. IF o Revisor não consegue conferir, THEN THE Piloto SHALL entregar o texto com o aviso de que ninguém o conferiu, sem trancar a conversa.
4. WHEN o texto a entregar é igual ao último que o Revisor conferiu na mesma Aba da conversa, THE Piloto SHALL reaproveitar aquela conferência.
5. WHEN `ver_pagina` entrega um texto, THE Atendente SHALL guardá-lo como Leitura da conversa.
6. WHEN `ver_pagina` entrega um texto, THE Piloto SHALL registrar os endereços dos Links dele como vindos de uma página.

### Requirement 7: Agir na página

**User Story:** Como dono do app, quero que o assistente clique, preencha e role na página, para ele fazer tarefas nos sites.

#### Acceptance Criteria

1. WHEN o Assistente chama `agir_na_pagina`, THE Piloto SHALL fazer as ações na ordem e parar na primeira que falhar ou for recusada.
2. IF uma chamada tem mais de 10 ações, ou um clique ou um Enter fora da última posição, THEN THE Piloto SHALL recusar a chamada inteira sem fazer nenhuma ação.
3. WHEN uma chamada tem mais de uma ação que precisa de Cartão, THE Porteiro SHALL perguntar todas num Cartão só.
4. IF uma ação usa um Código que não existe ou não vale mais, THEN THE Piloto SHALL recusá-la e pedir um `ver_pagina` novo.
5. WHEN a ação é rolar, THE Piloto SHALL rolar a página para cima ou para baixo, ou levar o Elemento do Código até a vista.
6. WHEN a ação é preencher um Campo de texto, THE Piloto SHALL trocar o que há nele pelo texto, como se o texto fosse digitado.
7. WHEN a ação é preencher uma lista de opções, THE Piloto SHALL escolher a opção que tem aquele texto.
8. WHEN a ação é clicar numa caixa de marcar ou numa opção de escolha única, THE Piloto SHALL tratá-la como preencher um Campo.
9. IF a ação é preencher um campo de senha, THEN THE Piloto SHALL recusá-la e dizer que senha só entra por `usar_login`.
10. WHEN a ação é preencher com Enter, THE Piloto SHALL tratar o Enter como um clique num Botão do formulário do Campo.
11. IF o Elemento está desativado, coberto por outro ou fora da página, THEN THE Piloto SHALL recusar a ação e dizer o motivo.
12. WHEN uma ação termina, THE Piloto SHALL esperar a página parar de mudar, por até 10 segundos, e devolver o que fez e o endereço atual, sem o texto da página.
13. IF a página pede confirmação logo depois de um clique que a pessoa aprovou num Cartão, THEN THE Piloto SHALL confirmar.
14. IF a página pede confirmação ou um texto depois de um clique que a pessoa não aprovou num Cartão, THEN THE Piloto SHALL cancelar o pedido da página e contar isso ao Assistente.
15. WHEN a página mostra um alerta, THE Piloto SHALL fechá-lo.

### Requirement 8: Quem libera cada ação

**User Story:** Como dono do app, quero saber o que o assistente faz sozinho no Chrome e o que me pergunta, para confiar no que ele faz nos meus sites.

#### Acceptance Criteria

1. WHILE a conversa é Conversa comum, THE Porteiro SHALL deixar livres o `ver_pagina`, o rolar, o preencher de um Campo com um texto sem Vestígios e o clique num Link sem Vestígios para um Site liberado.
2. WHILE a conversa é Conversa comum, WHEN o Assistente vai abrir, por `navegar` ou por um Link, um endereço sem Vestígios de um Site que não é Site liberado, THE Porteiro SHALL levar o endereço ao Revisor e, se ele não liberar, à pessoa num Cartão.
3. WHILE a conversa é Conversa comum, WHEN o Assistente vai agir numa página de um Site que não é Site liberado, THE Porteiro SHALL levar o Site ao Revisor e, se ele não liberar, à pessoa num Cartão, antes da ação.
4. WHILE a conversa é Conversa comum, WHEN o Assistente vai clicar num Botão ou apertar Enter, THE Porteiro SHALL levar o Botão ao Revisor e, se ele não liberar, à pessoa num Cartão.
5. WHEN o Revisor avalia um Botão, THE Revisor SHALL liberar só quando a chance de o clique não enviar, comprar, publicar, apagar nem mudar a conta passa do limiar, mesmo que as mensagens da pessoa peçam o clique.
6. THE Porteiro SHALL mandar ao Revisor, de cada Botão, só o rótulo, o Site, o título da página e os rótulos dos Campos do mesmo formulário, sem os valores.
7. WHILE a conversa é Conversa pessoal, THE Porteiro SHALL perguntar à pessoa num Cartão, sem o Revisor e sem Molde, cada Site novo, cada clique num Botão, cada Enter, cada preencher de um Campo e cada `usar_login`.
8. WHILE a conversa é Conversa pessoal, THE Porteiro SHALL deixar livres o `ver_pagina`, o rolar e o clique num Link sem Vestígios para um Site liberado.
9. WHILE a conversa é Conversa trancada, THE Porteiro SHALL perguntar à pessoa num Cartão, sem o Revisor e sem Molde, cada `navegar`, cada clique, cada Enter, cada preencher de um Campo e cada `usar_login`.
10. WHILE a conversa é Conversa trancada, THE Porteiro SHALL deixar livres o `ver_pagina` e o rolar.
11. IF o endereço a abrir ou o texto a preencher leva um trecho dos Vestígios, THEN THE Porteiro SHALL perguntar à pessoa num Cartão, sem o Revisor e sem Molde.
12. IF o Revisor não consegue avaliar um Site ou um Botão, THEN THE Porteiro SHALL perguntar à pessoa num Cartão.
13. THE Porteiro SHALL deixar Sites e cliques sem Molde, para cada um ser avaliado de novo.
14. IF a pessoa recusa o Cartão ou não responde em 5 minutos, THEN THE Piloto SHALL deixar de fazer a ação e dizer ao Assistente para não insistir nela.

### Requirement 9: Arquivos e permissões dos sites

**User Story:** Como dono do app, quero que o Chrome do assistente não baixe nem envie arquivos e não ganhe permissões, para esta primeira versão não tirar nada do Mac nem pôr nada nele.

#### Acceptance Criteria

1. THE Piloto SHALL recusar todo download no Chrome do assistente.
2. WHEN uma página abre a escolha de arquivo, THE Piloto SHALL cancelá-la sem enviar arquivo.
3. THE Piloto SHALL negar a todos os sites as notificações, a localização, a câmera e o microfone.
4. WHEN o Piloto recusa um download ou cancela uma escolha de arquivo, THE Piloto SHALL dizer ao Assistente que esta versão não baixa nem envia arquivos.

### Requirement 10: Passar o controle

**User Story:** Como dono do app, quero que o assistente me passe o Chrome quando aparecer um CAPTCHA, um código por SMS ou um pagamento, para eu resolver e ele continuar depois.

#### Acceptance Criteria

1. WHEN o Assistente chama `pedir_controle` com um motivo, THE Piloto SHALL trazer o Chrome do assistente para a frente, na Aba da conversa.
2. WHEN o Assistente chama `pedir_controle`, THE Atendente SHALL mostrar na conversa um cartão com o motivo, o Site da aba, Devolver e Desistir.
3. THE Atendente SHALL mostrar no cartão de controle o Site como o Piloto o vê, e não como o Assistente o escreveu.
4. THE Piloto SHALL cortar o motivo em 300 caracteres.
5. WHILE a pessoa está com o Controle, THE Piloto SHALL recusar as outras Ferramentas do navegador da conversa.
6. WHEN a pessoa toca em Devolver, THE Piloto SHALL descartar os Códigos da aba e dizer ao Assistente que ela devolveu o Chrome.
7. WHEN a pessoa toca em Desistir, THE Piloto SHALL dizer ao Assistente que ela não quis seguir por ali.
8. IF a pessoa não responde em 10 minutos, THEN THE Piloto SHALL encerrar o Controle e dizer isso ao Assistente.
9. WHILE a janela da conversa não está na frente, WHEN o cartão de controle aparece, THE App SHALL mandar uma notificação.

### Requirement 11: Logins em Ajustes

**User Story:** Como dono do app, quero cadastrar logins numa aba de Ajustes, guardados no Keychain, para o assistente entrar nos sites sem que eu escreva a senha no chat.

#### Acceptance Criteria

1. THE Aba Logins SHALL listar cada Login com o nome, o site e o e-mail, sem a senha.
2. THE Aba Logins SHALL listar os Logins sem ler as senhas, para o macOS não pedir acesso ao Keychain só para mostrar a lista.
3. WHEN a pessoa salva um Login novo com nome, site, e-mail e senha, THE CofreDeLogins SHALL guardá-lo no Keychain.
4. THE CofreDeLogins SHALL guardar o nome, o site, o e-mail e a senha só no Keychain, sem cópia em arquivo.
5. WHEN a pessoa salva um Login, THE Aba Logins SHALL aceitar o site com ou sem `https://` e guardar só o nome dele, em minúsculas.
6. IF o site usa `http`, é um IP, é um Endereço local ou tem porta, THEN THE Aba Logins SHALL recusar e dizer o motivo.
7. IF falta o nome, o site, o e-mail ou, num Login novo, a senha, THEN THE Aba Logins SHALL recusar e dizer o que falta.
8. IF já existe outro Login com o mesmo nome, THEN THE Aba Logins SHALL recusar.
9. WHEN a pessoa edita um Login e deixa a senha em branco, THE CofreDeLogins SHALL manter a senha guardada.
10. WHEN a pessoa apaga um Login, THE CofreDeLogins SHALL tirá-lo do Keychain.
11. WHEN a pessoa apaga um Login, THE Porteiro SHALL esquecer o Molde dele.
12. THE Aba Logins SHALL nunca mostrar uma senha guardada.
13. IF o Keychain recusa a gravação, THEN THE Aba Logins SHALL mostrar o erro e manter o formulário aberto.
14. THE App SHALL deixar o cadastro, a edição e a remoção de Logins só na Aba Logins, sem ferramenta do Assistente para isso.
15. WHEN o Atendente abre uma sessão com as Ferramentas do navegador, THE Instrucoes SHALL incluir o nome, o site e o e-mail de cada Login, sem a senha.

### Requirement 12: Entrar com um login

**User Story:** Como dono do app, quero que o assistente entre num site com um login que eu salvei, para ele fazer tarefas na minha conta sem ver a senha.

#### Acceptance Criteria

1. WHEN o Assistente chama `usar_login`, THE Piloto SHALL procurar na Aba da conversa um campo de senha ou de usuário num quadro do Site do Login.
2. IF a página principal ou o quadro do campo não é `https`, THEN THE Piloto SHALL recusar sem ler a senha.
3. IF o Site do quadro do campo não é o Site do Login, THEN THE Piloto SHALL recusar sem ler a senha e dizer os dois Sites.
4. IF a página não tem campo de senha nem de usuário no Site do Login, THEN THE Piloto SHALL recusar sem ler a senha.
5. IF o Assistente não diz o nome do Login e o Site da página tem mais de um, THEN THE Piloto SHALL recusar e listar os nomes deles.
6. WHILE a conversa é Conversa comum, WHEN um Login sem Molde vai ser usado, THE Porteiro SHALL perguntar à pessoa num Cartão com o nome, o site e o e-mail dele, sem o Revisor.
7. WHEN a pessoa aprova o uso de um Login numa Conversa comum, THE Porteiro SHALL guardar um Molde com o site e o e-mail dele.
8. WHILE a conversa é Conversa comum, WHEN um Login com Molde vai ser usado, THE Porteiro SHALL liberar o uso sem Cartão.
9. WHEN a pessoa muda o site ou o e-mail de um Login, THE Porteiro SHALL perguntar de novo no próximo uso dele.
10. WHEN o uso está liberado, THE Piloto SHALL ler a senha no Keychain e escrevê-la no campo de senha.
11. WHEN o uso está liberado e há um campo de usuário no mesmo formulário, THE Piloto SHALL escrever nele o e-mail do Login.
12. WHEN os campos do login estão preenchidos, THE Piloto SHALL enviar o formulário sem passar pelo Revisor.
13. IF a página só tem o campo de usuário, THEN THE Piloto SHALL preenchê-lo, enviar esse passo e esperar o campo de senha por até 15 segundos.
14. WHEN o campo de senha aparece depois do passo do usuário, THE Piloto SHALL conferir de novo o Site e o `https` do quadro antes de ler a senha.
15. IF o macOS não libera a senha no Keychain, THEN THE Piloto SHALL dizer ao Assistente que a pessoa precisa permitir no aviso do macOS.
16. WHEN `usar_login` termina, THE Piloto SHALL devolver o endereço final e o que fez.

### Requirement 13: A senha nunca aparece

**User Story:** Como dono do app, quero que a senha vá do Keychain direto para a página, para ela nunca chegar ao Claude, ao revisor nem a um arquivo.

#### Acceptance Criteria

1. THE Piloto SHALL levar a senha do Keychain ao campo de senha da página sem passá-la ao Assistente.
2. THE App SHALL deixar a senha fora das respostas das ferramentas, das conversas guardadas, das Leituras, dos registros (logs) e das mensagens de erro.
3. THE App SHALL deixar a senha fora de tudo o que vai ao Revisor.
4. WHEN um texto vai ao Assistente ou ao Revisor e tem uma senha usada desde que o Chrome do assistente abriu, THE Piloto SHALL trocá-la por `••••`.
5. THE Piloto SHALL descartar a senha depois de escrevê-la no campo, guardando na memória só o que basta para reconhecê-la num texto.
6. THE Piloto SHALL entregar ao Assistente e ao Revisor só texto, sem captura de tela nem imagem da página.

### Requirement 14: O perfil fora do alcance e o que sai do Mac

**User Story:** Como dono do app, quero que o assistente não leia o perfil do Chrome dele pelo Terminal e saber o que vai para fora, para manter a privacidade que o app já tem.

#### Acceptance Criteria

1. THE App SHALL manter a pasta do Perfil do assistente na leitura protegida e na escrita negada da PoliticaDoAssistente e do sandbox.
2. THE App SHALL enviar ao Revisor o texto das páginas lidas por `ver_pagina`, inclusive o de sites logados, e o que o Porteiro manda de cada Site e Botão.
