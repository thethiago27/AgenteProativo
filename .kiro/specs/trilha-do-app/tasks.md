# Implementation Plan

## Overview

As tarefas constroem a Trilha de baixo para cima: primeiro o Domínio puro (tipos, limpeza, linha, retenção, leitura e o Coletor do turno, cada função com a sua propriedade), depois a Aplicação (a porta, o contexto, a Trilha com o Gravador e os decoradores), os Passos dentro dos componentes que decidem, a Infra (disco, motores, clientes da internet e as fábricas da `Configuracao`), o App (Painel, Ajustes e a Janela da Trilha) e o Comando trilha. As tarefas 3, 8, 12 e 14 são checkpoints. Siga a ordem das ondas do grafo no fim.

## Tasks

- [x] 1. Domínio da Trilha
  - [x] 1.1 Tipos do Passo e do Rastro
    - Em `Sources/Dominio/Trilha.swift` (novo): `NivelDaTrilha`, `OrigemNaTrilha`, `CategoriaDoPasso`, `TipoDePasso` (com os `rawValue` do design e `categoria` pelo prefixo; `trilha.*` e `protocolo` são `.app`), `PontoDeDecisao`, `Rastro` (com `Rastro.app`) e `PassoDaTrilha`, com as constantes `maximoDaDescricao = 300`, `maximoDoCampo = 2_000`, `maximoDoTexto = 100_000` e `maximoDoProtocolo = 1_000_000`.
    - O `init` de `PassoDaTrilha` arredonda `quando` para milissegundos e começa com `ordem = 0`, `falhou = false`, `campos`, `conteudo` e `cortados` vazios.
    - _Requirements: 1.2, 6.1_
  - [x] 1.2 Limpeza do Passo
    - Em `Sources/Dominio/LimpezaDaTrilha.swift` (novo): `Limites`, `limites(para:)` (o do protocolo para `.protocolo`), `preparar(_:)` e `semConteudo(_:)`.
    - Ordem de `preparar`: Descrição em uma linha (quebras e espaços repetidos viram um espaço); para cada texto, pré-corte em 4× o limite, `Segredos.ocultar`, corte no limite e soma do que saiu em `cortados[chave]` (Campos com a chave do Campo, Conteúdo com a chave do texto, Descrição com `descricao`).
    - _Requirements: 3.1, 3.4, 3.5, 3.6, 3.7, 22.4, 22.5_
  - [x] 1.3 Linha JSON e dia do arquivo
    - Em `Sources/Dominio/LinhaDaTrilha.swift` (novo): `codificar` (`JSONEncoder` com `.sortedKeys` e `.withoutEscapingSlashes`, datas ISO 8601 em UTC com milissegundos, `categoria` derivada, chaves vazias e nulas fora, `\n` no fim), `decodificar` (nulo para linha vazia, incompleta ou que não é Passo; ignora `categoria`), `dia(de:fuso:)` e `temAssunto(_:em:)`.
    - _Requirements: 1.1, 1.2_
  - [x] 1.4 Retenção
    - Em `Sources/Dominio/RetencaoDaTrilha.swift` (novo): `ArquivoDaTrilha`, `dias(_:)` (padrão 7, de 1 a 30), `maximoEmBytes(_:)` (padrão 500 MB, de 50 a 5.000 MB) e `paraApagar(_:hoje:dias:maximo:)`: primeiro os dias fora do prazo, depois, enquanto a soma passar, o dia mais antigo inteiro (Trilha e protocolo juntos), nunca `hoje`.
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7_
  - [x] 1.5 Leitura: filtro, Fios, páginas, texto, visão e comando
    - Em `Sources/Dominio/LeituraDaTrilha.swift` (novo): `ChaveDoFio` (Assunto > tarefa > Plano > Rotina > Origem), `Fio`, `FiltroDaTrilha.aceita` (busca sem caixa e sem acento na Descrição, nos Campos e no Conteúdo; `tipo` por começo; `identificador` pelo começo de qualquer id do Rastro), `Fios.agrupar`, `PaginaDaTrilha.mostrar` (500 por página), `TextoDoPasso` (`linha`, `detalhe`, `duracao`), `VisaoDaTrilha` (com `Vazia`) e `PedidoDoComando.ler` (`seguir` com `--origem`, `--tipo`, `--falhas`, `--completa` e `--protocolo`; `ver` com identificador de 8 ou mais caracteres e `--protocolo`; `dias`; `Erro.uso` e `Erro.identificadorCurto`).
    - _Requirements: 23.4, 23.5, 23.6, 23.7, 23.9, 23.10, 23.11, 23.12, 23.13, 23.20, 24.4, 24.5, 24.6, 24.7, 24.12_
  - [x] 1.6 Coletor do turno
    - Em `Sources/Dominio/ColetorDoTurno.swift` (novo): `Situacao`, `Novidade`, `receber(_:em:)` e `terminar(motivo:falhou:em:)`, com as regras do design: pensamento e texto fechados antes de cada `ferramenta.inicio`; um início e um fim por id; id que só aparece em atualização começa na hora; a primeira situação final fecha e as outras são ignoradas; interrompida no fim do Turno; um `adaptador.aviso` por tipo com a contagem; `modelo.plano` na hora; `modelo.fim` com as contas e o último uso; Rastro do Turno em todos e `chamada` nos de ferramenta; sem textos guardados com `comConteudo` falso.
    - _Requirements: 6.2, 7.3, 7.4, 7.5, 7.6, 7.8, 8.1, 8.2, 8.3, 8.4_
  - [x] 1.7 Caminho da decisão e motivo do Assunto
    - Em `Sources/Dominio/CaminhoDaDecisao.swift` (novo): `CaminhoDaDecisao` com as `Etapa` do design, `passar` e `texto` (etapas separadas por " › ").
    - Em `Sources/Dominio/Assuntos.swift`: `MotivoDoAssunto` e `Assuntos.motivo(_:em:agora:tempoParaNovo:)`, com a mesma conta de `Assuntos.destino`.
    - _Requirements: 15.1, 17.1_
  - [x] 1.8 Geradores da Trilha
    - Em `Tests/NucleoTests/GeradorDaTrilha.swift` (novo), numa `extension Gerador`: `passoDaTrilha(tipo:)`, `textoComSegredos()`, `novidadesDoTurno()`, `arquivosDaTrilha()` e `entregasComAssuntos()`, como no Testing Strategy do design.
    - _Requirements: 3.1, 3.5, 4.5, 5.3, 7.3, 23.12_
  - [x] 1.9 Property 2: nenhum segredo de formato conhecido chega ao arquivo
    - Em `Tests/NucleoTests/LimpezaSegredosTests.swift` (novo), com `textoComSegredos`: depois de `LimpezaDaTrilha.preparar`, nenhum segredo gerado aparece na Descrição, nos Campos nem no Conteúdo, com os limites comuns e os do protocolo, inclusive os segredos perto de 100.000 e de 4× esse limite e a chave PEM cortada.
    - _Requirements: 3.1, 22.4_
  - [x]* 1.10 Property 3: o corte cabe e conta o que tirou
    - Em `Tests/NucleoTests/LimpezaCorteTests.swift` (novo): tamanhos de vazio a 5× os limites; Descrição em uma linha com até 300; Campos até 2.000; Conteúdo até 100.000 (1.000.000 no protocolo); texto e `cortados` iguais aos de um modelo de referência escrito no teste; `cortados` só para o que perdeu algo.
    - _Requirements: 3.4, 3.5, 3.6, 3.7, 22.5_
  - [x] 1.11 Property 4: a linha vai e volta igual
    - Em `Tests/NucleoTests/LinhaDaTrilhaTests.swift` (novo): um único `\n` no fim; `decodificar(codificar(p)) == p`; `codificar` do decodificado dá os mesmos bytes; `dia(de:fuso:)` igual ao dia de `quando` num `Calendar` com o fuso gerado.
    - _Requirements: 1.1, 1.2_
  - [x] 1.12 Property 6: a limpeza respeita prazo, limite e hoje
    - Em `Tests/NucleoTests/RetencaoDaTrilhaTests.swift` (novo), com `arquivosDaTrilha`: nunca hoje; todos os dias fora do prazo; depois de apagar, a soma cabe ou só sobra hoje; dias apagados por limite mais antigos que os que ficaram; nenhum dia do prazo apagado quando a soma já cabe; os dois arquivos de um dia saem juntos. Mais os exemplos das faixas de `dias` e `maximoEmBytes` (0, 1, 30, 31, negativos, 49, 5.001 e nulo).
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7_
  - [x]* 1.13 Property 8: o Coletor conserva o texto e pareia as ferramentas
    - Em `Tests/NucleoTests/ColetorDoTurnoTests.swift` (novo), com `novidadesDoTurno`: junção dos `modelo.texto` e dos `modelo.pensamento` igual à dos pedaços; nada sai depois do `ferramenta.inicio` que o fechou; um início antes de um fim por id; interrompida sem situação final; última entrada e saída no fim; contas do `modelo.fim`; um `adaptador.aviso` por tipo; Rastro do Turno e `chamada`.
    - _Requirements: 6.2, 7.3, 7.4, 7.6, 7.8, 8.1, 8.2, 8.3, 8.4_
  - [x]* 1.14 Property 12: o motivo do Assunto segue a regra
    - Em `Tests/NucleoTests/MotivoDoAssuntoTests.swift` (novo): para destinos, Assuntos com horas, instantes e tempos gerados, o Assunto é o de `Assuntos.destino` e o motivo segue a tabela do Requisito 17.1.
    - _Requirements: 17.1_
  - [x]* 1.15 Property 13: filtro, Fios e páginas mostram o que devem
    - Em `Tests/NucleoTests/LeituraDaTrilhaTests.swift` (novo): correção e completude de `FiltroDaTrilha.aceita` para combinações geradas, ordem do arquivo, páginas de 500 sem buraco nem repetição, `temMais`, um Fio por Passo pela ordem das chaves, soma de `quantos` e Fios do mais recente para o mais antigo.
    - _Requirements: 23.5, 23.7, 23.9, 23.10, 23.11, 23.12, 24.4, 24.6_
  - [x]* 1.16 Exemplos do Domínio da leitura
    - Em `Tests/NucleoTests/VisaoDaTrilhaTests.swift` (novo): `TextoDoPasso.linha` e `detalhe`; `VisaoDaTrilha` abre no Fio Tudo, recebe ao vivo só no dia mostrado e distingue as duas telas vazias; `PedidoDoComando.ler` para cada comando e opção, identificador com 7 caracteres e opção desconhecida.
    - _Requirements: 23.4, 23.13, 23.20, 24.5, 24.7, 24.12_

