# Design Document

## Overview

Dois arquivos em Markdown passam a guardar quem o Assistente é e o que ele sabe da pessoa:

- **SOUL.md**: a personalidade. Entra no começo de cada conversa, depois das regras de segurança, que valem mais. O Assistente ajusta o arquivo de tempos em tempos (no máximo uma vez por dia), com o que aprendeu sobre como a pessoa gosta que ele aja.
- **MEMORIA.md**: o que o Assistente sabe da pessoa. Toma o lugar do `perfil.json`. Um trabalho em segundo plano o atualiza quando a conversa fica parada, a partir das mensagens, das respostas e do que o Claude leu (e-mails, agenda, páginas).

O desenho reaproveita a arquitetura já existente: o `Caderno` (um `actor` que serializa as mudanças do perfil), o `Aprendiz` da Apple, a `Instrucoes`, o `Atendente` e o `ExecutorDeRotina`. A maior mudança é trocar a representação do perfil, de uma lista de itens tipados (`Perfil`) por um documento Markdown com seções, mudado por linha, para preservar o que a pessoa editou à mão. Dois trabalhos novos em segundo plano (`Consolidador` e `Lapidador`) escrevem nos arquivos usando o Claude.

### Decisões principais

1. **Markdown como fonte de verdade, não JSON.** O pedido é "um arquivo onde mora a personalidade/memória" que a pessoa lê e edita. Um `MEMORIA.md` com seções e tópicos (`- `) atende isso e combina com o estilo do MEMORY.md do Muse e do SOUL.md do OpenClaw. O custo é não ter mais campos tipados (origem, datas por item); essas informações passam para o `Historico`, à parte.
2. **Mudança por linha, nunca reescrita.** Tanto o App quanto o Claude mexem no arquivo acrescentando, trocando ou apagando um tópico de cada vez. Assim o que a pessoa escreveu num editor não se perde quando o Assistente aprende algo. O `DocumentoMarkdown` (Domínio) garante que mexer num tópico mantém todo o resto byte a byte.
3. **O Claude escreve os arquivos, via JSON de mudanças.** O `Consolidador` e o `Lapidador` não deixam o Claude reescrever o texto: pedem uma lista de mudanças em JSON (`acrescentar`/`trocar`/`apagar` + seção + alvo + texto), validam cada uma e aplicam no Domínio. Isso limita o estrago de uma resposta ruim e é o ponto onde as travas de segurança entram (seções de trabalho intocáveis, procedência obrigatória, tetos).
4. **Separação de poderes entre os dois arquivos.** O `Consolidador` muda o MEMORIA.md e nunca o SOUL.md; o `Lapidador` muda o SOUL.md e nunca o MEMORIA.md. O `Lapidador` não recebe Leituras (e-mails, páginas): a personalidade não muda com o que terceiros escreveram. A seção "Fixo" do SOUL.md e as seções de trabalho do MEMORIA.md só mudam pela pessoa ou pelo `memoria perfil`.
5. **Sem dependências novas.** O `Package.swift` proíbe novas dependências, então as propriedades não usam uma biblioteca de PBT de terceiros. Elas rodam num harness próprio, `Gerador`, com um RNG semeado (`SeededRandomNumberGenerator`) e ao menos 100 casos por propriedade, em Swift Testing. Isso é property-based testing com geradores e invariantes; sem encolhimento automático, o caso que falha é impresso com a semente para reproduzir.

## Architecture

```mermaid
flowchart TD
    subgraph Dominio
        DM[DocumentoMarkdown\nseções, tópicos, mudar por linha]
        MM[ModeloInicial\nSOUL.md e MEMORIA.md]
        VM[ValidarMudancas\ntravas: seção, procedência, tetos]
    end
    subgraph Aplicacao
        CAD[Caderno\nactor: MEMORIA.md]
        PER[Personalidade\nactor: SOUL.md]
        CON[Consolidador]
        LAP[Lapidador]
        INS[Instrucoes]
        HIS[Historico]
    end
    subgraph Infra
        MA[MemoriaEmMarkdown\nMEMORIA.md 0600]
        AA[AlmaEmArquivo\nSOUL.md 0600]
        HA[HistoricoEmArquivo\nversões + registro]
        CL[Claude\nMotorDeAgente]
    end
    CAD --> DM
    PER --> DM
    CON --> CAD
    CON --> VM
    CON --> CL
    LAP --> PER
    LAP --> VM
    LAP --> CL
    CAD --> MA
    PER --> AA
    CAD --> HIS
    PER --> HIS
    HIS --> HA
    INS --> CAD
    INS --> PER
```

