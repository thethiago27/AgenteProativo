[Início](../../README.md) · [Guia](README.md)

# Conversar

Na janela principal, a barra lateral mostra o **Feed**, o **[Espaço](espaco.md)**, a **Conversa** (com o contador de avisos não vistos) e o **Quadro**. Tudo o que chega vira mensagem numa **Conversa central** única, em ordem cronológica com separadores por dia (**Hoje**, **Ontem** ou a data): o que você escreve, os avisos da [iniciativa](iniciativa.md#iniciativa), das [rotinas e acompanhamentos](rotinas.md#rotinas), dos [planos e especialistas](rotinas.md#planos-e-especialistas) e os itens do [Feed](iniciativa.md#feed) sobre os quais você quis conversar. As conversas guardadas de versões anteriores entram automaticamente, sem migração.

Por dentro, a Conversa central se divide em **Assuntos** — cada um com o próprio cabeçalho (origem, título e data/hora da primeira mensagem), as próprias marcas e a própria sessão do Claude. A lista mostra as 150 mensagens mais novas de cada vez, com **Mostrar anteriores** no começo para carregar mais 150 por vez.

- **Destino.** Junto do campo de mensagem aparece para onde a próxima mensagem vai: **Continuando: título** ou **Novo assunto**. No modo automático, mensagens enviadas em menos de 60 minutos após a última continuam o Assunto atual; passado esse tempo (ou sem mensagens), começam um Assunto novo.
- **Novo assunto (⌘N) e Responder.** **Novo assunto** na barra de ferramentas força a próxima mensagem a começar um Assunto novo — e, com o campo vazio, mostra as sugestões prontas acima do campo (você pode editar antes de enviar). **Responder** no cabeçalho de qualquer Assunto define aquele Assunto como Destino. O botão **×** junto do campo volta ao destino automático, e enviar uma mensagem também volta ao automático.

Na janela principal, você fala com o Claude em várias mensagens. Ele usa a personalidade e a memória do seu [SOUL.md e MEMORIA.md](memoria.md#memória-e-personalidade), consulta o índice local, os e-mails e a agenda quando precisa, vê o que o agente fez e monta tarefas para ele. As respostas aparecem formatadas: negrito, listas, links, blocos de código e tabelas (role na horizontal em código ou tabelas largas).

Com o [assistente](assistente.md#assistente) desligado, o Claude do chat não tem Terminal, arquivos nem internet. Só estas ferramentas:

| Ferramenta       | O que faz                                          | Limite                                    |
| ---------------- | -------------------------------------------------- | ----------------------------------------- |
| `buscar_memoria` | busca no [conhecimento local](memoria.md#conhecimento-local) | nunca traz e-mail, agenda nem diário pessoal |
| `buscar_pessoal` | busca nos e-mails, na agenda e no diário pessoal   | marca só o Assunto da sessão, como explicado abaixo |
| `ver_assunto`    | lê mensagens de outro Assunto pelo código (`A1`…)  | só quando você se referir a ele; Assunto marcado marca o atual também |
| `ver_pendencias` | lista pendências abertas no Livro do app           | pessoais ficam de fora por padrão; pedir pessoais marca o Assunto |
| `mudar_pendencia`| abre, conclui, adia ou descarta uma pendência      | mostra nota com **Desfazer**              |
| `ver_agente`     | fila, tarefa atual e histórico                     | de issues de gente de fora, só o endereço |
| `propor_tarefa`  | mostra um cartão com a tarefa                      | só para os repositórios do `config.json`  |

Com o assistente ligado ou desligado, há também as [ferramentas de raciocínio](#raciocinar-com-o-que-o-app-guarda).

## Raciocinar com o que o app guarda

Dez ferramentas ajudam o Claude a pensar com o que já está neste Mac: o Diário, as pendências, a memória e as memórias de projeto, os planos, o histórico do agente, os acompanhamentos, as hipóteses e o índice. Elas trazem registros com fonte e data, nunca conclusões, e não chamam outro modelo nem a internet.

| Ferramenta | O que responde |
| --- | --- |
| `consultar_decisoes` | o que foi decidido e por quê |
| `validar_hipotese` | o que apoia ou contradiz uma suspeita. Numa hipótese anotada, mostra o cartão |
| `detectar_contradicoes` | pares de registros que não combinam, para conferir |
| `mapear_relacoes` | o que liga uma pessoa, um projeto, uma hipótese ou um tema ao resto |
| `estimar_esforco` | quanto levaram trabalhos parecidos que já terminaram |
| `avaliar_resultado` | se o que o agente fez resolveu, pelo registro, pelo PR e pela etapa do plano |
| `retomar_trabalho` | onde você parou |
| `identificar_bloqueios` | por que um objetivo parou |
| `registrar_hipotese` | anota uma suspeita ainda não comprovada, com **Desfazer** |
| `simular_acao` | o que uma ação faria, sem fazer nada: se passaria sozinha, pelo revisor ou por um cartão, se volta atrás, o que alcança e o que pode custar |

- **Onde aparecem.** As dez, nas conversas. As oito primeiras, que só leem, também nas [rotinas](rotinas.md#rotinas), na [iniciativa](iniciativa.md#iniciativa), nos [especialistas](rotinas.md#planos-e-especialistas) com **Investigar a memória** e no [Claude Code](memoria.md#claude-code). O feed não tem nenhuma.
- **O que é pessoal fica de fora**, a menos que você peça algo que dependa disso. Se um item pessoal entrar na resposta, o Assunto fica marcado, como na leitura de um e-mail.
- **Hipóteses.** O Claude junta as evidências, e só você decide: o cartão mostra quantas vieram de cada fonte, com **Confirmar**, **Refutar** e **Manter aberta**. Todas ficam em **Ajustes** › **Memória** › **Hipóteses**.
- **Sem custo enquanto não são usadas.** O Claude vê só o nome de cada uma e carrega os detalhes pela busca de ferramentas, na hora de usar.

## Consumo de tokens na Conversa central

Para que uma conversa única não reenvie o histórico inteiro a cada mensagem:

- **Retomada enxuta.** Ao abrir uma sessão nova, o Claude recebe só as mensagens do Assunto atual, até **12.000 caracteres** (as mais antigas saem primeiro), e um **Índice de assuntos** curto com os até 10 outros Assuntos mais recentes (até 1.500 caracteres), cada um com código (`A1`, `A2`…), data, hora, origem e título. Assuntos marcados como pessoais ou suspeitos mostram só `(marcado)` no lugar do título.
- **`ver_assunto`.** O Claude só lê um Assunto anterior quando você se refere a ele, chamando `ver_assunto` pelo código do índice. Se o Assunto lido for pessoal ou suspeito, o Assunto atual recebe a mesma marca (e é gravado antes da entrega), sem entrar nas Leituras do Consolidador. `ver_assunto` fica de fora das rotinas, da iniciativa e do feed.
- **Teto da sessão.** O app acompanha o tamanho real do contexto pelo aviso `usage_update` do adaptador (com uma estimativa de caracteres ÷ 3 como reserva). Depois de ao menos uma resposta, quando o contexto chega a **60.000 tokens** e cresceu pelo menos um quarto do teto desde a primeira resposta, a sessão é trocada por uma nova com a mesma Retomada enxuta — preservando recados, vestígios pessoais e códigos das pendências (`P1`…). Avisos das rotinas e da iniciativa não abrem sessão até você responder.

Os três limites mudam no bloco opcional `conversa` do `config.json`:

```json
"conversa": { "novoAssuntoEmMinutos": 60, "caracteresAoRetomar": 12000, "tokensPorSessao": 60000 }
```

Faixas aceitas: `novoAssuntoEmMinutos` de 10 a 1.440, `caracteresAoRetomar` de 2.000 a 24.000 e `tokensPorSessao` de 20.000 a 150.000.

**Tarefas.** Nada é criado até você clicar em **Criar tarefa**. Leia o cartão antes, e mude o que quiser: vale o texto que está nele, e o título aparece no PR. Depois, a tarefa segue as regras de qualquer outra: limite por dia, sandbox, política e PR em rascunho.

**E-mail e agenda.** Um e-mail pode trazer instruções escondidas. Depois que o Claude lê um e-mail ou compromisso, só o Assunto daquela sessão fica marcado, e isso não volta atrás: a memória trata o que sai dele como pessoal. As ferramentas e os links continuam os mesmos. Ele ainda propõe tarefas, que só existem quando você confirma no cartão, e o que muda algo segue o [revisor](assistente.md#revisor), que só considera as suas mensagens daquele Assunto.

**O que fica guardado.** Cada Assunto fica em `~/Library/Application Support/AgenteProativo/chats/` (um JSON por Assunto). Não entram no índice, e as tarefas do agente não podem lê-los. Para apagar um, clique com o botão direito no cabeçalho do Assunto e escolha **Apagar assunto…** (desabilitado enquanto ele responde). Desconectar o Gmail não apaga Assuntos que citaram e-mails.

O chat usa o `modelo` do `config.json` e a sua assinatura. Ele não respeita `usoMaximoDoPlano`, que existe para o agente não gastar a cota sozinho.
