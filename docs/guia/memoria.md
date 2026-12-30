[Início](../../README.md) · [Guia](README.md)

# Conhecimento local

Um índice no seu Mac com o que você já resolveu e como gosta de trabalhar. O app o atualiza sozinho, mesmo com o agente pausado.

| O que entra    | De onde                                                                                                        |
| -------------- | -------------------------------------------------------------------------------------------------------------- |
| Notas e regras | memória do Claude Code, `CLAUDE.md`, `AGENTS.md`, `.kiro/steering`, a parte de trabalho do perfil              |
| Conversas      | Claude Code, Codex e Kiro: só o seu pedido e a resposta final                                                  |
| Projetos       | README, `docs/` e os seus commits com explicação, nas pastas em que você conversou com um assistente           |
| Agente         | o que ele publicou, concluiu sem mudar ou você desfez                                                          |
| Agenda         | app Calendário do Mac, 12 meses para cada lado, sem feriados e aniversários. Só se você permitir               |
| E-mail         | Gmail, da semana antes da conexão em diante, sem promoções, redes, fóruns, spam, lixeira. Só contas conectadas |

Segredos com formato conhecido são apagados antes de gravar. A filtragem é por padrão de texto e pode deixar passar algo.

```sh
scripts/instalar-modelo.sh           # uma vez: busca por significado (precisa do uv; baixa ~490 MB)
swift run memoria indexar            # só relê o que mudou
swift run memoria buscar "pergunta"
swift run memoria avaliar            # mede a busca com as perguntas de avaliacao.json
```

