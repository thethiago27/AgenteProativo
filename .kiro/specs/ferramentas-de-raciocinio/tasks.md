# Implementation Plan

## Overview

As tarefas constroem as Ferramentas de raciocínio de baixo para cima: primeiro o Domínio puro (Hipóteses, Retrato, Alcance e uma função por ferramenta, cada uma com a sua propriedade), depois a Aplicação (Caderno de hipóteses, Acervo, Investigador, a Previsão do Porteiro, o Simulador e a entrada nas Sessões), a Infra (arquivo, servidores e o Acervo em arquivo) e o App. As tarefas 3, 7 e 9 são checkpoints, e a 11 fecha a spec. Siga a ordem das ondas do grafo no fim.

## Tasks

- [x] 1. Domínio: Hipóteses, Retrato e Alcance
  - [x] 1.1 Hipóteses e os campos novos da mensagem
    - Em `Sources/Dominio/Hipotese.swift` (novo): `ReferenciaDeEvidencia`, `Hipotese` (com `codigo`), `ResultadoDoRegistro`, `RecusaDaHipotese`, `Hipoteses` (`registrar`, `concluir`, `reabrir`, `esquecer`, `desfazer`, `podar`, `pelo(codigo:)`, `proximoNumero` começando em 1), `NotaDeHipotese` e `CartaoDeHipotese`, como no design. Limpar texto e `como_confirmar` com `Pendencia.limparTexto(_, maximo: 300, umaLinha: true)`, pessoas com `limparPessoas(_, maximo: 6)` e projeto com `limparProjeto`; título das Evidências até 160.
    - Em `Sources/Dominio/Chat.swift`: `Mensagem.hipoteses: [NotaDeHipotese]?` e `Mensagem.cartoesDeHipotese: [CartaoDeHipotese]?`, opcionais para as conversas antigas.
    - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.8, 5.9, 5.10, 5.13, 6.3, 6.4, 8.4, 8.5, 9.7, 9.8, 9.9, 9.10_
  - [x] 1.2 Ligação e Corte
    - Em `Sources/Dominio/Ligacao.swift` (novo): `Ligacao.termos` (`Termos.de(_, maximo: .max)`), `comuns`, `ligado(_:a:)` para consultas (dois Termos, ou o único) e `ligados` para dois Itens; `Corte.caber(cabecalho:blocos:rodape:dica:)` com `maximoDaResposta = 10_000`, `maximoDoBloco = 2_000` e a nota "Mais N ficaram de fora." com a dica.
    - _Requirements: 3.3, 3.4, 4.2, 7.4_
  - [x] 1.3 Mudanças pequenas no Domínio
    - Em `Sources/Dominio/Estado.swift`: `Registro.iniciado: Date?`, opcional no JSON. Em `Sources/Dominio/Especialista.swift`: `FerramentaDeLeitura.investigar`, com o rótulo "Investigar a memória" no `switch` de `Sources/App/EspecialistasView.swift` no mesmo passo. Em `Sources/Dominio/DocumentoMarkdown.swift`: `investigacao`, `simulacao` e `hipoteses?` em `marcasDeBloco`.
    - _Requirements: 3.2, 12.13, 12.14, 20.1, 20.2, 20.3_
  - [x] 1.4 Retrato da memória e Alcance
    - Em `Sources/Dominio/Investigacao.swift` (novo): `ReferenciaDeItem`, `TopicoDoAcervo`, `ResumoDoAcompanhamento`, `SituacaoDoAgente`, `FalhaDaFonte` e `RetratoDaMemoria`, com a `referencia` de cada tipo de Item (ids estáveis, `pessoal` e `doPerfil`); `AlcanceDaInvestigacao` com os quatro lugares, `ehPessoal`, `permite(_:)` para Itens e Trechos e `filtrar`, na ordem de recusa do design (inclusive a Pendência sem projeto e o Item sem projeto numa Delegação sem projetos, e o Plano que fica só com as Etapas permitidas).
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 2.9, 2.10, 20.6_
  - [x] 1.5 Geradores das Ferramentas de raciocínio
    - Em `Tests/NucleoTests/Gerador.swift`: `retratoDaMemoria(...)`, `trechos(...)`, `alcances(...)`, `operacoesDoCaderno(...)` e `textosSujos(...)` (links, marcas de bloco com `</investigacao>`, comentários HTML abertos, segredos de formato conhecido, quebras de linha, nomes repetidos com e sem acento), sobre um vocabulário pequeno para os Termos se repetirem, como no Testing Strategy do design.
    - _Requirements: 2.1, 3.2, 5.2, 6.3_
  - [x]* 1.6 Property 3: o corte cabe e conta o que deixou de fora
    - Em `Tests/NucleoTests/CorteTests.swift`: blocos de tamanhos gerados, inclusive maiores que `maximoDoBloco`; no máximo 10.000 caracteres, prefixo da sequência, blocos inteiros depois do corte do próprio bloco e a nota se e só se sobrou bloco, com total − mostrados.
    - _Requirements: 3.3, 3.4_
  - [x]* 1.7 Property 6: o texto de uma Hipótese sai limpo
    - Em `Tests/NucleoTests/HipoteseTextoTests.swift`, com `textosSujos`: uma linha de até 300 sem marca, comentário, link completo nem segredo; até 6 pessoas sem repetir; projeto válido ou nenhum; recusa se e só se o texto limpo fica vazio.
    - _Requirements: 5.2, 5.3, 5.4, 5.10_
  - [x] 1.8 Property 7: o Caderno de hipóteses segue o modelo
    - Em `Tests/NucleoTests/HipotesesModeloTests.swift`, com `operacoesDoCaderno` e um modelo de referência simples escrito no teste: Números estritamente crescentes e nunca reaproveitados; a aberta repetida devolve a existente; teto de 100 abertas em registrar e reabrir; concluir com Situação, data e até 10 Evidências, ligando `pessoal`; reabrir sem data e com Evidências; podar só as concluídas há mais de 90 dias.
    - _Requirements: 5.1, 5.8, 5.9, 6.3, 6.4, 8.4, 8.5, 9.7, 9.8, 9.9, 9.10_
  - [x]* 1.9 Property 8: desfazer o registro volta exatamente ao que era
    - Em `Tests/NucleoTests/HipotesesDesfazerTests.swift`: desfazer logo depois devolve as mesmas Hipóteses, com o próximo Número avançado; depois de concluir, descartar ou reabrir, não muda nada e devolve falso.
    - _Requirements: 5.13, 5.14_
  - [x]* 1.10 Property 9: hipoteses.json vai e volta igual
    - Em `Tests/NucleoTests/HipotesesJSONTests.swift`: `Hipoteses` gerados, com datas com frações de segundo, voltam iguais por um `JSONEncoder` com `.prettyPrinted` e `.sortedKeys` e um `JSONDecoder` padrão.
    - _Requirements: 6.7_

