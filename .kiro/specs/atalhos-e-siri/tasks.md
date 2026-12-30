# Implementation Plan

## Overview

As tarefas constroem a integração de baixo para cima: primeiro o Domínio puro (a marca das Mensagens pelos Atalhos, a seleção de Entidades, a Fala, os cortes e a regra do Spotlight, cada função com a sua propriedade), depois a Aplicação (a exclusão nos consumidores e a resposta para a Ação), a Infra (o bloco `atalhos`), o App (a Ponte e o registro, as Entidades e as Ações, o Spotlight, as Doações, as anotações e os Ajustes), o `empacotar.sh` e o Guia. As tarefas 3 e 8 são checkpoints. Siga a ordem das ondas do grafo no fim.

## Tasks

- [ ] 1. Domínio das Ações
  - [ ] 1.1 A marca das Mensagens pelos Atalhos
    - Em `Sources/Dominio/Chat.swift`: `Mensagem.pelosAtalhos: Bool?` (ausente nas antigas e nas escritas); `enum MensagensDaPessoa { static func escritas(_:) }` (autor `.voce` e `pelosAtalhos != true`, na ordem dada); `OrigemDoAssunto.atalhos` com rótulo "Atalhos" e `Chat.origem` devolvendo `.atalhos` quando a primeira mensagem é `pelosAtalhos` e não é rotina, item nem chamada.
    - _Requirements: 5.1, 5.3, 5.10_
  - [ ] 1.2 Texto, Fala, resumo e título
    - Em `Sources/Dominio/AcoesDoApp.swift` (novo): `TextoDaAcao.valor(de:)` (`Citacoes.tirar` + `Segredos.ocultar`, aparado); `FalaDaResposta` (`maximo = 500`, `cortada`, `montar(_:cartoes:)`); `ResumoDoCartao` (`maximo = 1_200`, `montar(titulo:valor:cartoes:)`); `TituloDoLembrete.de(_:)` (primeira linha, 120).
    - _Requirements: 3.7, 3.8, 3.9, 3.10, 9.5, 13.1_
  - [ ] 1.3 Seleção de Assuntos
    - Em `Sources/Dominio/AcoesDoApp.swift`: `ItemDeEntidade`; `SelecaoDeAssuntos` com `rotulo` (marcado → "Assunto marcado de <data>"), `sugestoes` (20 por `atualizado` desc), `procurar` (contém com `folding` sem caixa/acento, exclui marcado, 20, recentes primeiro) e `por` (existentes dos ids, inclui marcado, ignora inexistentes).
    - _Requirements: 7.2, 7.3, 7.4, 7.5, 7.8, 7.9_
  - [ ] 1.4 Seleção de Pendências
    - Em `Sources/Dominio/AcoesDoApp.swift`: `PendenciasParaAcao`; `SelecaoDePendencias.verPendencias(_:incluirPessoais:em:)` (até 50, ordem para confirmar → atrasadas → hoje → esperando resposta → próximas, filtra pessoais, Fala com contagem por grupo não vazio ou "Nenhuma pendência aberta."), `procurar` (abertas/paraConfirmar, não pessoal, contém) e `por`.
    - _Requirements: 7.6, 8.1, 8.2, 8.3, 8.4_
  - [ ] 1.5 Seleção de Rotinas
    - Em `Sources/Dominio/AcoesDoApp.swift`: `SelecaoDeRotinas.listar` (não encerradas), `procurar` (não encerradas, contém com `folding`) e `por`.
    - _Requirements: 7.7, 7.8, 7.9_
  - [ ] 1.6 Elegibilidade e itens do Spotlight
    - Em `Sources/Dominio/AcoesDoApp.swift`: `ItemDoSpotlight` (`id`, `tipo`, `titulo`, `linha = "<tipo> · <data>"`, sem corpo) e `SpotlightDasAcoes` com `assuntos` (não marcados), `pendencias` (abertas/paraConfirmar, não pessoal) e `rotinas` (não encerradas, não leuPessoal).
    - _Requirements: 15.2, 15.3_
  - [ ] 1.7 Geradores das Ações
    - Em `Tests/NucleoTests/GeradorDasAcoes.swift` (novo), numa `extension Gerador`: `mensagensComAtalhos()`, `respostaComSegredos()` (texto com `[n]` e segredos conhecidos), `chatsVariados()` (marcados e não), `pendenciasVariadas()` e `rotinasVariadas()`.
    - _Requirements: 3.7, 5.4, 7.4, 8.1, 15.2_
  - [ ] 1.8 Property 3: uma Mensagem pelos Atalhos nunca vira pedido da pessoa
    - Em `Tests/NucleoTests/MensagensDaPessoaTests.swift` (novo), com `mensagensComAtalhos`: `MensagensDaPessoa.escritas` conserva, na ordem, exatamente as de autor `.voce` sem `pelosAtalhos`, e nenhuma outra.
    - _Requirements: 5.4, 5.5, 5.6, 5.7_
  - [ ]* 1.9 Property 1: o valor da Ação não leva citação nem segredo
    - Em `Tests/NucleoTests/TextoDaAcaoTests.swift` (novo), com `respostaComSegredos`: `TextoDaAcao.valor` não contém marcas `[n]` nem nenhum segredo gerado.
    - _Requirements: 3.7_
  - [ ] 1.10 Property 2: a Fala cabe em 500 e avisa o que não coube
    - Em `Tests/NucleoTests/FalaDaRespostaTests.swift` (novo): `FalaDaResposta.montar` tem no máximo 500; termina com a frase fixa exatamente quando o valor não coube; menciona a contagem de Cartões exatamente quando ela é maior que zero.
    - _Requirements: 3.8, 3.9, 3.10_
  - [ ] 1.11 Property 4: a escolha de Assuntos acha, exclui marcados e ordena
    - Em `Tests/NucleoTests/SelecaoDeAssuntosTests.swift` (novo), com `chatsVariados`: correção e completude de `procurar` (não marcados, contém com fold, 20, recentes primeiro), `sugestoes` (20 mais recentes) e `por` (existentes inclusive marcados, ignora inexistentes).
    - _Requirements: 7.3, 7.4, 7.5, 7.8, 7.9_
  - [ ] 1.12 Property 5: Ver pendências e a busca seguem a ordem e o filtro pessoal
    - Em `Tests/NucleoTests/SelecaoDePendenciasTests.swift` (novo), com `pendenciasVariadas`: `verPendencias` com no máximo 50, na ordem de grupos, sem pessoais quando desligado, com a Fala batendo a contagem por grupo; `procurar` só abertas/paraConfirmar não pessoais que contêm o texto.
    - _Requirements: 7.6, 8.1, 8.2, 8.3_
  - [ ]* 1.13 Property 6: a escolha de Rotinas deixa as encerradas de fora
    - Em `Tests/NucleoTests/SelecaoDeRotinasTests.swift` (novo), com `rotinasVariadas`: `listar` e `procurar` nunca devolvem encerrada; `procurar` devolve exatamente as não encerradas que contêm o texto sem caixa nem acento.
    - _Requirements: 7.7_
  - [ ] 1.14 Property 7: só vai ao Spotlight o que a regra permite, sem corpo
    - Em `Tests/NucleoTests/SpotlightDasAcoesTests.swift` (novo), com os geradores variados: `SpotlightDasAcoes.*` devolve itens exatamente para os elegíveis e cada `linha` tem tipo e data sem o corpo de mensagem, detalhe nem texto.
    - _Requirements: 15.2, 15.3_
  - [ ]* 1.15 Exemplos e bordas do Domínio
    - Em `Tests/NucleoTests/CortesDasAcoesTests.swift` (novo): Fala vazia e exatamente 500; `ResumoDoCartao` em torno de 1.200; `TituloDoLembrete` com primeira linha e 120; `SelecaoDeAssuntos.rotulo` de um Assunto marcado; `verPendencias` sem nada devolve "Nenhuma pendência aberta.".
    - _Requirements: 7.2, 8.4, 9.5, 13.1_

