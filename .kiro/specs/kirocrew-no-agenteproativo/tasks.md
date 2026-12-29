# Implementation Plan

## Overview

A numeração agrupa responsabilidades. Execute pela ordem das ondas no grafo final. Após as propriedades de Domínio, entregue primeiro o piloto vertical de PR (8.5–8.7), incluindo o caminho real até o Assunto. Só depois integre as demais fontes, memória, planos e especialistas. Cada mudança começa por seus casos de teste. Usar falsos sem consumo de plano.

## Tasks

- [x] 1. Domínio: Acompanhamento, Leitura e Impressão
  - [x] 1.1 Alvo, Critério, Leitura e os Fatos por tipo
    - Em `Sources/Dominio/Acompanhamento.swift` (novo): `AlvoDeAcompanhamento` (pr, release, rss, pagina, preco, email, reuniao) com `descricao` e `pessoal`; o parse de `dono/repo#n` e da URL de PR; `Criterio`; `Faceta`, `EstadoDaFaceta`, `Leitura` (`conta`, `facetas`, `campos`, `completa`); e `FatosDaLeitura` com `FatosDoPR`, `FatosDeRelease`, `FatosDeRSS`, `FatosDaPagina`, `FatosDePreco`, `FatosDeEmail`, `FatosDeReuniao`, cada um normalizando (ordenar coleções, descartar voláteis, guardar nos comentários e revisões id, autor, tipo, data, estado da revisão e possuiTexto, sem o corpo). Exigir exatamente as Facetas obrigatórias de cada tipo, inclusive com entrada vazia ou ausente.
    - _Requirements: 1.2, 2.1, 4.13, 17.1, 2.10, 4.14_
  - [x] 1.2 Forma canônica e Impressão
    - Em `Sources/Dominio/Impressao.swift` (novo): `FormaCanonica.json(_:versao:)` (chaves ordenadas recursivamente, arrays sem ordem ordenados, com o tipo e a Versão do extrator) e `Impressao.de(_:versao:)` (SHA-256 do CryptoKit, como no `IndiceSQLite`).
    - _Requirements: 2.4, 4.6_
  - [x] 1.3 Condições e o núcleo do Comparador
    - Em `Sources/Dominio/Comparador.swift` (novo): `ChaveDaCondicao`, `TipoDaCondicao` (bloqueio, novidade), `Condicao` (chave, tipo, estado, ocorrência, revisaoObservada), `ResultadoDaComparacao` (condicoes, abriu, resolveu, pendentes, desfecho) e o passo genérico que, dadas as Condições anteriores e as novas de Facetas completas, abre com a Ocorrência seguinte, mantém a persistente, resolve a que sumiu, abre Novidade só uma vez por Geração, não mexe no que a Faceta incompleta cobre e agrega as aberturas. Receber Referência anterior da Geração e calcular diferenças usando campos tipados. Leitura incompleta preserva todas as Condições.
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 2.11_

- [x] 2. Domínio: Critérios, espera e estado do monitor
  - [x] 2.1 Comparador de PR
    - Em `Sources/Dominio/ComparadorDePR.swift`: a função por `FatosDoPR` que monta a identidade do trabalho (arquivo, evento, nome com a variante da matriz), usa só a tentativa mais recente e o Commit atual, abre Bloqueio de check (com commit), de conflito, de branch atrasado e de mudanças pedidas (sem commit), trata fila, mergeability e Espera pelos checks como Pendente, resolve os Bloqueios de check ao mudar o commit, abre Novidade de comentário de terceiro e dá os desfechos pronto para revisão, integrado e fechado. Persistir o início da espera por SHA. Reavaliar vencimento em 304. Deixar pedidos de revisão ao Vigia e proibir mutações do PR.
    - _Requirements: 4.2, 4.3, 4.4, 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 5.7, 5.8, 5.9, 5.10, 5.11, 5.12, 5.13, 5.14, 5.15, 5.16, 5.17_
  - [x] 2.2 Comparadores das outras Fontes
    - Em `Sources/Dominio/ComparadorDeFontes.swift`: release (repo e tag), rss (guid ou link, cada item Novidade, ordem ignorada), pagina (texto do Trecho, linhas que entraram e saíram, Leitura incompleta sem o título), preco (produto, variante, moeda, centavos, cruzamento descendente), email (mensagem do participante esperado, ignorando a própria pessoa) e reuniao (uma ocorrência por calendário, evento e data, mudança de horário e cancelamento, ignorando outras ocorrências da série). Comparar hashes de linhas em ordem e encerrar reunião pelo relógio no início da ocorrência, mesmo sem alteração de conteúdo.
    - _Requirements: 17.2, 17.3, 17.4, 17.5, 17.6, 17.7, 17.8, 17.9, 17.10, 17.11, 17.12, 17.13, 17.14, 17.15, 17.16, 17.17, 17.18, 17.19_
  - [x] 2.3 Espera e limites
    - Em `Sources/Dominio/Acompanhamento.swift`: `LimitesDoAcompanhamento` (Erros seguidos, Máximo de análises, Espera pelos checks) e `EsperaDoAcompanhamento.proxima(errosSeguidos:base:esperaDaFonte:agora:)` com Espera progressiva não decrescente, teto e respeito à Espera da Fonte.
    - _Requirements: 8.5_
  - [x] 2.4 Estado do monitor e o redutor puro
    - Em `Sources/Dominio/Acompanhamento.swift`: `Execucao`, `OrigemDaExecucao`, `Entrega` (com estado, tentativas, assunto, texto em código), `Geracao`, `Acompanhamento` (conta, alvo, critério, versão, geração, referência, condições, entregas, contadores, errosSeguidos, estado, histórico com poda em 200) e o redutor puro `aplicar(leitura:geracaoAtual:agora:)` que decide pela Impressão e pelas Chaves, só avança a Referência com Leitura completa da mesma Geração, começa Geração nova sem Entrega do que já estava e descarta resultado de Geração diferente. Guardar espera por commit, ID da reserva, prazo de cota, estados de Análise e notificação. Limitar finalizadas a 200, compactar resolvidas e parar antes de ultrapassar 10.000 chaves por Geração.
    - _Requirements: 2.1, 2.2, 2.3, 2.6, 2.7, 10.1, 10.2, 10.3, 10.11, 10.12_

