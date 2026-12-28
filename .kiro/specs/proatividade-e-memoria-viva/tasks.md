# Implementation Plan

## Overview

O plano segue as camadas do `Package.swift`: primeiro o Domínio (Procedência, Pendências, Episódios, Memória de projeto, Momentos, Preferências, objetivos e padrões), depois a Aplicação (Cadernos, Livro, Vigia, Diario, MemoriaOperacional, Consolidador, Iniciativa, Atendente), a Infra e o App. Os testes usam Swift Testing. As 28 propriedades do design rodam no harness `Gerador`, com RNG semeado, ao menos 100 iterações e nenhuma dependência nova. As subtarefas marcadas com `*` são opcionais: as propriedades e os testes de exemplo e de adaptador.

## Tasks

- [x] 1. Procedência no Domínio
  - [x] 1.1 Criar `Sources/Dominio/Procedencia.swift` e `Sources/Dominio/Fichario.swift`
    - `Confianca`, `OrigemDaInformacao`, `Procedencia`, `PoliticaDeRevisao` (30, 120 e 180 dias, as seções que vencem na Confiança alta, nunca nas Seções operacionais), `FichaDeTopico`, `SugestaoGuardada`, `ItemParaRevisar` e `MudancaComProcedencia`.
    - `Fichario`: `migrar`, que lê o final "Isso veio de …, registrado em …"; `reconciliado`, que casa por seção e texto e depois só por texto, e dá "você" e Confiança alta ao texto novo; `registrando`; `unido`; `separar`, que transforma Leitura sobre Tópico de Confiança alta em Sugestão guardada, até 5 por ficha; `itensParaRevisar`.
    - `Tests/NucleoTests/Gerador.swift`: geradores de Fichários coerentes com um documento, de edições de fora (acrescentar, trocar, apagar e mover Tópicos entre seções) e de Tópicos com o final de procedência.
    - _Requirements: 14.1, 14.2, 14.5, 14.6, 14.7, 14.9, 14.10, 14.11, 15.4_
  - [x] 1.2 Property 22: reconciliar dá uma Procedência a cada Tópico, sem mexer no texto
    - _Requirements: 14.2, 14.7_
  - [x] 1.3 Property 23: uma interrupção não troca a origem
    - _Requirements: 14.8_
  - [x] 1.4 Property 24: Leitura não sobrescreve o que é certo
    - _Requirements: 14.9_
  - [x] 1.5 Property 25: a primeira Procedência respeita o que já está escrito
    - _Requirements: 14.10, 14.11_
  - [x] 1.6 Property 26: os Itens para revisar são exatamente os que pedem revisão
    - _Requirements: 15.4_
  - [x] 1.7 Testes de exemplo da Data de revisão
    - As três Confianças, as seções que vencem na Confiança alta e as Seções operacionais.
    - _Requirements: 14.6_