- [x] 2. Aplicação: porta, contexto, Trilha e decoradores
  - [x] 2.1 Porta, contexto e ajustes
    - Em `Sources/Aplicacao/Trilha.swift` (novo): `Anotador` (`anotar`, `querConteudo`, `querProtocolo`), `ContextoDaTrilha` (`@TaskLocal rastro` e `atual(ou:)`), as extensões `anotar(_:_:campos:duracao:falhou:rastro:conteudo:)` e `decidir(_:_:resultado:motivo:campos:falhou:conteudo:)` (o fechamento do Conteúdo só roda com `querConteudo`; `decidir` põe `ponto` e `resultado` nos Campos), `AjustesDaTrilha`, `SituacaoDaTrilha` e o protocolo `ArquivosDaTrilha`.
    - _Requirements: 6.1, 6.6_
  - [x] 2.2 Trilha e Gravador
    - No mesmo arquivo: `final class Trilha: Anotador` com o `Mutex` do estado (ajustes, dia cheio, Assuntos apagados, corte, falha), os `Atomic<Int>` da ordem e da fila, a fila `AsyncStream<Pedido>` sem limite próprio e a tarefa que a consome; `anotar` como no design (Nível, protocolo, Conteúdo, Assunto apagado, Rastro vazio, ordem, limite da fila e perdidos); `mudar`, `situacao`, `novidades()`, `apagar(conversa:)`, `apagarTudo()` e `encerrar(prazo:)`.
    - `actor Gravador`: corte do apagar tudo, `trilha.perdas` antes do Passo seguinte, `LimpezaDaTrilha.preparar`, dia cheio sem Conteúdo e um `trilha.cheia` por dia, `acrescentar` no dia ou no protocolo, `novidades` sem os de protocolo, limpeza pela `RetencaoDaTrilha` ao abrir, na virada do dia e a cada 10 MB, reescrita dos dias sem o Assunto e do protocolo sem as Sessões dele, `trilha.apagada` depois de apagar tudo, e falha de disco em `situacao.falha`.
    - _Requirements: 1.4, 1.5, 1.8, 1.9, 1.10, 1.11, 1.12, 2.2, 2.3, 2.4, 2.7, 4.5, 4.6, 4.7, 4.8, 4.9, 5.1, 5.2, 5.3, 5.4, 5.5, 22.2_
  - [x] 2.3 Falsos da Trilha
    - Em `Tests/NucleoTests/FalsosDaTrilha.swift` (novo): `AnotadorEmMemoria` (guarda os Passos, com `querConteudo` e `querProtocolo` ajustáveis) e `ArquivosDaTrilhaEmMemoria` (linhas por dia e por protocolo, que pode ser travado, destravado e mandado falhar).
    - _Requirements: 1.4, 1.8, 1.10_
  - [x] 2.4 Decoradores
    - Em `Sources/Aplicacao/DecoradoresDaTrilha.swift` (novo): `TriadorNaTrilha`, `AprendizNaTrilha`, `OlhoNaTrilha` e `AprovadorNaTrilha`, que repassam à base sem mudar nada, relançam o mesmo erro e entregam os Passos do design. O `OlhoNaTrilha` não grava `igual`, usa a Origem tela e nunca lê o título da janela, o assunto nem o resumo.
    - _Requirements: 12.1, 12.2, 12.3, 13.2, 13.3, 20.3, 20.4_
  - [x] 2.5 Property 1: o Nível manda no que é gravado
    - Em `Tests/NucleoTests/NivelDaTrilhaTests.swift` (novo), com `verificarPropriedadeAsync`, a Trilha e o `ArquivosDaTrilhaEmMemoria`: Passos gerados de todos os Tipos, intercalados com mudanças de Nível e de `protocolo`; cada gravado segue o Nível de quando chegou; nada com Desligada; Conteúdo vazio com Resumo; Conteúdo do Passo limpo com Completa; `protocolo` só com o ajuste e Completa.
    - _Requirements: 2.2, 2.3, 2.4, 2.7, 22.2_
  - [x]* 2.6 Property 5: a ordem é a de chegada, e nada some sem ser contado
    - Em `Tests/NucleoTests/OrdemDaTrilhaTests.swift` (novo): com o arquivo travado e limites de fila gerados, ordem estritamente crescente na ordem de entrega; gravados + deixados de fora = entregues; cada `trilha.perdas` com o número certo, logo antes do primeiro Passo gravado depois da falta.
    - _Requirements: 1.5, 1.10, 1.11, 1.12_
  - [x] 2.7 Property 7: apagar um Assunto não deixa rastro e não mexe no resto
    - Em `Tests/NucleoTests/ApagarAssuntoTrilhaTests.swift` (novo), com `entregasComAssuntos`: apagar X num ponto gerado, com Passos de X na fila e chegando depois; nenhuma linha com X; nenhuma linha do protocolo com Sessão de X; as outras na mesma ordem; nada de X gravado depois.
    - _Requirements: 5.3, 5.4, 5.5_
  - [x] 2.8 Property 9: os decoradores não mudam nada e gravam o que passou
    - Em `Tests/NucleoTests/DecoradoresDaTrilhaTests.swift` (novo): para entradas e resultados gerados (valor ou erro) das quatro bases falsas, resultado igual ao da base ou o mesmo erro; os Passos esperados, com os valores da base e a marca de falha; e, para títulos, assuntos e resumos gerados, em qualquer Nível, nenhum deles em campo algum dos Passos do Olho.
    - _Requirements: 12.1, 12.2, 12.3, 13.2, 13.3, 20.3, 20.4_
  - [x]* 2.9 Exemplos da Trilha
    - Em `Tests/NucleoTests/TrilhaTests.swift` (novo): `anotar` volta com o arquivo travado; falha do arquivo vira `situacao.falha` e o Passo seguinte é gravado; limite pequeno deixa o resto do dia sem Conteúdo com um `trilha.cheia`; `apagarTudo` com Passos na fila e `trilha.apagada` como primeira linha; Rastro vazio completado pelo `ContextoDaTrilha` e, fora dele, Origem app; `encerrar` espera a fila até o prazo.
    - _Requirements: 1.4, 1.8, 1.9, 4.8, 4.9, 5.1, 5.2, 6.6_