A busca combina palavras com significado, pelo [multilingual-e5-small](https://huggingface.co/intfloat/multilingual-e5-small) (licença MIT) convertido para Core ML. Sem o modelo, funciona só por palavras. Ela sempre devolve o que achou de mais parecido, mesmo quando nada responde.

## O que está guardado

A aba **Índice**, em **Ajustes**, mostra quantas coisas há de cada tipo e a lista delas, da mais nova para a mais antiga, com a data, o projeto e o arquivo de origem. Os e-mails e a agenda aparecem só com o título e a data. Ela não mostra o texto nem tem busca: quem consulta o conteúdo é o modelo, quando você conversa. **Conferir agora** relê o que mudou.

## Onde ele é usado, e o que vai para o Claude

| Uso                                                   | O que é enviado                                                                                                                                                                                                                           |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `memoria buscar`, no Terminal                         | nada                                                                                                                                                                                                                                      |
| Conversas no app                                      | o que você escrever, o perfil e os trechos que o Claude pedir, até 10 por busca, inclusive de e-mail e agenda. Ao retomar um Assunto, também o que já foi dito nele (até o Limite da retomada) e o Índice de assuntos. Com o [assistente](assistente.md#internet), as páginas e os resultados de busca |
| Tarefas do agente                                     | até 5 trechos do repositório da tarefa e a parte de trabalho do perfil. Nunca e-mail nem agenda. Os subagentes não recebem isso, a não ser o que o principal escrever no pedido                                                           |
| Claude Code, `buscar_memoria`                         | os trechos que ele pedir, de qualquer projeto. Nunca e-mail nem agenda                                                                                                                                                                    |
| Claude Code, ferramentas de raciocínio                | os registros que elas acharem, de qualquer projeto: decisões, pendências, planos, tarefas do agente, hipóteses e trechos. Nunca nada pessoal                                                                                               |
| Claude Code, `buscar_pessoal`                         | os trechos de e-mail e agenda que ele pedir                                                                                                                                                                                               |
| Destilar o perfil                                     | notas, regras e os seus pedidos do Claude Code. Codex, Kiro e `~/workplace` só se liberados                                                                                                                                               |

Um PR de repositório público pode citar o que o agente leu. Ele é instruído a não copiar, mas revise.

## E-mail e agenda

São ligados no app, em **Ajustes** › **Conexões**, e só o app os lê. Ficam separados do resto: chegam apenas às conversas, às rotinas e à iniciativa, ao `memoria buscar --pessoal "pergunta"` e à ferramenta `buscar_pessoal` do Claude Code.

Para a agenda, basta permitir. Para cada conta do Gmail, crie antes um acesso só seu no Google Cloud:

1. Entre no Google com a conta que vai conectar e abra a [integração do modo pessoal](https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp). Um projeto em modo pessoal só funciona para a conta que o criou e não pode ser convertido depois.
2. Deixe **Criar um novo projeto** e escolha o tipo **App para computador**.
3. Marque **Usar este cliente para um agente com tecnologia de IA**. Sem isso, o Gmail recusa os pedidos.
4. Aceite a política do Google, continue e clique em **Baixar o JSON** antes de fechar a janela: a chave não aparece de novo.
5. No app, em **Ajustes** › **Conexões** › **Escolher o JSON…**, escolha o arquivo e aprove no navegador. A permissão pedida é só de leitura. Depois, apague o JSON: a chave fica no Keychain.

Entram os e-mails da semana anterior à conexão e todos os que chegarem depois, sem prazo. Numa conversa mais antiga que recebe resposta, entram só as mensagens desse período. A primeira carga vai aos poucos, até 150 conversas por conferência. O que você apaga no Gmail sai do índice em até um dia. Anexos não são lidos. De cada mensagem saem a citação da anterior, a assinatura, os endereços completos dos links e os códigos de verificação.

Se a leitura de uma conta falhar, por exemplo pelo limite diário do Google ou porque o Keychain não liberou o acesso, o motivo aparece embaixo dela em **Ajustes** › **Conexões**, com **Conectar de novo**. O que já estava no índice fica.

**Desconectar** apaga os e-mails do índice e revoga o acesso no Google.

## Claude Code

```sh
scripts/instalar-mcp.sh              # repita para atualizar; ele mostra o `claude mcp add`
```

São dez ferramentas, com permissões separadas: `buscar_memoria`, `buscar_pessoal` e as oito [ferramentas de raciocínio](conversa.md#raciocinar-com-o-que-o-app-guarda) que só leem. Essas oito nunca trazem e-mail, agenda nem nada pessoal, e do `MEMORIA.md` leem só as seções de trabalho. Se você já usa o `memoria`, rode o script de novo para elas aparecerem.

Não marque "sempre permitir" para a `buscar_pessoal`: um e-mail pode trazer instruções escondidas, e no Claude Code há Terminal e rede. Ele é avisado para ignorá-las, mas isso reduz o risco, não elimina.

Depois que uma sessão do Claude Code lê e-mail ou agenda, o resto dela não entra no índice. Codex e Kiro não têm essa proteção: não use `--pessoal` neles.

Instale o app e o `memoria` da mesma versão. Um `memoria` antigo se recusa a abrir o índice novo.

## Memória e Personalidade

Os arquivos de memória e personalidade ficam em `~/Library/Application Support/AgenteProativo/conhecimento/` (permissão 0600, fora do alcance das ferramentas do assistente e do sandbox):

- **`MEMORIA.md` (aba Memória › Você)**: o que o assistente sabe de você — Fatos, Gostos, O que irrita, Como se comunica, Rotina, Pessoas importantes, Objetivos, Compromissos, Trabalho e "Trabalho, das suas notas". Substitui o `perfil.json`.
- **`projetos/<dono>/<repo>.md` (aba Memória › Projetos)**: memória separada por repositório (até 20.000 caracteres; até 8.000 entram nas tarefas daquele projeto). Guarda Objetivos, Arquitetura e Decisões (mudados só com a sua palavra) e as seções operacionais **Funcionou**, **Falhou** e **Precisou de você** (até 20 tópicos por seção), alimentadas automaticamente pelas lições das tarefas do agente, pelas recusas em aprovações, pelo **Desfazer** e pelo desfecho dos PRs no GitHub. Cada **Lição** tem identidade própria (`id` e revisão), classificação de **Aplicação** (`Permanente`, `Contextual` ou `Não classificada`), **Gatilho** opcional (ferramenta, campo e prefixo/conteúdo — nasce sempre em **Desligado**, podendo ir para **Observação** ou **Apresentação**, que devolve orientação consultiva antes de ferramentas do app sem nunca liberar ações nem inspecionar segredos), histórico das últimas **Exposições** (`correspondência`, `inclusão`, `envio confirmado`, `reensino` e `resultado` mostrado sempre como **relação a investigar**, nunca causalidade) e a lista explícita de **Canais sem cobertura**. As exposições ficam em `conhecimento/exposicoes.json` (0600, podadas após `licoes.exposicoesEmDias`, padrão 90 dias, faixa de 7 a 365).
- **`diario.json` (aba Memória › Diário)**: memória episódica com data (decisões, combinados, reuniões, conversas e fechamentos do dia), guardada por 365 dias (até 2.000 itens) e indexada no índice local separando episódios de trabalho e episódios pessoais. Você pode **Corrigir** ou **Esquecer** qualquer episódio.
- **`hipoteses.json` (aba Memória › Hipóteses)**: as suspeitas que o assistente anotou numa conversa e que ainda não foram comprovadas, com código (`H1`, `H2`…), como confirmar, projeto, pessoas e as evidências do dia da decisão. Só você muda a situação: **Confirmar**, **Refutar**, **Descartar**, **Reabrir** ou **Esquecer**. São até 100 abertas, e as concluídas saem depois de 90 dias.
- **Procedência e Revisar (`MEMORIA.procedencia.json` e `<repo>.procedencia.json`)**: todo tópico tem origem, datas, **Confiança** (baixa, média ou alta) e data de revisão. Uma leitura nunca sobrescreve um tópico de Confiança alta — vira uma **Sugestão guardada**. A sub-aba **Revisar** reúne tudo o que venceu, tem confiança baixa ou tem sugestões guardadas, com **Confirmar**, **Corrigir**, **Esquecer**, **Aceitar** e **Recusar**, além do botão **Ver a procedência de tudo**. Se o arquivo `.procedencia.json` corromper, ele é renomeado para `.estragado` e reconstruído a partir do Markdown.
- **`SOUL.md` (aba Personalidade)**: a personalidade do assistente — Fixo, Princípios, Jeito de falar e Limites. As regras de segurança do app sempre valem mais do que o `SOUL.md`. A seção **Fixo** só você muda.

Em **Ajustes** › **Memória** e **Ajustes** › **Personalidade**, você vê e edita os arquivos inteiros, abre no seu editor padrão com **Abrir no editor**, acompanha as mudanças recentes com **Desfazer** e, na aba Personalidade, pode voltar a qualquer uma das últimas 30 versões (**Voltar a esta versão**). Se o arquivo mudou no disco enquanto você editava, salvar oferece **Recarregar** ou **Sobrescrever** sem perder nada. Todas as mudanças automáticas mexem por tópico e preservam o resto do arquivo byte a byte.

**Apresentação.** Enquanto o `MEMORIA.md` não tem nenhum tópico, a aba Memória começa com cinco perguntas curtas e sugestões da agenda e das notas. Para repetir, use **Refazer apresentação**. **Apagar memória…** volta ao modelo inicial, limpa o histórico de versões e descarta as leituras em memória.

**Aprender nas conversas e Consolidador.** Depois de cada resposta, o modelo da Apple anota fatos rápidos no próprio Mac ("Anotei: … · Desfazer"). Depois que a conversa fica parada (Descanso) ou quando o app abre, o **Consolidador** pede ao Claude (respeitando `usoMaximoDoPlano`, sem ferramentas) mudanças em JSON para atualizar `MEMORIA.md`, até 3 memórias de projetos citados, o Livro de pendências (recebendo até 40 abertas) e o Diário de episódios. Fatos de leitura nunca vão para projetos nem sobrescrevem tópicos de Confiança alta, e pendências/episódios vindos de leitura ou de uma conversa marcada nascem marcados como pessoais e com confiança baixa. Acima de 45.000 caracteres no `MEMORIA.md` (ou 15.000 em um projeto), ele pede para condensar tópicos parecidos e remover vencidos.

**Lapidador (personalidade).** Depois de uma passada do Consolidador, se passaram pelo menos 24 horas (configurável) e há conversas novas sem texto suspeito, o **Lapidador** revisa o `SOUL.md` só com as suas mensagens e respostas do assistente — sem leituras nem `MEMORIA.md`, sem tocar na seção **Fixo** e descartando a revisão inteira se o arquivo passaria de 6.000 caracteres. Quando muda algo, chega uma notificação com o resumo.

| Vai para                        | O quê                                                                                                                               |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Conversas, rotinas e iniciativa | `SOUL.md` (até 6.000 caracteres), `MEMORIA.md` (até 60.000 caracteres), preferências e o que for consultado de projetos, diário, pendências e hipóteses |
| Tarefas do agente e índice      | só as seções de trabalho do `MEMORIA.md` (até 15.000 caracteres) e a memória do próprio projeto (até 8.000 caracteres); nunca `SOUL.md`, pendências, episódios pessoais nem preferências |
| Gemini (revisor) e OpenAI (busca) | nada — nem `MEMORIA.md`, `SOUL.md`, pendências, diário, hipóteses, memórias de projeto nem preferências saem para eles            |

Ajustes opcionais no `config.json`:

```json
"personalidade": { "atualizarMemoria": true, "mudarAlma": true, "intervaloDaAlmaEmHoras": 24 }
```

A seção `"Trabalho, das suas notas"` pode sair das suas notas e conversas com o Claude Code:

```sh
swift run memoria perfil previa      # mostra o que seria enviado, sem enviar
swift run memoria perfil             # gera perfil.proposto.md, usando o seu plano
swift run memoria perfil aceitar     # troca só os tópicos de "Trabalho, das suas notas"
```

Na primeira leitura, um `perfil.json` ou `perfil.md` de versões anteriores é migrado automaticamente para `MEMORIA.md` e renomeado para `perfil.importado.json` / `perfil.importado.md`.

## Ajustes e o que fica guardado

Fica em `~/Library/Application Support/AgenteProativo/conhecimento/`. No `config.json`:

```json
"conhecimento": { "pastasExcluidas": ["~/trabalho"], "liberadosNoPerfil": ["codex", "kiro", "workplace"] }
```

Os assistentes apagam conversas antigas, e o índice as mantém. Por isso, apagar o arquivo de uma conversa não a tira do índice. Para tirar um projeto, ponha a pasta em `pastasExcluidas`. Para apagar tudo, saia do app e apague a pasta `conhecimento`, que também guarda o perfil.