- [x] 2. Domínio: uma função por ferramenta
  - [x] 2.1 consultar_decisoes
    - Em `Sources/Dominio/Decisoes.swift` (novo): `DecisaoRegistrada` e `Decisoes.encontrar`, com as decisões dos Episódios (por item de `decisoes` ou pelo título de um Episódio de decisão, `id` `<episodio>#<i>`), os Tópicos de Decisões sem os que repetem o Diário, o filtro Ligado sobre título, texto e resumo, projeto e período, a ordem por Termos em comum, data e `id`, a justificativa até 400 e o `total`.
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 4.10_
  - [x]* 2.2 Property 5: consultar_decisoes segue o filtro, a ordem e o limite
    - Em `Tests/NucleoTests/DecisoesTests.swift`: compara com um modelo de referência no teste, com perguntas de zero, um e vários Termos.
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.10_
  - [x] 2.3 validar_hipotese
    - Em `Sources/Dominio/Evidencias.swift` (novo): `EvidenciaDaHipotese` e `Evidencias.procurar`, com o texto de cada tipo de Item do design (Registro de autor de fora sem texto), a Hipótese validada fora, o sinal do Item e a ordem: mesmo projeto, Termos em comum, data e `id`.
    - _Requirements: 7.1, 7.4, 7.6, 7.7, 7.8_
  - [x]* 2.4 Property 10: as Evidências são Ligadas, ordenadas e nunca a própria Hipótese
    - Em `Tests/NucleoTests/EvidenciasTests.swift`.
    - _Requirements: 7.1, 7.4, 7.6, 7.8_
  - [x] 2.5 detectar_contradicoes
    - Em `Sources/Dominio/Contradicoes.swift` (novo): `RegraDePar`, `LadoDoPar`, `CandidatoAContradicao` e `Contradicoes.detectar`, com os grupos e as condições da tabela do design, os 500 Itens mais novos por grupo, o índice invertido de Termos, um par sem ordem por vez (a primeira Regra de par da tabela), os filtros `projeto` e `tema` em ao menos um lado, a ordem (Sugestões primeiro, depois o lado mais novo) e `ondeResolver`.
    - _Requirements: 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7, 10.8, 10.9, 10.10, 10.11, 10.12, 10.15_
  - [x]* 2.6 Property 11: os Candidatos a contradição são os mesmos da força bruta
    - Em `Tests/NucleoTests/ContradicoesTests.swift`: um modelo no teste compara todos os pares de cada grupo, com o mesmo teto, e o resultado tem de ser igual, na mesma ordem, sem par de um Item com ele mesmo nem repetido.
    - _Requirements: 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7, 10.8, 10.9, 10.10, 10.11, 10.15_
  - [x] 2.7 mapear_relacoes
    - Em `Sources/Dominio/Relacoes.swift` (novo): `AlvoDaRelacao`, `GrupoDaRelacao`, `Relacao`, `Contagem`, `MapaDeRelacoes`, `Relacoes.interpretar` (Número da hipótese, projeto com Itens, pessoa citada, tema) e `Relacoes.mapear`, com os motivos, as `limite` Relações mais novas e as contagens de pessoas e projetos.
    - _Requirements: 11.1, 11.3, 11.4, 11.5, 11.6, 11.7, 11.8, 11.10_
  - [x]* 2.8 Property 12: cada Relação tem o motivo que diz ter
    - Em `Tests/NucleoTests/RelacoesTests.swift`.
    - _Requirements: 11.1, 11.3, 11.4, 11.5, 11.6, 11.7, 11.8, 11.10_
  - [x] 2.9 estimar_esforco
    - Em `Sources/Dominio/EstimativaDeEsforco.swift` (novo): `Amostra`, `ResumoNumerico`, `Parte`, `BaseDaEstimativa`, `EstimativaDeEsforco`, `Estimativas.estimar` e `Estimativas.resumo` (mediana e quartis pelas metades, quartis só com 4 ou mais), com as medidas do design: dias de calendário da Pendência, minutos do Registro com `iniciado`, tentativas do mesmo Assunto do evento e dias da Etapa.
    - _Requirements: 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.8, 12.9, 12.10, 12.11_
  - [x]* 2.10 Property 13: a estimativa é a conta das Amostras
    - Em `Tests/NucleoTests/EstimativaDeEsforcoTests.swift`: compara as Amostras, as medidas e as contas com um modelo de referência por ordenação.
    - _Requirements: 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.8, 12.9, 12.10, 12.11_
  - [x] 2.11 avaliar_resultado
    - Em `Sources/Dominio/Resultados.swift` (novo): `VereditoDoResultado`, `AvaliacaoDoResultado`, `BuscaDoResultado`, `Resultados.veredito` (a tabela do design e a tradução do Veredito da etapa, com a regra em texto), `Resultados.avaliar` (por `pr`, ou até 3 Ações do repositório Ligadas à pergunta, sem ignorados nem avisados) e `foraDoVigia` para publicados há mais de 30 dias sem Estado do PR.
    - _Requirements: 13.1, 13.2, 13.4, 13.6, 13.7, 13.8, 13.9, 13.10, 13.11, 13.12, 13.14_
  - [x]* 2.12 Property 14: o Veredito do resultado segue a tabela
    - Em `Tests/NucleoTests/ResultadosTests.swift`.
    - _Requirements: 13.2, 13.4, 13.6, 13.7, 13.8, 13.9, 13.11_
  - [x] 2.13 retomar_trabalho
    - Em `Sources/Dominio/PontoDeRetomada.swift` (novo): `EntradaDaLinha`, `PontoDeRetomada` e `Retomadas.montar`, com a data de cada tipo de Item do design, a Linha do tempo de até 15 no período, o que está em aberto sem olhar o período e o próximo passo registrado.
    - _Requirements: 14.1, 14.2, 14.3, 14.5, 14.6, 14.7, 14.8, 14.9_
  - [x]* 2.14 Property 15: o Ponto de retomada fica no período e começa pelo mais novo
    - Em `Tests/NucleoTests/PontoDeRetomadaTests.swift`.
    - _Requirements: 14.1, 14.2, 14.3, 14.5, 14.6, 14.7, 14.8, 14.9_
  - [x] 2.15 identificar_bloqueios
    - Em `Sources/Dominio/Bloqueios.swift` (novo): `CategoriaDoBloqueio`, `Bloqueio`, `ExameDoObjetivo` e `Bloqueios.examinar`, com os Objetivos do MEMORIA.md, das Memórias de projeto e dos Planos ativos ou pausados, o `parado` de `Acompanhamento.acompanhar` (e, num Plano, sem Etapa aprovada em 14 dias), os Itens ligados e a tabela de Categorias do design, até 10 Objetivos, os parados primeiro.
    - _Requirements: 15.1, 15.2, 15.3, 15.4, 15.5, 15.6, 15.7, 15.8, 15.9, 15.10, 15.11, 15.12, 15.13_
  - [x]* 2.16 Property 16: os Bloqueios seguem as regras, e o parado é o da Revisão da semana
    - Em `Tests/NucleoTests/BloqueiosTests.swift`: o `parado` é comparado direto com `Acompanhamento.acompanhar`, e cada regra da tabela com um modelo de referência.
    - _Requirements: 15.1, 15.2, 15.3, 15.4, 15.5, 15.6, 15.7, 15.8, 15.9, 15.10, 15.11, 15.12_
  - [x] 2.17 Reversibilidade de uma ação
    - Em `Sources/Dominio/Simulacao.swift` (novo): `Reversibilidade` e `Reversibilidade.de(comando:)`, pela primeira palavra de cada etapa, como no design, com "não dá para saber" num comando composto ou que roda código escrito na hora.
    - _Requirements: 17.8_
  - [x]* 2.18 Fumaça: tempo de detectar_contradicoes
    - Em `Tests/NucleoTests/ContradicoesTempoTests.swift`: um Retrato gerado com 2.000 Episódios, 50 Memórias de projeto de 20.000 caracteres e 300 Hipóteses responde em menos de 3 segundos.
    - _Requirements: 10.14_