- [ ] 2. Aplicação: exclusão e resposta para a Ação
  - [ ] 2.1 Atendente
    - Em `Sources/Aplicacao/Atendente.swift`: `enviar(_:em:pelosAtalhos:)` grava a mensagem da pessoa com a marca; `suas(em:)` e `aprenderDepois` passam por `MensagensDaPessoa.escritas`; a retomada (em `Instrucoes`) escreve "Pessoa (pelos Atalhos):" e junta a Nota dos Atalhos à mensagem corrente marcada; `respostaParaAcao(em:) -> RespostaDaAcao?` com `texto`, `aviso` e a contagem de Cartões.
    - _Requirements: 5.1, 5.4, 5.5, 5.8, 5.9_
  - [ ] 2.2 Consolidador e Lapidador
    - Em `Sources/Aplicacao/Consolidador.swift` e `Sources/Aplicacao/Lapidador.swift`: toda extração de "mensagens da pessoa" passa por `MensagensDaPessoa.escritas`.
    - _Requirements: 5.6, 5.7_
  - [ ] 2.3 Exemplos da Aplicação
    - Em `Tests/NucleoTests/AtalhosNoAtendenteTests.swift` (novo): a mensagem marcada nasce com `pelosAtalhos`; o Atendente, o Consolidador e o Lapidador deixam as marcadas fora; a retomada mostra "Pessoa (pelos Atalhos):"; conversa antiga abre sem a marca; `respostaParaAcao` conta os Cartões e devolve o aviso.
    - _Requirements: 5.1, 5.6, 5.7, 5.9, 5.10_