- [x] 2. Pendências e seguimento no Domínio
  - [x] 2.1 Criar `Sources/Dominio/Pendencia.swift`
    - `Pendencia` (tipos, Situações, Chave de origem, `pessoal`, `cobrada`), `AcaoNaPendencia` e `TransicaoInvalida`.
    - `Pendencias`: `abrir` tira links completos com `Links.soSite`, aplica `Segredos.ocultar`, deixa o título em uma linha e corta nos tetos de 160 e 1.000, com até 6 pessoas. `aplicar` segue a tabela de transições. Completam a coleção `visiveis`, `grupos`, `diasDeEspera` e `podar`.
    - `Tests/NucleoTests/Gerador.swift`: geradores de Pendências e de sequências de ações.
    - _Requirements: 1.1, 1.3, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 1.10, 1.12, 7.1_
  - [x] 2.2 Criar `Sources/Dominio/Seguimento.swift` e a sincronização
    - `PedidoNoEmail` e `PalavrasDePrazo`, com listas em português e inglês.
    - `ConversaDeEmail.agrupar` fica com o primeiro trecho de cada mensagem, trata "e-mail enviado" como da pessoa e guarda só o nome de quem enviou.
    - `LeituraDoVigia`, `EstadoDoPR`, `PRPedido` e `PullRequestDoAgente`.
    - `Pendencias.sincronizar` com as regras de cada fonte. E-mail: abrir, fechar pelo lado que responde e guardar `cobrada`. Agenda: abrir e descartar com "saiu da agenda". GitHub: manter, aceito, fechado e "revisado ou fechado". Em todas, uma chave descartada ou feita não reabre, uma fonte não lida não muda nada, e as Pendências de e-mail e agenda são Pessoais.
    - `Tests/NucleoTests/Gerador.swift`: geradores de conversas de e-mail como trechos do índice e de compromissos no fuso de São Paulo.
    - _Requirements: 2.4, 2.5, 2.6, 2.7, 2.8, 2.9, 2.10, 2.11, 2.12, 2.13, 2.14, 2.15, 2.16_
  - [x] 2.3 Property 2: ciclo de vida da Pendência
    - _Requirements: 1.4, 1.5, 1.6, 1.7, 1.8_
  - [x] 2.4 Property 5: os grupos da aba são uma partição
    - _Requirements: 1.12_
  - [x] 2.5 Property 6: o seguimento por e-mail segue a regra
    - _Requirements: 2.4, 2.5, 2.15_
  - [x] 2.6 Property 7: a resposta fecha o seguimento
    - _Requirements: 2.6, 2.7_
  - [x] 2.7 Property 8: sincronizar é idempotente e não duplica
    - _Requirements: 2.13, 2.14, 2.16_
  - [x] 2.8 Testes de exemplo do Vigia no Domínio
    - Frases com e sem pedido, em português e inglês; palavras de prazo com acento e maiúsculas; PR aceito, fechado e sem pedido de revisão; compromisso que saiu da agenda; dias de espera na virada do dia.
    - _Requirements: 2.8, 2.10, 2.11, 2.12, 7.1_

- [x] 3. Episódios, Memória de projeto, validadores e Lição no Domínio
  - [x] 3.1 Criar `Sources/Dominio/Episodio.swift`
    - `Episodio` (tipos, `pessoal`, Procedência), com o mapeamento para `Documento`.
    - `Episodios`: `registrar` mantém o antigo quando chega um do mesmo dia com título igual; `podar` mantém 365 dias e até 2.000; `ligados` acha os Episódios por pessoas, título e projeto.
    - `TipoDeTrecho.episodio` e `.episodioPessoal`, este em `TipoDeTrecho.pessoais`.
    - `Tests/NucleoTests/Gerador.swift`: gerador de Episódios.
    - _Requirements: 11.1, 11.6, 11.7, 11.8_
  - [x] 3.2 Ampliar `ModeloInicial` e `ValidarMudancas` e criar `Sources/Dominio/ValidarDaPassada.swift`
    - A seção "Como se comunica" no MEMORIA.md; `ModeloInicial.projeto`, `secoesDoProjeto`, `secoesOperacionais` e `CaminhoDoProjeto.relativo`.
    - `ValidarMudancas.validarComProcedencia`, com `validar` por cima dela, e o alvo `.projeto(enviados:mensagensDaPessoa:)`.
    - `PendenciaProposta`, `EpisodioProposto`, `ValidarPendencias` e `ValidarEpisodios`. As Pendências têm até 10 por Passada e ficam sugeridas, Pessoais e com Confiança baixa quando vêm de Leitura ou de conversa Trancada. Os Episódios têm até 5 por Passada, resumo de até 1.500 e até 10 decisões, e ficam Pessoais e com Confiança baixa nas mesmas condições.
    - `DocumentoMarkdown.marcasDeBloco` passa a tirar também `pendencias`, `episodios`, `projetos`, `projeto` e `preferencias`.
    - _Requirements: 3.4, 3.5, 11.4, 11.5, 12.1, 12.2, 12.6, 12.7, 12.8, 14.4, 14.5, 15.11_
  - [x] 3.3 Criar `Sources/Dominio/Licao.swift`
    - `Licao.extrair` pega a última linha "Lição:" com conteúdo e a devolve em uma linha, com até 300 caracteres, sem links e sem segredos.
    - `Operacional.secao(para:)` e `Operacional.excedentes`, que deixa os 20 Tópicos mais novos pela data de registro.
    - `Tests/NucleoTests/Gerador.swift`: gerador de resumos com e sem Lição.
    - _Requirements: 13.2, 13.3, 13.8, 13.9_
  - [x] 3.4 Property 15: Episódio Pessoal só no índice pessoal
    - _Requirements: 11.6, 11.7_
  - [x] 3.5 Property 16: o caminho do projeto não sai da pasta
    - _Requirements: 12.1_
  - [x] 3.6 Property 17: o Consolidador só muda projeto com a palavra da pessoa
    - _Requirements: 12.6, 12.7, 12.8_
  - [x] 3.7 Property 9: o que veio de Leitura entra com desconfiança
    - _Requirements: 3.4, 11.5_
  - [x] 3.8 Property 3: todo texto aceito é limpo e cabe
    - _Requirements: 1.3, 3.5, 11.4_
  - [x] 3.9 Property 21: a Lição sai limpa ou não sai
    - _Requirements: 13.9_
  - [x] 3.10 Property 4: a poda guarda só o que deve
    - _Requirements: 1.10, 11.8_