- [x] 3. Checkpoint: Domínio
  - Rodar `swift build` e `swift test`. Conferir que a Property 7 e as outras propriedades já escritas rodam com ao menos 100 iterações e passam, e que nada novo entrou no `Package.swift`. Perguntar à pessoa se algo ficou em dúvida antes de seguir.
  - _Requirements: 2.1, 5.1, 6.3_

- [x] 4. Aplicação: Caderno de hipóteses, Acervo e Investigador
  - [x] 4.1 Caderno de hipóteses
    - Em `Sources/Aplicacao/CadernoDeHipoteses.swift` (novo): `ArquivoDeHipoteses` e o ator `CadernoDeHipoteses` (`ler`, `registrar`, `concluir`, `reabrir`, `esquecer`, `desfazer`, `mudancas`), relendo o cache, podando a cada gravação e recusando gravar por cima de um arquivo estragado. Em `Tests/NucleoTests/Falsos.swift`: `HipotesesFalsas`, que conta gravações e pode lançar ao carregar e ao salvar.
    - _Requirements: 5.1, 6.4, 6.5, 6.6_
  - [x] 4.2 Ler a memória sem gravar
    - Em `Sources/Aplicacao/Historico.swift`: `EditorDeDocumento.lerSemGravar()`, que carrega o documento e a Procedência e reconcilia só na memória (`Fichario.reconciliado`, ou `Fichario.migrar` sem arquivo). Em `Caderno.swift` e `CadernoDeProjetos.swift`: `lerSemGravar`, sem `limparOrfas` nem `salvar`.
    - _Requirements: 1.9, 21.1_
  - [x] 4.3 Portas das Ferramentas de raciocínio
    - Em `Sources/Aplicacao/Portas.swift`: `CapacidadeDoChat.investigar`, `.hipoteses` e `.simular`; `PedidoDeInvestigacao`, `PedidoDeHipotese` e `PedidoDeSimulacao`; `investigar`, `registrarHipotese` e `simular` em `FerramentasDoChat`, com o padrão `FerramentaIndisponivel`. Em `Sources/Aplicacao/Consultas.swift`: `periodo: DateInterval? = nil` em `memoria`.
    - _Requirements: 1.1, 1.2, 1.3, 14.1_
  - [x] 4.4 Acervo do App
    - Em `Sources/Aplicacao/AcervoDaMemoria.swift` (novo): o protocolo `AcervoDaMemoria` e `AcervoDoApp`, que lê o Diário, o Livro (Pendências e `prsDoAgente`), `caderno.lerSemGravar()`, `projetos.lerSemGravar(_:)` de cada projeto conhecido, `condutor.listar()`, o `Estado`, as Rotinas e os Acompanhamentos e as Hipóteses, transformando cada falha numa `FalhaDaFonte` e um componente nulo numa coleção vazia.
    - _Requirements: 1.8, 1.9, 3.9_
  - [x] 4.5 Investigador
    - Em `Sources/Aplicacao/Investigador.swift` (novo): `AssuntoLigavel`, `ResultadoDaInvestigacao` (`achados`, `pessoais`, `cartao`, `texto(aPartirDe:)`) e `Investigador.responder`: lê e filtra o Retrato, valida projeto, Número da hipótese e argumentos, busca os Trechos de trabalho e, só com `alcance.pessoais`, os pessoais (5 e 3, ou 5 do período com a prioridade de tipos em `.retomada`), chama a função do Domínio e monta o texto: aviso de dados, `<investigacao>`, blocos limpos com tipo, data, projeto e Procedência, Trechos como `[n]`, `Corte`, a linha das fontes que faltaram, os textos fixos de cada ferramenta e a sugestão de `buscar_memoria` quando nada atende.
    - _Requirements: 1.8, 2.1, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.9, 3.10, 3.11, 4.11, 7.2, 7.3, 7.5, 7.9, 7.10, 10.13, 11.2, 11.9, 12.12, 13.3, 13.5, 13.13, 14.4, 14.11_
  - [x] 4.6 Property 1: nada sai do Alcance
    - Em `Tests/NucleoTests/AlcanceDaInvestigacaoTests.swift`, com `retratoDaMemoria`, `trechos`, `alcances` e um Acervo e um Buscador falsos: para os oito pedidos, toda Referência de item e todo Trecho do resultado satisfazem um predicado de referência escrito no teste a partir do Requisito 2; `pessoais` só traz o que `ehPessoal` diz; e filtrar duas vezes dá o mesmo que filtrar uma.
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 2.9, 2.10, 20.6_
  - [x] 4.7 Property 2: o Bloco de dados não deixa o texto escapar
    - Em `Tests/NucleoTests/BlocoDaInvestigacaoTests.swift`, com `textosSujos` nos Itens e nos Trechos: começa pelo aviso, tem uma `<investigacao>` e uma `</investigacao>`, nessa ordem, e nenhuma marca de bloco nem comentário HTML entre elas.
    - _Requirements: 3.1, 3.2_
  - [x]* 4.8 Property 4: a mesma memória dá a mesma resposta
    - Em `Tests/NucleoTests/InvestigadorDeterminismoTests.swift`: duas respostas iguais no mesmo instante, e o mesmo texto com as coleções do Retrato e os Trechos embaralhados.
    - _Requirements: 3.8_
  - [x]* 4.9 Exemplos do Investigador
    - Em `Tests/NucleoTests/InvestigadorTests.swift`: os campos de cada tipo de Item, a justificativa e "sem justificativa registrada", o sinal das Evidências e o pedido de classificação, os avisos de contradição e do Vigia, os Documentos e os Trechos do período com a prioridade de tipos, os campos dos Bloqueios; e as bordas: Retrato vazio em cada ferramenta, fonte que falha, Índice que lança, argumentos fora da faixa, datas inválidas e de um dia só, Hipótese inexistente, `pr` fora do histórico e avaliação sem argumentos; com um motor, um Revisor e um leitor de páginas que falham se chamados e um Acervo que conta gravações.
    - _Requirements: 1.8, 1.9, 3.5, 3.9, 3.10, 3.11, 3.12, 4.7, 4.8, 4.9, 4.11, 7.3, 7.5, 7.7, 7.9, 7.10, 10.12, 10.13, 11.2, 11.9, 12.12, 13.3, 13.5, 13.10, 13.12, 13.13, 13.14, 14.4, 15.13_

