# Implementation Plan

## Overview

Troca a representação do perfil por dois arquivos Markdown (SOUL.md e MEMORIA.md), mudados por linha, e acrescenta dois trabalhos em segundo plano que os atualizam com o Claude. As tarefas seguem as camadas do `Package.swift` (Domínio → Aplicação → Infra → App), com testes em Swift Testing; as propriedades do design rodam num harness próprio com RNG semeado, sem dependência nova. Cada tarefa de implementação é uma subtarefa numerada; as subtarefas marcadas com `*` são opcionais (propriedades e testes extras).

## Tasks

- [x] 1. Documento Markdown e harness de propriedades
  - [x] 1.1 Criar `Sources/Dominio/DocumentoMarkdown.swift` e o harness de testes
    - `DocumentoMarkdown`: parsing em linhas, índice de seções (`## `) e tópicos (`- ` com continuação), `texto`, `secoes`, `topicos(da:)`, `aplicar`/`comAplicadas`, `iguais`, mantendo o resto do arquivo byte a byte.
    - `Tests/NucleoTests/Gerador.swift`: `SeededRandomNumberGenerator`, geradores de documentos (seções conhecidas, acentos, continuação, linhas em branco, comentários HTML, marcas de bloco), de listas de `Mudanca` e de textos com segredos, e um ajudante que roda uma propriedade por ≥100 iterações imprimindo a semente da falha.
    - _Requirements: 2.7, 6.7, 7.10, 7.18_
  - [x]* 1.2 Property: ida e volta e localidade da mudança (Property 1)
    - _Requirements: 2.7, 7.10_
  - [x]* 1.3 Property: acrescentar duplicata é inerte (Property 7)
    - _Requirements: 6.7_
  - [x]* 1.4 Property: alvo ausente não muda nada (Property 13)
    - _Requirements: 7.18_

- [x] 2. Modelo inicial, migração e enxugamento do Perfil
  - [x] 2.1 Criar `Sources/Dominio/ModeloInicial.swift` e a construção a partir do perfil
    - `ModeloInicial` com o texto de fábrica do SOUL.md e do MEMORIA.md (seções e comentário de topo).
    - Em `DocumentoMarkdown`, construir a partir de itens de perfil (categoria → seção; destilado → "Trabalho, das suas notas") e converter um `perfil.md` antigo em tópicos da seção das notas.
    - Enxugar `Sources/Dominio/Perfil.swift` (manter `Categoria`, `Origem`, `Fato`, `Anotacao` por seção+texto); `Vestigios.guardar` varre os tópicos não-trabalho do documento.
    - _Requirements: 2.1, 2.2, 2.3, 10.3_
  - [x]* 2.2 Property: a migração preserva os itens (Property 2)
    - _Requirements: 2.2, 2.3_

- [x] 3. Visão por destino e limpeza para o prompt
  - [x] 3.1 Implementar `texto(para:)` e a limpeza com corte no teto
    - `texto(para: .assistente | .tarefa)` (tarefa: só seções de trabalho, teto 2.000); limpeza para prompt (tira comentários HTML, seções vazias e marcas de bloco) com corte por unidade inteira no teto e aviso de corte.
    - _Requirements: 2.8, 4.5, 4.7, 4.10, 4.11_
  - [x]* 3.2 Property: visão de trabalho só com seções de trabalho e no teto (Property 3)
    - _Requirements: 2.8, 4.5_
  - [x]* 3.3 Property: texto do prompt é limpo (Property 4)
    - _Requirements: 4.7, 4.9_
  - [x]* 3.4 Property: corte no teto em unidades inteiras, em prefixo, com aviso (Property 5)
    - _Requirements: 4.10, 4.11_

- [x] 4. Arquivos em disco e migração (Infra)
  - [x] 4.1 Criar `MemoriaEmMarkdown` e `AlmaEmArquivo`
    - Gravam `MEMORIA.md`/`SOUL.md` em `conhecimento`, 0600, atômico, com `salvar(_:seAindaFor:)` para o conflito de disco; `carregar` migra `perfil.json`/`perfil.md` (renomeia para `.importado`) ou cria do `ModeloInicial`; apontar `ConhecimentoLocal` e aposentar `PerfilEmArquivo`.
    - _Requirements: 1.1, 1.2, 2.4, 2.5, 2.6, 5.2, 5.3_
  - [x]* 4.2 Testes de disco da memória e da alma
    - `AdaptadorTests`: criação do modelo, 0600, migração de `perfil.json` (destilado → notas, renomeia) e de `perfil.md`, e a recusa de `salvar` quando o disco mudou.
    - _Requirements: 1.1, 1.2, 2.4, 2.5, 2.6, 5.3_

