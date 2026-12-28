# Implementation Plan

## Overview

Dá ao assistente um Chrome só dele, controlado pelo pipe do CDP, com cinco ferramentas e os logins no Keychain. As tarefas seguem as camadas do `Package.swift` (Domínio → Aplicação → Infra → App). As subtarefas com `*` são opcionais: propriedades e testes extras. As propriedades usam `verificarPropriedade`, com RNG semeado e pelo menos 100 iterações.

Antes de começar: o `main` tem trabalho sem commit (`proatividade-e-memoria-viva`) em arquivos que este plano também muda, como `Atendente.swift`, `ServidorDoChat.swift`, `Configuracao.swift`, `Instrucoes.swift`, `Portas.swift`, `Chat.swift` e `Painel.swift`. Feche esse trabalho primeiro, para não haver conflito.

## Tasks

- [x] 1. Ações, vereditos e moldes do navegador
  - [x] 1.1 Estender `Acao` e a `PoliticaDoAssistente`
    - Em `Sources/Dominio/Politica.swift`: os casos `navegar(endereco:origem:siteNovo:)`, `clicar(BotaoNaPagina)`, `preencher(site:campo:texto:)` e `usarLogin(nome:site:email:)`, com `assinatura` e `descricao`. `BotaoNaPagina` com rótulo, Site, título, rótulos do formulário e `enter`, nos limites do design.
    - Em `PoliticaDoAssistente`: os vereditos `livreSemDesconfianca` e `perguntarUmaVez`, a avaliação da tabela do design, `paraORevisor` e `alvos` dos casos novos.
    - `PoliticaDeAutonomia.avaliar` nega os quatro casos. `Molde.de` devolve `entrar em <site> como <e-mail>` para `usarLogin` e nada para `navegar` e `clicar`.
    - _Requirements: 3.8, 8.1, 8.2, 8.4, 8.13, 12.6, 12.7, 12.9_
  - [ ]* 1.2 Property 16: o molde do login depende do site e do e-mail
    - _Requirements: 12.7, 12.9_

- [x] 2. Site, Login, Senha e Tarja
  - [x] 2.1 Criar `Sites.swift`, `Login.swift`, `Senha.swift` e `Tarja.swift` em `Sources/Dominio`
    - `Site.normalizado` e `Site.mesmo`, com `www.` opcional.
    - `Login` (Codable), `Login.site(de:)` com as recusas de http, IP, porta, usuário e Endereço local, `Login.validar` (campos faltando, nome repetido, senha obrigatória no novo) e `atende(_:)`. `MetadadosDoLogin` em JSON, sem senha.
    - `Senha`, que se imprime e se reflete como `••••` e só se lê por `usar`.
    - `Tarja` com resumo por `Hasher`, janelas por comprimento em escalares NFC, `lembrar` e `tarjar`, sem guardar o texto.
    - _Requirements: 11.4, 11.5, 11.6, 11.7, 11.8, 12.3, 13.4, 13.5_
  - [ ]* 2.2 Property 13: os metadados do Login vão e voltam iguais
    - _Requirements: 11.4_
  - [ ]* 2.3 Property 14: o site do Login fica normalizado e seguro
    - _Requirements: 11.5, 11.6_
  - [ ]* 2.4 Property 18: a Tarja tapa toda senha e só ela
    - _Requirements: 13.4_