### Quem dispara o quê

```mermaid
sequenceDiagram
    participant J as Janela/Conversa
    participant A as Atendente
    participant C as Consolidador
    participant L as Lapidador
    J->>A: conversa termina, 10 min paradа (Descanso)
    A->>C: rodar sobre conversas com Marca vencida
    C->>C: Claude → mudanças JSON → aplica no MEMORIA.md
    C-->>A: descarta Leituras usadas, grava Marcas
    C->>L: se passou o intervalo e há conversas novas
    L->>L: Claude → mudanças JSON → aplica no SOUL.md
    L-->>J: notificação com o resumo
```

## Components and Interfaces

### Dominio

**`DocumentoMarkdown`** (novo). Modela um dos arquivos como uma lista de linhas, com um índice de seções (`## Título`) e tópicos (`- ...` com as linhas de continuação). Não é `Codable`: a fonte de verdade é o texto.

```swift
public struct DocumentoMarkdown: Hashable, Sendable {
    public init(_ texto: String)
    public var texto: String { get }                 // round-trip: DocumentoMarkdown(t).texto == t
    public func secoes() -> [String]
    public func topicos(da secao: String) -> [Topico] // Topico: texto + faixa de linhas
    public enum Mudanca: Sendable {
        case acrescentar(secao: String, texto: String)
        case trocar(secao: String, alvo: String, texto: String)
        case apagar(secao: String, alvo: String)
    }
    // Aplica uma mudança mantendo o resto byte a byte. Nulo quando o alvo sumiu ou é duplicata.
    public mutating func aplicar(_ m: Mudanca) -> ResultadoDaMudanca?
    public func comAplicadas(_ ms: [Mudanca]) -> (DocumentoMarkdown, [ResultadoDaMudanca])
    public static func iguais(_ a: String, _ b: String) -> Bool  // ignora caixa, acento, pontuação final
}
```

`ResultadoDaMudanca` guarda o antes e o depois de cada tópico, para o `Historico` e para o Desfazer.

**`ModeloInicial`** (novo). O texto de fábrica dos dois arquivos, com as seções e um comentário de topo explicando o arquivo (como o cabeçalho do MEMORY.md do Muse). MEMORIA.md: Fatos, Gostos, O que irrita, Rotina, Pessoas importantes, Objetivos, Compromissos, Trabalho, "Trabalho, das suas notas". SOUL.md: Fixo, Princípios, Jeito de falar, Limites.

**`ValidarMudancas`** (novo, função pura). Recebe as mudanças que o Claude propôs e o alvo (memória ou alma) e devolve só as que valem, já normalizadas:
- no máximo o limite de mudanças (20 na memória, 5 na alma);
- cada texto em uma linha, no teto (800 na memória, 300 na alma), depois de `Segredos.ocultar`;
- seções protegidas recusadas (trabalho para o `Consolidador`, "Trabalho, das suas notas" sempre, Fixo para o `Lapidador`);
- procedência: uma mudança de Leitura, ou marcada "pessoa" sem palavra das mensagens da pessoa, ganha o sufixo "Isso veio de …, registrado em …" e não pode mexer em seção de trabalho.

**`Perfil`** (existente, enxugado). Deixa de ser a representação guardada. Permanecem o enum `Categoria` (que vira o título da seção) e `Fato`/`Anotacao`, agora apontando para um tópico pelo texto e pela seção, não por `UUID`. O `Vestigios.guardar(_: Perfil)` passa a receber o `DocumentoMarkdown` e varre os tópicos das seções que não são de trabalho.

### Aplicacao

**`Caderno`** (existente, reescrito por dentro). Continua um `actor` que serializa as mudanças, relê o disco antes de cada uma e avisa quem acompanha. A API externa muda pouco:

```swift
public actor Caderno {
    public func ler() throws -> DocumentoMarkdown
    public func texto(para destino: Perfil.Destino) -> String?     // .assistente: inteiro; .tarefa: só seções de trabalho
    public func anotar(_ fatos: [Perfil.Fato], origem: Perfil.Origem) throws -> [Perfil.Anotacao]
    public func desfazer(_ anotacao: Perfil.Anotacao) throws -> Bool
    public func acrescentar(_ texto: String, em: Perfil.Categoria, origem: Perfil.Origem) throws -> Perfil.Anotacao?
    public func aplicar(_ mudancas: [DocumentoMarkdown.Mudanca], de origem: Origem) throws -> [ResultadoDaMudanca]
    public func trocarNotas(por topicos: [String]) throws               // memoria perfil aceitar
    public func apagarTudo() throws                                     // volta ao ModeloInicial
}
```

**`Personalidade`** (novo `actor`, irmão do `Caderno`). Mesma forma, para o SOUL.md: `ler`, `texto`, `aplicar`, `voltarA(versao:)`.

**`Consolidador`** (novo). Roda uma Passada:
1. junta as conversas com mensagens depois da Marca; monta o material (MEMORIA.md numerado, data, mensagens das duas partes, cartões, Leituras — só mensagens da pessoa quando `leuSuspeito`);
2. pede ao Claude a lista de mudanças em JSON, com um motor de Teto do plano, sem ferramentas, em pasta vazia;
3. `ValidarMudancas` + `Caderno.aplicar`;
4. em sucesso, grava as Marcas e devolve as conversas consumidas para o `Atendente` descartar as Leituras; em erro de formato ou plano no teto, mantém tudo pendente; 3 falhas seguidas avançam a Marca e registram a falha.

Serializa com um pedido de cada vez (uma `Task` encadeada, como o aprendizado do `Atendente`).

**`Lapidador`** (novo). Roda uma Revisão quando a última tem ≥ 24h (ou `intervaloDaAlmaEmHoras`) e há conversas novas: material = SOUL.md numerado + mensagens da pessoa e respostas do Assistente (sem Leituras, sem MEMORIA.md, sem conversas `leuSuspeito`); mudanças validadas contra a alma; se o resultado passaria de 6.000, descarta a Revisão inteira; grava a data; devolve o resumo para a notificação.

**`Instrucoes`** (existente, ampliado). `blocoDaAlma(_:)` e `blocoDoPerfil(_:)` produzem `<alma>`/`<perfil>` já limpos (sem comentário HTML, sem seção vazia, sem marca de bloco, `Segredos.ocultar`, corte por tópico/linha no teto com aviso). `doChat`/`doAssistente`/`Conversa.responder`/`daRotina` recebem a alma depois das regras. `limpo` passa a remover também a marca `alma`. O texto fixo perde o "de forma direta, sem enrolar": o tom vem do SOUL.md.

**`Historico`** (novo). Antes de cada gravação, guarda a versão anterior e registra a Mudança (quem, quando, conversas, antes/depois). Expõe os registros recentes e o Desfazer, que reverte cada tópico que ainda tem o texto de depois.

### Infra

**`MemoriaEmMarkdown`** e **`AlmaEmArquivo`** (novos, substituem `PerfilEmArquivo`). Gravam `MEMORIA.md`/`SOUL.md` em `conhecimento`, 0600, atômico, com a trava de concorrência (`salvar(_:seAindaFor:)`). `MemoriaEmMarkdown.carregar` migra, em ordem: `MEMORIA.md` existente → `perfil.json` (itens pela categoria; destilado → "Trabalho, das suas notas"; renomeia para `perfil.importado.json`) → `perfil.md` (→ seção das notas; renomeia para `perfil.importado.md`) → `ModeloInicial`.

**`HistoricoEmArquivo`** (novo). Versões em `conhecimento/historico/<arquivo>/<timestamp>.md` (30 por arquivo) e o registro em `historico/<arquivo>.json`, todos 0600.

**`PastasProtegidas`** (existente). Acrescenta à leitura protegida e à escrita negada: `MEMORIA.md`, `SOUL.md`, a pasta `historico` e `conhecimento/consolidador.json`. Os caminhos já estão sob `conhecimento`, que inteira é protegida na leitura; os itens explícitos deixam claro na escrita negada e na conferência final da Task de fechamento.

**`Configuracao`** (existente). Novo bloco opcional `personalidade`:

```json
"personalidade": { "atualizarMemoria": true, "mudarAlma": true, "intervaloDaAlmaEmHoras": 24 }
```