- [x] 4. Momentos, Preferências, objetivos e padrões no Domínio
  - [x] 4.1 Criar `Sources/Dominio/Momento.swift` e ampliar `MemoriaDaIniciativa`
    - `Momento`, `AjustesDosMomentos` (crons padrão, Tolerâncias, Antecedência e `preparacoesPorDia`), `EstadoDoMomento`, `AgendaDosMomentos.devida`, `Preparacoes.proxima`, `Preparacoes.marca` e `Preparacoes.serie`.
    - `MemoriaDaIniciativa` ganha `momentos`, `preparadas`, `seriesSilenciadas`, `padroesSugeridos` e `aprendizadoDesde`, com 200 Chamadas e o resumo das antigas cortado. `chamadas(noDiaDe:)` passa a contar só as Chamadas livres, e o arquivo de versões anteriores continua abrindo.
    - _Requirements: 4.2, 4.3, 4.11, 4.13, 6.1, 6.2, 6.5, 6.6_
  - [x] 4.2 Criar `Sources/Dominio/Preferencias.swift` e ampliar `Chamada`
    - `Assunto` e `FaixaDoDia`. `Chamada` ganha `momento`, `assunto`, `aberta`, `respondida` e `avaliacao`, e continua lendo o formato antigo.
    - `Preferencias.calcular` usa os pesos, a meia-vida de 30 dias, a janela de 60 e `aprendizadoDesde`. Completam a conta `silenciado`, `evita`, `limiteDoDia`, `recusasSeguidas`, `paraOPrompt` e `motivos`.
    - `Tests/NucleoTests/Gerador.swift`: gerador de históricos de Chamadas com Reações.
    - _Requirements: 16.1, 16.4, 16.5, 16.6, 16.7, 16.8, 16.9, 16.13, 16.14_
  - [x] 4.3 Criar `Sources/Dominio/Objetivos.swift`
    - `Objetivo`, `ObjetivoAcompanhado` e `Acompanhamento.acompanhar`, que liga por duas palavras em comum, marca parado em 14 dias e conta as tarefas pelo repositório ou pelo título. Ao lado, `ligados` e `horasPorTitulo`.
    - _Requirements: 9.2, 9.3, 9.4_
  - [x] 4.4 Criar `Sources/Dominio/Padroes.swift`
    - `PedidoDaPessoa`, `Padrao` e `DetectorDePadroes.detectar`: 60 dias, Jaccard de 0,5, 3 pedidos em 3 dias, semanal ou nos dias úteis e cron no dia e na hora mais comuns. Ficam de fora o Padrão parecido com rotina ativa e o já sugerido.
    - `Tests/NucleoTests/Gerador.swift`: gerador de primeiras mensagens com repetições plantadas.
    - _Requirements: 10.1, 10.2, 10.3, 10.4, 10.5_
  - [x] 4.5 Property 10: cada horário de Momento roda uma vez, na hora
    - _Requirements: 4.2, 4.3_
  - [x] 4.6 Property 11: preparação só para quem merece, uma vez
    - _Requirements: 6.1, 6.2, 6.5_
  - [x] 4.7 Property 27: o interesse acompanha as reações
    - _Requirements: 16.4, 16.5, 16.6, 16.13_
  - [x] 4.8 Property 28: silêncio e limite seguem a regra
    - _Requirements: 16.7, 16.9_
  - [x] 4.9 Property 12: objetivos se ligam por palavras em comum
    - _Requirements: 9.2_
  - [x] 4.10 Property 13: as horas por título somam o total
    - _Requirements: 9.4_
  - [x] 4.11 Property 14: padrões respeitam o mínimo, a agenda e as rotinas
    - _Requirements: 10.1, 10.2, 10.3, 10.4_
  - [x] 4.12 Testes de exemplo dos Momentos e das Preferências
    - `iniciativa.json` e Chamada de versões anteriores; título silenciado depois de duas recusas; Faixa evitada; 5 recusas seguidas de um Momento; Objetivo parado.
    - _Requirements: 4.13, 6.6, 9.3, 16.8, 16.14_
  - [x] 4.13 Property 1: ida e volta em JSON
    - _Requirements: 1.1, 11.1, 14.1, 16.1_