- [ ] 3. Checkpoint: núcleo e aplicação
  - Rodar `source scripts/_xcode.sh && swift test`; todas as propriedades e exemplos do Domínio e da Aplicação passam.
  - _Requirements: 3.7, 3.8, 5.4, 7.4, 8.1, 15.2_

- [ ] 4. Infra: o bloco `atalhos`
  - [ ] 4.1 Ajustes e gravação
    - Em `Sources/Infra/Configuracao.swift`: `AjustesDosAtalhos { ligados, spotlight, sugestoes: Bool? }` e `var atalhos`; leitura tolerante (valor não booleano cai no padrão e vira nota); `guardar(atalhosLigados:)`, `guardar(spotlightDosAtalhos:)` e `guardar(sugestoesDosAtalhos:)` pelo `mudar`/`ligar` existentes.
    - _Requirements: 2.5, 15.1, 16.1, 18.2, 18.5_
  - [ ]* 4.2 Exemplos de config
    - Em `Tests/AdaptadorTests/ConfiguracaoAtalhosTests.swift` (novo): `atalhos` ausente dá padrões; valor inválido cai no padrão e gera a nota; gravar um botão não mexe nos outros campos do arquivo.
    - _Requirements: 2.5, 15.1, 16.1, 18.2, 18.5_

- [ ] 5. App: a Ponte e o registro
  - [ ] 5.1 PonteDasAcoes
    - Em `Sources/App/PonteDasAcoes.swift` (novo): `ErroDaAcao` (`CustomLocalizedStringResourceConvertible`, pt-BR); `PonteDasAcoes` `@MainActor` com `aceitandoAcoes()`, `pronto()` (espera até 30s, erros de app abrindo e de componente ausente) e uma função por Ação que roda o caminho do botão, entrega o Passo `pessoa.acao` à Trilha (Origem atalho, nome, resultado, motivo, duração, Assunto no Rastro) e traduz erros.
    - _Requirements: 2.2, 2.3, 2.4, 2.6, 2.7, 19.1, 19.2_
  - [ ] 5.2 Métodos do Painel para a Ponte
    - Em `Sources/App/Painel.swift`: abrir um Assunto por id e marcá-lo como Destino; ler o estado do Feed (ligado, com pesquisa, atualizando) e do Agente (pausado); criar o Lembrete por data via Agendador; perguntar num Assunto por `enviar(...pelosAtalhos:)` e observar os `pedidos` do Assunto; ler/gravar os botões de `atalhos` e a nota de valor inválido.
    - _Requirements: 6.2, 9.4, 10.2, 10.7, 18.2, 18.3, 18.5_
  - [ ] 5.3 Registro no sistema
    - Em `Sources/App/AgenteProativoApp.swift` e `Sources/App/Janelas.swift`: registrar `PonteDasAcoes.compartilhada` no `AppDependencyManager`, ligar a Ponte ao `Painel` quando ele é criado e garantir que uma Ação sem janela abre o App só na barra de menu.
    - _Requirements: 2.1_