- [x] 3. Domínio: Memória, Plano, Especialista e Quadro
  - [x] 3.1 Lições e Gatilhos
    - Em `Sources/Dominio/Licao.swift` (estendido): `Aplicacao`, `IdentidadeDaLicao` (id, revisão), `ModoDoGatilho`, `GatilhoDaLicao` (ferramenta, campo, comparação por prefixo ou conteúdo, texto até 120, modo, `invalidez(ferramentas:)`, `combina(valor:)` sem maiúsculas nem acentos), `Licao` (identidade, projeto, seção, texto, aplicação, gatilho, confiança, aceita) e `DecisaoDoGatilho`, o passo puro que, dado o modo, as Lições já apresentadas e a Chamada de ferramenta, devolve registrar, apresentar ou nada.
    - _Requirements: 12.1, 15.1, 15.3, 15.6, 15.8, 15.9, 15.10, 15.11_
  - [x] 3.2 Seletor de lições
    - Em `Sources/Dominio/SeletorDeLicoes.swift` (novo): `DestinoDoModelo`, `LicaoEscolhida` e `escolher(_:assunto:orcamento:destino:)`, que ordena permanente › contextual (≥2 termos em comum, pelos `Termos`) › não classificada, cabe no Orçamento com Lições inteiras cortando do fim, devolve o motivo de cada incluída e cortada, e devolve vazio no Destino OpenAI.
    - _Requirements: 13.1, 13.3, 13.4, 13.5, 13.6, 13.7_
  - [x] 3.3 Exposições
    - Em `Sources/Dominio/Exposicao.swift` (novo): `Sinal`, `Canal`, `Exposicao` (identidade, projeto, sinal, canal, turno, motivo, data, registro, situacao) e a dedupe pura por identidade, Sinal e Turno.
    - _Requirements: 16.9, 16.10_
  - [x] 3.4 Plano e Veredito
    - Em `Sources/Dominio/Plano.swift` (novo): `CriterioDeAceite`, `Veredito`, `Etapa`, `Plano` com `ciclo()` e `prontas()`, e `Vereditos.combinar(_:)` (aprovado só com todos; reprovado se algum; pendente se algum pendente e nenhum reprovado; senão sem evidência).
    - _Requirements: 19.5, 20.2, 20.3, 21.12, 21.13, 21.14, 21.15, 21.20_
  - [x] 3.5 Especialista e Permissões efetivas
    - Em `Sources/Dominio/Especialista.swift` (novo): `PerfilDeEspecialista` (nome, objetivo, ferramentas, projetos, orçamento, com os limites e as validações), `PermissoesEfetivas.interseccao(perfil:pedido:modelo:autorizadas:)`, `Afirmacao`, `Parecer`, `Divergencia` e `Relatorio`.
    - _Requirements: 24.3, 24.4, 25.2, 25.8_
  - [x] 3.6 Quadro
    - Em `Sources/Dominio/Quadro.swift` (novo): `Quadro`, `SecaoDoQuadro` e `montar(...)`, que recebe os dados já lidos do disco e as datas de Fonte e devolve as quatro Seções com a marca de atraso, mantendo as Seções independentes.
    - _Requirements: 23.4, 23.5, 23.6_

- [x] 4. Geradores da spec
  - Em `Tests/NucleoTests/Gerador.swift`: geradores de Leituras de PR (checks, revisões e comentários com páginas fora de ordem, tentativas repetidas e variantes de matriz de nomes parecidos), sequências de preços, feeds RSS reordenados, conjuntos de Lições (aplicação, termos, aceita), grafos de Etapas (com e sem ciclo) e conjuntos de ferramentas e projetos para as permissões.
  - _Requirements: 3.1, 5.1, 13.4, 17.8, 19.5, 25.2_