- [x] 5. Histórico de versões e Desfazer
  - [x] 5.1 Criar `Historico` (porta) e `HistoricoEmArquivo`
    - Guarda a versão anterior (30 por arquivo, 0600) e registra cada Mudança (quem, quando, conversas, antes/depois); expõe os registros recentes e o Desfazer que reverte só os tópicos que ainda têm o texto de depois.
    - _Requirements: 9.1, 9.2, 9.3, 9.5, 9.6, 9.7_
  - [x]* 5.2 Property: Desfazer é a volta exata (Property 6)
    - _Requirements: 6.3, 9.5_
  - [x]* 5.3 Testes de disco do histórico
    - `AdaptadorTests`: 30 versões mantidas, 0600, e "Voltar a esta versão" guarda a atual antes de gravar.
    - _Requirements: 9.1, 9.2, 9.7_

- [x] 6. Caderno e Personalidade sobre o documento
  - [x] 6.1 Reescrever `Caderno` e criar `Personalidade`
    - `Caderno` opera no `DocumentoMarkdown`: `ler`, `texto(para:)`, `anotar`, `desfazer`, `acrescentar`, `aplicar`, `trocarNotas`, `apagarTudo` (volta ao modelo, apaga versões, sinaliza descartar Leituras); grava via `Historico` e relê antes de cada mudança. `Personalidade` é o actor irmão do SOUL.md, com `voltarA(versao:)`.
    - _Requirements: 5.6, 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7_
  - [x]* 6.2 Testes do Caderno e da Personalidade
    - `CadernoTests`: anotar vira tópico na seção; Desfazer volta ou mantém (6.3/6.4); `trocarNotas` só mexe nas notas; `apagarTudo` restaura e limpa versões.
    - _Requirements: 5.6, 6.1, 6.3, 6.4, 6.5, 6.6_

- [x] 7. Instruções: alma e memória nas conversas
  - [x] 7.1 Injetar os dois arquivos nos prompts
    - `blocoDaAlma` e ajuste de `blocoDoPerfil` (limpeza + corte no teto); alma depois das regras em `doChat`, `doAssistente`, `Conversa.responder` e `daRotina`; tirar o tom fixo do texto; `limpo` remove a marca `alma`; ligar a leitura dos dois arquivos no `Atendente`, no Perguntar… e no `ExecutorDeRotina`; garantir que o `Agente` recebe só a parte de trabalho e nunca a alma.
    - _Requirements: 1.3, 1.4, 4.1, 4.2, 4.3, 4.4, 4.6, 4.8, 4.9, 4.12_
  - [x]* 7.2 Testes das instruções e das sessões
    - `ChatTests`/`AgenteTests`/`ExecutorDeRotinaTests`: ordem alma-depois-das-regras, memória no `<perfil>`, tarefa só com trabalho e sem alma, releitura ao abrir sessão (4.12), e uma mensagem com `</alma>` não fecha o bloco.
    - _Requirements: 4.1, 4.2, 4.4, 4.6, 4.12_

- [x] 8. Checkpoint: perfil migrado e conversas usando os dois arquivos
  - Rodar `swift build` e `swift test`; conferir no app que o `perfil.json` virou `MEMORIA.md`, que o SOUL.md nasceu do modelo e que uma conversa responde com o tom do SOUL.md e cita fatos do MEMORIA.md.
  - _Requirements: 1.1, 2.1, 4.1, 4.2_

- [x] 9. Buffer de Leituras no Atendente
  - [x] 9.1 Guardar as Leituras por conversa e ligar à trava
    - Guardar só na memória, por conversa, as Leituras entregues ao Claude, até 30.000 caracteres (mais antigas saem primeiro); expor ao Consolidador e descartar as usadas após uma Passada boa; contar os tópicos pessoais do MEMORIA.md em `Vestigios`.
    - _Requirements: 7.5, 7.6, 10.3_
  - [x]* 9.2 Property: buffer de Leituras guarda o sufixo mais novo no teto (Property 8)
    - _Requirements: 7.5_
  - [x]* 9.3 Testes de Leituras e trava
    - `ChatTests`: Leituras descartadas após a Passada (7.6) e um endereço com trecho de um tópico de Fatos pergunta sempre (10.3).
    - _Requirements: 7.6, 10.3_