- [x] 3. Checkpoint: núcleo da Trilha
  - Rodar `source scripts/_xcode.sh && swift build` e `swift test --filter 'Limpeza|LinhaDaTrilha|RetencaoDaTrilha|ColetorDoTurno|MotivoDoAssunto|LeituraDaTrilha|VisaoDaTrilha|NivelDaTrilha|OrdemDaTrilha|ApagarAssuntoTrilha|DecoradoresDaTrilha|TrilhaTests'`. Todos passam antes de seguir; pergunte se algo ficar em dúvida.

- [x] 4. Aplicação: decisões e trabalho nos componentes
  - [x] 4.1 Agente
    - Em `Sources/Aplicacao/Agente.swift`: `anotador` no `init`; `decidir` devolve também a trava; `decisao triagem` em `captar`; `decisao fila` no fim de `ciclo` quando há fila e nada começou (pausa, `adiadoAte` ou `tarefasPorDia`); `trabalhar` envolvido no Rastro de Origem tarefa, com `trabalho.inicio` (tentativa, limite, Lições, lembranças) e `trabalho.fim` (situação, detalhe, PR, duração, inclusive adiado pelo plano, pausado e retirado); `decisao autonomia` em `resolver` com o veredito, `estado.confianca`, a resposta e o `Bool` devolvido; `decisao publicacao` em `concluir`; `decisao controle` em `pedir`, `retirar`, `pausar`, `retomar` e `desfazer`.
    - _Requirements: 6.1, 14.1, 14.2, 14.3, 14.4, 14.5, 14.6, 14.7, 14.8_
  - [x] 4.2 Porteiro
    - Em `Sources/Aplicacao/Porteiro.swift`: `anotador` no `init`; em `autorizar([Acao]…)`, um `CaminhoDaDecisao` por ação, preenchido em cada etapa (política, desconfiança, sem conversa, sem aprovador, Molde, endereço, Revisor ou falha dele, Pedido de permissão, cancelado) e entregue num `defer` com o `Bool` final de cada posição e um `grupo` quando são várias ações; `decisao rotinaPedida` em `duvida`; `decisao chrome` em `passarControle`.
    - _Requirements: 15.1, 15.2, 15.3, 15.4, 15.5, 15.6_
  - [x] 4.3 Roteador e Equipe
    - Em `Sources/Aplicacao/Roteador.swift`: `anotador` e `decisao roteador` em `escolher` (candidatos, parecer ou falha, corte, faixa, escolhido e motivo), com falha quando não há candidato. Em `Sources/Aplicacao/Equipe.swift`: `decisao equipe` em `despachar`; cada Subagente roda no Rastro de Origem subagente com o rótulo e a tarefa, entre um `trabalho.inicio` e um `trabalho.fim`.
    - _Requirements: 6.4, 16.1, 16.2, 16.3, 16.4, 16.5_
  - [x] 4.4 Atendente
    - Em `Sources/Aplicacao/Atendente.swift`: `anotador` no `init`; `enviar` entrega `pessoa.mensagem` e roda `responder` no Rastro de Origem conversa com o Assunto e um Turno novo; `decisao contexto` ao abrir a Sessão; `decisao teto` na troca pelo orçamento; `decisao reabertura` depois de `SessaoPerdida`; `decisao marca` quando o Assunto vira pessoal ou suspeito; `pessoa.acao` nas ações públicas da tabela do design; em `apagar`, um `pessoa.acao` com Rastro sem Assunto e sem título.
    - _Requirements: 6.2, 13.1, 13.4, 13.5, 13.9, 17.2, 17.3, 17.4, 17.5_
  - [x] 4.5 Iniciativa, Agendador e Acompanhador
    - Em `Sources/Aplicacao/Iniciativa.swift`: `decisao iniciativa` em `passar`, cada Momento e a Chamada livre no Rastro de Origem iniciativa com `trabalho.fim`, e `pessoa.acao` em `dispensar` e `avaliar`. Em `Sources/Aplicacao/Agendador.swift`: `decisao rotina` (roda agora ou `espera`/`reservarVaga`) e `executar` no Rastro de Origem rotina com `trabalho.fim`; `verificar` no Rastro de Origem acompanhamento. Em `Sources/Aplicacao/Acompanhador.swift`: `trabalho.fim` em `verificar`.
    - _Requirements: 13.7, 18.1, 18.2, 18.3, 18.4, 18.5_
  - [x] 4.6 Curador, Curadoria e Mural
    - Em `Sources/Aplicacao/Curador.swift`: `montar` no Rastro de Origem feed, com `trabalho.fim` (entraram, recusados, duração). Em `Sources/Aplicacao/Curadoria.swift`: `decisao feed` em `publicarNoFeed`. Em `Sources/Aplicacao/Mural.swift`: `pessoa.acao` em `reagir`, `tirarReacao`, `abriu` e `ligarConversa`.
    - _Requirements: 13.8, 18.6, 18.7_
  - [x] 4.7 Delegador e Condutor
    - Em `Sources/Aplicacao/Delegador.swift`: `executar` no Rastro de Origem delegação, cada Sessão com `quem` Pesquisador ou Conferente, e `trabalho.fim` (Especialista, escopo efetivo, conferido, Divergências, duração). Em `Sources/Aplicacao/Condutor.swift`: `verificar` e `avancar` no Rastro de Origem plano; `decisao etapa` com o veredito por critério e a evidência; `decisao entrega`.
    - _Requirements: 6.5, 18.8, 18.9, 18.10_
  - [x] 4.8 Consolidador, Lapidador, Vigia e Indexador
    - Em `Sources/Aplicacao/Consolidador.swift`, `Lapidador.swift`, `Vigia.swift` e `Indexador.swift`: `anotador` no `init`, o trabalho no Rastro da Origem de cada um e `trabalho.fim` com o resultado da passada, o `BalancoDoVigia` e o `Balanco` do Indexador, sem textos.
    - _Requirements: 18.11, 20.1, 20.2_
  - [x] 4.9 Navegador e Guarda de lições
    - Em `Sources/Aplicacao/Navegador.swift`: `decisao navegador` em `abrir` (segredo no endereço ou recusa de quem autoriza, e a liberação) e `decisao inspecao` em `entregar` (chance, suspeita, falha do Revisor). Em `Sources/Aplicacao/GuardaDeLicoes.swift`: `decisao guarda` quando `avaliar` devolve uma orientação, com a orientação no Conteúdo.
    - _Requirements: 8.5, 19.1, 19.2_
  - [x] 4.10 Property 10: o Agente grava a triagem e a autonomia que aplicou
    - Em `Tests/NucleoTests/AgenteNaTrilhaTests.swift` (novo), com os falsos do Agente e o `AnotadorEmMemoria`: Eventos, estados e Triadores gerados; decisão e motivo iguais aos da Triagem aplicada; trava igual à de um modelo de referência; para ações, vereditos, aprovações e respostas geradas, o resultado do `decisao autonomia` igual ao `Bool` devolvido ao motor e a resposta quando houve Pedido de permissão.
    - _Requirements: 14.1, 14.4, 14.5_
  - [x] 4.11 Property 11: o Porteiro grava o caminho que percorreu
    - Em `Tests/NucleoTests/PorteiroNaTrilhaTests.swift` (novo): listas de ações, vereditos, vestígios, Moldes, endereços, Revisor e Aprovador gerados, com e sem conversa; um `decisao porteiro` por ação; resultado igual ao `Bool` da posição; caminho igual ao de um modelo de referência; mesmo `grupo` num Pedido só e nunca entre chamadas.
    - _Requirements: 15.1, 15.2, 15.3_
  - [x]* 4.12 Exemplos dos Pontos de decisão e do trabalho
    - Em `Tests/NucleoTests/DecisoesNaTrilhaTests.swift` (novo), um exemplo por Ponto de decisão fora das propriedades (fila, publicação, controle, rotinaPedida, chrome, cancelamento no Porteiro, roteador, equipe, contexto, teto, reabertura, marca, iniciativa, rotina, feed, etapa, entrega, navegador, inspeção e guarda), os `trabalho.inicio` e `trabalho.fim` de cada componente, as ações da pessoa e o Rastro do Subagente e da Delegação lido dentro do motor falso.
    - _Requirements: 6.4, 6.5, 8.5, 13.4, 13.5, 13.7, 13.8, 13.9, 14.2, 14.6, 14.8, 15.4, 15.5, 15.6, 16.1, 16.3, 17.2, 17.3, 17.4, 17.5, 18.1, 18.3, 18.6, 18.9, 18.10, 19.1, 19.2_