- [x] 3. Retrato da página, lote de ações e conferências puras
  - [x] 3.1 Criar `Sources/Dominio/RetratoDaPagina.swift`
    - `AlvoNaPagina` (opaco: sessão do quadro e `backendNodeId`), `TipoDeCampo`, `TipoDeElemento`, `ElementoDaPagina`, `RetratoDaPagina` e `ElementoBruto`.
    - `Classificacao.de`, com as regras de Campo sensível, Campo, Link e Botão.
    - `ApresentacaoDaPagina`: Códigos `e1`…, uma linha por Elemento, valor só em Campo não sensível e não preenchido por login, partes de até 30.000 caracteres cortadas entre linhas, com "Parte N de M", e o mapa de Código para Elemento.
    - _Requirements: 5.1, 5.3, 5.4, 5.5, 5.6, 7.8, 7.9_
  - [x] 3.2 Criar `AcaoNaPagina`, `LoteDeAcoes` e `ConferenciaDeDocumento`, e estender `Vestigios`
    - `LoteDeAcoes.validar`: até 10 ações, no máximo um clique ou Enter, só no fim.
    - `ConferenciaDeDocumento.decidir(endereco:ips:principal:)` com as Travas de `EnderecoDaWeb`, `EnderecoDaWeb.redeLocal` e o `http` da página principal.
    - `Vestigios.aparecem(emTexto:)`.
    - _Requirements: 3.1, 3.2, 4.1, 4.2, 4.3, 7.2, 8.11_
  - [ ]* 3.3 Property 4: cada Elemento tem um Código, no lugar dele
    - _Requirements: 5.1_
  - [ ]* 3.4 Property 5: valor sensível nunca aparece
    - _Requirements: 5.5_
  - [ ]* 3.5 Property 6: as partes juntas são a página inteira
    - _Requirements: 5.6_
  - [ ]* 3.6 Property 8: a classificação segue as regras
    - _Requirements: 7.8, 7.9_
  - [ ]* 3.7 Property 3: documento local ou http na página principal nunca segue
    - _Requirements: 3.1, 3.2, 4.1, 4.2, 4.3_
  - [ ]* 3.8 Property 12: um trecho pessoal copiado é reconhecido
    - _Requirements: 8.11_

- [x] 4. Porteiro, revisão e pedidos
  - [x] 4.1 Ensinar o Porteiro os vereditos novos
    - Em `Sources/Aplicacao/Porteiro.swift`: `livreSemDesconfianca` e `perguntarUmaVez` em `autorizar`; `desconfianca(de:vestigios:leuSuspeito:leuPessoal:)` por ação, como na tabela do design; `passarControle(site:motivo:contexto:)`; `esquecer(login:)`.
    - `Revisao.tipo` (`mudanca`, `pagina`, `site`, `botao`) e `origemDaPagina` também de `navegar`.
    - `Pedido.tipo` (`permissao`, `controle(site:)`) e `Pedido.prazo`; a `FilaDeAprovacoes` usa o prazo do pedido.
    - _Requirements: 7.3, 8.1, 8.2, 8.3, 8.4, 8.7, 8.8, 8.9, 8.10, 8.11, 8.12, 8.13, 10.8, 11.11, 12.6, 12.7, 12.8_
  - [ ]* 4.2 Property 9: o Porteiro segue a tabela de liberação
    - Modelo de referência com o `RevisorFalso` e o `AprovadorFalso`, sobre ação, estado da conversa, Vestígios, Site liberado, molde e resposta do Revisor.
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.7, 8.8, 8.9, 8.10, 8.11, 8.12, 8.13, 12.6, 12.8_
  - [ ]* 4.3 Testes de exemplo do Porteiro e da fila
    - Um lote com preencher e clicar vira um Cartão só; o controle espera 10 minutos e responde Devolver, Desistir ou prazo; `esquecer(login:)` tira o molde; a desconfiança de um texto com Vestígios.
    - _Requirements: 7.3, 10.6, 10.7, 10.8, 11.11_

- [x] 5. Checkpoint: regras puras e Porteiro
  - Rodar `swift build` e `swift test`. Os testes atuais do Porteiro, da política e do `abrir_pagina` continuam passando.
  - _Requirements: 2.7, 8.1_