- [ ] 6. App: Entidades e Ações
  - [ ] 6.1 Entidades e buscas
    - Em `Sources/App/EntidadesDasAcoes.swift` (novo): `AssuntoEntity`, `PendenciaEntity`, `RotinaEntity` (`AppEntity`, `IndexedEntity`) e suas `EntityQuery`/`EntityStringQuery` chamando a Ponte e a seleção pura; `AssuntoEntity.displayRepresentation` por `SelecaoDeAssuntos.rotulo`; com `#available(macOS 27, *)`, `IndexedEntityQuery` para reindexar.
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.8, 7.9, 15.10_
  - [ ] 6.2 Perguntar ao Agente Proativo e o Cartão
    - Em `Sources/App/AcoesDoApp.swift` (novo): `PerguntarIntent` (`[.background, .foreground(.dynamic)]`) com validação, envio marcado, continuação em primeiro plano no Pedido de permissão, valor/Fala/Cartão no fim e a notificação Resposta pronta quando o sistema deixa de esperar; `CartaoDaRespostaSnippetIntent` (`SnippetIntent`, só leitura) e `ContinuarAssuntoIntent`; `#available(macOS 26.4, *)` para `CancellableIntent`.
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.11, 3.12, 3.13, 3.14, 3.15, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 13.1, 13.2, 13.3, 13.4, 13.5_
  - [ ] 6.3 Abrir, Pendências, Rotinas, Agente e Feed
    - Em `Sources/App/AcoesDoApp.swift`: `AbrirAssuntoIntent`, `NovoAssuntoIntent`, `AbrirFeedIntent`, `AbrirQuadroIntent`; `VerPendenciasIntent`, `ConcluirPendenciaIntent`, `AdiarPendenciaIntent`; `PausarRotinaIntent`, `RetomarRotinaIntent`, `CriarLembreteIntent`; `RodarAgenteIntent`, `PausarAgenteIntent`, `RetomarAgenteIntent`, `AtualizarFeedIntent`, cada um chamando a função da Ponte e devolvendo a Fala ou o erro.
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 8.5, 8.6, 8.7, 8.8, 8.9, 9.1, 9.2, 9.3, 9.6, 9.7, 9.8, 9.9, 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7, 10.8_
  - [ ] 6.4 Desfazer das Ações
    - Em `Sources/App/AcoesDoApp.swift`: `UndoableIntent` em Concluir/Adiar pendência, Pausar/Retomar rotina, Criar lembrete e Pausar/Retomar o agente, registrando no `undoManager` a volta pela Ponte (Livro.desfazer, inverso do Agendador, apagar o Lembrete criado, inverter a pausa do Agente).
    - _Requirements: 12.1, 12.2, 12.3, 12.4, 12.5_
  - [ ] 6.5 Atalhos do App
    - Em `Sources/App/AtalhosDoApp.swift` (novo): `AtalhosDoApp: AppShortcutsProvider` com os dez Atalhos do App, cada um com `shortTitle`, `systemImageName` e frases em português com `\(.applicationName)` e sem Entidades; `requestValueDialog` em português nos `@Parameter` de Perguntar e Criar lembrete.
    - _Requirements: 11.1, 11.2, 11.3, 11.4, 13.6, 14.1, 14.2, 14.3, 14.4, 14.5, 14.6_

- [ ] 7. App: Spotlight, Doações, anotações e Ajustes
  - [ ] 7.1 Índice do Spotlight
    - Em `Sources/App/IndiceDoSpotlight.swift` (novo): `@MainActor` que, com Busca no Spotlight e Aceite ligados, recomputa `SpotlightDasAcoes.*` e empurra/remove por `CSSearchableIndex` de forma coalescida; desligar ou abrir desligado apaga tudo; abrir um resultado usa `agenteproativo://` ou a aba de Ajustes; guarda o motivo de falha.
    - _Requirements: 15.4, 15.5, 15.6, 15.7, 15.8, 15.9, 15.11_
  - [ ] 7.2 Doações
    - Em `Sources/App/DoacoesDasAcoes.swift` (novo): `@MainActor` que, com Sugestões e Aceite ligados, doa a Ação equivalente depois de cada ação da pessoa dar certo, sem texto de mensagem nem de lembrete, e apaga as Doações quando o alvo vira pessoal, é apagado, concluído ou descartado, ou quando a pessoa desliga; ignora falha de Doação.
    - _Requirements: 16.2, 16.3, 16.4, 16.5, 16.6, 16.7, 16.8, 16.9, 16.10, 16.11, 16.12, 16.13, 16.14, 16.15_
  - [ ] 7.3 Anotações de tela e o balão
    - Em `Sources/App/ConversarView.swift` e `Sources/App/PendenciasView.swift`: a `.appEntityIdentifier` no cabeçalho de Assunto não marcado e na linha de Pendência não pessoal, com o Aceite ligado; o balão da pessoa mostra "pelos Atalhos".
    - _Requirements: 5.2, 17.1, 17.2, 17.3_
  - [ ] 7.4 Notificação Resposta pronta
    - Em `Sources/App/Avisos.swift`: a notificação Resposta pronta, com o título do Assunto, que abre o Assunto por `agenteproativo://conversa/ID`.
    - _Requirements: 4.9, 4.10_
  - [ ] 7.5 Seção Atalhos e Siri
    - Em `Sources/App/AjustesView.swift`: a seção "Atalhos e Siri" em Geral, com os três botões e as frases, os dois de baixo travados com o Aceite desligado, aplicando sem reabrir e mostrando a nota de valor inválido e o motivo de falha do índice.
    - _Requirements: 18.1, 18.3, 18.4, 18.5, 15.11_