- [x] 5. Propriedades do Domínio
  - [x] 5.1 Propriedade 1: a Impressão é determinística, não depende da ordem e ignora o volátil
    - Em `Tests/NucleoTests/ImpressaoTests.swift`: permutar as coleções não muda a Impressão; mudar duração, progresso, horário, ids de tentativa e URLs temporárias não muda; campos observados diferentes dão Impressões diferentes.
    - _Requirements: 2.5, 4.5, 4.6, 17.2_
  - [x] 5.2 Propriedade 2: a Chave da condição é estável
    - Em `Tests/NucleoTests/ChaveDaCondicaoTests.swift`: permutar coleções e trocar ids de tentativa dá o mesmo conjunto de Chaves; mesma identidade lógica com tentativas diferentes dá uma Chave; variantes de matriz diferentes dão Chaves diferentes.
    - _Requirements: 3.1, 4.2, 4.3_
  - [x] 5.3 Propriedade 3: Condições abrem e resolvem pelas Chaves, com Ocorrências consistentes
    - Em `Tests/NucleoTests/ComparadorTests.swift`: numeração por Chave, persistência sem reentrega, resolução ao sumir, Novidade uma vez por Geração, Faceta incompleta inerte, uma Entrega por Verificação e sem nova Ocorrência por repetição, preservando a avaliação de prazos.
    - _Requirements: 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9_
  - [x] 5.4 Propriedade 4: o Critério de PR classifica cada estado uma vez
    - Em `Tests/NucleoTests/CriterioDePRTests.swift`: Bloqueios com e sem commit, Pendentes, fatos que não bloqueiam, resolução ao mudar o commit e o desfecho pronto para revisão. Relógio antes e no limite da espera, reinício, commit antigo visto agora, troca de SHA no minuto 14 e 304.
    - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 5.9, 5.11, 5.12, 5.16, 5.17_
  - [x] 5.5 Propriedade 5: a Referência só avança com Leitura completa da mesma Geração
    - Em `Tests/NucleoTests/ReferenciaTests.swift`, com o redutor `aplicar`: a Referência é sempre a última Leitura completa da Geração; erro, sem acesso e Faceta incompleta preservam; Geração nova não entrega o que já estava; resultado de Geração diferente é descartado. Incluir mapa vazio, PR sem checks na resposta, fonte errada, SHA divergente e Faceta omitida.
    - _Requirements: 2.2, 2.3, 2.6, 2.7, 2.10, 4.14_
  - [x] 5.6 Propriedade 6: o preço avisa uma vez por cruzamento descendente
    - Em `Tests/NucleoTests/PrecoTests.swift`: Ocorrência exatamente nos cruzamentos para baixo do limite, sem Entrega enquanto continua abaixo, resolução ao voltar.
    - _Requirements: 17.8, 17.9, 17.10, 17.11_
  - [x] 5.7 Propriedade 7: a Espera progressiva cresce com os erros
    - Em `Tests/NucleoTests/EsperaTests.swift`: o intervalo não diminui com mais erros, é positivo, respeita o teto e a Espera da Fonte.
    - _Requirements: 8.5_
  - [x] 5.8 Propriedade 8: o Seletor de lições respeita escopo, ordem e orçamento
    - Em `Tests/NucleoTests/SeletorDeLicoesTests.swift`: ordem por Aplicação e documento, contextual só com dois termos, soma dentro do Orçamento cortando do fim, vazio no Destino OpenAI.
    - _Requirements: 13.1, 13.3, 13.4, 13.5, 13.6_
  - [x] 5.9 Propriedade 9: o Gatilho apresenta uma Lição no máximo uma vez por Sessão ou Tarefa
    - Em `Tests/NucleoTests/GatilhoTests.swift`, com `DecisaoDoGatilho`: desligado inerte, observação só registra, apresentação intercepta a primeira e deixa as seguintes passarem, comparação sem maiúsculas nem acentos.
    - _Requirements: 15.6, 15.8, 15.9, 15.10, 15.11_
  - [x] 5.10 Propriedade 10: o Registro de exposições deduplica por identidade, Sinal e Turno
    - Em `Tests/NucleoTests/ExposicaoTests.swift`: no máximo uma Exposição por identidade, Sinal e Turno; inclusão só com a Lição sobrevivente ou apresentada; observação sem inclusão nem envio.
    - _Requirements: 16.1, 16.2, 16.6, 16.10_
  - [x] 5.11 Propriedade 11: o Plano reconhece ciclos e a prontidão das Etapas
    - Em `Tests/NucleoTests/PlanoTests.swift`: `ciclo` não vazio se e só se há ciclo; `prontas` são as sem aprovação com dependências aprovadas; uma bloqueada não tira uma independente.
    - _Requirements: 19.5, 20.2, 20.3_
  - [x] 5.12 Propriedade 12: o Veredito da Etapa combina os Critérios de aceite
    - Em `Tests/NucleoTests/VereditoTests.swift`: aprovado só com todos; reprovado se algum; pendente se algum pendente e nenhum reprovado; senão sem evidência.
    - _Requirements: 21.12, 21.13, 21.14, 21.15, 21.20_
  - [x] 5.13 Propriedade 13: as Permissões efetivas são a interseção
    - Em `Tests/NucleoTests/PermissoesEfetivasTests.swift`: só ferramentas e projetos nos quatro conjuntos; nenhum projeto fora do Perfil ou da autorização; vazio quando falta ferramenta ou a interseção de projetos pedidos é vazia.
    - _Requirements: 25.2, 25.8_

- [x] 6. Exemplos do Domínio
  - [x] 6.1 Sequência de 9 Leituras de PR
    - Em `Tests/NucleoTests/AcompanhamentoDePRTests.swift`: a tabela da seção 4 do guia, da referência inicial ao encerramento, com as Ocorrências e os silêncios esperados.
    - _Requirements: 1.13, 5.9, 5.13, 3.9_
  - [x] 6.2 Fontes do A1
    - Em `Tests/NucleoTests/FontesDeAcompanhamentoTests.swift`: as linhas da tabela da seção 7 (release, rss, página, preço, e-mail, reunião), com o teste decisivo de cada uma. Cobrir linhas repetidas, A → B → A e reunião que começa sem nova leitura.
    - _Requirements: 17.2, 17.3, 17.4, 17.5, 17.6, 17.7, 17.13, 17.14, 17.15, 17.16, 17.17, 2.11, 17.19_
  - [x] 6.3 Parse de Alvo e limites de configuração
    - Em `Tests/NucleoTests/AlvoTests.swift`: `dono/repo#n` e a URL, Alvo inválido, e os limites de `LimitesDoAcompanhamento` abaixo, dentro e acima da faixa.
    - _Requirements: 1.2, 17.1, 26.1, 26.3_
  - [x] 6.4 Identidade das Lições
    - Em `Tests/NucleoTests/LicaoIdentidadeTests.swift`: ID e Revisão em 1, mudar o texto mantém o ID e soma a Revisão, cópia para outro projeto ganha ID novo, Gatilho inválido recusado, `invalidez` por ferramenta e campo.
    - _Requirements: 12.1, 12.2, 12.3, 15.3_
  - [x] 6.5 Quadro e Relatório
    - Em `Tests/NucleoTests/QuadroTests.swift`: Seções com data válida e atraso, uma Fonte derrubada sem mexer nas outras; e a montagem do Relatório com Divergências a partir de um Parecer e de uma conferência.
    - _Requirements: 23.4, 23.5, 23.6, 25.10_

