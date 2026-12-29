# O que aproveitar do Rakazo no AgenteProativo

[Ver o roadmap em quatro fases](roadmap-rakazo.md)

Estudo de 29/12/2026 sobre o [Rakazo em 93e7228](https://github.com/elie222/rakazo/tree/93e7228cdacc44f13b62b304ec4300cacf527191) e o AgenteProativo em `feat/feed-leitura`. Análise estática de código e testes. As mudanças propostas abaixo ainda não foram implementadas.

**Recomendação inicial** — Permitir que o usuário acompanhe a última versão estável de um projeto no GitHub. O Mac verifica se a versão mudou. Só quando houver novidade vale gastar uma sessão do Claude para explicar o impacto no projeto do usuário.

## Fingerprint — como decidir se algo mudou

Um fingerprint é um resumo calculado a partir dos dados que escolhemos observar. Neste caso, usamos SHA-256 sobre uma representação estável desses dados. Dois resumos diferentes indicam que a entrada mudou. Para saber **o que mudou**, precisamos também dos campos anteriores ou de uma referência que permita recuperá-los.

A decisão de produto mais importante é escolher quais diferenças importam. Se o pedido for “avise quando sair uma versão”, uma edição nas notas da versão atual pode passar em silêncio. Se o pedido for “acompanhe as correções nas notas”, essa mesma edição precisa disparar o monitor.

### Como o Rakazo implementa isso

| Tipo de leitura | O que entra no fingerprint | Consequência |
|---|---|---|
| Texto HTTP | Texto recebido | Até uma mudança de espaços pode disparar a rotina. |
| JSON completo | JSON com chaves de objetos ordenadas recursivamente | A ordem das chaves é indiferente. A ordem de arrays continua significativa. |
| Coleção monitorada por ID | Identificadores e campos selecionados, com ordenação estável | Permite ignorar reordenação e campos voláteis e comparar registros individuais. |

Veja a [leitura HTTP](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-http-watch.ts#L56-L73), a [seleção por registro](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-watch-reading.ts#L195-L239) e a [serialização estável](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-watch-reading.ts#L285-L300).

O [comparador do Rakazo](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-watch-reading.ts#L25-L86) separa três resultados. A primeira leitura válida estabelece a referência. Uma leitura idêntica termina em silêncio. Uma diferença pode acionar uma condição sobre os itens alterados. Se nenhum passar, o sistema registra a nova leitura mesmo assim, evitando reavaliar a mesma diferença indefinidamente.

Há um limite para os detalhes por item. Acima dele, o resumo global ainda detecta mudanças, mas pode faltar informação para explicar quais registros mudaram. Para uma condição que exige esses detalhes, nosso app deveria indicar leitura insuficiente e evitar inferir um resultado.

### Exemplo completo — acompanhar uma versão estável

Para este pedido, o repositório identifica a fonte e a tag identifica a versão. Usaríamos o [endpoint de última release do GitHub](https://docs.github.com/en/rest/releases/releases#get-the-latest-release), cuja definição de última release pode divergir da maior versão semântica. Os dados abaixo são fictícios.

| Leitura | Tag | Downloads | Resultado local | Claude |
|---|---|---:|---|---|
| 09h | v2.4.0 | 120 | Salvar referência A | Não |
| 10h | v2.4.0 | 200 | Continua A | Não |
| 11h | Indisponível | — | Preservar A e reagendar | Não |
| 12h | v2.5.0 | 3 | Salvar B e enfileirar a mudança A → B | Só se houver pedido de análise |
| 13h | v2.5.0 | 88 | Continua B, sem novo disparo | Não |

Entrada exata do hash às 09h e às 10h, em UTF-8 sem quebra de linha final:

```json
{"repo":"exemplo/app","tag":"v2.4.0"}
```

Excluir downloads, horário de coleta e outros metadados evita alarmes falsos. Guardar a tag anterior permite mostrar “v2.4.0 → v2.5.0” sem IA. Uma tag que retrocede também muda o fingerprint. Se o pedido exigir apenas versões superiores, aplicar uma regra de versão separada.

### Três decisões independentes

1. **Preciso baixar o conteúdo?** Quando disponível, enviar o ETag anterior em If-None-Match. Um HTTP 304 permite reutilizar a leitura válida da mesma representação. Um 200 ainda pode trazer a mesma tag. Ver [GitHub](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api#use-conditional-requests-if-appropriate) e [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110#section-15.4.5).
2. **Mudou algo que observo?** Validar a resposta, selecionar os campos, normalizar e comparar o fingerprint. Se o extrator mudou de versão, reconstruir a referência antes de comparar.
3. **Isso merece uma ação?** Aplicar a condição local. Para “avise quando cair abaixo de R$ 5.000”, uma queda de R$ 5.300 para R$ 5.100 atualiza a referência em silêncio. A passagem para R$ 4.990 dispara o aviso. Uma nova queda para R$ 4.950 continua abaixo do limite e fica em silêncio.

## Encaixe no AgenteProativo

O [Vigia e as rotinas](guia/rotinas.md#pendências-e-vigia) já oferecem verificações locais e agendamento. O [índice SQLite](../Sources/Infra/Conhecimento/IndiceSQLite.swift) já usa [SHA-256 do CryptoKit](https://developer.apple.com/documentation/cryptokit/sha256). O ganho vem de decidir quando uma rotina precisa iniciar uma sessão de IA.

| Ponto de integração | Mudança proposta |
|---|---|
| [Rotina](../Sources/Dominio/Rotina.swift) | Distinguir execução por horário de verificação periódica de uma condição. |
| [Agendador](../Sources/Aplicacao/Agendador.swift) | Verificar a fonte antes de reservar uma sessão de IA. Registrar silêncio, falha, espera e mudança. |
| [ExecutorDeRotina](../Sources/Aplicacao/ExecutorDeRotina.swift) | Receber a mudança já detectada quando houver análise a produzir. Preservar as restrições de leitura externa. |
| [RotinasView](../Sources/App/RotinasView.swift) | Exibir última verificação válida, última mudança e motivo de silêncio. |
| [FeedView](../Sources/App/FeedView.swift) | Oferecer **Acompanhar** em fontes compatíveis, com condição, frequência e validade visíveis antes da confirmação. |

### Estado mínimo e recuperação

- **Identidade.** Separar monitor, conta, fonte, versão da configuração e versão do extrator. Descartar resultados atrasados de configurações anteriores.
- **Leitura válida.** Persistir fingerprint, campos mínimos para explicar a mudança, data e ETag opcional. Uma resposta parcial, um erro de autenticação ou um campo obrigatório ausente preserva a referência anterior. Uma coleção vazia só é válida quando a fonte confirma uma leitura completa.
- **Entrega.** Persistir a nova referência e a mudança pendente na mesma operação. Se o Claude estiver sem cota ou o app fechar, retomar a pendência. Identificar cada ocorrência separadamente para permitir A → B → A → B. Deduplicar novas tentativas da mesma ocorrência.
- **Privacidade.** Evitar guardar respostas inteiras em histórico e logs. Um hash de dados previsíveis não garante sigilo. Tratar textos externos como dados sem autoridade para conceder permissões ou alterar a rotina.
- **Custo.** Verificação sem IA ainda usa rede e energia. Medir verificações, respostas 304, mudanças, sessões de IA e avisos úteis separadamente.

## Outros achados, em ordem sugerida

| Prioridade | O que aproveitar | Aplicação local |
|---|---|---|
| 1 | [Histórico de execuções](https://github.com/elie222/rakazo/blob/93e7228/packages/core/src/routines/routine-runs.test.ts) | Mostrar horário previsto, atraso, duração, consumo de IA e motivo de silêncio. Incluir a primeira versão no piloto. |
| 2 | [Espera progressiva](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-backoff.test.ts) e [agrupamento](https://github.com/elie222/rakazo/blob/93e7228/packages/adapters/src/routines/routine-coalescing.test.ts) | Respeitar renovação de cota, espaçar falhas repetidas e preservar execuções manuais. |
| 3 | [Executar agora](https://github.com/elie222/rakazo/blob/93e7228/apps/api/src/routines/routine-run-now.test.ts) e testar | Pré-visualizar a leitura sem consumir a referência nem alterar o próximo horário. |
| 4 | [Gatilhos](https://github.com/elie222/rakazo#routines) e Feed | Expandir para RSS, eventos do GitHub e páginas com extração confiável. Sugerir automações de pedidos recorrentes com confirmação. |
| 5 | [Páginas atualizáveis](https://github.com/elie222/rakazo#pages) | Criar painéis locais de projetos e pesquisas com componentes SwiftUI. Atualizar só a seção afetada. |
| 6 | [Consentimento contextual](https://github.com/elie222/rakazo/blob/93e7228/apps/api/src/content/page-routine-action.test.ts) e [revisão de memória](https://github.com/elie222/rakazo/blob/93e7228/apps/api/src/bots/memory-suggestions.postgres.test.ts) | Testar aprovação após mudança de destino, sugestões duplicadas e decisões concorrentes. |

Especialistas persistentes, conectores configuráveis e acesso pelo iPhone ficam para uma etapa posterior. O piloto funciona localmente, sem infraestrutura multiusuário ou computadores virtuais.

## Plano de testes antes da implementação

| Cenário | Critério de aceite |
|---|---|
| Primeira leitura, reinício e 100 leituras equivalentes | Uma referência persistida, zero alertas e zero sessões de IA. |
| Chaves reordenadas, downloads alterados ou HTTP 304 | Nenhum disparo. Um 304 sem referência válida exige nova consulta sem o validador. |
| Lista por ID reordenada e lista em que posição importa | Só a segunda dispara. |
| Timeout, resposta truncada, acesso revogado ou paginação incompleta | Preservar a referência e registrar o motivo sem inventar remoções. |
| Alteração real com duas verificações simultâneas | Uma mudança pendente e um único aviso visível. |
| Queda do app após detectar mudança e antes de entregar | Recuperar a pendência após reiniciar, sem perder a mudança. |
| Condição de preço e retorno acima do limite | Avisar uma vez por cruzamento descendente. |
| Troca de conta, edição durante consulta ou nova versão do extrator | Impedir comparação entre contextos incompatíveis. |
| Conteúdo externo com instruções e dados pessoais | Nenhuma ampliação de permissões ou exposição do conteúdo bruto no histórico. |

**Critério para expandir ao Feed** — Demonstrar no piloto que uma alteração relevante chega ao usuário mesmo após reinício, que leituras equivalentes dispensam IA e que o histórico explica por que houve ou não aviso.