- [x] 6. As portas do navegador e o Piloto
  - [x] 6.1 Criar as portas e os falsos
    - `Sources/Aplicacao/PortasDoNavegador.swift`: `ControleDoChrome`, `ArquivoDeLogins`, `AbaDoChrome`, `Navegacao`, `Efeito`, `CamposDeLogin`, `EventoDoChrome` e `SenhaNegada`.
    - No `Navegador`, `origem(de:em:suas:)` e `lembrar(_:como:em:)` passam a ser do módulo.
    - Em `Tests/NucleoTests/Falsos.swift`: `ChromeFalso`, com páginas roteirizadas, quadros, origens, diálogos, eventos e o registro das ações, e `LoginsFalsos`, que conta as leituras de senha.
    - _Requirements: 1.8, 3.5, 12.1_
  - [x] 6.2 Criar o `Piloto` com `navegar`, `ver_pagina` e `agir_na_pagina`
    - `Sources/Aplicacao/Piloto.swift`: o estado por conversa, a `Tarja` da sessão do Chrome e o `Juiz`.
    - `navegar`: Travas, origem, segredo em endereço do Claude, IPs, Juiz com `siteNovo`, Sites liberados e Códigos que caem.
    - `ver_pagina`: retrato, campos preenchidos por login, Logins do Site, apresentação, `Segredos.ocultar`, `Tarja`, conferência no Revisor com o resumo da última, links registrados como `.pagina` e o envelope `<web>`.
    - `agir_na_pagina`: lote, Códigos, Site da página atual, uma chamada ao Juiz para o lote, execução na ordem até a primeira recusa ou falha e `confirmar` para o clique aprovado por Cartão.
    - Eventos do Chrome: o Chrome que fechou (aviso de reabertura), a aba nova que vira a ativa e volta, download recusado e escolha de arquivo cancelada.
    - Toda resposta e todo texto que vai ao Revisor passam pela `Tarja`. Nenhuma imagem da página sai do Piloto.
    - _Requirements: 1.8, 1.9, 1.10, 1.11, 1.13, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.9, 3.10, 5.1, 5.7, 5.8, 5.9, 5.10, 6.3, 6.4, 6.6, 7.1, 7.2, 7.4, 7.11, 7.12, 7.13, 7.14, 8.3, 8.14, 9.4, 13.2, 13.3, 13.4, 13.6_
  - [x] 6.3 Acrescentar `usar_login` e `pedir_controle` ao Piloto
    - `usar_login`: escolha pelo nome ou pelo Site, `camposDeLogin`, `https` e Site conferidos antes de ler a senha, Juiz com `usarLogin`, e-mail e senha escritos, envio, os dois passos com 15 segundos e conferência de novo, `SenhaNegada` e a senha lembrada na `Tarja`.
    - `pedir_controle`: motivo em 300 caracteres, `emControle`, Chrome na frente, as outras ferramentas recusadas, e Códigos que caem ao voltar.
    - _Requirements: 10.1, 10.4, 10.5, 10.6, 10.7, 10.8, 12.1, 12.2, 12.3, 12.4, 12.5, 12.10, 12.11, 12.12, 12.13, 12.14, 12.15, 12.16, 13.1, 13.5_
  - [ ]* 6.4 Property 2: uma conversa não alcança a aba de outra
    - _Requirements: 1.11, 3.7_
  - [ ]* 6.5 Property 7: um lote roda inteiro, até a primeira falha, ou não roda
    - _Requirements: 7.1, 7.2_
  - [ ]* 6.6 Property 15: a senha só é lida no Site certo, em https
    - _Requirements: 12.2, 12.3, 12.14_
  - [ ]* 6.7 Property 17: a senha não sai do Piloto
    - _Requirements: 13.2, 13.3_
  - [ ]* 6.8 Testes de exemplo do Piloto
    - Reabertura com aviso; aba nova seguida; Código velho; elemento coberto; confirmação aceita só depois de clique aprovado; alerta fechado; Logins listados no texto; login ambíguo; Keychain negado; controle com Devolver, Desistir e prazo; `Senha` interpolada dá `••••`; o `Mirror` da `Tarja` não tem a senha.
    - _Requirements: 1.9, 1.13, 5.9, 7.4, 7.11, 7.13, 7.14, 7.15, 10.5, 10.6, 10.7, 10.8, 12.5, 12.15, 13.5_