- [x] 7. Checkpoint: Domínio
  - Rodar `swift build` e `swift test`. Conferir que as 13 propriedades passam com ao menos 100 iterações e que nada novo entrou no `Package.swift`.
  - _Requirements: 2.5, 3.9, 5.12, 13.6, 21.20_

- [x] 8. Aplicação: Acompanhador e Agendador
  - [x] 8.1 Acompanhador e as portas das Fontes
    - Em `Sources/Aplicacao/Acompanhador.swift` (novo): o actor com `criar`, `verificar`, `testar`, `retrato`, `pendentesParaDespachar`, `registrarAssunto`, `registrarNotificacao`, `recomecar`, `tentarDeNovo` e `apagar`, usando o redutor `aplicar`, gravando atômico por `ArquivoDeAcompanhamento`, reconferindo Geração e estado após cada espera e recusando a segunda Verificação do mesmo monitor; `FontesDeAcompanhamento`, `CacheDeLeitura`, `ArquivosDeAcompanhamento` e `RetratoDoAcompanhamento` nas Portas.
    - _Requirements: 1.4, 1.11, 2.8, 2.9, 6.1, 6.2, 6.3, 7.2, 7.3, 7.4, 7.5, 7.8, 8.3, 8.4, 8.8, 8.9, 8.11, 8.12, 11.3, 11.4_
  - [x] 8.2 Tipo de Rotina e ciclo no Agendador
    - Em `Sources/Dominio/Rotina.swift` e `Sources/Aplicacao/Agendador.swift`: `Rotina.Tipo.acompanhamento` (sem usar o Claude), `vencendo` separando Acompanhamentos, `verificar(acompanhar:entregar:)` que roda uma Verificação por monitor vencido, uma de cada vez, e devolve quando voltar, respeitando intervalo, validade, pausa e o máximo de ativas, e deixando as Verificações fora do Teto de execuções. Serializar cadastro, pausa e exclusão por ID. Criar arquivo antes de cadastrar, descadastrar antes de limpar e reconciliar órfãos antes dos ciclos. Preservar rotinas legadas.
    - _Requirements: 7.1, 8.1, 8.2, 8.6, 8.7, 8.10, 8.13, 1.14, 11.1, 11.2, 11.5, 11.6, 11.7, 7.10_
  - [x] 8.3 Análise com orçamento
    - Em `Sources/Aplicacao/ExecutorDeRotina.swift` (estendido) ou `ExecutorDeAnalise.swift` (novo): rodar a Análise de uma Entrega pelo `Preparador`, com as mudanças como dado e sem ferramentas que mudam nada; reservar a vaga do Máximo de análises, esperar cota por até 6 horas, cair para texto em código quando esgota ou falha, contar no Teto de execuções e registrar Verificações, Análises e consumo em separado. No Agendador, migrar o consumo legado uma vez e reservar no registro global de 24h por ID. Persistir espera e início antes de chamar o modelo. Recuperar reservas sem repetir sessões incertas.
    - _Requirements: 6.12, 9.1, 9.2, 9.3, 9.4, 9.5, 9.6, 9.7, 9.8, 9.9, 9.10, 9.11, 9.12, 9.13, 9.14_
  - [x] 8.4 Exemplos do Acompanhador
    - Em `Tests/NucleoTests/AcompanhadorTests.swift`, injetar queda antes da gravação e repetir a leitura se o fato persistir. Após gravação, exigir uma mensagem por Entrega. Testar grava só Histórico. Executar agora aplica transições e avisos. Ambos preservam a próxima automática. Conferir conta trocada, limite de erros, acesso, expiração, pausa seguida de retomada e poda sem perder deduplicação.
    - _Requirements: 6.5, 6.9, 6.10, 7.6, 7.7, 7.9, 8.13, 7.10, 10.11, 10.12_
  - [x] 8.5 Piloto de PR com persistência real
    - Em Infra/Local implementar arquivos privados de monitor e consumo. Em AdaptadorTests interromper cada gravação de criação, entrega e exclusão. Simular cadastro ilegível, órfãos, migração repetida, rotina antiga sem monitor, rotina única removida e duas solicitações para a última vaga. Reiniciar antes e depois das seis horas, após reserva, débito, início e resultado. Nenhuma segunda chamada se o início ficou incerto.
    - _Requirements: 11.1, 11.2, 11.3, 11.4, 11.5, 11.6, 11.7, 9.11, 9.12, 9.13, 9.14_
  - [x] 8.6 Integrar o piloto do PR à conversa central
    - Compor o leitor de PR e a porta de fontes no Painel. Entregar o caminho de acompanhar PR no Atendente, ServidorDoChat, Portas, cartão e RotinasView. Ligar ciclos e recuperação. Reservar os demais tipos para 14.4. Gravar ID junto à mensagem, pesquisar por ID ao reabrir, separar envio macOS e tratar tentativa incerta. Reusar essa integração nas tarefas 11, 14 e 17.
    - _Requirements: 1.1, 1.8, 1.9, 6.4, 6.5, 6.6, 6.7, 6.8, 6.9, 6.13, 6.14_
  - [x] 8.7 Checkpoint obrigatório do piloto antes das demais integrações
    - Rodar swift build e swift test. No app empacotado com fonte simulada e Análise desligada, confirmar PR, repetir 100 leituras sem IA, abrir dois bloqueios juntos, interromper após gravar Assunto e durante a notificação, reiniciar e conferir uma mensagem, sem novo envio incerto. Resolver, reabrir e encerrar. Validar silêncio do Vigia para o mesmo bloqueio e ausência de escrita no GitHub. Registrar evidências.
    - _Requirements: 3.9, 5.14, 5.15, 6.10, 6.13, 6.14_