- [x] 5. Infra: disco, leitor e configuração
  - [x] 5.1 Arquivos da Trilha
    - Em `Sources/Infra/Local/TrilhaEmArquivo.swift` (novo): `TrilhaEmArquivo: ArquivosDaTrilha` com a pasta 0700 e os arquivos 0600 (`open` com `O_APPEND`, `fchmod` no que já existia), o descritor do dia guardado e conferido por `fstat` (`st_nlink == 0` recria), `\n` antes da primeira escrita quando a última linha está incompleta, `reescrever` pelo `ArquivoSoSeu` e `apagar`. A pasta do protocolo é `trilha/protocolo`.
    - _Requirements: 1.1, 1.3, 1.6, 1.7, 5.6, 22.3_
  - [x] 5.2 Leitor da Trilha
    - Em `Sources/Infra/Local/LeitorDaTrilha.swift` (novo): `dias()`, `ler(dia:protocolo:)` (só leitura, pula a última linha sem `\n` e as que não decodificam, guarda a linha bruta) e `seguir(desde:posicao:fuso:intervalo:)`, que lê o que foi acrescentado e passa para o arquivo do dia seguinte quando o dia vira.
    - _Requirements: 23.21, 24.1, 24.2, 24.3, 24.9, 24.10_
  - [x] 5.3 Bloco `trilha` na Configuracao
    - Em `Sources/Infra/Configuracao.swift`: `AjustesDaTrilhaNoArquivo`, a chave `trilha` nas `CodingKeys` e no `init(from:)`, `ajustesDaTrilha` (com `RetencaoDaTrilha.dias`, `maximoEmBytes` e o aviso para Nível desconhecido), `guardar(nivelDaTrilha:)` pelo `mudar`, `pastaDaTrilha`, a propriedade `anotador` (fora da decodificação) e `comMotorAvulso` no Rastro de Origem avulso.
    - _Requirements: 2.1, 2.6, 2.8, 3.8, 4.1, 4.2, 4.3, 4.4, 24.13_
  - [x] 5.4 Testes do disco e da configuração
    - Em `Tests/AdaptadorTests/TrilhaEmArquivoTests.swift` (novo): modos 0700 e 0600, arquivo que já existia com 0644, arquivo apagado no meio, última linha sem `\n`, `reescrever` que falha deixa o original, leitor com linha incompleta e virada do dia por relógio falso. Em `Tests/AdaptadorTests/ConfiguracaoTrilhaTests.swift` (novo): padrões, faixas, Nível inválido com aviso e o resto do arquivo valendo, `guardar(nivelDaTrilha:)` sem tocar nos outros campos, e `pastaDaTrilha` dentro de `PastasProtegidas.doApp` e fora das pastas das fontes do Índice.
    - _Requirements: 1.3, 1.6, 1.7, 2.1, 2.6, 2.8, 3.8, 3.9, 4.2, 4.4, 5.6, 24.3_