- [x] 5. Aplicação: Previsão e Simulador
  - [x] 5.1 Previsão do Porteiro
    - Em `Sources/Aplicacao/Porteiro.swift`: `Previsao` e `Porteiro.prever(_:pasta:contexto:)`, na mesma ordem de `autorizar` (Política do assistente, desconfiança, Molde aprovado, endereço liberado da conversa e Revisor), sem `usar`, `lembrar` nem `gravar`.
    - _Requirements: 17.2, 17.3, 17.11_
  - [x] 5.2 Property 17: a Previsão é o caminho da autorização, sem efeito
    - Em `Tests/NucleoTests/PrevisaoTests.swift`, com um gerador `acoesDoPorteiro(...)` no próprio arquivo e o `RevisorFalso` e o `AprovadorNaMao` como espiões: livre, pelo Molde ou endereço liberado se e só se `autorizar` libera sem chamar nenhum; recusada se e só se nega sem chamar nenhum; Revisor se e só se chama o Revisor; cartão se e só se chama o aprovador sem o Revisor; o Molde que nasceria é o que `autorizar` lembra; e `prever` deixa aprovações, usos e endereços iguais.
    - _Requirements: 16.3, 17.2, 17.3, 17.11_
  - [x] 5.3 Leituras sem efeito para a Simulação
    - Em `Sources/Aplicacao/AgendaDoAssistente.swift`: `evento(_ codigo:, em:) -> EventoNaAgenda?`. Em `Sources/Aplicacao/Piloto.swift`: `liberado(_ site:, em:) -> Bool`. Nenhuma das duas muda o estado.
    - _Requirements: 17.10, 18.1_
  - [x] 5.4 Simulador
    - Em `Sources/Aplicacao/Simulador.swift` (novo): `ContextoDaSimulacao` e `Simulador.simular`, com a capacidade e os campos de cada tipo, a tabela do design (Previsão, domínios fora do sandbox, `Reversibilidade`, travas de `EnderecoDaWeb`, site novo, evento pelo código com convidados e repetição, Pendência pelo `P…` com Desfazer e a chave do Vigia, Rotina por `agendador.montar` com as 3 próximas vezes, as vezes em 24 horas, o plano e a validade, e tarefa com o repositório, a cota de 24 horas, os textos fixos e até 5 Tópicos de Falhou e Precisou de você Ligados ao título), a frase do começo e o que ele não prevê.
    - _Requirements: 16.1, 16.2, 16.3, 16.4, 16.5, 16.6, 16.7, 17.1, 17.4, 17.5, 17.6, 17.7, 17.8, 17.9, 17.10, 18.1, 18.2, 18.3, 18.4, 18.5, 18.6, 18.7, 18.8, 18.9, 18.10, 18.11, 18.12_
  - [x]* 5.5 Property 18: a Simulação de uma Rotina é a do Agendador
    - Em `Tests/NucleoTests/SimulacaoDeRotinaTests.swift`, com um gerador `pedidosDeRotina(...)` no próprio arquivo e `RotinasFalsas` com números variados de Rotinas ativas.
    - _Requirements: 18.7, 18.8_
  - [x]* 5.6 Exemplos do Simulador
    - Em `Tests/NucleoTests/SimuladorTests.swift`: a frase do começo e o fim, os nove tipos, a falta de capacidade e de campos, o contexto que chega ao Porteiro, o Molde que cobre com a data e os usos, o caminho do Revisor, os motivos da Política, os domínios fora do sandbox, a tabela da `Reversibilidade`, editar sem cópia, as travas do endereço, o evento com convidados e repetido, o código que falta, a Pendência com Desfazer e a do Vigia, a Rotina pedida e sugerida, a cota de tarefas, o rascunho e as Lições; e, com espiões, nenhuma mudança em Pendências, Rotinas, eventos e fila.
    - _Requirements: 16.1, 16.2, 16.3, 16.4, 16.5, 16.6, 16.7, 17.1, 17.4, 17.5, 17.6, 17.7, 17.8, 17.9, 17.10, 18.1, 18.2, 18.3, 18.4, 18.5, 18.6, 18.9, 18.10, 18.11, 18.12_