Monta `Consolidador`/`Lapidador` com `motorDoChat`… não: com um motor de **Teto do plano** (`configuracao.motor`), porque quem pede é o relógio, e não a pessoa.

## Data Models

- **MEMORIA.md** (texto). Seções fixas por título; cada fato é um tópico `- `. "Trabalho" e "Trabalho, das suas notas" são as Seções de trabalho. A segunda é a única que o `memoria perfil aceitar` troca.
- **SOUL.md** (texto). Seções Fixo (só a pessoa), Princípios, Jeito de falar, Limites.
- **`consolidador.json`**: para cada `Chat.ID`, a Marca (data da última mensagem consolidada) e o contador de falhas; e a data da última Revisão do `Lapidador`. 0600.
- **Leituras**: em memória, no `Atendente`, por conversa, um buffer de textos até 30.000 caracteres (os mais antigos saem primeiro). Não vão ao disco.
- **`historico/<arquivo>.json`**: lista de registros `{ quem, quando, conversas, mudancas: [{ secao, antes, depois }] }`.
- **`Mensagem.anotacoes`** (existente, `Perfil.Anotacao`): passa a guardar seção + texto antes/depois, não `UUID`. Opcional, para abrir conversas antigas; o Desfazer antigo procura o tópico pelo texto na seção da categoria.

## Error Handling

- Arquivo ilegível: a `Instrucoes` cai no `ModeloInicial` do código; a Janela mostra o erro e oferece recriar.
- Conflito de gravação (disco mudou): a porta recusa e devolve o erro; a Janela mostra Recarregar/Sobrescrever; o `Caderno`/`Personalidade` relê e reaplica a mudança por linha (não perde a edição externa).
- Resposta do Claude fora do formato: descartada inteira; nada muda; pendências mantidas; 3 vezes seguidas avançam a Marca e registram a falha.
- Plano no Teto (`ErroDoMotor.limiteDoPlano`): Passada/Revisão adiadas, sem mexer em Marca nem data.
- Falha ao gravar o `Historico`: não impede a gravação do arquivo principal (o histórico é um extra), mas é registrada.
- Aprendizado/consolidação são extras: uma falha neles nunca derruba a conversa.

## Testing Strategy

- **Domínio puro** (`DocumentoMarkdown`, `ModeloInicial`, `ValidarMudancas`, migração, orçamento): Swift Testing em `NucleoTests`, a maior parte como propriedades no harness `Gerador` (RNG semeado, ≥100 casos).
- **Aplicação** (`Caderno`, `Personalidade`, `Consolidador`, `Lapidador`, `Atendente`): falsos de motor, arquivo e histórico em `Tests/NucleoTests/Falsos.swift`; relógio falso para os tempos, sem `sleep`.
- **Infra/disco** (`MemoriaEmMarkdown`, `AlmaEmArquivo`, `HistoricoEmArquivo`, `FonteDeNotas`): `AdaptadorTests`, com arquivos de verdade e conferência de permissão 0600.
- **Interface** (abas Memória/Personalidade, editor, "Abrir no editor", avisos de teto): conferência manual; a lógica por trás (teto, "sem tópicos", apagar) fica no Domínio/Aplicação e é testada lá.
- **Privacidade** (10.1, 10.2): montagem revisada mais um marcador único da memória nos testes do `RevisorGemini` e da `BuscaCodex`, conferindo que não aparece no que sai.
- **Harness de propriedades**: `Gerador` cria documentos Markdown (seções conhecidas, tópicos com acento, continuação, linhas em branco, comentários), listas de mudanças e textos com segredos e marcas injetadas. Cada propriedade roda ≥100 iterações; a semente da falha é impressa.

## Correctness Properties

### Property 1: Ida e volta do Markdown e localidade da mudança
Para todo texto `t` gerado, `DocumentoMarkdown(t).texto == t`. E para todo documento `d` e toda `Mudanca` válida `m`, se `d.aplicar(m)` muda o tópico alvo, então toda linha de `d` fora da faixa desse tópico (e todas as outras seções) ficam idênticas, na mesma ordem, em `d` depois da aplicação.
**Validates: Requirements 2.7, 7.10**

### Property 2: A migração preserva os itens
Para toda lista de itens de perfil (categorias e textos gerados), migrar para MEMORIA.md e depois ler devolve, por seção, o mesmo multiconjunto de textos que entraram; todo item de trabalho com origem "destilado" cai na seção "Trabalho, das suas notas", e os demais na seção da categoria.
**Validates: Requirements 2.2, 2.3**