- [x] 7. Atendente, ferramentas e instruções
  - [x] 7.1 Ligar o Piloto ao Atendente
    - `CapacidadeDoChat.navegador` e os cinco métodos de `FerramentasDoChat`, com o padrão `FerramentaIndisponivel`.
    - `Atendente`: `piloto` só com o `mac`; capacidade quando o Chrome está instalado; o `Balcao` com `conferir`, `mostrar(.naWeb(site))`, o `Juiz` e `receberDaWeb`; Leitura de `ver_pagina`; `contexto` com `leuPessoal`; e-mails dos Logins nos Vestígios da sessão; `apagar` chama `piloto.esquecer`; `pedirControle` pelo `porteiro.passarControle`, com `.esperandoVoce`.
    - O `Preparador` não recebe o Piloto.
    - _Requirements: 1.12, 2.1, 2.2, 2.4, 2.6, 6.1, 6.2, 6.5, 8.7, 8.9, 8.11, 10.2, 10.3_
  - [x] 7.2 Contar ao Claude o que o navegador faz
    - `Instrucoes.doAssistente` com `navegador: [Login]?`: o bloco do design, com a lista de Logins sem senha.
    - _Requirements: 2.5, 11.15_
  - [ ]* 7.3 Testes do Atendente e das instruções
    - Capacidades com e sem Chrome e sem o `mac`; `ver_pagina` suspeito tranca antes de entregar; a Leitura registrada; a conversa apagada fecha a aba; Conversa pessoal pergunta no campo; as instruções têm os Logins e nenhuma senha; o `Preparador` sem as ferramentas.
    - _Requirements: 1.12, 2.1, 2.2, 2.4, 2.5, 6.2, 6.5, 8.7, 11.15_

- [x] 8. Checkpoint: Aplicação completa com os falsos
  - Rodar `swift test`. Uma conversa de teste navega, vê, preenche, clica com Cartão e entra com um login, tudo pelo `ChromeFalso`.
  - _Requirements: 3.6, 5.1, 7.1, 12.10_

- [x] 9. O canal com o Chrome
  - [x] 9.1 Criar `Sources/Infra/Chrome/ProcessoComPipe.swift` e `ConexaoCDP.swift`
    - `ProcessoComPipe` com `posix_spawn`: pipes em 3 e 4, `/dev/null` em 0 a 2, `POSIX_SPAWN_CLOEXEC_DEFAULT`, `Ambiente.semCredenciais` e aviso de término.
    - `Enquadramento` puro e `ConexaoCDP` no molde do `ConexaoJSONRPC`: `id`, sessões, eventos, prazo de 15 segundos, encerramento, sem registro.
    - `Programas.chrome()`.
    - _Requirements: 1.3, 1.4, 13.2_
  - [ ]* 9.2 Property 1: o Canal de controle entrega o que recebeu
    - _Requirements: 1.4_
  - [ ]* 9.3 Testes da `ConexaoCDP` com pipes no próprio processo
    - Respostas fora de ordem, eventos por sessão, prazo e quem espera quando a conexão cai.
    - _Requirements: 1.4_