- [x] 6. Aplicação: as ferramentas nas Sessões
  - [x] 6.1 Instruções
    - Em `Sources/Aplicacao/Instrucoes.swift`: `blocoDoRaciocinio(comHipoteses:comSimular:)` e `blocoDaInvestigacao`, com o texto do design; `comRaciocinio`, `comHipoteses` e `comSimular` em `doChat` e `doAssistente`, com padrão falso, para nada que chama mudar ainda.
    - _Requirements: 19.1, 19.2, 19.3, 19.4, 19.5, 19.6_
  - [x] 6.2 Agente guarda o começo da tarefa
    - Em `Sources/Aplicacao/Agente.swift`: `trabalhar` guarda a hora de começo junto de `estado.inicios`, e `registrar` a põe em `iniciado` no Registro da tarefa em andamento.
    - _Requirements: 12.13_
  - [x] 6.3 Atendente: investigar
    - Em `Sources/Aplicacao/Atendente.swift`: `investigador`, `hipoteses` e `simulador` no `init`; `.investigar`, `.hipoteses` e `.simular` em `capacidadesAtuais`, com e sem Mac; `.investigar` em `autorizacaoDeDelegacao`; os três métodos no `Balcao`; `investigar(_:em:)` com `conferir`, os `AssuntoLigavel` não marcados de `.retomada`, `.doAssunto`, `trancar` e Vestígios com Item pessoal, a numeração dos Trechos pela conversa e as Leituras; os blocos de `Instrucoes` ligados ao abrir a Sessão; `Atividade.investigando` e `.simulando` em `receber`, com os rótulos "Consultando a memória do app" e "Simulando antes de fazer" no `switch` de `Sources/App/ConversarView.swift` no mesmo passo.
    - _Requirements: 1.1, 2.11, 2.12, 2.13, 2.14, 2.15, 3.6, 3.7, 14.10, 19.1, 19.8, 19.9, 20.4_
  - [x] 6.4 Preparo e Preparador
    - Em `Sources/Aplicacao/Preparo.swift`: o fechamento `investigar` nos `Ajustes`, `.investigar` em `capacidades` (nunca `.hipoteses` nem `.simular`) e `investigar` com `.daSessaoSozinha(pessoais:, comPendencias: ajustes.lerPendencias != nil)`, a marca pessoal e os Vestígios e a numeração pelo `chat`. Em `Sources/Aplicacao/Preparador.swift`: `investigador` no `init`, posto nos `Ajustes` em `rodar`, com `Instrucoes.blocoDaInvestigacao` acrescentado às instruções; `curar` e `analisar` ficam como estão.
    - _Requirements: 1.2, 1.3, 1.7, 2.10, 2.16, 3.6, 8.8, 14.11, 19.5_
  - [x] 6.5 Delegação
    - Em `Sources/Aplicacao/Delegador.swift`: `investigar` em `ConsultasDeDelegacao` e em `doApp`; `.investigar` em `FerramentasDaDelegacao.capacidades` só com `investigar` nas Permissões efetivas; `investigar` com `.daDelegacao(permissoes, pessoais:)`, `pessoalLido` e a numeração a partir de 1; a linha de `blocoDaInvestigacao` nas instruções do Pesquisador e do Conferente com `investigar`.
    - _Requirements: 1.4, 1.5, 2.17, 3.6, 8.8, 19.6, 20.6_
  - [x] 6.6 Atendente: Hipóteses, nota e cartão
    - Em `Sources/Aplicacao/Atendente.swift`: `registrarHipotese(_:em:)` com a Procedência da conversa, `pessoal` e a Confiança pela marca, a `NotaDeHipotese` e o texto ao Claude; `investigar` põe ou troca o `CartaoDeHipotese` da mesma Hipótese na resposta e acrescenta "Só a pessoa confirma ou refuta, no cartão."; e, para a janela, `desfazerHipotese`, `confirmarHipotese`, `refutarHipotese` e `manterHipoteseAberta`, que gravam o Assunto e mostram a Situação encontrada quando a Hipótese já não está aberta.
    - _Requirements: 5.5, 5.6, 5.7, 5.11, 5.12, 5.13, 5.14, 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7_
  - [x] 6.7 Atendente: simular
    - Em `Sources/Aplicacao/Atendente.swift`: `simular(_:em:)` com `conferir`, o `ContextoDaSimulacao` (`contexto(chat)`, a `pasta`, as capacidades, os `P1`… da Sessão e a mensagem mais nova da pessoa) e o Simulador.
    - _Requirements: 16.6, 17.1, 18.4, 18.5_
  - [x] 6.8 Testes das marcas e do Alcance nas Sessões
    - Em `Tests/NucleoTests/RaciocinioNasSessoesTests.swift`: as capacidades do Atendente com e sem Mac, do Preparo, da Delegação com e sem `investigar` e da Curadoria; um Item pessoal marca e grava o Assunto antes do texto; com o arquivo de chats quebrado, só o motivo; os Vestígios; `pessoais: true` sem Item pessoal não marca; o Preparo marca o Aviso; a Delegação liga `leuPessoal`; os Trechos seguem a numeração da conversa e entram nas Leituras; `retomar_trabalho` cita só códigos de Assuntos não marcados, sem o texto deles.
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.7, 2.11, 2.12, 2.13, 2.14, 2.15, 2.16, 2.17, 3.6, 3.7, 14.10, 14.11_
  - [x]* 6.9 Exemplos das Hipóteses, da Simulação, das Instruções e do Agente nas Sessões
    - Em `Tests/NucleoTests/HipotesesNoAtendenteTests.swift`, `InstrucoesDoRaciocinioTests.swift` e `AgenteTests.swift`: Assunto pessoal, marcado e limpo dão `pessoal` e Confiança certos; a nota e o Desfazer, inclusive o que não deu; o cartão, a troca na mesma resposta, Confirmar, Refutar, Manter aberta e a Hipótese já concluída; texto avulso não grava; sem cartão no Preparo e na Delegação; o Caderno começa em H1 e não grava por cima de um arquivo estragado; `simular_acao` chega ao Simulador com o contexto da Sessão; as linhas de cada ferramenta nos prompts; as atividades no Retrato; o Registro guarda `iniciado` com o relógio falso e um `estado.json` antigo abre.
    - _Requirements: 5.5, 5.6, 5.7, 5.11, 5.12, 5.14, 6.5, 6.6, 7.2, 8.1, 8.2, 8.3, 8.6, 8.7, 8.8, 12.13, 12.14, 17.1, 19.1, 19.2, 19.3, 19.4, 19.5, 19.6, 19.8, 19.9_

