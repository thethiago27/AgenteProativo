# KiroCrew no AgenteProativo — guia para escrever as specs

**Proposta de 29/12/2026.** Estudo estático do [KiroCrew em 0eafe04d](https://github.com/kirodotdev/KiroCrew/tree/0eafe04d589139b1bf715abf262b76376474ec45) e do AgenteProativo em `75282fb`, considerando também a [spec de conversa central em andamento](../.kiro/specs/conversa-central/requirements.md). Nomes de tipos, estados, telas e entregas sugeridos abaixo ainda dependem das specs. Os testes descritos são critérios para a implementação futura.

**Comece por uma fatia pequena.** Peça ao app para acompanhar um PR até ele ficar pronto para revisão. Faça um check falhar, deixe outros checks avançarem, reinicie o app e resolva a falha. O resultado esperado é um único aviso sobre aquele bloqueio, histórico explicável e nenhuma sessão de IA para classificar essas leituras. Essa demonstração testa o principal diferencial do KiroCrew.

## 1. Como dividir o trabalho

Os identificadores abaixo servem para relacionar requisitos, design e testes. Cada linha pode virar uma pasta em `.kiro/specs/`. O [roadmap do Rakazo](roadmap-rakazo.md) continua como referência de produto. A sequência abaixo detalha as dependências técnicas e antecipa a memória contextual.

| Fase | Specs sugeridas | Depende de | Entrega visível |
|---|---|---|---|
| 1 · Monitoramento inteligente | M1 estado e histórico, M2 condições de PR, M3 orçamento | M2 e M3 usam M1 | Explicar quando um PR precisa de atenção |
| 2 · Memória contextual | L1 seleção, L2 gatilhos, L3 exposição | L2 e L3 usam os IDs de L1 | Mostrar a lição certa e explicar por que apareceu |
| 3 · Acompanhamento contínuo | A1 fontes e Feed | M1 e M3, com um classificador por fonte | Acompanhar uma release, página ou assunto compatível |
| 4 · Objetivos persistentes | O1 plano e evidências | M1 para esperas externas, M2 para PRs | Retomar um objetivo e verificar cada etapa |
| 5 · Inteligência proativa | I1 sugestões e feedback | A1 e preferências de Iniciativa | Converter um padrão recorrente em proposta editável |
| 6 · Painéis e especialistas | P1 painéis, P2 delegação | P1 usa M1 e O1, P2 usa L1 e O1 | Ver resultados e delegar análises com escopo limitado |

M1 e L1 podem evoluir em paralelo. Para preservar o [piloto de releases do Rakazo](rakazo-fingerprint.md), use a mesma persistência de M1 com um comparador simples de tags. O monitor de PR exercita condições simultâneas. Uma fonte não precisa esperar a outra.

## 2. O que vem de cada projeto

| Decisão | Referência observada | Adaptação proposta |
|---|---|---|
| Detectar uma mudança sem IA | [Leituras do Rakazo](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-watch-reading.ts) | Comparar campos estáveis e guardar o mínimo necessário para explicar diferenças |
| Decidir se há trabalho novo | [Condições de PR do KiroCrew](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/monitoring/pull_request.py#L544-L615) | Separar observação, bloqueio acionável e ocorrência já entregue |
| Controlar custo e duração | [Monitores do KiroCrew](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/docs/monitoring.md) | Combinar limites por monitor com as cotas globais existentes |
| Recuperar experiências | [Categorias](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/lesson_tiers.py), [gatilhos](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/lesson_triggers.py) e [exposição](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/memory_lesson_exposure.py) | Usar a procedência, a confiança e as permissões já existentes |
| Verificar conclusão | [Goal Conductor](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/builtin_skills/goal-conductor/references/verify-done.md) | Confrontar o relato do executor com evidências da revisão correta |
| Apresentar resultados | [Pages do Rakazo](https://github.com/elie222/rakazo#pages) e [conversa central](../.kiro/specs/conversa-central/requirements.md) | Renderizar dados locais e abrir o Assunto correspondente |

O [heartbeat do KiroCrew](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/heartbeat.py#L519-L537) evita sobreposição de passagens pelo arquivo de tarefas. Uma passagem pode chamar o agente. Para acompanhar um PR sem gastar uma sessão a cada consulta, usar o fluxo específico de monitores.

## 3. M1 — Estado, histórico e entrega recuperável

**História.** Quero saber o que foi conferido, por que o assistente ficou em silêncio e se uma interrupção deixou algum aviso pendente.

### Contratos propostos

| Registro | Campos mínimos | Invariante |
|---|---|---|
| Monitor | ID, conta, alvo canônico, objetivo, versão do extrator, geração, cadência, validade, estado | Uma leitura só pode alterar a geração que a iniciou |
| Leitura válida | Data, representação consultada, ETag opcional, campos normalizados, fingerprint, completude | Erro ou ausência de acesso nunca substitui uma leitura válida |
| Condição | Chave estável, estado aberto ou resolvido, número da ocorrência, revisão observada | Uma condição persistente mantém a ocorrência |
| Execução | ID, origem, horário previsto, início, fim, resultado, motivo, consumo conhecido | Distinguir verificação local de análise por modelo |
| Entrega | ID da ocorrência, canal, estado, tentativas, destino, referência à evidência | Uma repetição reutiliza a identidade da entrega |

### Implementação no app

1. Em Domínio, definir uma função pura que receba a leitura anterior, a nova leitura, o objetivo e o instante. Ela devolve o novo estado, as condições abertas ou resolvidas e as ações propostas. Testar sem rede, relógio real ou Claude.
2. No [Agendador](../Sources/Aplicacao/Agendador.swift), separar a verificação local da fila de sessões do [ExecutorDeRotina](../Sources/Aplicacao/ExecutorDeRotina.swift). Permitir no máximo uma consulta em andamento por monitor. Revalidar geração e estado depois de cada espera assíncrona.
3. Em Infra, persistir o novo estado, o histórico e as entregas pendentes em uma operação atômica. Uma opção é um banco local de monitores com [transações SQLite](https://www.sqlite.org/atomiccommit.html). O contrato precisa sobreviver a queda entre gravação e envio. Manter as rotinas antigas legíveis e sem monitor por padrão.
4. Despachar somente entregas persistidas. O [Atendente](../Sources/Aplicacao/Atendente.swift) precisa reconhecer o ID da entrega ao criar o Assunto. Persistir essa associação junto ao aviso para que uma repetição após falha retorne o mesmo Assunto. Uma gravação local isolada não garante entrega única em canais externos.
5. Em [Rotinas](../Sources/App/RotinasView.swift), exibir última leitura válida, próxima verificação, última mudança e motivo de silêncio. **Testar** não avança a referência nem publica avisos. **Executar agora** preserva a próxima data automática.

**Conversa central.** Seguir o requisito 3 da spec em andamento. Cada novo aviso de rotina começa um Assunto “Rotina: título”, inicialmente não visto, preservando as marcas pessoal e suspeito. Uma nova tentativa do mesmo aviso reutiliza o Assunto. O clique abre `agenteproativo://conversa/ID`. Se a notificação do macOS falhar, registrar a falha desse canal sem criar outra mensagem.

**Aceite M1.** Interromper antes da transação, depois dela e depois da criação do Assunto, antes de confirmar a entrega. Ao reabrir, conferir uma única mensagem visível por ocorrência. Simular duas consultas simultâneas, edição durante a leitura, disco indisponível e rotina antiga sem campos novos. Nenhuma falha de gravação autoriza publicar um resultado sem estado recuperável.

## 4. M2 — Fingerprint acionável de PR

**História.** Quero saber se preciso intervir no PR, sem receber um alerta por etapa do CI.

### Três decisões distintas

1. **Preciso transferir os dados?** Quando o endpoint aceitar, usar ETag e If-None-Match por conta, URL, parâmetros e representação. Um 304 vale apenas para aquela resposta. Se os checks e as revisões vêm de endpoints distintos, um 304 do PR não dispensa consultá-los. Sem referência local, repetir sem validador. Ver [GitHub REST](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api#use-conditional-requests-if-appropriate).
2. **Quais fatos mudaram?** Construir uma leitura tipada. Normalizar IDs, ordenar coleções sem ordem semântica e versionar a serialização. Calcular SHA-256 sobre os campos escolhidos como no [estudo de fingerprint](rakazo-fingerprint.md). Excluir duração, progresso, horário da coleta e URLs temporárias.
3. **Existe uma condição nova para este objetivo?** Comparar o conjunto de bloqueios por identidade. Um hash global diferente não deve republicar todas as falhas antigas. Uma condição resolvida que reaparece ganha nova ocorrência.

### Exemplo reproduzível

Alvo fictício `exemplo/app#42`, revisão `r1`, objetivo “acompanhar até ficar pronto para revisão”. A primeira leitura estabelece a referência e mostra o estado no painel. Para o piloto, um bloqueio preexistente aparece na confirmação sem disparar uma análise retroativa.

| Leitura | Fatos | Resultado esperado |
|---|---|---|
| 1 | Build e testes pendentes | Criar referência, sem aviso |
| 2 | Testes falharam, build pendente | Abrir ocorrência 1 de testes e avisar |
| 3 | Build avançou, mesma falha | Silêncio |
| 4 | Surgiram conflitos, mesma falha | Avisar sobre o conflito novo |
| 5 | API de checks incompleta | Preservar bloqueios, registrar indisponibilidade |
| 6 | Testes verdes, conflito continua | Resolver testes sem repetir o conflito |
| 7 | Testes voltaram a falhar em r1 | Abrir ocorrência 2 de testes |
| 8 | Nova revisão r2 com checks pendentes | Descartar resultados tardios de r1, aguardar r2 |
| 9 | r2 completa, verde, sem bloqueios e pronta conforme o objetivo | Encerrar monitor e registrar sucesso local |

Chave proposta para uma condição de CI: conta + repositório + PR + revisão + tipo de condição + identidade do check. Usar a identidade lógica do trabalho, incluindo a variante da matriz. Evitar o ID efêmero de uma tentativa. Para comentários, usar o identificador estável do comentário e sua revisão quando edições importarem. Não guardar o corpo no histórico por padrão.

**Semântica por objetivo.** O [KiroCrew distingue situações de espera e conclusão](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/docs/monitoring.md#understand-when-the-agent-runs). Checks verdes aguardando revisão ou um comentário humano podem justificar uma interação. Sucesso terminal pode encerrar em silêncio. No piloto local, definir explicitamente se rascunho, revisão pendente, branch atrasada e comentário de terceiro bloqueiam a conclusão. Manter o PR em rascunho quando essa for a política do app. Monitorar nunca concede autorização para publicar ou fazer merge.

**Onde implementar.** Reaproveitar a integração da [FonteGitHub](../Sources/Infra/GitHub/FonteGitHub.swift), com uma leitura específica por PR que expresse completude e erro. O [Vigia](../Sources/Aplicacao/Vigia.swift) continua responsável por pendências de revisão. Definir um único responsável por notificar cada condição para evitar dois avisos do mesmo fato. Só buscar logs e diff quando uma ação exigir esses dados.

**Aceite M2.** Automatizar a tabela, 100 leituras equivalentes sem IA, jobs de matriz com nomes semelhantes, páginas fora de ordem, mudança de conta e ausência de permissões. Testar PR aberto sem checks obrigatórios separadamente de checks desconhecidos. Comparar com os [testes de prontidão do KiroCrew](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/test/test_github_pull_request_monitor_readiness.py).

## 5. M3 — Orçamento e ciclo de vida por monitor

O KiroCrew documenta como padrões 5 minutos entre consultas, duração de 4 horas, 250 mil tokens reportados e 3 erros consecutivos. O limite de turnos concluídos é desativado por padrão. Esses números pertencem ao [produto de origem](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/docs/monitoring.md#start-the-monitor). Preservar inicialmente os limites locais de [Rotinas](guia/rotinas.md#rotinas).

- Antes de consultar, conferir validade, pausa, permissão e espera do provedor. Antes de chamar IA, verificar também a cota global e reservar uma vaga no orçamento individual.
- Registrar verificações, chamadas iniciadas, chamadas concluídas e consumo reportado separadamente. Consumo ausente é desconhecido. Usar prazo e quantidade de chamadas como limites verificáveis.
- Preservar a referência ao editar cadência e limites. Alterar conta, alvo, objetivo ou extrator exige nova referência. Durante uma ação externa em curso, bloquear a troca de destino até reconciliar o resultado.
- Expor estados distintos para espera de cota, erro recuperável, acesso revogado, orçamento esgotado, expiração, cancelamento e conclusão. Respeitar o prazo do provedor e aplicar espera progressiva em falhas transitórias.
- Ao pausar, impedir novos disparos. Ao remover, invalidar a geração, cancelar entregas não iniciadas e limpar o estado vinculado conforme a política de retenção definida na spec.

**Aceite M3.** Com relógio simulado, disputar a última vaga entre duas ações, esgotar a cota global, omitir consumo, renovar a janela, expirar durante uma espera e trocar o alvo. Nenhum limite individual amplia a autorização global.

## 6. L1, L2 e L3 — Memória no momento da decisão

**História.** Quero que o app se lembre da correção que ensinei para este projeto e consiga explicar quando a apresentou.

### L1 · Seleção por escopo e assunto

A [memória operacional](../Sources/Aplicacao/MemoriaOperacional.swift) já registra resultados, recusas e desfechos de PRs. [Licao](../Sources/Dominio/Licao.swift) extrai uma linha de até 300 caracteres com filtros de conteúdo. [CadernoDeProjetos](../Sources/Aplicacao/CadernoDeProjetos.swift) monta o texto usado na tarefa.

1. Associar cada tópico a um ID estável e uma revisão. Preservar [procedência](../Sources/Dominio/Procedencia.swift), confiança, projeto e data de revisão. Editar o texto muda a revisão. Uma cópia para outro projeto recebe outro ID.
2. Separar aplicação permanente, contextual e ainda não classificada. O KiroCrew trata legadas com cautela para preservar diretrizes. No app, conservar o comportamento anterior na migração, sem transformar automaticamente observações externas em regras permanentes.
3. Filtrar primeiro por permissão, conta, projeto e destino do modelo. Depois selecionar por assunto e orçamento de contexto. Uma regra permanente vale dentro de seu escopo. Nenhuma memória amplia acesso ou substitui uma confirmação.
4. Mostrar em Memória por que o tópico foi escolhido. Permitir corrigir, desativar o gatilho ou esquecer o tópico e suas associações.

**Aceite L1.** Usar dois projetos com recomendações contraditórias, um contexto sem projeto, um tópico legado e uma sugestão externa ainda não confirmada. Comprovar isolamento inclusive na delegação. Respeitar as restrições atuais sobre [dados enviados aos subagentes](guia/agente.md#o-que-vai-para-os-subagentes).

### L2 · Gatilhos antes de ferramentas

Exemplo: no projeto CDA, antes de um teste de integração, apresentar “confira se o Colima está disponível”. O exemplo ilustra uma regra cadastrada pelo usuário.

| Modo | Efeito proposto |
|---|---|
| Desligado | Mantém o comportamento atual |
| Observação, equivalente a shadow | Registra apenas a correspondência, sem enviar a lição |
| Apresentação, equivalente a enforce | Entrega uma orientação consultiva no máximo uma vez por lição e sessão |

Modelar o gatilho como ferramenta permitida, campo permitido e comparação limitada por prefixo ou conteúdo. Evitar persistir argumentos brutos. Usar os modos do [KiroCrew](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/lesson_triggers.py), que [começa desligado](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/config/memory_sections.py#L925-L930).

**Dependência a comprovar no design.** Verificar por adaptador se existe um ponto anterior à execução capaz de devolver contexto ao modelo e permitir reconsideração. Começar por ferramentas controladas pelo app. Se o adaptador apenas observa a chamada concluída, oferecer somente observação ou contexto na próxima decisão. Não prometer intervenção retroativa. Preservar as decisões da [fila de aprovações](../Sources/Aplicacao/FilaDeAprovacoes.swift).

**Aceite L2.** Duas chamadas iguais na mesma sessão apresentam a lição uma vez. Outra sessão pode reapresentá-la. Um gatilho inválido, projeto diferente ou argumento sensível não gera exposição indevida. Uma chamada proibida continua proibida. Ver [testes de gatilhos](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/test/test_lesson_triggers.py).

### L3 · Registro de exposição

O [KiroCrew contabiliza lições incluídas em prompts](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/memory_lesson_exposure.py). A cobertura descrita é parcial, centrada no dashboard. Ausência de registro em outros canais não comprova desuso.

| Sinal | Quando registrar | O que permite concluir |
|---|---|---|
| Correspondência | Uma regra encontrou uma chamada compatível | Era candidata |
| Inclusão | A lição permaneceu no contexto final após cortes | Foi incluída no pedido preparado |
| Envio confirmado | O adaptador confirmou o envio | O contexto chegou ao limite observável do app |
| Reensino | O usuário vinculou nova correção à lição | Houve nova orientação |
| Resultado | Existe evidência associada à tarefa | Permite investigar a relação, sem atribuir causalidade |

Guardar ID e revisão da lição, ID do turno, canal, motivo e data. Deduplicar repetições do mesmo envio. Não guardar prompt, argumentos, e-mail ou comando completo. Indicar canais sem cobertura na interface. Definir retenção e exclusão antes de habilitar o registro.

**Aceite L3.** Uma lição removida por limite de contexto não conta como enviada. Uma falha de envio não conta como confirmação. Observação não conta como apresentação. Esquecer a memória remove os vínculos de exposição. Comparar com [testes de exposição](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/test/test_memory_lesson_exposure.py).

## 7. A1 — Aplicar o monitoramento ao Feed e às fontes pessoais

Em [FeedView](../Sources/App/FeedView.swift), oferecer **Acompanhar** em itens compatíveis. Mostrar fonte, condição, frequência, validade e destino antes de ativar. Conversar sobre um item continua sendo uma ação distinta. Uma busca aberta sobre um tema pode exigir IA mesmo sem novidade e precisa informar esse custo.

| Pedido | Comparação local | Teste decisivo |
|---|---|---|
| Nova versão estável | Repositório e tag | Downloads e edição das notas não disparam |
| Novo item RSS | Identificador estável por fonte | Reordenação não dispara |
| Mudança na documentação | Trecho escolhido e extrator versionado | Rodapé diferente não dispara, trecho ausente gera leitura inválida |
| Preço abaixo de R$ 5.000 | Produto, variante, moeda e valor em centavos | 5.100 → 4.990 → 4.950 gera um aviso, novo cruzamento gera outro |
| Resposta por e-mail | Conta, conversa e participante esperado | Mensagem do próprio usuário não resolve espera por terceiro |
| Mudança de reunião | Calendário, ocorrência, horário e cancelamento | Uma exceção não cancela a série inteira |

Começar por releases. RSS e páginas exigem testes próprios de extração. E-mail e agenda passam pelos conectores autorizados e pelo Vigia. A sessão do Feed continua sem acesso às fontes pessoais. Preservar as validações de páginas e o tratamento de conteúdo externo já documentados no [Feed](guia/iniciativa.md#feed).

**Aceite A1.** Criar pelo Feed um acompanhamento de release, simular uma nova tag e abrir o aviso na conversa central. Pausar, publicar outra tag simulada e confirmar que nenhuma consulta é iniciada durante a pausa. Remover o acompanhamento e verificar que a reação de interesse no Feed foi preservada.

## 8. O1 — Objetivos executáveis e evidências

O app já tem [Objetivo e ObjetivoAcompanhado](../Sources/Dominio/Objetivos.swift) para revisão semanal. Criar um plano executável vinculado ao objetivo somente após intenção explícita. Escrever uma meta em memória não inicia trabalho por conta própria.

**Exemplo.** “Atualize as dependências de dois projetos e deixe os PRs em rascunho.” Criar uma etapa por repositório, com revisão de origem, resultado esperado, orçamento, tentativas, responsável e evidências. Uma etapa bloqueada não impede outra independente.

1. Persistir plano e dependências. Recusar ciclos. Cada etapa precisa de um critério verificável ou de uma confirmação humana definida antes da execução.
2. Delegar pelo [Agente](../Sources/Aplicacao/Agente.swift) e pelas regras de [Subagentes](../Sources/Dominio/Subagentes.swift). Manter os limites atuais e a separação de repositórios.
3. Ao receber um relato de conclusão, passar para **aguardando verificação**. Consultar evidência independente do texto do executor.
4. Classificar em aprovado, reprovado, pendente ou sem evidência suficiente. Só aprovado conclui a etapa. Registrar o motivo e o próximo evento esperado.
5. Retomar após reinício consultando o estado externo antes de repetir efeitos. Exigir nova verificação se o commit mudar. Parar quando o orçamento acabar ou for necessária uma decisão humana.

| Critério | Evidência mínima | Caso que impede aprovação |
|---|---|---|
| Testes passaram | Comando autorizado, revisão, saída e contagem da suíte | Suíte vazia, pulada ou executada em outro commit |
| PR criado em rascunho | Repositório, número, head e indicador de rascunho consultados no provedor | PR publicado ou de outro repositório |
| CI aprovado | Checks exigidos para a revisão atual, leitura completa | Check pendente, desconhecido ou verde na revisão anterior |
| Decisão humana | Aprovação vinculada ao alvo, ação e versão do plano | Alteração do destino depois da aprovação |

**Aceite O1.** Simular executor que declara sucesso sem evidência, reinício depois de criar o PR, commit novo após CI verde e objetivo com um projeto sem acesso. O plano não duplica PRs, não declara sucesso parcial como total e permite retomar o item bloqueado. Adaptar os [tipos de aceite do KiroCrew](https://github.com/kirodotdev/KiroCrew/blob/0eafe04d/src/kiro_crew/builtin_skills/goal-conductor/references/acceptance-kinds.md) à política local de rascunhos.

## 9. I1, P1 e P2 — Como aplicar os resultados

### I1 · Sugestões proativas

A [revisão semanal](guia/iniciativa.md#iniciativa) já sugere até três padrões recorrentes. Transformar uma sugestão em cartão editável de rotina com justificativa, fonte, custo, frequência e validade. Reusar o fluxo de confirmação do Atendente. Uma recusa deve respeitar o assunto e as preferências locais.

**Aceite.** Recusar uma sugestão não cria rotina. Confirmar duas vezes cria apenas uma. Uma sugestão originada de conteúdo externo preserva a revisão exigida. Desfazer interrompe futuras verificações.

### P1 · Painéis locais

Apresentar dados persistidos em componentes SwiftUI. Começar por projetos, PRs, pendências e etapas de objetivos. Cada seção informa fonte, última atualização válida e motivo de desatualização. Abrir o painel lê o estado local. Atualizar uma seção reutiliza o monitor correspondente.

**Aceite.** Derrubar uma fonte e manter as demais disponíveis. O painel preserva os últimos dados com sinalização de atraso. Reabrir a tela não consome IA.

### P2 · Especialistas

Configurar objetivo, ferramentas, fontes e orçamento por perfil. Calcular permissões efetivas pela interseção entre perfil, tarefa, modelo e autorização do usuário. Um especialista pesquisa, outro verifica evidências e o responsável consolida divergências. A aprovação continua vinculada à ação e ao destino.

**Aceite.** Delegar uma tarefa com dois projetos, dos quais só um é autorizado. O segundo fica fora da consulta, do contexto, da memória e do relatório. Repetir com escopo vazio. Um parecer conflitante permanece visível até a resolução.

## 10. Plano de validação e decisões para as specs

### Antes de escrever código

- **Requirements.** Transformar cada cenário de aceite em entrada, evento, saída observável e efeito proibido. Declarar o comportamento desligado e o comportamento após atualização do app.
- **Design.** Desenhar a máquina de estados, listar quem grava cada registro e marcar fronteiras de autorização, retenção, descarte e recuperação. Identificar fontes que não permitem comparar sem IA.
- **Tasks.** Começar por exemplos fixos e relógio simulado, depois implementar domínio, persistência, adaptadores e UI. Encerrar cada entrega com uma demonstração de ponta a ponta.

### Suítes de partida

| Nível | Material local | O que acrescentar |
|---|---|---|
| Domínio e agenda | [RotinaTests](../Tests/NucleoTests/RotinaTests.swift), [AgendadorTests](../Tests/NucleoTests/AgendadorTests.swift) | Tabelas de transição, geração, orçamento, concorrência e retomada |
| Integrações | [GitHubTests](../Tests/AdaptadorTests/GitHubTests.swift), [RotinasInfraTests](../Tests/AdaptadorTests/RotinasInfraTests.swift) | Respostas gravadas sem segredos, paginação, 304, falha de escrita e migração |
| Memória e escopo | [LicaoTests](../Tests/NucleoTests/LicaoTests.swift), [LivroEVigiaTests](../Tests/NucleoTests/LivroEVigiaTests.swift) | Gatilhos, isolamento, reensino e exclusão |
| Execução | [ExecutorDeRotinaTests](../Tests/NucleoTests/ExecutorDeRotinaTests.swift) | Contador de chamadas ao modelo, cancelamento, aprovação e evidência ausente |

No macOS com Xcode configurado, executar as suítes com `swift test` e registrar separadamente falhas, testes pulados e integrações que dependem de credenciais. Para o teste manual, usar repositório de teste autorizado e conferir o histórico, a notificação e o Assunto após reiniciar. Não usar produção para provocar falhas.

### Decisões de produto a registrar antes de fechar cada spec

| Questão | Ponto de partida proposto |
|---|---|
| O que acontece se a primeira leitura já contiver um problema? | Mostrar na confirmação, sem disparar IA retroativamente |
| O que encerra o acompanhamento de PR? | Critério explícito selecionado pelo usuário. Separar pronto para revisão, aprovado e integrado |
| O que pode ser automático? | Comparação local e aviso autorizado. Ações externas seguem as aprovações atuais |
| Como tratar dados sensíveis? | Guardar IDs e fatos mínimos, definir prazo de retenção por registro e exclusão vinculada à fonte |
| Quando ligar os gatilhos? | Começar desligados, validar em observação e habilitar apresentação por ferramenta |
| Como avaliar economia? | Comparar consultas, mudanças, chamadas efetivas e avisos por monitor. Não estimar tokens poupados sem medição de referência |

**Limite da primeira entrega.** Uma fonte, um objetivo, uma sequência reproduzível de estados e uma entrega recuperável. A validação do piloto não depende de especialistas, painéis, execução remota nem de trocar o motor de IA.