- [x] 5. Checkpoint: Domínio
  - Rodar `swift build` e `swift test`. Conferir que as propriedades da spec `alma-e-memoria` continuam passando com a seção "Como se comunica" e as marcas de bloco novas.
  - _Requirements: 14.10, 15.11_

- [x] 6. Cadernos com Procedência
  - [x] 6.1 Ligar a Procedência ao `EditorDeDocumento` e ao `Caderno`
    - Porta `ArquivoDeFichas` e a ordem de gravação: Fichario unido, documento com `seAindaFor`, Fichario final. O Fichario é refeito a cada volta do conflito. Ler reconcilia e grava só o Fichario quando ele mudou.
    - A Procedência de cada caminho (Aprendiz, Apresentação, Janela, `trocarNotas`, Desfazer), e os autores `AutorDaMudanca.revisao` e `.operacional`.
    - `Caderno` ganha `procedencias`, `paraRevisar`, `confirmar`, `corrigir`, `esquecer`, `aceitar`, `recusar` e `aplicar` com Procedência e Sugestões guardadas. O Consolidador passa a usar `validarComProcedencia` para a memória.
    - `Tests/NucleoTests/Falsos.swift`: `FichasFalsas`, que pode falhar no meio de uma gravação.
    - _Requirements: 14.1, 14.2, 14.3, 14.4, 14.5, 14.7, 14.8, 14.9, 15.5, 15.6, 15.7, 15.8, 15.9_
  - [x] 6.2 Criar `Sources/Aplicacao/CadernoDeProjetos.swift`
    - Porta `ArquivosDeProjetos`; `conhecidos`; `ler`, que usa o modelo quando o arquivo não existe; `texto(paraTarefa:)`, limpo, com até 8.000 caracteres e Tópicos inteiros.
    - `aplicar` descarta a lista que passaria de 20.000 caracteres e recusa do autor `operacional` qualquer seção fora das Seções operacionais.
    - `salvarTexto`, Histórico, Desfazer e revisão por repositório.
    - `Tests/NucleoTests/Falsos.swift`: `ProjetosFalsos`.
    - _Requirements: 12.1, 12.2, 12.3, 12.9, 12.11, 13.10, 15.2_
  - [x] 6.3 Property 18: a Memória de projeto não passa do teto
    - _Requirements: 12.9_
  - [x] 6.4 Testes do Caderno com Procedência
    - Em `CadernoTests`: a Confiança de cada caminho; Confirmar, Corrigir, Esquecer, Aceitar e Recusar; a interrupção com `FichasFalsas`; o Desfazer que volta com Confiança alta.
    - _Requirements: 14.3, 14.4, 14.8, 15.5, 15.6, 15.7, 15.8, 15.9_