- [x] 7. Checkpoint: Aplicação
  - Rodar `swift build` e `swift test`. Conferir que as propriedades 1, 2 e 17 passam com ao menos 100 iterações, que os testes de `RaciocinioNasSessoesTests` passam e que os testes de hoje das conversas, do Preparo e da Delegação continuam passando. Perguntar à pessoa se algo ficou em dúvida antes de seguir.
  - _Requirements: 2.1, 2.12, 17.2_

- [x] 8. Infra
  - [x] 8.1 Arquivo das Hipóteses
    - Em `Sources/Infra/Local/HipotesesEmArquivo.swift` (novo): `ArquivoDeHipoteses` com `ArquivoSoSeu.gravar` e `JSONEncoder` com `.prettyPrinted` e `.sortedKeys`, vazio quando o arquivo não existe. Em `Sources/Infra/PastasProtegidas.swift`: `conhecimento/hipoteses.json` em `daMemoriaQueEvolui`. Em `Sources/Infra/Configuracao.swift`: `hipoteses`.
    - _Requirements: 6.1, 6.2, 6.6_
  - [x] 8.2 Argumentos e declarações das Ferramentas de investigação
    - Em `Sources/Infra/ACP/ArgumentosDaInvestigacao.swift` (novo): `ler(_:_:calendario:comPessoais:)`, com as faixas de cada ferramenta, as datas por `ServidorMCP.periodo` e as mensagens de formato; `declaracoes(comPessoais:privado:)`, com `readOnlyHint`, sem `_meta` e, com `privado`, a frase de privacidade.
    - _Requirements: 3.11, 3.12, 19.7, 21.3, 21.5, 21.6_
  - [x] 8.3 Servidor do chat
    - Em `Sources/Infra/ACP/ServidorDoChat.swift`: `porCapacidade` com `.investigar`, `.hipoteses` e `.simular`, sem `visivel`; o despacho das oito por `ArgumentosDaInvestigacao.ler`, de `registrar_hipotese` e de `simular_acao` por `tipo`, com os campos de cada um; `investigar` no `enum` de `ferramentas` de `delegar`.
    - _Requirements: 1.1, 16.2, 16.7, 19.7, 20.5_
  - [x] 8.4 Acervo em arquivo
    - Em `Sources/Infra/Conhecimento/AcervoEmArquivo.swift` (novo): `AcervoDaMemoria` que só lê `conhecimento/diario.json`, `conhecimento/pendencias.json`, as Memórias de projeto com a Procedência reconciliada na memória, as Seções de trabalho do `MEMORIA.md`, `planos/`, `estado.json`, `rotinas.json`, `acompanhamentos/` e `conhecimento/hipoteses.json`, com uma `FalhaDaFonte` com o nome de cada arquivo que falta ou não abre.
    - _Requirements: 21.1, 21.2, 21.7_
  - [x] 8.5 Servidor MCP do memoria
    - Em `Sources/Infra/Conhecimento/ServidorMCP.swift`: `investigador` no `init`; `tools/list` com `declaracoes(comPessoais: false, privado: true)`; `tools/call` das oito com `comPessoais: false`, `projeto` traduzido pela mesma função de `buscar_memoria`, `.doClaudeCode` e Trechos a partir de 1. Em `Sources/Memoria/main.swift`: `memoria mcp` monta o `Investigador` com `AcervoEmArquivo(pasta: Configuracao.pasta)` e `Consultas` sobre a `BuscaSobDemanda`.
    - _Requirements: 1.6, 2.5, 21.3, 21.4_
  - [x] 8.6 Testes do servidor MCP: só leitura e nada pessoal
    - Em `Tests/AdaptadorTests/InvestigacaoMCPTests.swift`, numa pasta temporária com todos os arquivos do App, inclusive Itens pessoais e um MEMORIA.md com seções pessoais: `tools/list` tem as oito sem `pessoais` e com a frase de privacidade; uma chamada de cada não muda nenhum byte nem data de modificação; nada pessoal sai; só as Seções de trabalho do MEMORIA.md entram; `projeto` aceita pasta e `dono/repo`; um arquivo ausente vira a linha da fonte que faltou.
    - _Requirements: 1.6, 2.5, 21.1, 21.2, 21.3, 21.4, 21.5, 21.6, 21.7_
  - [x]* 8.7 Outros testes de Adaptador
    - Em `Tests/AdaptadorTests/HipotesesInfraTests.swift` e nos testes de hoje do servidor do chat: `HipotesesEmArquivo` grava com 0600 e de uma vez e abre o arquivo ausente; `PastasProtegidas.lista` tem `hipoteses.json`; as declarações novas do `ServidorDoChat` não têm `_meta`, as oito têm `readOnlyHint` e cada capacidade traz só as suas; `delegar` aceita `investigar`; um `especialistas.json` gravado antes desta spec abre igual; o teste que confere o conjunto exato de ferramentas de uma conversa passa a contar as novas, visíveis ou atrás da busca, como o servidor falso as reportar.
    - _Requirements: 1.1, 6.1, 6.2, 6.6, 19.7, 20.3, 20.5_