- [x] 10. O `ChromePorPipe`
  - [x] 10.1 Abrir, conectar e barrar
    - Pasta `navegador` 0700, processo órfão encerrado, `PreferenciasDoPerfil.aplicar`, argumentos do design.
    - Permissões negadas, downloads recusados, `setAutoAttach` com espera, `Fetch` de documentos com `ConferenciaDeDocumento` e o resolvedor (com `servir` para os testes), escolha de arquivo interceptada, diálogos, abas e eventos, `trazerParaFrente` e `encerrar`.
    - _Requirements: 1.1, 1.2, 1.3, 1.5, 1.6, 1.7, 1.13, 4.1, 4.2, 4.3, 4.4, 4.5, 7.13, 7.14, 7.15, 9.1, 9.2, 9.3_
  - [x] 10.2 Retratar e agir
    - Árvore de acessibilidade e `DOMSnapshot` de cada quadro para o `RetratoDaPagina`, com a `Classificacao` e sem o valor dos Campos sensíveis.
    - Clicar, escrever com `Input.insertText`, Enter, escolher e rolar; a conferência de elemento coberto ou desativado; a espera de até 10 segundos.
    - _Requirements: 5.1, 5.2, 5.5, 7.5, 7.6, 7.7, 7.10, 7.11, 7.12_
  - [x] 10.3 Entrar com login
    - `camposDeLogin` num mundo isolado de cada quadro, `escreverSenha` com a conferência no quadro antes do foco e `enviarLogin`.
    - _Requirements: 12.1, 12.2, 12.3, 12.10, 12.11, 12.12, 13.1_
  - [ ]* 10.4 Testes de integração com o Chrome em `--headless=new`
    - Só quando `Programas.chrome()` acha o Chrome. Páginas `https` do `servir` e resolvedor falso.
    - Nenhuma porta TCP nem `DevToolsActivePort`; as preferências depois de fechar; retrato com quadro; clicar, preencher, escolher e rolar; a senha só no quadro do Site certo e fora do retrato, também depois de "mostrar senha"; documentos locais barrados, também por redirecionamento; `fetch` para `127.0.0.1` barrado pelo Chrome; download recusado; escolha de arquivo cancelada; janela nova seguida.
    - _Requirements: 1.3, 1.5, 4.1, 4.2, 4.4, 5.2, 5.5, 7.5, 7.6, 7.7, 9.1, 9.2, 12.3, 13.1, 13.4_

- [x] 11. Keychain, revisor, servidor e configuração
  - [x] 11.1 Criar `Sources/Infra/Local/CofreDeLogins.swift`
    - Itens `login:<UUID>` no serviço do `CofreDeToken`, metadados em `kSecAttrGeneric`, `listar` sem ler a senha, `senha(de:)` com `SenhaNegada`, `salvar` com atualização e com o caminho de outra compilação, `apagar`.
    - _Requirements: 11.2, 11.3, 11.4, 11.9, 11.10, 12.15_
  - [x] 11.2 Ensinar o `RevisorGemini` a julgar sites e botões
    - `sobreSite`, `sobreBotao` e `concluirBotao` com os motivos do design, escolhidos por `revisao.tipo`.
    - Casos novos em `Sources/Diagnostico/casos-do-revisor.json` para os botões e os sites.
    - _Requirements: 3.8, 8.5, 8.6, 8.12_
  - [x] 11.3 Declarar as ferramentas e ligar a configuração
    - `ServidorDoChat`: as cinco declarações em `porCapacidade[.navegador]` e o roteamento, com `acoes` lida como lista.
    - `Configuracao`: `assistente.navegador` e `piloto(revisor:navegador:)`.
    - `PastasProtegidas.doNavegador` na leitura protegida e na escrita negada.
    - _Requirements: 2.1, 2.3, 2.4, 11.14, 14.1_
  - [ ]* 11.4 Property 10: o Revisor só libera um Botão sem efeito
    - _Requirements: 8.5_
  - [ ]* 11.5 Property 11: valor de Campo nunca vai ao Revisor
    - _Requirements: 8.6_
  - [ ]* 11.6 Testes de Infra
    - `CofreDeLogins` no serviço de teste; o corpo e a leitura de `sobreSite` e `sobreBotao`; as declarações só com `.navegador`; a pasta `navegador` nas listas protegidas.
    - _Requirements: 2.3, 11.2, 11.3, 11.9, 11.10, 11.14, 14.1_

- [x] 12. Checkpoint: Infra com o Chrome de verdade
  - Rodar `swift test`, com o teste de integração do Chrome. Conferir à mão, com `lsof`, que o Chrome do assistente aberto pelo app não escuta nenhuma porta.
  - _Requirements: 1.1, 1.3, 4.4_