- [x] 7. Livro e Vigia
  - [x] 7.1 Criar `Sources/Aplicacao/Livro.swift`
    - Porta `ArquivoDePendencias` e `actor Livro`, com `ler`, `abrir`, `aplicar` (devolve a `MudancaNaPendencia`), `desfazer`, `sincronizar`, `acompanhar` e `mudancas`.
    - Poda a cada gravação e recusa gravar por cima de um arquivo estragado.
    - `Tests/NucleoTests/Falsos.swift`: `PendenciasFalsas`.
    - _Requirements: 1.1, 1.2, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 1.10, 1.11_
  - [x] 7.2 Criar `Sources/Aplicacao/Vigia.swift`
    - `FontesDoVigia` e `conferir`: uma conferência por vez, e nada sem Acompanhar pendências.
    - As fontes: e-mails desde 30 dias atrás, ou desde a espera aberta mais antiga, até 90 dias; agenda dos próximos 14 dias; PRs do Agente dos últimos 30 dias; revisões pedidas.
    - `seguimentoEmDias`, o balanço por fonte e o aviso de PR aceito ou fechado. O Vigia não recebe nenhum motor.
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.8, 2.9, 2.10, 2.11, 2.16, 2.18_
  - [x] 7.3 Testes do Livro e do Vigia
    - Editar deixa Confiança alta; arquivo estragado não é sobrescrito; Conferir agora; fonte que falha; `seguimentoEmDias`; conferência sem motor.
    - _Requirements: 1.9, 1.11, 2.2, 2.3, 2.16, 2.18_

- [x] 8. Diário e Memória operacional
  - [x] 8.1 Criar `Sources/Aplicacao/Diario.swift`
    - Porta `ArquivoDoDiario` e `actor Diario`, com `ler`, `registrar`, `corrigir` (origem "você", Confiança alta), `esquecer`, `noPeriodo` e `mudancas`. Poda a cada gravação.
    - `Tests/NucleoTests/Falsos.swift`: `DiarioFalso`.
    - _Requirements: 11.1, 11.2, 11.8, 11.9, 11.10_
  - [x] 8.2 Criar `Sources/Aplicacao/MemoriaOperacional.swift` e ligar ao `Agente`
    - `terminou` põe a Lição em Funcionou ou Falhou e as recusas em Precisou de você, uma vez por tarefa. `desfeito` registra em Falhou. `desfecho` sobe a Lição para Confiança alta quando o PR é aceito e registra em Falhou quando ele é fechado, menos se já foi desfeito. Depois de cada escrita, apaga os excedentes.
    - `Agente` ganha `projeto:`, `aoTerminar` com as recusas da tarefa e `aoDesfazer`. `Instrucoes.montar` põe a Memória do projeto no bloco `<memoria>` e a regra da Lição.
    - _Requirements: 12.11, 12.12, 13.1, 13.2, 13.3, 13.4, 13.5, 13.6, 13.7, 13.8, 13.9, 13.10, 17.4_
  - [x] 8.3 Property 20: a memória operacional fica no lugar e no tamanho
    - _Requirements: 13.8, 13.10_
  - [x] 8.4 Property 19: cada tarefa vê só o seu projeto
    - _Requirements: 12.11, 12.12_
  - [x] 8.5 Testes da MemoriaOperacional e do Agente
    - Em `AgenteTests`: Lição por desfecho, duas recusas na mesma tarefa, Desfazer, PR aceito e fechado, e o prompt da tarefa sem Pendências, sem Episódios Pessoais e sem Preferências.
    - _Requirements: 13.1, 13.2, 13.3, 13.4, 13.5, 13.6, 13.7, 17.4_

- [x] 9. Consolidador ampliado
  - [x] 9.1 Ampliar `Sources/Aplicacao/Consolidador.swift`
    - Dependências opcionais `livro`, `diario`, `projetos` e `projetosConhecidos`.
    - O prompt ganha as Pendências abertas numeradas (até 40), as Memórias numeradas dos até 3 projetos citados, o pedido de juntar Tópicos acima de 15.000 e as regras das chaves novas.
    - A resposta aceita `projetos`, `pendencias` e `episodios`, opcionais e validados. A aplicação segue a ordem memória, projetos, pendências, episódios. A Marca avança quando a memória grava, e uma parte que falha vai para `ultimaFalha` sem impedir as outras.
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 11.3, 11.4, 11.5, 12.4, 12.5, 12.6, 12.7, 12.8, 12.10, 15.11_
  - [x] 9.2 Testes do Consolidador ampliado
    - Em `ConsolidadorTests`: abrir e concluir Pendência, as abertas no prompt, Episódio guardado, mudança de projeto, quatro projetos citados (só três vão) e o pedido de juntar acima de 15.000.
    - _Requirements: 3.1, 3.2, 3.3, 11.3, 12.4, 12.5, 12.10_