- [x] 10. Validação das mudanças do Claude
  - [x] 10.1 Criar `Sources/Dominio/ValidarMudancas.swift`
    - Limite de mudanças, uma linha por texto, teto de caracteres, `Segredos.ocultar`, seções protegidas por alvo (trabalho/notas/Fixo), procedência obrigatória para Leitura e para "pessoa" sem palavra das mensagens, descarte de mudança de Leitura em seção de trabalho.
    - _Requirements: 7.13, 7.14, 7.15, 7.16, 7.17, 8.6, 8.7_
  - [x]* 10.2 Property: procedência obrigatória (Property 10)
    - _Requirements: 7.13, 7.14_
  - [x]* 10.3 Property: seções intocáveis pelo Consolidador (Property 11)
    - _Requirements: 7.15, 7.16_
  - [x]* 10.4 Property: validação respeita os limites (Property 12)
    - _Requirements: 7.17, 8.7_
  - [x]* 10.5 Property: Lapidador não toca a seção Fixo (Property 14)
    - _Requirements: 8.6_

- [x] 11. Consolidador: a memória se atualiza
  - [x] 11.1 Criar `Sources/Aplicacao/Consolidador.swift` e o estado
    - Monta o material (memória numerada, data, mensagens das duas partes, cartões, Leituras; só mensagens da pessoa quando `leuSuspeito`; condensar acima de 45.000; instrução de esquecer), pede o JSON de mudanças a um motor de Teto do plano sem ferramentas em pasta vazia, valida, aplica, grava Marcas e devolve as conversas consumidas; trata formato inválido, plano no teto e 3 falhas seguidas; uma Passada por vez; estado em `conhecimento/consolidador.json`.
    - _Requirements: 7.1, 7.3, 7.4, 7.7, 7.8, 7.9, 7.10, 7.11, 7.12, 7.19, 7.20, 7.21_
  - [x]* 11.2 Property: resposta inválida não muda nada (Property 9)
    - _Requirements: 7.11_
  - [x]* 11.3 Testes do Consolidador
    - `ConsolidadorTests` com motor e relógio falsos: material enviado (7.4, 7.7), uma Passada por vez (7.3), Marcas gravadas (7.21), plano no teto mantém pendentes (7.9), 3 falhas avançam e registram (7.12), condensar (7.20) e instrução de esquecer (7.19).
    - _Requirements: 7.3, 7.4, 7.7, 7.9, 7.12, 7.19, 7.20, 7.21_

- [x] 12. Lapidador: a personalidade muda sozinha
  - [x] 12.1 Criar `Sources/Aplicacao/Lapidador.swift`
    - Dispara após uma Passada quando a última Revisão tem ≥ intervalo e há conversas novas; material = SOUL.md numerado + mensagens da pessoa e respostas do Assistente (sem Leituras, sem memória, sem `leuSuspeito`); valida contra a alma; descarta a Revisão inteira se passaria de 6.000; grava a data; devolve o resumo para a notificação; trata plano no teto e formato inválido.
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.8, 8.9, 8.10, 8.11, 8.12_
  - [x]* 12.2 Property: revisão acima do teto é descartada inteira (Property 15)
    - _Requirements: 8.8_
  - [x]* 12.3 Testes do Lapidador
    - `LapidadorTests` com relógio falso: intervalo e conversas novas (8.1, 8.2), material sem leitura/memória (8.4), conversa suspeita de fora (8.5), resumo (8.10), data gravada (8.11), plano no teto/formato inválido mantêm a data (8.12).
    - _Requirements: 8.1, 8.2, 8.4, 8.5, 8.10, 8.11, 8.12_

- [x] 13. Ligar os trabalhos em segundo plano no Painel
  - [x] 13.1 Montar e disparar Consolidador e Lapidador
    - No `Painel`, montar os dois com um motor de Teto do plano, `Historico` e o bloco `personalidade`; disparar a Passada no Descanso (gancho em `Conversas`/`Atendente`) e na abertura do App; encadear a Revisão após a Passada; respeitar `atualizarMemoria`/`mudarAlma`; acrescentar o bloco `personalidade` em `Configuracao`.
    - _Requirements: 7.1, 7.2, 7.22, 8.1, 8.13_
  - [x]* 13.2 Testes de ligação e configuração
    - `ConfiguracaoTests`/testes do Painel: `atualizarMemoria` falso não roda Passada (7.22), `mudarAlma` falso não roda Revisão (8.13), `intervaloDaAlmaEmHoras` respeitado (8.2).
    - _Requirements: 7.22, 8.2, 8.13_