- [x] 6. Infra: os motores
  - [x] 6.1 Escuta e processos na ConexaoJSONRPC
    - Em `Sources/Infra/ACP/ConexaoJSONRPC.swift`: parâmetros `rotulo`, `anotador` e `escuta` (com valores padrão, para os chamadores atuais compilarem); `escuta` em `enviar` e em `receber`, com mensagem nula para texto solto; `app.processo` depois de `run()` e no `terminationHandler` (código, sinal, tempo aberto; nunca o ambiente); a tarefa de leitura dentro de `ContextoDaTrilha.$rastro.withValue(nil)`.
    - _Requirements: 6.3, 21.4, 21.5, 22.1, 22.6_
  - [x] 6.2 Motor do Claude
    - Em `Sources/Infra/ACP/MotorACP.swift`: `Ajustes.anotador` e `Ajustes.rotulo`; `Sessao.rastro`, `coletor`, `abertaEm` e `turnos`; `sessao.aberta` em `abrirSessao`; Turno, `modelo.pedido` e o `terminar` do Coletor em `enviar`, com `modelo.falha` para `ErroRPC`; `static func novidades(de:)` para cada tipo de `session/update` e o aviso fora de Turno; `ferramenta.permissao` em `atender` e `autorizar` no Rastro da Sessão com a `chamada`; `mcp/message` no Rastro da Sessão do servidor; `decisao cota` antes de `conferirConta` e `conferirUso` lançarem; `sessao.fechada` em `fechar` e no fim de `executar`; `sessao.perdida` no `aoEncerrar`; com `querProtocolo`, a `escuta` com o mapa servidor → Sessão num `Mutex`.
    - _Requirements: 6.2, 6.3, 7.1, 7.2, 7.5, 7.6, 7.7, 7.9, 7.10, 7.11, 8.1, 8.2, 8.3, 8.4, 9.1, 9.2, 22.1_
  - [x] 6.3 Motor do Codex
    - Em `Sources/Infra/Codex/MotorCodex.swift`: `Ajustes.anotador`, rótulo `codex`; `modelo.pedido` em `turn/start` com o uso (pesquisa ou Subagente), o modelo e o perfil do sandbox; tradução de `item/started` e `item/completed` (`commandExecution`, `fileChange`, `webSearch`, `agentMessage`, `reasoning`) em novidades do Coletor; `terminar` em `turn/completed`; `ferramenta.permissao` nos dois `requestApproval`; uso de tokens quando vier; `escuta` com `querProtocolo`.
    - _Requirements: 9.3, 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7, 22.1_
  - [x]* 6.4 Testes das traduções dos motores
    - Em `Tests/AdaptadorTests/TraducaoDaTrilhaTests.swift` (novo): `MotorACP.novidades(de:)` com o JSON de cada tipo de `session/update` do adaptador 0.120.1; o Passo de permissão para cada quem decidiu e para o pedido sem opção; o `sessao.aberta` das opções montadas; a tradução dos itens e das aprovações do Codex.
    - _Requirements: 7.1, 7.5, 7.7, 9.1, 9.2, 9.3, 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7_