- [x] 10. Checkpoint: memória que evolui nas Passadas e nas tarefas
  - Rodar `swift build` e `swift test`. Com motor falso, conferir que uma Passada vira Pendência, Episódio e Tópico de projeto, que uma tarefa recebe só a Memória do próprio projeto e que uma Lição entra em Funcionou.
  - _Requirements: 3.1, 11.3, 12.4, 12.11, 13.2_

- [x] 11. Iniciativa com Momentos e Preferências
  - [x] 11.1 Momentos na `Iniciativa`
    - `ligar(_:_:)` e a ordem da passada: Momento com horário, preparação, Chamada livre.
    - Tolerância, Teto do plano e 2 tentativas por ocorrência. Material vazio gasta a ocorrência sem abrir o Claude.
    - A entrega registra a Chamada com o Momento, fora de `chamadasPorDia`, e `passar` devolve quando quer passar de novo.
    - `Sources/Aplicacao/Materiais.swift` monta a manhã (com as contagens), a reunião, o fim do dia e a semana (Objetivos acompanhados, horas por título, Pendências da semana, até 3 Padrões novos e Itens para revisar).
    - `FontesDoPanorama` ganha as fontes novas, com padrão vazio. A Iniciativa guarda o Episódio do dia e silencia o título depois de duas recusas.
    - _Requirements: 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.9, 4.11, 5.1, 5.2, 6.1, 6.2, 6.3, 6.5, 6.6, 7.3, 8.1, 8.4, 9.1, 9.2, 9.3, 9.4, 9.6, 10.6, 10.7_
  - [x] 11.2 Instruções e Preparo dos Momentos
    - `Instrucoes.daMomento` e `pedido(_ material:)`, com as regras de cada Momento: contagens, preparação, seguimento, fechamento e semana, e nunca dizer que enviou.
    - `Preparo` ganha `momento`, `assuntoFixo`, `temQueAvisar` com Material cheio, `ver_pendencias` só de leitura, a intenção fixa de cada Momento e os vestígios do Material. `leuPessoal` vem do Material.
    - _Requirements: 3.10, 4.8, 4.10, 5.3, 5.4, 6.4, 7.4, 7.5, 8.2, 8.3, 9.5, 17.5, 17.6_
  - [x] 11.3 Preferências na Chamada livre
    - As Reações (`abriu`, `respondeu`, `avaliar`, `dispensar`) e `esquecerAprendizado`.
    - `avisar` guarda o Assunto, usa "outro" quando falta ou é desconhecido e recusa o Assunto silenciado. Antes de abrir o Claude, valem a Faixa evitada e o limite das Preferencias.
    - `dispensados` passa a ter só os títulos das Chamadas livres. `blocoDasPreferencias` entra nas sessões. O Panorama ganha as Pendências novas do Vigia e os Seguimentos.
    - _Requirements: 2.17, 7.2, 16.1, 16.2, 16.7, 16.8, 16.9, 16.10, 16.11, 16.13_
  - [x] 11.4 Testes dos Momentos
    - Em `IniciativaTests`: Material vazio, ordem da passada, Teto do plano, conversa Trancada, contagens, `nada_novo` recusado, Material da reunião, Episódio do dia, Itens para revisar, Padrão que não volta e intenção fixa no revisor.
    - _Requirements: 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 4.10, 4.11, 5.1, 5.2, 5.3, 5.4, 6.3, 8.4, 9.6, 10.6, 10.7, 17.6_
  - [x] 11.5 Testes das Preferências na Iniciativa
    - Pendência do Vigia e Seguimento como novidade uma vez, Assunto ausente ou desconhecido, bloco no prompt e Agora não por título só na Chamada livre.
    - _Requirements: 2.17, 7.2, 16.2, 16.10, 16.11_