- [x] 9. Aplicação: memória viva
  - [x] 9.1 Identidade das Lições no Caderno de projetos
    - Em `Sources/Aplicacao/CadernoDeProjetos.swift` e no `Fichario`: preencher `idDaLicao`, `revisao` e `aplicacao` ao abrir, sem mudar o Markdown; manter o ID e somar a Revisão ao mudar o texto; ID novo na cópia; `licoes(de:)`, `mudarAplicacao`, `definirGatilho`, `desligarGatilho`; e a exclusão do Tópico com Aplicação e Gatilho. Aplicar reconciliação por identidade conforme o design, desligar gatilhos após edição, usar ID novo em ambiguidade e limpar exposições órfãs ao abrir.
    - _Requirements: 12.2, 12.4, 12.5, 12.6, 12.7, 14.2, 14.5, 14.6, 12.8, 12.9_
  - [x] 9.2 Guarda de lições e seleção nas tarefas
    - Em `Sources/Aplicacao/GuardaDeLicoes.swift` (novo), `Agente.swift`, `Equipe.swift` e `Instrucoes.swift`: a Guarda confere o Gatilho antes de uma Ferramenta do app, devolve a Orientação uma vez por Sessão ou Tarefa, pula campo com segredo e mantém as travas; o Agente usa o `SeletorDeLicoes` no bloco de memória do projeto, como dado; a Equipe recusa texto de Lição para o GPT; nenhuma Lição entra num escopo sem o projeto.
    - _Requirements: 13.2, 13.8, 13.9, 13.10, 13.11, 15.4, 15.7, 15.12, 15.13, 15.14, 15.15_
  - [x] 9.3 Registro de exposições
    - Em `Sources/Aplicacao/RegistroDeExposicoes.swift` (novo): o actor sobre `exposicoes.json` que registra correspondência, inclusão, envio confirmado, reensino e resultado, deduplica, poda pelo prazo e apaga por ID da lição quando a Lição some.
    - _Requirements: 16.3, 16.4, 16.5, 16.7, 16.8, 16.11, 14.7_
  - [x] 9.4 Exemplos da memória viva
    - Em `Tests/NucleoTests/MemoriaVivaTests.swift`: dois projetos com Lições contraditórias comprovam o isolamento; um projeto sem IDs ganha IDs sem mudar o Markdown byte a byte; a Guarda apresenta a Lição uma vez por Sessão; o Registro não conta observação como envio nem conta uma Lição cortada como enviada; esquecer a Lição apaga as Exposições. Testar duplicatas, mudança de seção, reordenação, edição externa ambígua, perda de procedência, exclusão e recriação.
    - _Requirements: 12.6, 13.11, 14.7, 15.10, 16.2, 16.5, 12.8, 12.9_