- [x] 9. Checkpoint: Infra
  - Rodar `swift build`, `swift test` e `scripts/testar-adaptador.sh`. Conferir que `InvestigacaoMCPTests` passa e que `memoria mcp` compila no modo release. Perguntar à pessoa se algo ficou em dúvida antes de seguir.
  - _Requirements: 1.6, 21.1_

- [x] 10. App
  - [x] 10.1 Painel
    - Em `Sources/App/Painel.swift`: criar o `CadernoDeHipoteses` com `configuracao.hipoteses`, o `AcervoDoApp`, o `Investigador` e o `Simulador` (com o Porteiro, o sandbox, a Agenda do assistente, o Piloto, o Livro, o Agendador, o estado e os Limites do agente, os repositórios e o Caderno de projetos), passá-los ao Atendente, ao `Preparador` e a `ConsultasDeDelegacao.doApp`, e publicar as Hipóteses e o erro de leitura para a camada Hipóteses, com a ordem das abertas primeiro.
    - _Requirements: 1.1, 1.2, 1.4, 9.2, 9.11_
  - [x] 10.2 Nota e Cartão de hipótese na conversa
    - Em `Sources/App/ConversarView.swift` e `Sources/App/Conversas.swift`: `NotaDeHipoteseView` (com Desfazer, "Desfeito" e "Não deu para desfazer: ela mudou") e `CartaoDeHipoteseView` (Número, texto, quantas Evidências de cada fonte e Confirmar, Refutar e Manter aberta, ou a Situação final), ligados às ações do Atendente.
    - _Requirements: 5.11, 5.13, 5.14, 8.1, 8.4, 8.6, 8.7_
  - [x] 10.3 Camada Hipóteses
    - Em `Sources/App/MemoriaArquivoView.swift` e `Sources/App/HipotesesView.swift` (novo): a camada Hipóteses depois de Diário, com os campos de cada Hipótese, Confirmar, Refutar e Descartar nas abertas, Reabrir nas outras, Esquecer com confirmação e o motivo quando o arquivo não abre.
    - _Requirements: 9.1, 9.2, 9.3, 9.4, 9.5, 9.6, 9.7, 9.8, 9.10, 9.11_