- [ ] 8. Checkpoint: empacotamento
  - [ ] 8.1 empacotar.sh gera os Metadados
    - Em `scripts/empacotar.sh`: montar o pacote num staging; achar o `*-primary.swiftconstvalues` e o `*.SwiftFileList` do módulo do App; rodar o `appintentsmetadataprocessor` (parando com instrução se a ferramenta ou as entradas faltarem), gravar `Metadata.appintents` em `Resources` antes do `codesign`, falhar se não houver Ação nem Atalho, imprimir as contagens e só então mover para `dist`.
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.6_
  - [ ] 8.2 Compilar, empacotar e conferir
    - Rodar `scripts/empacotar.sh`; conferir que `dist/AgenteProativo.app/Contents/Resources/Metadata.appintents/extract.actionsdata` tem as Ações e os dez Atalhos do App, e que o app abre.
    - _Requirements: 1.1, 1.6, 14.1_

- [ ] 9. Guia e README
  - [ ] 9.1 Documentação
    - Em `docs/guia/atalhos.md` (novo): as Ações, as frases, os três botões, o que fica só na janela e o que fazer quando as Ações não aparecem; atualizar `docs/guia/README.md`, `docs/guia/privacidade.md`, `docs/guia/conversa.md`, `docs/guia/assistente.md`, `docs/guia/desenvolvimento.md` e o `README.md` da raiz (linha Atalhos e Siri na tabela, com o link).
    - _Requirements: 20.1, 20.2, 20.3, 20.4, 20.5_
  - [ ]* 9.2 CHANGELOG
    - Em `CHANGELOG.md`: a entrada da versão com Atalhos, Siri e Spotlight.
    - _Requirements: 20.5_

## Task Dependency Graph

```json
{
	"waves": [
		{ "id": 0, "tasks": ["1.1"] },
		{ "id": 1, "tasks": ["1.2", "1.3", "1.4", "1.5", "1.6", "1.7", "4.1"] },
		{
			"id": 2,
			"tasks": [
				"1.8",
				"1.9",
				"1.10",
				"1.11",
				"1.12",
				"1.13",
				"1.14",
				"1.15",
				"2.1",
				"2.2",
				"4.2"
			]
		},
		{ "id": 3, "tasks": ["2.3"] },
		{ "id": 4, "tasks": ["3"] },
		{ "id": 5, "tasks": ["5.1", "5.2"] },
		{ "id": 6, "tasks": ["5.3", "6.1"] },
		{ "id": 7, "tasks": ["6.2", "6.3", "6.5"] },
		{ "id": 8, "tasks": ["6.4"] },
		{ "id": 9, "tasks": ["7.1", "7.2", "7.3", "7.4", "7.5"] },
		{ "id": 10, "tasks": ["8.1"] },
		{ "id": 11, "tasks": ["8.2"] },
		{ "id": 12, "tasks": ["9.1", "9.2"] }
	]
}
```

## Notes

- A linguagem é Swift 6.2, pelo SwiftPM; não há projeto do Xcode. As Ações, as Entidades e o provedor ficam no alvo executável `App`, para o Swift Build emitir as constantes que o `appintentsmetadataprocessor` lê.
- As tarefas com `*` são opcionais (testes de exemplo/borda e o CHANGELOG). Os sete testes de propriedade mapeiam 1:1 com as Correctness Properties do design.
- O alvo de implantação é o macOS 26: as APIs de 26.0 entram sem `@available`; `CancellableIntent` (26.4) e o `IndexedEntityQuery` de reindexação (27.0) entram com `if #available`.
- Toda Ação passa pela `PonteDasAcoes`, que confere o Aceite, espera o Painel, reusa o caminho dos botões e entrega o Passo à Trilha. Nenhuma Ação fala direto com os componentes internos.