- [x] 10. Aplicação: objetivos e especialistas
  - [x] 10.1 Condutor e Verificador
    - Em `Sources/Aplicacao/Condutor.swift` (novo): gravar Planos, entregar Etapas prontas pelo `Agente.pedir` com a Marca da etapa, pôr em aguardando verificação, reentregar ou bloquear pelos Vereditos, recuperar o PR pela Marca após reinício e nunca concluir com Etapa não aprovada; o `Verificador` busca as Evidências por uma porta (PR em rascunho, CI aprovado, testes passaram, Decisão humana) e dá o Veredito por `Vereditos.combinar`. Persistir tentativa e Marca antes de enfileirar, reconciliar fila, tarefa corrente e histórico. Distinguir bloqueio de publicação de falha retentável. Podar Planos terminais após 90 dias.
    - _Requirements: 19.3, 20.1, 20.4, 20.5, 20.6, 20.7, 20.8, 20.9, 20.10, 20.11, 20.12, 20.13, 20.14, 21.1, 21.2, 21.3, 21.4, 21.5, 21.6, 21.7, 21.8, 21.9, 21.10, 21.11, 21.16, 21.17, 21.18, 21.19, 20.15, 20.16, 20.17_
  - [x] 10.2 Delegador
    - Em `Sources/Aplicacao/Delegador.swift` (novo): calcular as Permissões efetivas, recalcular ao confirmar, rodar o Pesquisador e o Conferente pelo `Preparador` só de leitura, manter os projetos de fora fora de tudo, montar o Relatório com as Divergências e entregá-lo como Aviso do app.
    - _Requirements: 25.5, 25.6, 25.7, 25.8, 25.9, 25.10, 25.13, 25.14, 25.15_
  - [x] 10.3 Perfis de especialista
    - Em `Sources/Aplicacao/Delegador.swift` ou `Especialistas.swift` (novo): a leitura e a gravação dos Perfis de especialista por uma porta, com as validações de nome, objetivo, ferramentas de leitura e orçamento.
    - _Requirements: 24.1, 24.2, 24.3, 24.4_
  - [x] 10.4 Exemplos de objetivos e delegação
    - Em `Tests/NucleoTests/CondutorTests.swift` e `DelegadorTests.swift`: executor falso que declara sucesso sem Evidência não conclui; reinício depois de criar o PR acha o PR pela Marca; commit novo após CI verde volta a Etapa; uma Delegação com dois projetos, um não autorizado, deixa o segundo fora da consulta, do contexto, da memória e do Relatório; escopo vazio recusa.
    - _Requirements: 20.7, 21.1, 21.18, 25.4, 25.8_
  - [x] 10.5 Propagar política de rascunho e Marca até OficinaGit
    - Estender Evento, Agente e OficinaGit preservando Eventos antigos. Validar Marca, autor, branch, SHA e rascunho antes de criar ou recuperar PR. Bloquear em ambiguidade ou erro, sem fallback publicado. Em AdaptadorTests simular 422 e conferir apenas um POST draft, resposta perdida, PR de outro autor, SHA diferente e reinício sem duplicar PR.
    - _Requirements: 20.5, 20.6, 20.7, 20.8, 20.14, 20.15, 20.16_
  - [x] 10.6 Implementar a porta de evidências em Infra
    - Separar metadados, aprovações e leitura limitada de logs sob demanda. Testar no servidor falso suíte vazia, pulada, falha, sucesso, log truncado ou desconhecido, SHA e tentativa errados, acesso revogado, CI sem jobs e aprovação obsoleta. Garantir zero consultas de log no acompanhamento comum.
    - _Requirements: 4.12, 21.4, 21.7, 21.8, 21.9, 21.10, 21.21, 21.22_

- [x] 11. Aplicação: Atendente, ferramentas e Iniciativa
  - [x] 11.1 Ferramentas e Entrega no Atendente
    - Em `Sources/Aplicacao/Atendente.swift`, `Portas.swift` e `Instrucoes.swift`: estender o piloto com as capacidades `.acompanhar`, `.planejar`, `.delegar`; as ferramentas `acompanhar`, `planejar`, `delegar` com os cartões e as recusas (repo fora dos marcados, PR já pronto, ciclo, Etapa sem Critério, mais de 10 Etapas, escopo vazio), passando pelo Revisor; `avisar(_:de:entrega:)` reconhecendo a identidade da Entrega e marcando Assunto pessoal nas Fontes de e-mail e agenda; e os Assuntos do Plano e da Delegação.
    - _Requirements: 1.1, 1.3, 1.5, 1.6, 1.7, 1.8, 1.9, 1.10, 1.12, 6.4, 6.11, 17.22, 17.23, 19.1, 19.2, 19.4, 19.6, 19.7, 19.8, 19.9, 19.10, 25.1, 25.3, 25.11_
  - [x] 11.2 Sugestões de rotina editáveis
    - Em `Sources/Aplicacao/Iniciativa.swift` e `Atendente.swift`: pôr no Cartão de rotina a justificativa, as contagens e a fonte; mostrar custo, frequência e validade; editar com validação; guardar a recusa do Padrão; criar uma única Rotina ao confirmar duas vezes; e a origem de fora quando a Sessão leu e-mail, agenda ou Texto suspeito.
    - _Requirements: 22.1, 22.3, 22.4, 22.5, 22.6, 22.7, 22.8, 22.9_
  - [x] 11.3 Exemplos do Atendente e da Iniciativa
    - Em `Tests/NucleoTests/FerramentasDoAtendenteTests.swift`: `acompanhar` cria, recusa e mostra o cartão; `planejar` e `delegar` mostram o cartão sem começar e recusam nos casos de borda; a Entrega reusa o Assunto; a Sugestão de rotina de conteúdo de fora só cria após confirmar.
    - _Requirements: 1.3, 1.7, 6.5, 19.5, 22.8, 25.4_

- [x] 12. Checkpoint: Aplicação
  - Rodar `swift build` e `swift test`. Com os falsos, conferir de ponta a ponta: um PR acompanhado abre uma Ocorrência e entrega uma vez após reinício; uma tarefa recebe as Lições do projeto certo; um Plano conclui só com Evidências; uma Delegação respeita o escopo.
  - _Requirements: 6.10, 13.11, 21.20, 25.8_

- [x] 13. Infra: GitHub e páginas
  - [x] 13.1 Pedidos condicionais no ClienteGitHub
    - Em `Sources/Infra/GitHub/ClienteGitHub.swift`: `obterCondicional` que manda If-None-Match, trata 304 e devolve status, ETag e dados, guardando o ETag e a resposta só na memória.
    - _Requirements: 4.8, 4.9, 4.10, 4.11_
  - [x] 13.2 Leitor de PR
    - Em `Sources/Infra/GitHub/LeitorDePR.swift` (novo): ler o PR, os workflows, as execuções do Commit atual com os trabalhos, as revisões e os comentários, cada consulta condicional, decodificar para `FatosDoPR`, marcar cada Faceta completa ou incompleta, sem baixar logs nem diff e sem o texto dos comentários. Revalidar SHA, extrair estado e presença de texto antes de descartar corpos, manter incompletude explícita e normalizar só após selecionar última tentativa.
    - _Requirements: 4.1, 4.2, 4.4, 4.7, 4.12, 4.13, 4.14_
  - [x] 13.3 Leitor de páginas e feeds
    - Em `Sources/Infra/Web/LeitorDePaginas.swift` (novo): usar o `LeitorHTTP` e o `Pagina` para extrair o Trecho (do título ao próximo título de mesmo nível) e o preço, detectar RSS e Atom, com as travas de endereço do `abrir_pagina`, sem cookies nem login, devolvendo Leitura incompleta quando o título ou o preço não aparece.
    - _Requirements: 17.5, 17.6, 17.12, 17.20_