- [ ] 11. Fechamento
  - Atualizar o `README.md`: as dez Ferramentas de raciocínio na tabela da conversa e na do assistente, o que cada uma lê e onde aparece; as oito nas Rotinas, na Iniciativa, nos Especialistas ("Investigar a memória") e no Claude Code, com `scripts/instalar-mcp.sh` para atualizar o `memoria`; a camada Hipóteses e `conhecimento/hipoteses.json`; e, em "O que vai para fora", que o resultado delas vai só à Anthropic, nas Sessões em que aparecem, e nunca ao Gemini nem à OpenAI. Registrar no `CHANGELOG.md`. Rodar `swift test` e `scripts/testar-adaptador.sh` completos. No app empacotado, conferir a camada Hipóteses, a nota, o cartão, a opção do Especialista e as atividades, e, numa conversa de verdade, que o Claude encontra `consultar_decisoes` e `simular_acao` pela busca de ferramentas.
  - _Requirements: 1.6, 9.1, 19.7, 20.2_

## Notes

- As tarefas "Property N" usam `verificarPropriedade`, com RNG semeado e ao menos 100 iterações, e ligam uma a uma às propriedades do design. Não entra dependência nova no `Package.swift`.
- As tarefas sem asterisco incluem os testes que guardam a privacidade e a autorização: as Properties 1, 2, 7 e 17, os testes das marcas nas Sessões (6.8) e os do servidor MCP (8.6). As outras propriedades e exemplos são opcionais.
- Cada teste novo fica no seu arquivo, para as tarefas de uma mesma onda não mexerem no mesmo lugar. `NucleoTests` depende só de Domínio e Aplicação; o que fala com disco ou com os servidores vai para `AdaptadorTests`.
- Ao estender um `enum` ou um protocolo, atualizar no mesmo passo os `switch` exaustivos, as conformidades e os falsos. Nunca oferecer uma capacidade antes de ela estar ligada no Painel.
- Nada gasta plano nos testes: o Claude, o Gemini e as páginas entram por falsos ou pelo servidor falso.

## Task Dependency Graph

```json
{
  "waves": [
    {"id": 0, "tasks": ["1.1", "1.2", "1.3", "2.17"]},
    {"id": 1, "tasks": ["1.4", "1.6"]},
    {"id": 2, "tasks": ["1.5", "2.1", "2.3", "2.9", "2.11", "2.13", "2.15"]},
    {"id": 3, "tasks": ["1.7", "1.8", "1.9", "1.10", "2.2", "2.4", "2.5", "2.7", "2.10", "2.12", "2.14", "2.16"]},
    {"id": 4, "tasks": ["2.6", "2.8", "2.18"]},
    {"id": 5, "tasks": ["3"]},
    {"id": 6, "tasks": ["4.1", "4.2", "4.3", "5.1", "5.3", "6.1", "6.2"]},
    {"id": 7, "tasks": ["4.4", "5.2"]},
    {"id": 8, "tasks": ["4.5", "5.4"]},
    {"id": 9, "tasks": ["4.6", "4.7", "4.8", "4.9", "5.5", "5.6", "6.3", "6.4", "6.5"]},
    {"id": 10, "tasks": ["6.6", "6.8"]},
    {"id": 11, "tasks": ["6.7"]},
    {"id": 12, "tasks": ["6.9"]},
    {"id": 13, "tasks": ["7"]},
    {"id": 14, "tasks": ["8.1", "8.2", "8.4"]},
    {"id": 15, "tasks": ["8.3", "8.5"]},
    {"id": 16, "tasks": ["8.6", "8.7"]},
    {"id": 17, "tasks": ["9"]},
    {"id": 18, "tasks": ["10.1", "10.2"]},
    {"id": 19, "tasks": ["10.3"]},
    {"id": 20, "tasks": ["11"]}
  ]
}
```