- [x] 13. Aba Logins, cartões e ligação no app
  - [x] 13.1 Criar `Sources/App/LoginsView.swift` e a aba
    - `AbaDosAjustes.logins`, a lista, a folha de Adicionar e Editar com `SecureField`, "Deixe em branco para manter", Apagar com confirmação e os erros na folha.
    - _Requirements: 11.1, 11.5, 11.6, 11.7, 11.8, 11.12, 11.13_
  - [x] 13.2 Ligar o Piloto ao `Painel` e mostrar o cartão de controle
    - `Painel`: monta o Piloto, encerra o Chrome na saída do App, grava e apaga Logins pelo `CofreDeLogins` com `porteiro.esquecer(login:)`, leva Mostrar o Chrome ao Piloto e notifica o pedido de controle.
    - `ConversarView`: o cartão de controle com o Site, o motivo, Devolver, Desistir e Mostrar o Chrome.
    - _Requirements: 1.7, 10.2, 10.3, 10.9, 11.11_

- [x] 14. Fechamento
  - `README.md`: a seção do Chrome do assistente, as cinco ferramentas, a tabela de quem libera cada ação, a aba Logins e o aviso do Keychain, "O que vai para fora" (o revisor lê as páginas do Chrome do assistente, inclusive de sites logados), "Como desligar cada parte" (`assistente.navegador`) e a pasta `navegador`. `CHANGELOG.md`.
  - `scripts/testar-adaptador.sh`: a conferência do pipe sem porta.
  - Rodar `swift test` e `scripts/testar-adaptador.sh`. À mão: entrar num site com "lembrar de mim", fechar o App e voltar logado; um CAPTCHA com `pedir_controle`; o aviso do Keychain numa compilação sem certificado.
  - _Requirements: 1.6, 2.7, 14.2_

## Notes

- `NucleoTests` depende só de Domínio e Aplicação: o Piloto é testado com o `ChromeFalso` e os `LoginsFalsos`. O que fala com o Chrome, o Keychain ou o Gemini vai para `AdaptadorTests`.
- Nenhum teste gasta plano: Claude e Gemini entram por falsos ou por JSON gravado. O teste com o Chrome de verdade roda em `--headless=new`, com páginas servidas pelo `Fetch`, sem rede.
- Não entra dependência nova no `Package.swift`.
- As Tasks 5, 8 e 12 são checkpoints de integração. Rode `swift test` depois de cada tarefa.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "2.1", "3.1", "3.2"] },
    { "id": 1, "tasks": ["1.2", "2.2", "2.3", "2.4", "3.3", "3.4", "3.5", "3.6", "3.7", "3.8", "4.1"] },
    { "id": 2, "tasks": ["4.2", "4.3"] },
    { "id": 3, "tasks": ["5"] },
    { "id": 4, "tasks": ["6.1"] },
    { "id": 5, "tasks": ["6.2"] },
    { "id": 6, "tasks": ["6.3"] },
    { "id": 7, "tasks": ["6.4", "6.5", "6.6", "6.7", "6.8", "7.1"] },
    { "id": 8, "tasks": ["7.2"] },
    { "id": 9, "tasks": ["7.3"] },
    { "id": 10, "tasks": ["8"] },
    { "id": 11, "tasks": ["9.1"] },
    { "id": 12, "tasks": ["9.2", "9.3", "10.1", "11.1", "11.2"] },
    { "id": 13, "tasks": ["10.2", "11.3", "11.4", "11.5"] },
    { "id": 14, "tasks": ["10.3", "11.6"] },
    { "id": 15, "tasks": ["10.4"] },
    { "id": 16, "tasks": ["12"] },
    { "id": 17, "tasks": ["13.1", "13.2"] },
    { "id": 18, "tasks": ["14"] }
  ]
}
```