- [x] 14. Infra: persistência, configuração e ACP
  - [x] 14.1 Arquivos
    - Em `Sources/Infra/Local/`: reusar os arquivos do piloto e acrescentar `PlanosEmArquivo`, `EspecialistasEmArquivo` e `ExposicoesEmArquivo`, com `ArquivoSoSeu` (0600, atômico) na pasta do App, parando só o monitor cujo arquivo não lê.
    - _Requirements: 6.1, 11.4, 24.5_
  - [x] 14.2 Configuração
    - Em `Sources/Infra/Configuracao.swift`: os blocos `assistente.acompanhamentos` (`errosSeguidos`, `analises`, `esperaPelosChecksEmMinutos`) e `licoes.exposicoesEmDias`, limitados; e passar os limites ao Painel, único responsável pela montagem.
    - _Requirements: 26.1, 26.2, 26.3, 26.4_
  - [x] 14.3 ACP e a Guarda de lições
    - Em `Sources/Infra/ACP/ServidorDoChat.swift` e `MotorACP.swift`: declarar `acompanhar`, `planejar` e `delegar`; passar cada Chamada de ferramenta pela `GuardaDeLicoes` antes de executar; e confirmar ao App quando o pedido chegou ao adaptador, para o Sinal de envio confirmado.
    - _Requirements: 15.10, 16.4_
  - [x] 14.4 Fontes de acompanhamento
    - Em `Sources/Infra/`: a implementação de `FontesDeAcompanhamento` que junta o Leitor de PR, o Leitor de páginas e as fontes de e-mail e agenda do Vigia, e resolve a Conta de cada Alvo; o `rss` e o `release` pelo GitHub e pelo `LeitorHTTP`.
    - _Requirements: 4.1, 17.21_

- [x] 15. Infra: testes de adaptador
  - [x] 15.1 Testes do GitHub
    - Em `Tests/AdaptadorTests/LeitorDePRTests.swift`: respostas gravadas sem segredos; 304 com If-None-Match; páginas fora de ordem; jobs de matriz de nomes parecidos; PR aberto sem checks obrigatórios separado de checks desconhecidos; mudança de conta; ausência de permissões. Simular revisão dispensada, comentário sem texto, aprovação posterior, páginas truncadas, mudança de SHA entre consultas e 304 apenas do PR.
    - _Requirements: 4.5, 4.7, 4.8, 4.9, 2.8_
  - [x] 15.2 Testes de persistência
    - Em `Tests/AdaptadorTests/AcompanhamentoInfraTests.swift`: um `AcompanhamentosEmArquivo` numa pasta temporária mantém os bytes entre aberturas; arquivo estragado para só aquele monitor; falha de gravação não despacha.
    - _Requirements: 6.3, 11.3, 11.4_
  - [x] 15.3 Testes de configuração e ACP
    - Em `Tests/AdaptadorTests/`: a `Configuracao` lê e limita `acompanhamentos` e `exposicoesEmDias`; o `ServidorDoChat` declara `acompanhar`, `planejar` e `delegar`; a Guarda intercepta uma Ferramenta do app no servidor falso.
    - _Requirements: 26.1, 26.2, 26.3, 26.4_

- [x] 16. Checkpoint: Infra
  - Rodar `swift build`, `swift test` e `scripts/testar-adaptador.sh`. Conferir o Leitor de PR com respostas gravadas, a persistência entre aberturas e a leitura da configuração.
  - _Requirements: 4.9, 6.3, 26.1_

- [x] 17. App
  - [x] 17.1 Aba Rotinas
    - Em `Sources/App/RotinasView.swift`: completar o piloto para cada Acompanhamento com Alvo, Critério, última Leitura completa, próxima Verificação, última mudança, Motivo do silêncio, Condições abertas, contadores e estados distintos; Testar, Executar agora, Histórico, Editar (sem Alvo nem Critério), Pausar, Recomeçar, Tentar de novo e Apagar; e só Histórico e Apagar quando concluído.
    - _Requirements: 8.14, 10.4, 10.5, 10.6, 10.7, 10.8, 10.9, 10.10_
  - [x] 17.2 Acompanhar no Feed
    - Em `Sources/App/FeedView.swift`: Acompanhar em cada Item, com as opções compatíveis, a prévia de Fonte, condição, frequência, validade e destino, o aviso de custo nas novidades do tema, e separado de Conversar sobre isto, preservando o Item ao apagar o Acompanhamento.
    - _Requirements: 18.1, 18.2, 18.3, 18.4, 18.5, 18.6, 18.7, 18.8, 18.9_
  - [x] 17.3 Aba Memória
    - Em `Sources/App/MemoriaView.swift`: em cada Lição, a Aplicação, o Gatilho (com Definir e Desligar), o Modo, as últimas Exposições e o resultado como relação a investigar; e os Canais sem cobertura.
    - _Requirements: 14.1, 14.3, 14.4, 15.2, 15.5, 16.12_
  - [x] 17.4 Quadro e Painel
    - Em `Sources/App/QuadroView.swift` (novo), na barra lateral e no `Sources/App/Painel.swift`: o Quadro depois do Feed e da Conversa, lendo só o disco, com as quatro Seções, a marca de atraso e Atualizar delegando a quem cuida da Fonte; ampliar os ciclos e o despacho do piloto para as demais fontes e compor os serviços restantes; o Vigia guardando a data válida, o motivo da falha e o último estado de cada PR do Agente.
    - _Requirements: 23.1, 23.2, 23.3, 23.7, 23.8, 23.9, 23.10, 6.6, 6.7, 6.8, 6.9_
  - [x] 17.5 Aba Especialistas
    - Em `Sources/App/EspecialistasView.swift` (novo): criar, mudar e apagar Perfis de especialista, com as validações e os limites de orçamento.
    - _Requirements: 24.1, 24.2, 24.3, 24.4_
  - [x] 17.6 Cartões e divergências na conversa
    - Em `Sources/App/ConversarView.swift` e `Conversas.swift`: os Cartões de plano e de delegação com confirmar, as Divergências com Resolver, e os Cartões de rotina com custo, frequência e validade.
    - _Requirements: 19.2, 22.2, 25.3, 25.12, 25.13_