- [x] 7. Infra: Gemini, GitHub, git, páginas, Gmail e as fábricas
  - [x] 7.1 Gemini
    - Em `Sources/Infra/Gemini/ClienteGemini.swift`: `anotador` e `decidir(_:uso:)`, com `modelo.chamada` no sucesso e na falha, sem o `URLRequest` nem os cabeçalhos. Em `RevisorGemini.swift` e `DecisorGemini.swift`: o uso de cada chamada (`acao`, `rotina`, `site`, `botao`, `inspecao`, `decisor`) e o `anotador` no `init`.
    - _Requirements: 3.2, 11.1, 11.2_
  - [x] 7.2 GitHub e git
    - Em `Sources/Infra/GitHub/ClienteGitHub.swift`: `externo.github` em `chamar` (método, caminho, situação, cache, `X-RateLimit-Remaining`, duração; corpo do pedido no Conteúdo quando não é `GET`; corpo da resposta nunca). Em `Sources/Infra/GitHub/OficinaGit.swift`: `externo.git` em `rodar`, com os argumentos filtrados (`extraheader` e URL com usuário e senha viram `[segredo]`) e a saída de erro no Conteúdo quando falha; o ambiente nunca.
    - _Requirements: 3.2, 19.4, 19.5, 19.6, 19.7, 19.8_
  - [x] 7.3 Páginas e Gmail
    - Em `Sources/Infra/Web/LeitorHTTP.swift`: `externo.pagina` em `buscar` (endereço pedido e final, redirecionamentos, situação, `Content-Type`, bytes, duração), sem corpo. Em `Sources/Infra/Google/ClienteMCPGmail.swift`: `externo.gmail` em `pedir` (conta, método, quantas vieram, situação, duração), sem a consulta nem os e-mails.
    - _Requirements: 19.3, 19.9_
  - [x] 7.4 O anotador nas fábricas da Configuracao
    - Em `Sources/Infra/Configuracao.swift`: passar `anotador` e o rótulo (`conversas`, `tarefas`, `assistente`, `personalidade`) em `motor(usoMaximo:log:guarda:)`; `anotador` em `motorCodex`, `github`, `oficina`, `revisor`, o Decisor, `navegador` e `fontesDeAcompanhamento` (o `LeitorHTTP`) e no `ClienteMCPGmail` das contas. O `piloto` e o `ChromePorPipe` não recebem anotador nem escuta.
    - _Requirements: 3.3, 7.1, 10.1, 11.1, 19.3, 19.4, 19.7, 19.9_
  - [x] 7.5 Testes que guardam os segredos na Infra
    - Em `Tests/AdaptadorTests/SegredosNaTrilhaTests.swift` (novo), com transportes falsos e o `AnotadorEmMemoria` da Infra (no próprio arquivo): `ClienteGemini` com sucesso, bloqueio, HTTP 500 e sem conexão, sem a chave nem os cabeçalhos; `ClienteGitHub` com 200, 304 e POST, sem o token e sem o corpo da resposta (inclusive um log de CI); `OficinaGit` num repositório local, com um comando que falha e um argumento com credencial; `LeitorHTTP` sem o corpo; `ClienteMCPGmail` sem a consulta nem os e-mails.
    - _Requirements: 3.2, 11.1, 11.2, 19.3, 19.5, 19.6, 19.7, 19.8, 19.9_
  - [x] 7.6 Teste com o Adaptador de verdade
    - Em `Tests/AdaptadorTests/TrilhaACPTests.swift` (novo), com `.enabled(if: AGENTE_ADAPTADOR)` como o `MotorACPTests`, e no filtro de `scripts/testar-adaptador.sh`: um Turno com uma ferramenta que pede permissão deixa `sessao.aberta`, `modelo.pedido`, `ferramenta.inicio`, `ferramenta.permissao`, `ferramenta.fim`, `modelo.texto` e `modelo.fim` com o mesmo Turno; o `autorizar` lê em `ContextoDaTrilha.rastro` a Sessão e o Turno dele; com `querProtocolo`, as mensagens saem com a Sessão; encerrar o processo deixa `app.processo` e `sessao.perdida`.
    - _Requirements: 6.3, 7.10, 21.4, 21.5, 22.1_