- [x] 12. Pendências nas conversas
  - [x] 12.1 Ferramentas de Pendências no `Atendente`
    - `FerramentasDoChat` ganha `verPendencias`, `mudarPendencia` e `avisar` com Assunto, com padrões que não quebram os falsos de hoje. `CapacidadeDoChat` ganha `.pendencias` e `.mudarPendencias`.
    - `ver_pendencias` numera as Pendências, e as Pessoais trancam a conversa.
    - `mudar_pendencia` passa pelo Livro, grava sugerida em conversa Trancada ou suspeita e guarda `Mensagem.pendencias` com Desfazer. Os textos das Pessoais entram nos vestígios.
    - _Requirements: 3.6, 3.7, 3.8, 3.9, 17.5_
  - [x] 12.2 Testes no `ChatTests`
    - Pessoais de fora por padrão, conversa Trancada ao pedir Pessoais, Desfazer, sugerida em conversa Trancada e um endereço com trecho de Pendência Pessoal que pergunta sempre.
    - _Requirements: 3.6, 3.7, 3.8, 3.9, 17.5_

- [x] 13. Infra
  - [x] 13.1 Arquivos das camadas novas
    - `PendenciasEmArquivo`, `DiarioEmArquivo`, `FichasEmArquivo` (com o `.estragado`) e `ProjetosEmMarkdown` (documento, Procedência e Histórico por projeto), todos com 0600 e gravação atômica. O `Caderno` do app passa a usar `MEMORIA.procedencia.json`.
    - _Requirements: 1.2, 1.11, 11.2, 12.1, 12.3, 14.2_
  - [x] 13.2 Fontes do índice
    - `FonteDoDiario`, com origem `diario:<id>` e sem guardar o que sumiu, e `FonteDeProjetos`, com o tipo `memoria` no escopo do repositório, as duas no `ConhecimentoLocal`.
    - _Requirements: 11.6, 11.7, 11.11, 12.13_
  - [x] 13.3 PRs no GitHub
    - `PRsNoGitHub` com `estados` e `revisoesPedidas`, a tradução do JSON em funções estáticas e 403, 404 e 410 como lista vazia.
    - _Requirements: 2.8, 2.9, 2.10_
  - [x] 13.4 Ferramentas, ajustes e proteções
    - `ServidorDoChat` declara `ver_pendencias`, `mudar_pendencia` e o `assunto` do `avisar`.
    - `Configuracao` lê `manha`, `fimDoDia`, `semana`, `antecedenciaEmMinutos`, `preparacoesPorDia` e `pendencias.seguimentoEmDias`, e trata um cron errado como erro.
    - `PastasProtegidas.daMemoriaQueEvolui` entra na leitura protegida e na escrita negada.
    - _Requirements: 2.18, 4.12, 6.7, 16.2, 17.1_
  - [x] 13.5 Testes de adaptador
    - Disco com 0600, ficha estragada, fontes do índice pelo `Indexador`, `PRsNoGitHub` com JSON gravado, declarações do `ServidorDoChat`, chaves da `Configuracao`, listas protegidas e marcadores que não saem pelo `RevisorGemini` nem pela `BuscaCodex`.
    - _Requirements: 1.2, 2.9, 4.12, 11.2, 11.11, 12.13, 17.1, 17.2, 17.3_