- [x] 18. Fechamento
  - Atualizar o `README.md` (Rotinas com Acompanhamentos, Memória com Lições e Exposições, o Quadro, os Especialistas, o que sai para fora e os blocos novos do `config.json`) e o `CHANGELOG.md`. Rodar `swift test` e `scripts/testar-adaptador.sh` completos.
  - _Requirements: 10.4, 14.1, 23.1, 26.1_

## Notes

- As tarefas "Propriedade N" usam `verificarPropriedade`, com RNG semeado e ao menos 100 iterações, e ligam uma a uma às propriedades do design. Não entra dependência nova no `Package.swift`.
- Cada teste novo fica no seu arquivo, para as tarefas de uma mesma onda não mexerem no mesmo lugar.
- `NucleoTests` depende só de Domínio e Aplicação. O que fala com disco, GitHub, ACP ou o servidor falso vai para `AdaptadorTests`.
- Nada gasta plano nos testes: o Claude, o Gemini, o GitHub e as páginas entram por falsos ou pelo servidor falso.
- O App não tem alvo de testes. Depois da tarefa 17, confira no app empacotado: pedir o acompanhamento de um PR de teste, fazer um check falhar, reiniciar e ver um único aviso, o Histórico, a notificação e o Assunto; Acompanhar pelo Feed; a aba Memória; o Quadro com uma Fonte derrubada; e uma Delegação com escopo limitado.
- Checkpoints 7, 8.7, 12 e 16. A tarefa 18 fecha a spec. Rodar `swift test` após cada tarefa. Ao estender enums e protocolos, atualizar também os switches exaustivos, conformidades e falsos no mesmo passo. Nunca expor capacidades ainda indisponíveis.

## Task Dependency Graph

```json
{
  "waves": [
    {"id": 0, "tasks": ["1.1"]},
    {"id": 1, "tasks": ["1.2", "1.3"]},
    {"id": 2, "tasks": ["2.1", "2.2", "2.3", "3.1", "3.3", "3.4", "3.5"]},
    {"id": 3, "tasks": ["2.4", "3.2", "3.6"]},
    {"id": 4, "tasks": ["4"]},
    {"id": 5, "tasks": ["5.1", "5.2", "5.3", "5.4", "5.5", "5.6", "5.7", "5.8", "5.9", "5.10", "5.11", "5.12", "5.13", "6.1", "6.2", "6.3", "6.4", "6.5"]},
    {"id": 6, "tasks": ["7"]},
    {"id": 7, "tasks": ["8.1", "13.1"]},
    {"id": 8, "tasks": ["8.2", "13.2"]},
    {"id": 9, "tasks": ["8.3", "15.1"]},
    {"id": 10, "tasks": ["8.4"]},
    {"id": 11, "tasks": ["8.5"]},
    {"id": 12, "tasks": ["8.6"]},
    {"id": 13, "tasks": ["8.7"]},
    {"id": 14, "tasks": ["9.1", "13.3"]},
    {"id": 15, "tasks": ["9.3"]},
    {"id": 16, "tasks": ["9.2"]},
    {"id": 17, "tasks": ["9.4", "10.3"]},
    {"id": 18, "tasks": ["10.1"]},
    {"id": 19, "tasks": ["10.2"]},
    {"id": 20, "tasks": ["10.4"]},
    {"id": 21, "tasks": ["10.5"]},
    {"id": 22, "tasks": ["10.6"]},
    {"id": 23, "tasks": ["11.1"]},
    {"id": 24, "tasks": ["11.2"]},
    {"id": 25, "tasks": ["11.3"]},
    {"id": 26, "tasks": ["12"]},
    {"id": 27, "tasks": ["14.1"]},
    {"id": 28, "tasks": ["14.2"]},
    {"id": 29, "tasks": ["14.3"]},
    {"id": 30, "tasks": ["14.4"]},
    {"id": 31, "tasks": ["15.2", "15.3"]},
    {"id": 32, "tasks": ["16"]},
    {"id": 33, "tasks": ["17.1"]},
    {"id": 34, "tasks": ["17.2", "17.3", "17.5"]},
    {"id": 35, "tasks": ["17.6"]},
    {"id": 36, "tasks": ["17.4"]},
    {"id": 37, "tasks": ["18"]}
  ]
}
```