- [x] 14. Janela Assistente: abas Memória e Personalidade
  - [x] 14.1 Editor dos dois arquivos, histórico e Desfazer
    - Trocar `PerfilView` por um editor do MEMORIA.md e criar a aba Personalidade para o SOUL.md; Salvar com a trava de conflito (Recarregar/Sobrescrever), "Abrir no editor", reler ao voltar à frente, "Apagar memória…", apresentação quando não há tópicos, aviso de teto, lista de Mudanças recentes com Desfazer e "Voltar a esta versão"; atualizar `AssistenteView` e `Conversas` (Desfazer de anotação por seção+texto).
    - _Requirements: 5.1, 5.4, 5.5, 5.7, 5.8, 9.4, 9.6, 2.9, 2.10_
  - [x]* 14.2 Testes do Desfazer de anotação antiga
    - `ChatTests`: conversa antiga com anotações abre sem erro (2.9) e o Desfazer acha o tópico pela seção+texto (2.10).
    - _Requirements: 2.9, 2.10_

- [x] 15. Proteções, privacidade e `memoria perfil`
  - [x] 15.1 Listas protegidas, índice só do trabalho e `memoria perfil aceitar`
    - Em `PastasProtegidas`, acrescentar `MEMORIA.md`, `SOUL.md`, `historico` e `consolidador.json` à leitura protegida e à escrita negada; apontar `FonteDeNotas` para os tópicos de trabalho do MEMORIA.md (tipo `.estilo`, título "Perfil de trabalho"); ajustar `memoria perfil aceitar` para `trocarNotas`; conferir que `Consolidador`/`Lapidador` só recebem o motor do Claude.
    - _Requirements: 3.1, 3.2, 6.6, 10.1, 10.2, 10.4_
  - [x]* 15.2 Testes de proteção e privacidade
    - `PoliticaDoAssistenteTests`/`AssistenteACPTests`: ler/gravar os dois arquivos negado (3.1, 3.2); `ConhecimentoInfraTests`: índice só com trabalho (10.4); `RevisorGeminiTests`/`BuscaCodexTests`: um marcador da memória não sai (10.2).
    - _Requirements: 3.1, 3.2, 10.2, 10.4_

- [x] 16. Fechamento
  - Atualizar `README.md` (seção Perfil → Memória e Personalidade, tabela "O que vai para fora", ajustes do bloco `personalidade` e como desligar cada parte) e o `CHANGELOG.md`; teste que garante que os quatro caminhos novos estão nas listas protegidas de leitura e de escrita; rodar `swift test` e `scripts/testar-adaptador.sh` completos.
  - _Requirements: 3.1, 3.2, 10.1_

## Notes

- As propriedades (`*`) usam o harness `Gerador` com RNG semeado e ≥100 iterações; não há dependência nova no `Package.swift`.
- `NucleoTests` depende só de Domínio e Aplicação; o que fala com disco, rede ou ACP vai para `AdaptadorTests`.
- Nada que gaste plano roda nos testes: Claude, Gemini e busca entram por falsos.
- As Tasks 8 e 16 são checkpoints de integração; rode `swift test` após cada tarefa.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2", "1.3", "1.4", "2.1"] },
    { "id": 2, "tasks": ["2.2", "3.1", "4.1"] },
    { "id": 3, "tasks": ["3.2", "3.3", "3.4", "4.2", "5.1"] },
    { "id": 4, "tasks": ["5.2", "5.3", "6.1"] },
    { "id": 5, "tasks": ["6.2", "7.1", "9.1", "10.1"] },
    { "id": 6, "tasks": ["7.2", "9.2", "9.3", "10.2", "10.3", "10.4", "10.5", "8"] },
    { "id": 7, "tasks": ["11.1", "12.1"] },
    { "id": 8, "tasks": ["11.2", "11.3", "12.2", "12.3", "13.1"] },
    { "id": 9, "tasks": ["13.2", "14.1", "15.1"] },
    { "id": 10, "tasks": ["14.2", "15.2", "16"] }
  ]
}
```