### Property 3: A visão de trabalho só tem seções de trabalho e cabe no teto
Para todo MEMORIA.md gerado, `texto(para: .tarefa)` contém apenas textos de tópicos das Seções de trabalho e no máximo 15.000 caracteres.
**Validates: Requirements 2.8, 4.5**

### Property 4: O texto do prompt é limpo
Para todo documento gerado (com comentários HTML, seções vazias e marcas de bloco injetadas), o texto produzido por `blocoDaAlma`/`blocoDoPerfil` não contém `<!--`, nenhuma marca de bloco (`<alma>`, `</alma>`, `<perfil>`, …) e nenhum título de seção sem ao menos um tópico abaixo.
**Validates: Requirements 4.7, 4.9**

### Property 5: O corte no teto pega unidades inteiras, em prefixo, com aviso
Para todo documento gerado e todo teto, o texto incluído cabe no teto; toda unidade incluída (tópico na memória, linha na alma) está inteira; o conjunto incluído é um prefixo das unidades na ordem do arquivo; e há exatamente o aviso de corte se, e só se, alguma unidade ficou de fora.
**Validates: Requirements 4.10, 4.11**

### Property 6: Desfazer é a volta exata
Para todo documento `d` e toda lista de mudanças válida aplicada a `d` produzindo `d'` e um registro `r`, desfazer `r` sobre `d'` (sem edição no meio) devolve um texto byte a byte igual a `d`.
**Validates: Requirements 6.3, 9.5**

### Property 7: Acrescentar duplicata é inerte
Para todo documento `d` e todo texto já presente numa seção (sob a igualdade que ignora caixa, acento e pontuação final), acrescentar esse texto nessa seção devolve `d` inalterado.
**Validates: Requirements 6.7**

### Property 8: O buffer de Leituras guarda o sufixo mais novo dentro do teto
Para toda sequência de Leituras adicionadas a um buffer, o total guardado é no máximo 30.000 caracteres e o conteúdo guardado é o maior sufixo (as mais novas) dessa sequência que cabe no teto.
**Validates: Requirements 7.5**

### Property 9: Resposta inválida não muda nada
Para todo texto que não decodifica no formato JSON de mudanças, aplicar uma Passada com essa resposta deixa o MEMORIA.md e as marcas de conversa idênticos.
**Validates: Requirements 7.11**

### Property 10: Procedência obrigatória para o que não veio da pessoa
Para toda lista de mudanças gerada, toda mudança aceita cuja fonte é Leitura, e toda mudança marcada "pessoa" sem nenhuma palavra das mensagens da pessoa, termina com o sufixo "Isso veio de …, registrado em …"; e nenhuma dessas mudanças mexe numa Seção de trabalho.
**Validates: Requirements 7.13, 7.14**

### Property 11: Seções intocáveis pelo Consolidador
Para todo MEMORIA.md e toda lista de mudanças do Consolidador, a Seção "Trabalho, das suas notas" fica byte a byte igual; e `texto(para: .tarefa)` fica igual quando toda mudança da lista tem fonte Leitura.
**Validates: Requirements 7.15, 7.16**

### Property 12: A validação respeita os limites
Para toda lista de mudanças gerada e todo alvo (memória com 20/800, alma com 5/300), `ValidarMudancas` devolve no máximo o limite de mudanças; cada texto é uma única linha, no teto de caracteres, sem nenhum segredo de formato conhecido.
**Validates: Requirements 7.17, 8.7**

### Property 13: Alvo ausente não muda nada
Para todo documento e toda `trocar`/`apagar` cujo tópico alvo não está no documento, aplicar a mudança devolve o documento inalterado.
**Validates: Requirements 7.18**

### Property 14: O Lapidador não toca a seção Fixo
Para todo SOUL.md e toda lista de mudanças do Lapidador, a Seção Fixo fica byte a byte igual depois de aplicar.
**Validates: Requirements 8.6**

### Property 15: Revisão acima do teto é descartada inteira
Para todo SOUL.md e toda lista de mudanças do Lapidador, ou o documento resultante cabe em 6.000 caracteres, ou o documento fica byte a byte igual ao de entrada (nenhuma mudança aplicada).
**Validates: Requirements 8.8**