- [x] 14. App
  - [x] 14.1 Ligar tudo no `Painel`
    - Montar o Livro, o Vigia (laço de 30 minutos e Conferir agora), o Diario, o CadernoDeProjetos com os Projetos conhecidos, a MemoriaOperacional com os ganchos do Agente e do Vigia, e a Iniciativa com `AjustesDosMomentos`.
    - As Reações chegam por `conversas.escolhida`, `Conversas.aoEnviar` e pelos botões. Tudo isso só com o assistente ligado. O ciclo dorme até o menor horário entre o das rotinas e o da Iniciativa.
    - _Requirements: 2.1, 2.2, 4.6, 16.1, 17.7_
  - [x] 14.2 Aba Pendências
    - `PendenciasView` na `AjustesView`: grupos, ações por Situação, origem, data, dias de espera, Acompanhar pendências, Conferir agora e o erro do arquivo.
    - _Requirements: 1.11, 1.12, 1.13, 1.14, 2.2_
  - [x] 14.3 Aba Memória em camadas
    - Seletor com Você, Projetos, Diário e Revisar. `ProjetosView`, `DiarioView` e `RevisarView` com as ações e "Ver a procedência de tudo".
    - _Requirements: 11.9, 11.10, 15.1, 15.2, 15.3, 15.4, 15.10_
  - [x] 14.4 Aba Iniciativa
    - Um botão por Momento, com o horário em português e o erro de cron; "O que ele aprendeu", com os motivos; Esquecer o que aprendeu; a sugestão de desligar um Momento.
    - _Requirements: 4.1, 16.12, 16.13, 16.14_
  - [x] 14.5 Janela principal
    - Útil e Não ajudou nas conversas de Chamadas, e a nota de Pendência com Desfazer.
    - _Requirements: 3.8, 16.3_

- [x] 15. Fechamento
  - Atualizar o `README.md`: aba Pendências e Vigia, Momentos, camadas da memória e Procedência, o que ele aprende, a tabela "O que vai para fora", os ajustes novos do `config.json` e como desligar cada parte. Atualizar o `CHANGELOG.md`.
  - Escrever o teste que garante os caminhos novos nas listas protegidas de leitura e de escrita.
  - Rodar `swift test` e `scripts/testar-adaptador.sh` completos, e conferir à mão as abas e um dia com os Momentos ligados.
  - _Requirements: 17.1, 17.2, 17.3, 17.7_

## Notes

- As propriedades (`*`) usam `verificarPropriedade`, com RNG semeado e ao menos 100 iterações. Não entra dependência nova no `Package.swift`.
- `NucleoTests` depende só de Domínio e Aplicação. O que fala com disco, rede, GitHub ou ACP vai para `AdaptadorTests`.
- Nada gasta plano nos testes: Claude, Gemini, busca e GitHub entram por falsos ou por JSON gravado.
- Os Momentos e a Chamada livre nascem desligados. Acompanhar pendências nasce ligado, mas só roda com o assistente ligado.
- As Tasks 5, 10 e 15 são checkpoints de integração. Rode `swift test` depois de cada tarefa.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "4.1", "4.4"] },
    { "id": 1, "tasks": ["1.2", "1.3", "1.4", "1.5", "1.6", "1.7", "2.1", "3.1", "3.3", "4.2", "4.5", "4.6", "4.11"] },
    { "id": 2, "tasks": ["2.2", "2.3", "2.4", "3.2", "3.4", "3.9", "3.10", "4.3", "4.7", "4.8", "4.13"] },
    { "id": 3, "tasks": ["2.5", "2.6", "2.7", "2.8", "3.5", "3.6", "3.7", "3.8", "4.9", "4.10", "4.12"] },
    { "id": 4, "tasks": ["5"] },
    { "id": 5, "tasks": ["6.1", "7.1", "8.1"] },
    { "id": 6, "tasks": ["6.2", "6.4", "7.2"] },
    { "id": 7, "tasks": ["6.3", "7.3", "8.2", "9.1", "13.1", "13.2", "13.3"] },
    { "id": 8, "tasks": ["8.3", "8.4", "8.5", "9.2"] },
    { "id": 9, "tasks": ["10"] },
    { "id": 10, "tasks": ["11.1", "12.1"] },
    { "id": 11, "tasks": ["11.2", "11.3", "12.2"] },
    { "id": 12, "tasks": ["11.4", "11.5", "13.4"] },
    { "id": 13, "tasks": ["13.5"] },
    { "id": 14, "tasks": ["14.1"] },
    { "id": 15, "tasks": ["14.2", "14.3", "14.4", "14.5"] },
    { "id": 16, "tasks": ["15"] }
  ]
}
```
