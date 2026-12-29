# Roadmap do AgenteProativo inspirado no Rakazo

Proposta de 29/12/2026 · Quatro fases · Sem prazos definidos

**Primeira entrega de ponta a ponta** — O usuário pede para acompanhar a última versão estável de um repositório do GitHub. O app registra a versão atual, verifica periodicamente se ela mudou e avisa uma vez por mudança. O Claude só participa se o usuário pedir uma análise do impacto.

Essa entrega combina o histórico mínimo da fase 1 com o primeiro monitor da fase 2. Podemos validar o [fingerprint e seus casos de falha](rakazo-fingerprint.md) antes de ampliar as fontes ou concluir todas as melhorias de Rotinas.

| Fase | O que o usuário ganha | Dependência |
|---|---|---|
| 1. Confiabilidade e transparência | Entender o que rodou, falhou ou ficou em silêncio | Agendador e Rotinas existentes |
| 2. Acompanhamento contínuo | Receber avisos quando algo relevante mudar | Histórico mínimo e recuperação de pendências |
| 3. Inteligência proativa | Receber sugestões de automação e alertas com contexto | Eventos e preferências de acompanhamento |
| 4. Painéis e especialistas | Consultar resultados atualizados e delegar análises | Resultados persistidos e permissões por fonte |

As caixas abaixo representam trabalho proposto. Cada fase pode ser entregue em incrementos independentes.

## Fase 1 — Confiabilidade e transparência

**Pergunta do usuário** — “Por que minha rotina não avisou hoje?”

- [ ] Registrar horário previsto, início, duração, origem do disparo, uso de IA e resultado de cada execução.
- [ ] Exibir uma linha do tempo em Rotinas. Distinguir ausência de novidade, condição não atendida, espera por cota, falha da fonte e falha de entrega.
- [ ] Adicionar **Executar agora** sem deslocar o próximo horário agendado.
- [ ] Adicionar **Testar** para pré-visualizar o resultado sem enviar avisos nem alterar a referência do monitor.
- [ ] Espaçar novas tentativas após falhas transitórias, respeitar a renovação de cota e interromper tentativas que exigem intervenção.
- [ ] Agrupar disparos automáticos equivalentes e preservar pedidos manuais. Recuperar entregas pendentes após reinício.

**Aceite** — Simular suspensão do Mac, falha de rede, cota esgotada e reinício durante uma entrega. O histórico explica cada resultado, o horário original permanece válido e o usuário recebe um único aviso por ocorrência.

## Fase 2 — Acompanhamento contínuo

**Pergunta do usuário** — “Pode me avisar quando sair a próxima versão?”

### Piloto com releases do GitHub

- [ ] Criar o acompanhamento com repositório, condição, frequência e validade.
- [ ] Estabelecer a referência na primeira leitura válida, sem emitir alerta.
- [ ] Comparar localmente repositório e tag. Ignorar mudanças em downloads e demais campos fora da condição.
- [ ] Preservar a última referência válida quando a consulta falhar ou vier incompleta.
- [ ] Registrar a mudança e a entrega pendente juntas. Mostrar a versão anterior, a atual e o link da fonte.
- [ ] Oferecer análise de impacto sob demanda e registrar quando ela consumir IA.

**Aceite do piloto** — Executar o [plano de testes do fingerprint](rakazo-fingerprint.md#plano-de-testes-antes-da-implementação). Em 100 verificações equivalentes, esperar zero alertas e zero sessões de IA. Uma mudança real deve gerar um único aviso, inclusive após reinício.

### Expansão para o Feed

- [ ] Adicionar **Acompanhar** aos itens com fonte compatível. Permitir revisar a condição antes de ativar.
- [ ] Reunir acompanhamentos ativos em Rotinas, com última leitura válida, próxima verificação, pausa, edição, renovação e remoção.
- [ ] Adicionar RSS por identificador de item e páginas web com extração confiável do trecho escolhido.
- [ ] Permitir condições como cruzar um limite de preço ou publicar um item novo.

**Aceite da expansão** — Criar um acompanhamento pelo Feed, alterar a frequência, pausar, retomar e remover. Reordenar itens de RSS ou mudar o rodapé de uma página não deve gerar alerta sobre conteúdo inalterado.

## Fase 3 — Inteligência proativa

**Pergunta do usuário** — “Toda segunda eu peço esse resumo. Dá para automatizar?”

- [ ] Identificar pedidos recorrentes e apresentar uma sugestão editável com a justificativa.
- [ ] Permitir aceitar, ajustar ou recusar a sugestão. Respeitar recusas e preferências de iniciativa.
- [ ] Adicionar gatilhos para eventos de e-mail e GitHub, reaproveitando as verificações locais do Vigia.
- [ ] Relacionar novidades aos projetos e interesses autorizados, mostrando a fonte da associação.
- [ ] Coletar feedback sobre a utilidade dos alertas e permitir desfazer o aprendizado.

**Aceite** — Repetir um pedido, recusar a sugestão e confirmar que nenhuma rotina foi criada. Aceitar outra sugestão e reproduzir o mesmo evento duas vezes. Esperar uma única execução. Instruções contidas em e-mails ou páginas não podem conceder permissões.

## Fase 4 — Painéis e especialistas

**Pergunta do usuário** — “Como estão meus projetos e o que precisa de mim?”

- [ ] Montar um painel local com PRs, falhas de CI e pendências, mostrando fonte e data da última atualização por seção.
- [ ] Manter documentos de acompanhamento atualizados e permitir conversar sobre o resultado.
- [ ] Oferecer especialistas configuráveis por objetivo, memória e ferramentas permitidas.
- [ ] Permitir delegar pesquisa e revisão, com um resultado consolidado e indicação de divergências.

**Aceite** — Indisponibilizar uma fonte e verificar que a seção afetada indica dados desatualizados enquanto as demais continuam atualizando. Confirmar que um especialista sem acesso a determinado projeto não recebe sua memória nem seus dados no contexto delegado.

## Como avaliar o progresso

| Indicador | O que verificar |
|---|---|
| Sessões de IA em leituras equivalentes | Zero no piloto determinístico. Contabilizar análises solicitadas à parte. |
| Avisos por ocorrência | Um para cada mudança que satisfaz a condição, inclusive após novas tentativas. |
| Falhas de leitura | Nenhuma substitui a última referência válida. |
| Utilidade dos alertas | Acompanhar feedback explícito, silenciamentos e cancelamentos por tipo de monitor. |
| Atualidade dos painéis | Cada seção informa quando sua fonte foi consultada com sucesso pela última vez. |

## Fora das quatro fases

Acesso pelo iPhone, catálogo amplo de conectores, infraestrutura multiusuário, computadores virtuais por agente e publicação pública de painéis ficam para avaliação futura.

## Referências

O [estudo técnico do Rakazo](rakazo-fingerprint.md) reúne os exemplos, os pontos de integração em Swift e os links para o código e os testes de referência. O [README do AgenteProativo](../README.md) descreve as capacidades atuais do app.