- [x] 8. Checkpoint: Aplicação e Infra
  - Rodar `source scripts/_xcode.sh && swift build` e `swift test` completos, e `scripts/testar-adaptador.sh` com o adaptador instalado. Todos passam antes de seguir; pergunte se algo ficar em dúvida.

- [x] 9. App: Painel, Ajustes e captura na interface
  - [x] 9.1 Painel
    - Em `Sources/App/Painel.swift`: criar a `Trilha` no `init` com `TrilhaEmArquivo(pasta: Configuracao.pastaDaTrilha)` e os ajustes do `config.json` (os de fábrica se ele tem erro) e mantê-la entre as montagens; `app.abriu`; em `ligar()`, `trilha.mudar`, `configuracao.anotador = trilha`, os decoradores em volta do Triador, do Aprendiz, do Olho e da Fila de aprovações, o `anotador` em cada componente da tarefa 4 e `app.montagem` (sem tokens nem chaves); `app.falha` quando `erro` ganha texto; em `sair()`, `app.fechou` e `trilha.encerrar(prazo: .seconds(2))` antes de `terminate`; `apagar` de um Assunto chama `trilha.apagar(conversa:)` depois do Atendente; `nivelDaTrilha`, `situacaoDaTrilha`, `apagarTrilha()` e `pedidoDaTrilha`.
    - _Requirements: 1.13, 1.14, 2.6, 2.7, 4.10, 5.1, 5.3, 13.2, 20.3, 21.1, 21.2, 21.3, 21.6_
  - [x] 9.2 Seção Trilha em Ajustes › Geral
    - Em `Sources/App/AjustesView.swift` (`GeralView`): `Picker` do Nível com a explicação de cada um; prazo, limite e espaço ocupado; Abrir a Trilha, Mostrar no Finder e Apagar a Trilha… com `confirmationDialog`; a última falha, os Passos deixados de fora e o aviso do `config.json`, quando há.
    - _Requirements: 1.14, 2.5, 2.8, 2.9, 4.10, 5.1, 5.6, 23.2_
  - [x] 9.3 Conversas e Avisos
    - Em `Sources/App/Conversas.swift`: `decisao assunto` em `enviar()` com `Assuntos.motivo`, e `pessoa.acao` de interrupção em `parar()`. Em `Sources/App/Avisos.swift`: `pessoa.notificacao` em `notificar` e em `enviar(titulo:texto:)`.
    - _Requirements: 13.6, 13.10, 17.1_

- [x] 10. App: Janela da Trilha
  - [x] 10.1 Modelo da janela
    - Em `Sources/App/ModeloDaTrilha.swift` (novo): `@Observable @MainActor` com uma `VisaoDaTrilha`, os dias do `LeitorDaTrilha`, a carga do dia numa tarefa fora da `MainActor`, a assinatura de `trilha.novidades()` com o dia de hoje, os títulos dos Fios de Assunto pelas conversas do Painel e o atendimento a `pedidoDaTrilha`.
    - _Requirements: 23.3, 23.4, 23.6, 23.13, 23.21_
  - [x] 10.2 Telas da janela
    - Em `Sources/App/TrilhaView.swift` (novo): `NavigationSplitView` com a barra lateral de Fios (Tudo primeiro, título, Origem, quantos), a lista (hora com segundos, Categoria, Origem, Descrição, duração e destaque das falhas, Mostrar anteriores no começo, rolada até o fim), o detalhe (Tipo, data com milissegundos, duração, Rastro com copiar, Campos, Conteúdo em largura fixa selecionável, cortes, Copiar como JSON), a barra de ferramentas (dia, Categorias, Origens, Só falhas, `.searchable`, Apagar a Trilha…), os avisos de Resumo (Gravar tudo) e de Desligada (Ligar a Trilha) e as duas telas vazias.
    - _Requirements: 5.1, 23.5, 23.8, 23.9, 23.10, 23.11, 23.12, 23.14, 23.15, 23.16, 23.17, 23.18, 23.19, 23.20_
  - [x] 10.3 Janela, menu e Ver na Trilha
    - Em `Sources/App/Janelas.swift`: `Janela.trilha` e, em `Comandos`, `CommandGroup(before: .windowList)` com Trilha e ⌥⌘T. Em `Sources/App/AgenteProativoApp.swift`: `Window("Trilha", id: Janela.trilha)` com `NoDock()`. Em `Sources/App/ConversarView.swift`: Ver na Trilha no menu do cabeçalho de cada Assunto, com o dia da última mensagem e o Fio dele.
    - _Requirements: 23.1, 23.2, 23.3_

- [x] 11. Comando trilha
  - [x] 11.1 Programa e script
    - Em `Package.swift`: `.executableTarget(name: "trilha", dependencies: ["Dominio", "Infra"], path: "Sources/Trilha")`. Em `Sources/Trilha/main.swift` (novo): `PedidoDoComando.ler`; `seguir` (últimos 20, depois `LeitorDaTrilha.seguir` a cada 500 ms, filtros, `--completa`, `--protocolo`); `ver` (todos os dias, em ordem, com `TextoDoPasso.detalhe`); `dias`; saídas 0, 1 (sem a pasta) e 2 (uso ou identificador curto), sempre pela `Configuracao.pastaDaTrilha`. Em `scripts/trilha.sh` (novo, executável): `source scripts/_xcode.sh` e `swift run --quiet trilha "$@"`.
    - _Requirements: 24.1, 24.2, 24.4, 24.5, 24.6, 24.7, 24.8, 24.9, 24.10, 24.11, 24.12, 24.13_
  - [x]* 11.2 Teste do seguir
    - Em `Tests/AdaptadorTests/SeguirTrilhaTests.swift` (novo): numa pasta temporária, `LeitorDaTrilha.seguir` entrega os Passos acrescentados depois de começar, na ordem, e passa para o dia seguinte com o relógio falso.
    - _Requirements: 24.1, 24.2, 24.3_

- [x] 12. Checkpoint: App e comando
  - Rodar `source scripts/_xcode.sh && swift build`, `swift test` completos e `scripts/trilha.sh dias` numa pasta de teste (`AGENTE_PASTA`). Empacotar com `scripts/empacotar.sh`. Todos passam antes de seguir; pergunte se algo ficar em dúvida.

- [x] 13. Guia, README e CHANGELOG
  - Em `docs/guia/privacidade.md`: o que a Trilha guarda em cada Nível, onde fica, por quanto tempo, que nunca sai do Mac e o que nunca entra. Em `docs/guia/trilha.md` (novo, ligado em `docs/guia/README.md`): a Janela da Trilha, o Comando trilha, receitas de `jq` (por Assunto, por Ponto de decisão, só falhas), o Rastro do protocolo e o bloco `trilha` do `config.json` (`nivel`, `dias`, `maximoEmMB`, `protocolo`). No `README.md`, uma linha em Segurança e privacidade. No `CHANGELOG.md`, a Trilha em Não lançado › Novo.
  - _Requirements: 25.1, 25.2, 25.3, 25.4_

- [ ] 14. Checkpoint final
  - Rodar `swift test` e `scripts/testar-adaptador.sh` completos. No app empacotado: a seção Trilha (Nível, prazo, espaço, botões, falha); a Janela da Trilha (menu, ⌥⌘T, Ver na Trilha, Fios, filtros, busca, ao vivo, detalhe, Copiar como JSON, avisos e telas vazias); um fluxo com `usar_login` no Chrome do assistente e `grep` da senha em `trilha/`, que não pode achar nada; Apagar assunto… e conferir com `scripts/trilha.sh ver` que nada dele ficou; e a leitura do Guia. Pergunte se algo ficar em dúvida.
  - _Requirements: 3.3, 3.9, 5.3, 25.1_

## Notes

- As tarefas "Property N" usam `verificarPropriedade` ou `verificarPropriedadeAsync`, com RNG semeado e pelo menos 100 iterações, e ligam uma a uma às propriedades do design. Não entra dependência nova no `Package.swift`, além do alvo `trilha`.
- As tarefas sem asterisco incluem os testes que guardam a privacidade e a autorização: as Properties 1, 2, 4, 6, 7, 9, 10 e 11, os testes do disco e da configuração (5.4), os dos segredos na Infra (7.5) e o do Rastro nos callbacks com o Adaptador de verdade (7.6). As outras propriedades e exemplos são opcionais.
- Cada teste novo fica no seu arquivo, para as tarefas de uma mesma onda não mexerem no mesmo lugar. `NucleoTests` depende só de Domínio e Aplicação; o que fala com disco, processos ou rede vai para `AdaptadorTests`.
- Todo `anotador` novo entra com valor padrão `nil`: os chamadores atuais e os testes que já existem compilam sem mudança até o Painel ligar a Trilha (9.1).
- Ao estender um `enum` ou um protocolo, atualizar no mesmo passo os `switch` exaustivos, as conformidades e os falsos.
- Nada gasta plano nos testes: o Claude, o Codex, o Gemini, o GitHub e as páginas entram por falsos ou pelos servidores falsos.

## Task Dependency Graph

```json
{
  "waves": [
    {"id": 0, "tasks": ["1.1", "1.4", "1.7"]},
    {"id": 1, "tasks": ["1.2", "1.3", "1.5", "1.6"]},
    {"id": 2, "tasks": ["1.8", "1.16", "2.1"]},
    {"id": 3, "tasks": ["1.9", "1.10", "1.11", "1.12", "1.13", "1.14", "1.15", "2.2", "2.3", "2.4"]},
    {"id": 4, "tasks": ["2.5", "2.6", "2.7", "2.8", "2.9"]},
    {"id": 5, "tasks": ["3"]},
    {"id": 6, "tasks": ["4.1", "4.2", "4.3", "4.4", "4.5", "4.6", "4.7", "4.8", "4.9", "5.1", "5.2", "5.3", "6.1", "7.1", "7.2", "7.3"]},
    {"id": 7, "tasks": ["4.10", "4.11", "4.12", "5.4", "6.2", "6.3", "7.5"]},
    {"id": 8, "tasks": ["6.4", "7.4"]},
    {"id": 9, "tasks": ["7.6"]},
    {"id": 10, "tasks": ["8"]},
    {"id": 11, "tasks": ["9.1", "10.1", "11.1"]},
    {"id": 12, "tasks": ["9.2", "9.3", "10.2", "11.2"]},
    {"id": 13, "tasks": ["10.3"]},
    {"id": 14, "tasks": ["12"]},
    {"id": 15, "tasks": ["13"]},
    {"id": 16, "tasks": ["14"]}
  ]
}
```
