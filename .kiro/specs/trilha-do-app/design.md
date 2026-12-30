# Design Document

## Overview

A Trilha é o log do App. Cada componente que conversa com um modelo, chama uma ferramenta, decide algo ou fala com a internet entrega um Passo a uma porta só, o `Anotador`. A Trilha recebe o Passo sem esperar o disco, aplica o Nível, oculta segredos, corta o que passa dos limites e grava uma linha JSON no arquivo do dia, `trilha/AAAA-MM-DD.jsonl`, na Pasta do App. A Janela da Trilha e o Comando trilha leem esses arquivos; nenhum dos dois escreve neles.

O trabalho se divide em quatro partes:

1. **O núcleo**: os tipos do Passo e as funções puras no Domínio (limpeza, linha, retenção, filtro, Fios e o Coletor do turno), a porta `Anotador`, o contexto `ContextoDaTrilha` e o componente `Trilha` na Aplicação, e o arquivo em disco na Infra.
2. **Os pontos de captura**: os motores do Claude e do Codex, o Cliente do Gemini, quatro decoradores de portas (Triador, Aprendiz, Olho da tela e Aprovador), as decisões dentro dos componentes da Aplicação e os clientes da internet.
3. **A leitura**: a Janela da Trilha no App e o programa `trilha`.
4. **Os ajustes e o guia**: o bloco `trilha` do `config.json`, a seção Trilha em Ajustes › Geral e o texto de privacidade.

### Decisões principais

1. **JSONL por dia, e não `os.Logger` nem SQLite.** O registro unificado do macOS esconde como `<private>` o que não é público, trunca mensagens longas, não deixa controlar o prazo e não deixa apagar o que é de um Assunto. Um banco SQLite exigiria esquema, migração e trava entre processos. Uma linha por Passo resiste a uma queda no meio (no pior caso, a última linha fica incompleta e é ignorada), dá para seguir com `tail -f` e filtrar com `jq`, e apagar um Assunto é reescrever os arquivos sem as linhas dele.
2. **Uma porta, injetada como as outras.** `Anotador` é um protocolo da Aplicação com uma exigência síncrona, `anotar(_:)`, que nunca lança. Cada componente recebe `anotador: (any Anotador)? = nil` no `init`, como já recebe `agora` e `aoMudar`. Sem anotador, nada muda: os testes atuais continuam valendo, e os comandos `memoria` e `diagnostico` seguem sem Trilha. Um singleton global foi descartado porque os testes do Swift Testing rodam em paralelo e brigariam por ele.
3. **O Rastro anda por `@TaskLocal`.** Quem começa um trabalho (o Atendente numa mensagem, o Agente numa tarefa, o Agendador numa Rotina…) põe o Rastro em `ContextoDaTrilha.rastro` com `withValue`. Tudo o que roda dentro dessa tarefa, inclusive as filhas e os `Task {}`, herda o Rastro sem mudar assinatura nenhuma. Os callbacks do Adaptador chegam pela tarefa de leitura do processo, que não é filha de quem pediu. Por isso o Motor do Claude guarda o Rastro de cada Sessão e o reaplica ao chamar `autorizar` e as Ferramentas do App, e a tarefa de leitura da `ConexaoJSONRPC` roda com o Rastro vazio, para não herdar o de quem abriu o processo.
4. **Nada de I/O no caminho de quem trabalha.** `anotar` só confere o Nível, numera o Passo e o põe numa fila em memória. A ocultação, o corte, a codificação e a escrita rodam num ator próprio, o `Gravador`, que consome a fila. A fila aceita até 10.000 Passos esperando; acima disso, conta e deixa de fora, e grava um `trilha.perdas` quando volta a ter lugar. Os pedidos de apagar entram na mesma fila, então respeitam a ordem dos Passos que vieram antes deles.
5. **O Conteúdo só é montado quando vai ser gravado.** `Anotador.querConteudo` é falso nos Níveis Desligada e Resumo e no resto de um dia em que a Trilha encheu. Os produtores passam o Conteúdo como fechamento, que só roda quando ele é verdadeiro. Assim o Nível Resumo não copia prompts de 50 mil caracteres à toa.
6. **Um Coletor puro para os Turnos.** Os pedaços de texto e de pensamento chegam aos montes. O `ColetorDoTurno`, no Domínio, junta os pedaços e só fecha um `modelo.texto` ou `modelo.pensamento` quando começa uma ferramenta ou termina o Turno; ele também pareia o começo e o fim de cada chamada de ferramenta e conta os avisos. O Motor do Claude e o Motor do Codex só traduzem o JSON de cada protocolo em `Novidade` do Coletor. A lógica que precisa de propriedades fica onde o `verificarPropriedade` alcança.
7. **Conteúdo só onde há um modelo ou a pessoa do outro lado.** Pedidos, respostas, entradas e saídas de ferramentas e mensagens entram no Conteúdo. O que o App coleta em segundo plano (Índice, Gmail, Vigia, Diário da tela) entra só com contagens e situações, em qualquer Nível. O corpo das respostas do GitHub e das páginas nunca entra: o que o Claude leu de uma página já está na saída da ferramenta, e os logs de CI continuam sem ser guardados em disco.
8. **Decoradores onde a porta basta, chamadas explícitas onde a decisão é interna.** O Triador, o Aprendiz, o Olho da tela e o Aprovador ganham um decorador na Aplicação, sem mexer no código deles. O Agente, o Porteiro, o Roteador e os outros que decidem por dentro recebem o anotador e entregam o Passo `decisao` no ponto em que decidem, com o caminho que percorreram.
9. **O Rastro do protocolo é uma escuta na `ConexaoJSONRPC`.** Desligado por padrão, só com `trilha.protocolo: true` e o Nível Completa. Vai para outro arquivo, `trilha/protocolo/AAAA-MM-DD.jsonl`, para a Trilha continuar legível. O pipe do Chrome do assistente não tem escuta: é por ele que a senha de um Login chega ao campo.
10. **Uma janela própria para ler.** A Janela da Trilha é uma terceira `Window`, com barra lateral de Fios, lista e detalhe. Ela lê os arquivos com o `LeitorDaTrilha` e recebe os Passos novos de `Trilha.novidades()`. A codificação da linha é determinística (chaves em ordem), então "Copiar como JSON" de um Passo que chegou ao vivo dá os mesmos bytes do arquivo.

## Architecture

```mermaid
flowchart LR
    subgraph Produtores
        M[Motor do Claude<br/>Motor do Codex]
        G[Cliente do Gemini]
        D[Decoradores<br/>Triador · Aprendiz · Olho · Aprovador]
        A[Agente · Porteiro · Roteador · Equipe<br/>Atendente · Iniciativa · Agendador · ...]
        E[GitHub · git · páginas · Gmail]
        P[Painel · Conversas · Avisos]
    end
    M & G & D & A & E & P -->|anotar| T[Trilha<br/>Nível · ordem · fila]
    T -->|Pedido| GR[Gravador<br/>limpeza · linha · retenção]
    GR --> AR[(TrilhaEmArquivo<br/>trilha/AAAA-MM-DD.jsonl<br/>trilha/protocolo/...)]
    GR -->|novidades| J[Janela da Trilha]
    AR -->|LeitorDaTrilha| J
    AR -->|LeitorDaTrilha| C[Comando trilha]
```

### Uma mensagem na Conversa central

```mermaid
sequenceDiagram
    participant C as Conversas (App)
    participant AT as Atendente
    participant MA as Motor do Claude
    participant AD as Adaptador
    participant PO as Porteiro
    participant FA as Fila de aprovações
    participant T as Trilha
    C->>T: decisao assunto
    C->>AT: enviar(texto, em: Assunto)
    AT->>T: pessoa.mensagem
    Note over AT: ContextoDaTrilha.rastro = conversa, Assunto, Turno novo
    AT->>MA: abrir (se não há Sessão)
    MA->>T: sessao.aberta (Rastro da Sessão guardado)
    AT->>T: decisao contexto
    AT->>MA: dizer(pedido)
    MA->>T: modelo.pedido
    MA->>AD: session/prompt
    AD-->>MA: session/update (pedaços, tool_call…)
    MA->>T: modelo.texto, ferramenta.inicio (pelo Coletor)
    AD->>MA: session/request_permission
    Note over MA: reaplica o Rastro da Sessão
    MA->>AT: autorizar(ação)
    AT->>PO: autorizar
    PO->>FA: pedir
    FA->>T: pessoa.pedido, pessoa.resposta
    PO->>T: decisao porteiro (caminho)
    MA->>T: ferramenta.permissao
    AD-->>MA: tool_call_update (completed)
    MA->>T: ferramenta.fim
    AD-->>MA: resposta do prompt (end_turn)
    MA->>T: modelo.texto, modelo.fim
```

### Onde cada coisa mora

| Parte                                                                             | Arquivo                                                                                         |
| --------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| Tipos do Passo, Rastro, Níveis, Pontos de decisão                                 | `Sources/Dominio/Trilha.swift` (novo)                                                           |
| Limpeza (ocultação, Descrição, cortes)                                            | `Sources/Dominio/LimpezaDaTrilha.swift` (novo)                                                  |
| Linha JSON e dia do arquivo                                                       | `Sources/Dominio/LinhaDaTrilha.swift` (novo)                                                    |
| Retenção                                                                          | `Sources/Dominio/RetencaoDaTrilha.swift` (novo)                                                 |
| Filtro, Fios, páginas, texto do terminal, visão da janela e argumentos do comando | `Sources/Dominio/LeituraDaTrilha.swift` (novo)                                                  |
| Coletor do turno                                                                  | `Sources/Dominio/ColetorDoTurno.swift` (novo)                                                   |
| Caminho da decisão do Porteiro                                                    | `Sources/Dominio/CaminhoDaDecisao.swift` (novo)                                                 |
| Motivo do Assunto                                                                 | `Sources/Dominio/Assuntos.swift` (muda)                                                         |
| Porta, contexto, Trilha e Gravador                                                | `Sources/Aplicacao/Trilha.swift` (novo)                                                         |
| Decoradores                                                                       | `Sources/Aplicacao/DecoradoresDaTrilha.swift` (novo)                                            |
| Arquivos em disco e leitor                                                        | `Sources/Infra/Local/TrilhaEmArquivo.swift`, `Sources/Infra/Local/LeitorDaTrilha.swift` (novos) |
| Janela da Trilha                                                                  | `Sources/App/TrilhaView.swift`, `Sources/App/ModeloDaTrilha.swift` (novos)                      |
| Programa `trilha`                                                                 | `Sources/Trilha/main.swift` (novo), `scripts/trilha.sh` (novo)                                  |

## Components and Interfaces

### Dominio

#### `Trilha.swift`

```swift
public enum NivelDaTrilha: String, Codable, CaseIterable, Sendable { case desligada, resumo, completa }

public enum OrigemNaTrilha: String, Codable, CaseIterable, Sendable {
    case conversa, tarefa, subagente, rotina, acompanhamento, iniciativa, feed, delegacao, plano
    case consolidador, lapidador, vigia, indice, tela, avulso, app
}

public enum CategoriaDoPasso: String, Codable, CaseIterable, Sendable {
    case modelo, ferramenta, decisao, trabalho, pessoa, externo, app
}

public enum TipoDePasso: String, Codable, CaseIterable, Sendable {
    case sessaoAberta = "sessao.aberta", sessaoFechada = "sessao.fechada", sessaoPerdida = "sessao.perdida"
    case pedido = "modelo.pedido", texto = "modelo.texto", pensamento = "modelo.pensamento", plano = "modelo.plano"
    case fimDoTurno = "modelo.fim", falhaDoModelo = "modelo.falha", chamada = "modelo.chamada", avisoDoAdaptador = "adaptador.aviso"
    case ferramentaInicio = "ferramenta.inicio", ferramentaFim = "ferramenta.fim", permissao = "ferramenta.permissao"
    case decisao = "decisao"
    case trabalhoInicio = "trabalho.inicio", trabalhoFim = "trabalho.fim"
    case mensagem = "pessoa.mensagem", pedidoDePermissao = "pessoa.pedido", resposta = "pessoa.resposta"
    case acao = "pessoa.acao", notificacao = "pessoa.notificacao"
    case pagina = "externo.pagina", github = "externo.github", git = "externo.git", gmail = "externo.gmail"
    case abriu = "app.abriu", montagem = "app.montagem", fechou = "app.fechou", processo = "app.processo", falhaDoApp = "app.falha"
    case perdas = "trilha.perdas", cheia = "trilha.cheia", apagada = "trilha.apagada"
    case protocolo = "protocolo"

    public var categoria: CategoriaDoPasso { /* pelo prefixo; trilha.* e protocolo são .app */ }
}

public enum PontoDeDecisao: String, Codable, CaseIterable, Sendable {
    case triagem, fila, autonomia, publicacao, controle
    case porteiro, rotinaPedida, chrome
    case roteador, equipe
    case assunto, contexto, teto, reabertura, marca
    case iniciativa, rotina, feed, etapa, entrega
    case navegador, inspecao, guarda, cota
}

public struct Rastro: Codable, Hashable, Sendable {
    public var origem: OrigemNaTrilha
    public var conversa: UUID?
    public var tarefa: String?
    public var plano: UUID?
    public var rotina: UUID?
    public var sessao: String?
    public var turno: UUID?
    public var chamada: String?
    /// "claude", "codex", "gemini" ou "apple".
    public var motor: String?
    /// O rótulo do Subagente, o papel na Delegação ou o processo.
    public var quem: String?
    public static let app = Rastro(origem: .app)
}

public struct PassoDaTrilha: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    /// Milissegundos: a linha guarda e devolve exatamente isto.
    public let quando: Date
    /// Posta pela Trilha. Zero até lá.
    public var ordem: Int
    public let tipo: TipoDePasso
    public var rastro: Rastro
    public var descricao: String
    public var campos: [String: String]
    /// Segundos.
    public var duracao: Double?
    public var falhou: Bool
    public var conteudo: [String: String]
    /// Campo ou texto do Conteúdo → caracteres que ficaram de fora.
    public var cortados: [String: Int]
}
```

Limites, como constantes de `PassoDaTrilha`: `maximoDaDescricao = 300`, `maximoDoCampo = 2_000`, `maximoDoTexto = 100_000`, `maximoDoProtocolo = 1_000_000`. Os Campos usam chaves curtas e estáveis (`ponto`, `resultado`, `motivo`, `nome`, `situacao`, `modelo`, `uso`…), listadas em Data Models. Valores numéricos vão como texto (`"12"`), para os Campos ficarem `[String: String]`; a duração tem campo próprio, em número.

#### `LimpezaDaTrilha.swift`

```swift
public enum LimpezaDaTrilha {
    public struct Limites: Hashable, Sendable { public var descricao, campo, texto: Int }
    public static func limites(para tipo: TipoDePasso) -> Limites
    /// Ocultação de segredos em tudo, Descrição em uma linha, Campos e Conteúdo cortados, e `cortados` preenchido.
    public static func preparar(_ passo: PassoDaTrilha) -> PassoDaTrilha
    public static func semConteudo(_ passo: PassoDaTrilha) -> PassoDaTrilha
}
```

A ordem é ocultar e depois cortar, para um segredo no fim do limite não escapar pela metade. Para não rodar as expressões de `Segredos` num texto de megabytes, cada texto passa antes por um pré-corte em 4× o limite. O texto gravado é o começo, até o limite, de `Segredos.ocultar(String(texto.prefix(4 * limite)))`, e a contagem em `cortados` soma o que o pré-corte tirou (em caracteres do original) com o que o corte final tirou (em caracteres do texto ocultado). A Descrição troca quebras de linha e espaços repetidos por um espaço antes do corte. A chave privada em PEM cortada no meio continua oculta, porque a regra dela vai até o fim do texto.

#### `LinhaDaTrilha.swift`

```swift
public enum LinhaDaTrilha {
    /// JSON com chaves em ordem, datas ISO 8601 em UTC com milissegundos, `categoria` derivada, e "\n" no fim.
    public static func codificar(_ passo: PassoDaTrilha) -> Data
    /// Nulo para linha vazia, incompleta ou que não é um Passo.
    public static func decodificar(_ linha: Data) -> PassoDaTrilha?
    /// "AAAA-MM-DD" no fuso dado.
    public static func dia(de quando: Date, fuso: TimeZone) -> String
    /// O Assunto e a Sessão sem decodificar a linha inteira: procura o texto do UUID antes de decodificar.
    public static func temAssunto(_ id: UUID, em linha: Data) -> Bool
}
```

A `categoria` vai na linha para o `jq` filtrar sem tabela, e é ignorada na volta (sai do `tipo`). Quem cria um Passo arredonda `quando` para milissegundos, para o vai-e-volta ser exato.

#### `RetencaoDaTrilha.swift`

```swift
public struct ArquivoDaTrilha: Hashable, Sendable {
    public let dia: String
    public let protocolo: Bool
    public let bytes: Int
}

public enum RetencaoDaTrilha {
    public static func dias(_ pedido: Int?) -> Int          // padrão 7, entre 1 e 30
    public static func maximoEmBytes(_ pedidoEmMB: Int?) -> Int   // padrão 500, entre 50 e 5.000 MB
    /// Os de dias fora do prazo e, enquanto a soma passar do máximo, os do dia mais antigo. Nunca os de `hoje`.
    public static func paraApagar(_ arquivos: [ArquivoDaTrilha], hoje: String, dias: Int, maximo: Int) -> [ArquivoDaTrilha]
}
```

Os dias são comparados como texto `AAAA-MM-DD`, que ordena como data. O prazo de `dias` conta hoje: com 7, ficam hoje e os 6 dias anteriores. Os arquivos da Trilha e do protocolo de um mesmo dia saem juntos.

#### `LeituraDaTrilha.swift`

```swift
public enum ChaveDoFio: Hashable, Sendable {
    case assunto(UUID), tarefa(String), plano(UUID), rotina(UUID), origem(OrigemNaTrilha)
    public init(_ rastro: Rastro)   // Assunto > tarefa > Plano > Rotina > Origem
}

public struct Fio: Hashable, Identifiable, Sendable {
    public let chave: ChaveDoFio
    public let origem: OrigemNaTrilha
    public var quantos: Int
    public var ultimo: Date
    /// O `campos["titulo"]` mais recente do Fio, quando algum Passo trouxe.
    public var titulo: String?
}

public struct FiltroDaTrilha: Hashable, Sendable {
    public var categorias: Set<CategoriaDoPasso> = []   // vazio: todas
    public var origens: Set<OrigemNaTrilha> = []        // vazio: todas
    public var soFalhas = false
    public var busca = ""          // sem caixa e sem acento, na Descrição, nos Campos e no Conteúdo
    public var fio: ChaveDoFio?
    public var tipo: String?       // começo do Tipo do Passo (Comando trilha)
    public var identificador: String?  // começo de um id do Rastro, com 8 ou mais caracteres (Comando trilha)
    public func aceita(_ passo: PassoDaTrilha) -> Bool
}

public enum Fios {
    /// Um Fio por chave, do que tem o Passo mais recente para o que tem o mais antigo.
    public static func agrupar(_ passos: [PassoDaTrilha]) -> [Fio]
}

public enum PaginaDaTrilha {
    public static let porPagina = 500
    /// Os `paginas × porPagina` últimos, na ordem do arquivo, e se sobrou algum antes.
    public static func mostrar(_ filtrados: [PassoDaTrilha], paginas: Int) -> (passos: ArraySlice<PassoDaTrilha>, temMais: Bool)
}

public enum TextoDoPasso {
    /// "14:03:22.118  tarefa  ferramenta.fim  Bash: npm test, concluída (12,3 s)"
    public static func linha(_ passo: PassoDaTrilha, fuso: TimeZone) -> String
    /// Campos e Conteúdo, recuados, para `--completa` e `ver`.
    public static func detalhe(_ passo: PassoDaTrilha) -> String
    public static func duracao(_ segundos: Double) -> String
}

/// O estado da Janela da Trilha, sem SwiftUI: o que ela mostra sai daqui, e os testes alcançam.
public struct VisaoDaTrilha: Hashable, Sendable {
    public enum Vazia: Hashable, Sendable { case diaSemPassos, filtrosEsconderam }
    public var dia: String
    public var filtro: FiltroDaTrilha
    public var paginas: Int
    public private(set) var todos: [PassoDaTrilha]
    public var fios: [Fio] { get }
    public var mostrados: ArraySlice<PassoDaTrilha> { get }
    public var temMais: Bool { get }
    public var vazia: Vazia? { get }
    public mutating func carregar(_ passos: [PassoDaTrilha], dia: String)
    /// Ao vivo: acrescenta no fim, só quando o dia é o mostrado.
    public mutating func receber(_ passo: PassoDaTrilha, hoje: String)
    public mutating func mostrarAnteriores()
}

/// Os argumentos do Comando trilha, já conferidos.
public enum PedidoDoComando: Hashable, Sendable {
    case seguir(FiltroDaTrilha, completa: Bool, protocolo: Bool)
    case ver(String, protocolo: Bool)
    case dias
    public enum Erro: Error, Hashable { case uso(String), identificadorCurto }
    public static func ler(_ argumentos: [String]) -> Result<PedidoDoComando, Erro>
}
```

#### `ColetorDoTurno.swift`

```swift
public struct ColetorDoTurno: Sendable {
    public enum Situacao: String, Codable, Sendable { case pendente, emAndamento, concluida, falhou, recusada }

    public enum Novidade: Hashable, Sendable {
        case texto(String)
        case pensamento(String)
        case ferramentaComecou(id: String, nome: String, nativa: Bool, tipo: String?, titulo: String?, entrada: String?)
        case ferramentaMudou(id: String, titulo: String?, entrada: String?, saida: String?, situacao: Situacao?, codigoDeSaida: Int?)
        case plano([String])
        case uso(usados: Int, tamanho: Int?)
        case aviso(String)
    }

    public init(rastro: Rastro, comeco: Date, comConteudo: Bool)
    /// Os Passos que esta novidade fecha, na ordem.
    public mutating func receber(_ novidade: Novidade, em: Date) -> [PassoDaTrilha]
    /// O texto e o pensamento que sobraram, as ferramentas sem fim (interrompida), um `adaptador.aviso` por tipo e o `modelo.fim`.
    public mutating func terminar(motivo: String?, falhou: Bool, em: Date) -> [PassoDaTrilha]
}
```

Regras:

- `.texto` e `.pensamento` só juntam. `ferramentaComecou` fecha antes o texto e o pensamento juntados (`modelo.pensamento` primeiro, depois `modelo.texto`), e então entrega o `ferramenta.inicio`.
- `ferramentaMudou` de um id que ainda não começou entrega o `ferramenta.inicio` na hora, com o que veio. Atualizações seguintes guardam o título, a entrada e a saída mais recentes. A primeira com situação `concluida`, `falhou` ou `recusada` entrega o `ferramenta.fim`; as outras daquele id são ignoradas.
- `.plano` entrega um `modelo.plano` na hora. `.uso` guarda o último. `.aviso(tipo)` só conta.
- Todo Passo leva o Rastro do Turno; os de ferramenta levam também `chamada = id`. Com `comConteudo` falso, o Coletor não guarda os textos (só os tamanhos), e os Passos saem sem Conteúdo.
- `modelo.fim` traz `motivo`, `caracteresDeTexto`, `caracteresDePensamento`, `ferramentas` (ids distintos), `contexto` e `tamanhoDoContexto` (do último `.uso`) e a duração desde `comeco`.

#### `CaminhoDaDecisao.swift`

```swift
public struct CaminhoDaDecisao: Hashable, Sendable {
    public enum Etapa: Hashable, Sendable {
        case politica(veredito: String, motivo: String?)
        case desconfianca(String)
        case semConversa                 // sessão que roda sozinha: só página passa
        case semAprovador
        case molde(aprovado: Bool)
        case endereco(liberado: Bool)
        case revisor(seguro: Bool, motivo: String?)
        case revisorFalhou(String)
        case pedido(resposta: String)
        case cancelado
    }
    public private(set) var etapas: [Etapa] = []
    public mutating func passar(_ etapa: Etapa)
    /// "política: revisar (comando novo) › revisor: perguntar (…) › você: aprovado"
    public var texto: String
}
```

#### `Assuntos.swift` (muda)

`Assuntos.motivo(_ destino:, em:, agora:, tempoParaNovo:) -> MotivoDoAssunto` ao lado do `destino` que já existe, com `MotivoDoAssunto` = `escolhido`, `novoAssunto`, `atual` ou `novoPeloTempo`. As duas funções usam a mesma conta, e a propriedade 12 confere que andam juntas.

### Aplicacao

#### `Trilha.swift`

```swift
public protocol Anotador: Sendable {
    /// Volta na hora e nunca lança.
    func anotar(_ passo: PassoDaTrilha)
    /// Verdadeiro só quando o Conteúdo vai ser gravado.
    var querConteudo: Bool { get }
    /// Verdadeiro só com `trilha.protocolo` e o Nível Completa.
    var querProtocolo: Bool { get }
}

public enum ContextoDaTrilha {
    @TaskLocal public static var rastro: Rastro?
    /// O Rastro do trabalho atual, ou um novo com a Origem dada.
    public static func atual(ou origem: OrigemNaTrilha = .app) -> Rastro
}

extension Anotador {
    /// Monta o Passo com o Rastro do trabalho atual. `conteudo` só roda quando `querConteudo`.
    public func anotar(
        _ tipo: TipoDePasso, _ descricao: String, campos: [String: String] = [:], duracao: Double? = nil,
        falhou: Bool = false, rastro: Rastro? = nil, conteudo: () -> [String: String] = { [:] }
    )
    public func decidir(
        _ ponto: PontoDeDecisao, _ descricao: String, resultado: String, motivo: String? = nil,
        campos: [String: String] = [:], falhou: Bool = false, conteudo: () -> [String: String] = { [:] }
    )
}

public struct AjustesDaTrilha: Hashable, Sendable {
    public var nivel: NivelDaTrilha = .resumo
    public var dias = 7
    public var maximoEmBytes = 500 * 1_048_576
    public var protocolo = false
}

public struct SituacaoDaTrilha: Hashable, Sendable {
    public var falha: String?
    public var perdidos: Int
}

public protocol ArquivosDaTrilha: Sendable {
    func acrescentar(_ linha: Data, dia: String, protocolo: Bool) throws
    func arquivos() throws -> [ArquivoDaTrilha]
    func linhas(dia: String, protocolo: Bool) throws -> [Data]
    /// Reescreve de uma vez, ou não mexe. Devolve quantas linhas saíram.
    @discardableResult func reescrever(dia: String, protocolo: Bool, ficando: (Data) -> Bool) throws -> Int
    func apagar(_ arquivos: [ArquivoDaTrilha]) throws
}

public final class Trilha: Anotador {
    public init(arquivos: any ArquivosDaTrilha, ajustes: AjustesDaTrilha,
                agora: @escaping @Sendable () -> Date = { .now },
                fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
                limiteDaFila: Int = 10_000)
    public func anotar(_ passo: PassoDaTrilha)
    public var querConteudo: Bool { get }
    public var querProtocolo: Bool { get }
    public func mudar(_ ajustes: AjustesDaTrilha)
    public var situacao: SituacaoDaTrilha { get }
    /// Os Passos depois de gravados, já limpos, para a Janela da Trilha. Um fluxo por quem pede.
    public func novidades() -> AsyncStream<PassoDaTrilha>
    public func apagar(conversa: UUID) async throws
    public func apagarTudo() async throws
    /// Espera a fila esvaziar até o prazo.
    public func encerrar(prazo: Duration) async
}
```

Por dentro:

- O estado que `anotar` lê (ajustes, dia cheio, Assuntos apagados, corte do apagar tudo, falha) fica num `Mutex`; a ordem de chegada e a conta da fila, em `Atomic<Int>`. `anotar` devolve na hora: confere o Nível e `querProtocolo` para Passos `protocolo`, tira o Conteúdo quando não é Completa, descarta Passos de um Assunto apagado, completa o Rastro vazio com `ContextoDaTrilha.atual()`, numera, e põe na fila se ela tem menos de `limiteDaFila` Passos esperando. Senão, soma um aos perdidos.
- A fila é um `AsyncStream<Pedido>` sem limite próprio (o limite dos Passos é a conta acima, para os pedidos de apagar nunca se perderem), com `Pedido` = `.passo`, `.apagarConversa(UUID, CheckedContinuation)`, `.apagarTudo(corte: Int, CheckedContinuation)` e `.encerrar(CheckedContinuation)`. Uma tarefa consome a fila e chama o `Gravador`.
- `actor Gravador` guarda o dia atual e os bytes gravados desde a última limpeza. Para cada Passo: descarta se a ordem é menor que o corte de um apagar tudo; grava antes um `trilha.perdas` se há perdidos; aplica `LimpezaDaTrilha.preparar`; tira o Conteúdo se o dia encheu; codifica; acrescenta no arquivo do dia (ou do protocolo); avisa as `novidades` (menos os de protocolo); e, quando o dia vira ou passam 10 MB, limpa pela `RetencaoDaTrilha`. Se os arquivos de hoje passam do máximo, marca o dia como cheio no `Mutex` e grava o `trilha.cheia`.
- `apagar(conversa:)` marca o Assunto como apagado no `Mutex` (daí em diante `anotar` o descarta) e põe o pedido na fila. O `Gravador` junta as Sessões desse Assunto pelos Passos com `rastro.conversa`, reescreve cada dia sem as linhas do Assunto e cada dia do protocolo sem as linhas dessas Sessões.
- `apagarTudo()` guarda como corte a ordem atual, põe o pedido na fila, e o `Gravador` apaga todos os arquivos e grava o `trilha.apagada`.
- Uma falha de disco vira `situacao.falha`, e o Passo seguinte é tentado de novo. A falha nunca chega a quem chamou `anotar`.

#### `DecoradoresDaTrilha.swift`

```swift
public struct TriadorNaTrilha: Triador          // modelo.chamada, motor apple, uso triagem
public struct AprendizNaTrilha: Aprendiz        // modelo.chamada, motor apple, uso aprendiz
public struct OlhoNaTrilha: OlhoDaTela          // trabalho.fim, Origem tela, só app, pacote, atividade, travada, recusada
public struct AprovadorNaTrilha: Aprovador      // pessoa.pedido antes, pessoa.resposta depois, com a espera
```

Cada um repassa a chamada à base sem mudar nada e relança o mesmo erro. O `OlhoNaTrilha` só grava quando o Olho chamou o modelo (`leitura`, `recusada` ou erro); `igual` não gera Passo. Ele nunca lê `JanelaDaFrente.titulo`, `LeituraDaTela.assunto` nem `LeituraDaTela.resumo`, e não monta Conteúdo, em Nível nenhum.

#### Mudanças nos componentes

Todos recebem `anotador: (any Anotador)? = nil` no `init`. Onde a tabela diz "Rastro", o componente envolve o trabalho em `ContextoDaTrilha.$rastro.withValue(_:)`.

| Componente                  | Rastro                                                                                           | Passos                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| --------------------------- | ------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Agente`                    | `trabalhar`: Origem tarefa, `tarefa = evento.id`                                                 | `decidir` devolve a Triagem e a trava; `decisao triagem` em `captar`; `decisao fila` no fim de `ciclo` quando `proximo()` parou com fila; `trabalho.inicio` e `trabalho.fim` em `trabalhar`; `decisao autonomia` em `resolver`, com o veredito, as aprovações de `estado.confianca`, a resposta e o `Bool` devolvido; `decisao publicacao` em `concluir`; `decisao controle` em `pedir`, `retirar`, `pausar`, `retomar` e `desfazer`                                                                                                                                                                     |
| `Porteiro`                  | herda                                                                                            | um `CaminhoDaDecisao` por ação em `autorizar([Acao]…)`, gravado num `defer` com o `Bool` final; `grupo` (UUID) quando são várias ações; `decisao rotinaPedida` em `duvida`; `decisao chrome` em `passarControle`                                                                                                                                                                                                                                                                                                                                                                                         |
| `Roteador`                  | herda                                                                                            | `decisao roteador` em `escolher`, com candidatos, parecer ou falha do Decisor, faixa, corte e motivo (`escolha do Decisor`, `confiança abaixo do corte`, `sem Decisor`); falha quando não há candidato                                                                                                                                                                                                                                                                                                                                                                                                   |
| `Equipe`                    | cada Subagente: Origem subagente, `quem = rotulo`, mesma tarefa                                  | `decisao equipe` em `despachar`; `trabalho.inicio` e `trabalho.fim` por Subagente                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `Atendente`                 | `enviar`: Origem conversa, `conversa = id`, `turno = UUID()`; ações com Assunto: Origem conversa | `pessoa.mensagem`; `decisao contexto` ao abrir a Sessão; `decisao teto` na troca; `decisao reabertura` em `responder` depois de `SessaoPerdida`; `decisao marca` quando o Assunto vira pessoal ou suspeito; `pessoa.acao` em `confirmar`, `descartar`, `confirmarRotina`, `descartarRotina`, `editarCartaoDeRotina`, `confirmarPlano`, `descartarPlano`, `confirmarDelegacao`, `descartarDelegacao`, `resolverDivergencia`, `desfazer`, `desfazerRotina`, `desfazerPendencia`, `desfazerHipotese`, `confirmarHipotese`, `refutarHipotese`, `manterHipoteseAberta`; `pessoa.acao` sem Assunto em `apagar` |
| `Iniciativa`                | cada Momento e a Chamada livre: Origem iniciativa                                                | `decisao iniciativa` em `passar`; `trabalho.fim` por Momento; `pessoa.acao` em `dispensar` e `avaliar`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `Agendador`                 | `executar`: Origem rotina, `rotina = id`; `verificar`: Origem acompanhamento                     | `decisao rotina` com `espera` ou "roda agora"; `trabalho.fim` com o `Desfecho`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `Acompanhador`              | herda                                                                                            | `trabalho.fim` em `verificar`, com o `ResultadoDaVerificacao`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `Curador` e `Curadoria`     | `montar`: Origem feed                                                                            | `decisao feed` em `publicarNoFeed`; `trabalho.fim` no fim de `montar`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `Mural`                     | herda                                                                                            | `pessoa.acao` em `reagir`, `tirarReacao`, `abriu` e `ligarConversa`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `Delegador`                 | `executar`: Origem delegação; cada Sessão com `quem` Pesquisador ou Conferente                   | `trabalho.fim` com o escopo efetivo, conferido e Divergências                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `Condutor`                  | `verificar` e `avancar`: Origem plano, `plano = id`                                              | `decisao etapa` com o veredito por critério; `decisao entrega`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `Consolidador`, `Lapidador` | `rodar`: Origem consolidador ou lapidador                                                        | `trabalho.fim` com o resultado da passada                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `Vigia`                     | `conferir`: Origem vigia                                                                         | `trabalho.fim` com o `BalancoDoVigia`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `Indexador`                 | `indexar`: Origem índice                                                                         | `trabalho.fim` com o `Balanco`, sem textos                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `Navegador`                 | herda                                                                                            | `decisao navegador` em `abrir` (segredo no endereço ou `autorizar` recusou); `decisao inspecao` em `entregar`, com a chance e a suspeita                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `GuardaDeLicoes`            | herda                                                                                            | `decisao guarda` quando `avaliar` devolve uma orientação                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `FilaDeAprovacoes`          | —                                                                                                | sem mudança: o `AprovadorNaTrilha` a envolve no Painel                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |

### Infra

#### `Local/TrilhaEmArquivo.swift` e `Local/LeitorDaTrilha.swift`

```swift
public struct TrilhaEmArquivo: ArquivosDaTrilha {
    public init(pasta: URL)   // Configuracao.pasta/trilha
}

public struct LeitorDaTrilha: Sendable {
    public struct Lida: Hashable, Sendable { public let passo: PassoDaTrilha; public let linha: Data }
    public init(pasta: URL)
    public func dias() throws -> [(dia: String, bytes: Int, bytesDoProtocolo: Int)]
    public func ler(dia: String, protocolo: Bool = false) throws -> [Lida]
    /// Lê o que foi acrescentado desde `posicao` e passa para o arquivo do dia seguinte quando o dia vira.
    public func seguir(desde dia: String, posicao: UInt64, fuso: TimeZone, intervalo: Duration) -> AsyncStream<Lida>
}
```

- `acrescentar` abre com `open(O_WRONLY | O_CREAT | O_APPEND, 0o600)` e cria a pasta com 0700, como o `ArquivoSoSeu`. Se o arquivo já existia com outra permissão, aplica `fchmod(0o600)`.
- O descritor do dia fica aberto entre um Passo e outro. Antes de cada escrita, `fstat` confere `st_nlink`; com zero (o arquivo foi apagado por fora), fecha e abre de novo, recriando.
- Na primeira escrita num arquivo que já existe, lê o último byte; se não é `\n`, escreve um `\n` antes, para não juntar o Passo à linha incompleta.
- `reescrever` lê as linhas, filtra e grava pelo `ArquivoSoSeu` (temporário e `rename`), que deixa o original intacto se algo falha.
- O `LeitorDaTrilha` só abre arquivos para leitura e ignora a última linha quando ela não termina em `\n`.

#### `ACP/ConexaoJSONRPC.swift`

- Novo parâmetro `escuta: (@Sendable (_ sentido: SentidoNoProtocolo, _ linha: Data, _ mensagem: JSON?) -> Void)?`, chamado em `enviar` (`saiu`) e em `receber` (`chegou`, com `mensagem` nula quando a linha não é JSON).
- Novos parâmetros `rotulo: String` e `anotador: (any Anotador)?`: depois de `processo.run()`, entrega `app.processo` com o rótulo, o executável e o `processIdentifier`; no `terminationHandler`, outro `app.processo` com `terminationStatus`, `terminationReason == .uncaughtSignal` e o tempo aberto. Nunca o ambiente.
- A tarefa que lê a saída do processo roda dentro de `ContextoDaTrilha.$rastro.withValue(nil)`.

#### `ACP/MotorACP.swift`

- `Ajustes` ganha `anotador` e `rotulo` (`conversas`, `tarefas`, `assistente`, `personalidade`), postos pela `Configuracao` ao lado do nome do `.log`.
- `Sessao` ganha `rastro: Rastro` (o `ContextoDaTrilha.atual()` de quem abriu, com `sessao` e `motor = "claude"`), `coletor: ColetorDoTurno?`, `abertaEm` e `turnos`.
- `abrirSessao` entrega `sessao.aberta` com as opções montadas por `opcoes(_:)`: modelo, esforço, `tools`, as Ferramentas do App da Sessão, se o sandbox está ligado, os domínios e `persistSession`; no Conteúdo, o `systemPrompt` quando há.
- `enviar` dá à Sessão o Turno de `ContextoDaTrilha.rastro?.turno` ou um novo, cria o `ColetorDoTurno`, entrega `modelo.pedido` e, ao voltar, entrega o `terminar` do Coletor com o `stopReason`. Um `ErroRPC` vira `modelo.falha` com o código, a mensagem e o `ErroDoMotor` traduzido.
- `anotar(_:_:)` traduz cada `session/update` por uma função pura e testável, `static func novidades(de update: JSON) -> [ColetorDoTurno.Novidade]`: `agent_message_chunk` vira `.texto`; `agent_thought_chunk`, `.pensamento`; `tool_call`, `.ferramentaComecou` (nome curto de `_meta.claudeCode.toolName`, `nativa` quando não começa por `mcp__`, `kind`, `title` e `rawInput` em JSON), seguido de `.ferramentaMudou` se já vem com situação final; `tool_call_update`, `.ferramentaMudou` (o texto dos blocos de `content`, ou `rawOutput` em JSON); `plan` e `plan_update`, `.plano`; `usage_update`, `.uso`; qualquer outro tipo, `.aviso(tipo)`. Fora de um Turno, um aviso vira na hora um `adaptador.aviso` com quantas vezes = 1.
- `atender` mede o tempo e entrega `ferramenta.permissao` para `session/request_permission`, com `toolCallId`, a ferramenta, `Acao.descricao`, quem decidiu (`app`, `sessao` ou `ninguem`) e a resposta (`allow_once`, `reject_once` ou `cancelled`, com as opções que vieram). A chamada a `sessao.autorizar` roda dentro de `ContextoDaTrilha.$rastro.withValue(sessao.rastro com chamada = toolCallId)`. Para `mcp/message`, acha a Sessão pelo servidor e chama `servidor.responder` com o Rastro dela; a `chamada` é a mais antiga ferramenta do App em andamento com o mesmo nome, quando há.
- `conferirConta` e `conferirUso`, quando lançam, entregam `decisao cota` antes.
- `fechar` e `executar` (no fim) entregam `sessao.fechada`. O `aoEncerrar` da conexão entrega `sessao.perdida` para as Sessões que estavam abertas.
- Com `anotador?.querProtocolo`, a conexão recebe uma `escuta` que entrega Passos `protocolo` com `processo`, `sentido`, `metodo`, `id`, `json` (`sim` ou `texto solto`) e a linha no Conteúdo. A Sessão sai de `params.sessionId` ou, em `mcp/message`, de um mapa servidor → Sessão num `Mutex`, atualizado em `abrir` e `esquecer`.

#### `Codex/MotorCodex.swift`

O mesmo desenho, com `Ajustes.anotador` e o rótulo `codex`: `turn/start` entrega `modelo.pedido` com o uso (`pesquisa` em `pesquisar`, `subagente` em `executar`), o modelo e o perfil do sandbox; `item/started` e `item/completed` de `commandExecution` (comando, `aggregatedOutput`, `exitCode`), `fileChange` (caminhos e mudanças) e `webSearch` (consulta e resultados) viram novidades de ferramenta; `item/completed` de `agentMessage` vira `.texto`, e de `reasoning`, `.pensamento`; `turn/completed` chama `terminar`, com falha quando a situação não é `completed`; os dois `requestApproval` entregam `ferramenta.permissao`. O uso de tokens entra quando o Codex manda.

#### `Gemini/ClienteGemini.swift`

`ClienteGemini` ganha `anotador` e `decidir(_ corpo: JSON, uso: String)`. Entrega `modelo.chamada` com `motor = "gemini"`, o uso, o modelo do corpo, a situação HTTP e a duração; no Conteúdo, o corpo do pedido e o da resposta. A falha (`ErroGemini`) entrega o mesmo Passo com `falhou`, o motivo e o corpo do pedido. Nunca o `URLRequest` nem os cabeçalhos. O `RevisorGemini` passa o uso pelo tipo da `Revisao` (`acao`, `rotina`, `site`, `botao`) e `inspecao` em `inspecionar`; o `DecisorGemini`, `decisor`.

#### `GitHub/ClienteGitHub.swift` e `GitHub/OficinaGit.swift`

- `ClienteGitHub.chamar` entrega `externo.github` com o método, o caminho (sem a raiz), a situação, `cache` (`sim` para 304), `X-RateLimit-Remaining` e a duração. Com método diferente de `GET` e `querConteudo`, o corpo do pedido vai no Conteúdo. O corpo da resposta nunca, inclusive o de `dadosLimitados`.
- `OficinaGit.rodar` entrega `externo.git` com o subcomando, os argumentos e o código de saída. Os argumentos passam por um filtro que troca valores de `-c http.*.extraheader=…` e qualquer URL com usuário e senha por `[segredo]`, e a Ocultação de segredos cuida do resto. Na falha, a saída de erro vai no Conteúdo. O ambiente, onde fica o token, nunca.

#### `Web/LeitorHTTP.swift` e `Google/ClienteMCPGmail.swift`

- `LeitorHTTP.buscar` entrega `externo.pagina` com o endereço pedido, o final, quantos redirecionamentos, a situação, o `Content-Type`, os bytes e a duração. Sem corpo.
- `ClienteMCPGmail.pedir` entrega `externo.gmail` com a conta, o método da ferramenta, quantas conversas ou mensagens vieram, a situação e a duração. Sem a consulta e sem nada dos e-mails.

#### `Configuracao.swift`

```swift
public struct AjustesDaTrilhaNoArquivo: Codable, Sendable {
    public var nivel: String?
    public var dias: Int?
    public var maximoEmMB: Int?
    public var protocolo: Bool?
}
public var trilha: AjustesDaTrilhaNoArquivo?
/// Com o aviso quando `nivel` não é um Nível da Trilha.
public var ajustesDaTrilha: (ajustes: AjustesDaTrilha, aviso: String?) { get }
public static func guardar(nivelDaTrilha: NivelDaTrilha) throws
public var anotador: (any Anotador)?
public static var pastaDaTrilha: URL { pasta.appendingPathComponent("trilha") }
```

`trilha` entra nas `CodingKeys` e no `init(from:)` da extensão `Decodable`; `anotador` fica fora da decodificação. `nivel` é lido como texto, para um valor errado não estragar o `config.json` inteiro. `guardar(nivelDaTrilha:)` usa o `mudar` que já existe, que só mexe no campo pedido. As fábricas (`motor`, `motorDoChat`, `motorDoAssistente`, `motorDaPersonalidade`, `motorCodex`, `github`, `oficina`, `revisor`, `decisor`, `navegador`, `piloto`, `acessoAoMac`, `agendador`) passam `anotador` adiante. `comMotorAvulso` envolve a operação no Rastro de Origem avulso.

### App

- **`Painel`**: cria a `Trilha` no `init`, com `TrilhaEmArquivo(pasta: Configuracao.pastaDaTrilha)` e os ajustes de `Configuracao.carregar()` (os de fábrica se o arquivo tem erro), e a mantém entre as montagens, como o Atendente. Entrega `app.abriu` (versão de `CFBundleShortVersionString`, `ProcessInfo.operatingSystemVersionString`, Nível). Em `ligar()`, aplica `trilha.mudar(configuracao.ajustesDaTrilha.ajustes)`, põe `configuracao.anotador = trilha`, envolve o Triador, o Aprendiz, o Olho e a Fila de aprovações nos decoradores, passa o anotador aos componentes e entrega `app.montagem`. Em `sair()`, entrega `app.fechou` e espera `trilha.encerrar(prazo: .seconds(2))` antes de `terminate`. Quando `erro` ganha um texto, entrega `app.falha`. `apagar(_ assunto:)` chama `atendente.apagar` e depois `trilha.apagar(conversa:)`. Expõe `nivelDaTrilha` (get e set, que grava no `config.json` e chama `mudar`), `situacaoDaTrilha` (falha, perdidos, aviso do `config.json`, prazo, limite e espaço ocupado pelo `LeitorDaTrilha.dias()`), `apagarTrilha()` e `pedidoDaTrilha: (dia: String, fio: ChaveDoFio)?` para Ver na Trilha.
- **`AjustesView` › `GeralView`**: seção Trilha com o `Picker` do Nível (Desligada, Resumo, Completa) e a explicação de cada um; "Guarda N dias, até M MB. Ocupa X MB."; os botões Abrir a Trilha, Mostrar no Finder e Apagar a Trilha… (com `confirmationDialog`); a falha, os perdidos e o aviso do `config.json`, quando há.
- **`TrilhaView` e `ModeloDaTrilha`**: `NavigationSplitView` com a barra lateral de Fios (Tudo primeiro), a lista e o detalhe. O `ModeloDaTrilha` (`@Observable`, `@MainActor`) guarda uma `VisaoDaTrilha`, carrega o dia pelo `LeitorDaTrilha` numa tarefa fora da `MainActor` e, com o dia de hoje, passa cada Passo de `trilha.novidades()` a `VisaoDaTrilha.receber`. Toda regra do que aparece fica na `VisaoDaTrilha`; o `ModeloDaTrilha` só liga a interface a ela. A barra de ferramentas tem o dia, as Categorias, as Origens, Só falhas, a busca (`.searchable`) e Apagar a Trilha…. O detalhe mostra o Tipo, a data com milissegundos, a duração, o Rastro (cada id com botão de copiar), os Campos e cada texto do Conteúdo num `Text` de largura fixa com `.textSelection(.enabled)`, mais Copiar como JSON (`NSPasteboard` com a linha). Os avisos de Nível ficam no topo da lista. O título do Fio de um Assunto vem de `conversas` no Painel; os de tarefa, Plano e Rotina, de `campos["titulo"]`.
- **`AgenteProativoApp` e `Janelas`**: `Window("Trilha", id: Janela.trilha)` com `NoDock()`; em `Comandos`, `CommandGroup(before: .windowList)` com o botão Trilha e `.keyboardShortcut("t", modifiers: [.command, .option])`.
- **`ConversarView`**: Ver na Trilha no menu do cabeçalho de cada Assunto, que põe `pedidoDaTrilha` (dia da última mensagem e `.assunto(id)`) e abre a janela.
- **`Conversas`**: `enviar()` entrega `decisao assunto` com `Assuntos.motivo`; `parar()` entrega `pessoa.acao` de interrupção com o Assunto.
- **`Avisos`**: `notificar` e `enviar(titulo:texto:)` entregam `pessoa.notificacao`.

### Comando trilha

`Package.swift` ganha `.executableTarget(name: "trilha", dependencies: ["Dominio", "Infra"], path: "Sources/Trilha")`, e `scripts/trilha.sh` roda `swift run --quiet trilha "$@"` com o `_xcode.sh`, como o `diagnostico.sh`.

```
uso: scripts/trilha.sh seguir [--origem ORIGEM] [--tipo PREFIXO] [--falhas] [--completa] [--protocolo]
     scripts/trilha.sh ver IDENTIFICADOR [--protocolo]
     scripts/trilha.sh dias
```

- Os argumentos passam por `PedidoDoComando.ler`, no Domínio; o `main.swift` só executa o pedido.
- `seguir`: mostra os últimos 20 Passos de hoje que passam no filtro e segue com `LeitorDaTrilha.seguir`, a cada 500 ms. Ctrl-C encerra.
- `ver`: com 8 caracteres ou mais, lê todos os dias guardados e mostra, em ordem, `TextoDoPasso.linha` e `TextoDoPasso.detalhe` de cada Passo com `FiltroDaTrilha.identificador`.
- `dias`: cada dia com os bytes da Trilha, os do protocolo e quantos Passos.
- Saídas: 0 quando deu certo; 1 quando a pasta `trilha` não existe; 2 para comando, opção ou identificador inválido, com o uso. A pasta é `Configuracao.pastaDaTrilha`, que respeita `AGENTE_PASTA`.

## Data Models

### Uma linha da Trilha

```json
{
	"campos": { "nativa": "sim", "nome": "Bash", "situacao": "concluida" },
	"categoria": "ferramenta",
	"conteudo": { "entrada": "{\"command\":\"npm test\"}", "saida": "…" },
	"cortados": { "saida": 18234 },
	"descricao": "Bash: npm test, concluída (12,3 s)",
	"duracao": 12.31,
	"falhou": false,
	"id": "5C1E…",
	"ordem": 1842,
	"quando": "2026-12-30T17:03:22.118Z",
	"rastro": {
		"chamada": "toolu_01A",
		"motor": "claude",
		"origem": "tarefa",
		"sessao": "9f2…",
		"tarefa": "dono/repo#ci-123",
		"turno": "A77…"
	},
	"tipo": "ferramenta.fim"
}
```

Chaves vazias ou nulas ficam de fora da linha. No Nível Resumo, `conteudo` não aparece.

### O bloco `trilha` do `config.json`

```json
"trilha": { "nivel": "completa", "dias": 7, "maximoEmMB": 500, "protocolo": false }
```

### Pastas

```
~/Library/Application Support/AgenteProativo/
  trilha/                      0700
    2026-12-30.jsonl           0600
    protocolo/                 0700
      2026-12-30.jsonl         0600
```

### Tipos do Passo e quem entrega

| Tipo                                                                               | Categoria                        | Quem entrega                                                                                                                       |
| ---------------------------------------------------------------------------------- | -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `sessao.aberta`, `sessao.fechada`, `sessao.perdida`                                | Modelos                          | Motor do Claude                                                                                                                    |
| `modelo.pedido`, `modelo.texto`, `modelo.pensamento`, `modelo.fim`, `modelo.falha` | Modelos                          | Motor do Claude, Motor do Codex                                                                                                    |
| `modelo.plano`, `adaptador.aviso`                                                  | Modelos                          | Motor do Claude                                                                                                                    |
| `modelo.chamada`                                                                   | Modelos                          | Cliente do Gemini, `TriadorNaTrilha`, `AprendizNaTrilha`                                                                           |
| `ferramenta.inicio`, `ferramenta.fim`, `ferramenta.permissao`                      | Ferramentas                      | Motor do Claude, Motor do Codex                                                                                                    |
| `decisao`                                                                          | Decisões                         | os componentes da tabela de Pontos de decisão                                                                                      |
| `trabalho.inicio`, `trabalho.fim`                                                  | Trabalho                         | Agente, Equipe, Iniciativa, Agendador, Acompanhador, Curador, Delegador, Consolidador, Lapidador, Vigia, Indexador, `OlhoNaTrilha` |
| `pessoa.mensagem`, `pessoa.acao`                                                   | Pessoa                           | Atendente, Conversas, Iniciativa, Mural                                                                                            |
| `pessoa.pedido`, `pessoa.resposta`                                                 | Pessoa                           | `AprovadorNaTrilha`                                                                                                                |
| `pessoa.notificacao`                                                               | Pessoa                           | Avisos                                                                                                                             |
| `externo.pagina`, `externo.github`, `externo.git`, `externo.gmail`                 | Internet e GitHub                | `LeitorHTTP`, `ClienteGitHub`, `OficinaGit`, `ClienteMCPGmail`                                                                     |
| `app.abriu`, `app.montagem`, `app.fechou`, `app.falha`                             | App                              | Painel                                                                                                                             |
| `app.processo`                                                                     | App                              | `ConexaoJSONRPC`                                                                                                                   |
| `trilha.perdas`, `trilha.cheia`, `trilha.apagada`                                  | App                              | Trilha                                                                                                                             |
| `protocolo`                                                                        | App (só no arquivo do protocolo) | `MotorACP`, `MotorCodex`                                                                                                           |

### Pontos de decisão

| Ponto                    | Componente       | Campos principais                                                                                |
| ------------------------ | ---------------- | ------------------------------------------------------------------------------------------------ |
| `triagem`                | Agente           | `repositorio`, `tipoDoEvento`, `titulo`, `assunto`, `resultado`, `motivo`, `trava`               |
| `fila`                   | Agente           | `esperando`, `motivo`, `ate`                                                                     |
| `autonomia`              | Agente           | `acao`, `veredito`, `motivo`, `aprovacoes`, `resposta`, `resultado`                              |
| `publicacao`             | Agente           | `arquivos`, `veredito`, `pr`, `endereco`                                                         |
| `controle`               | Agente           | `pedido`, `efeito`                                                                               |
| `porteiro`               | Porteiro         | `acao`, `caminho`, `resultado`, `grupo`                                                          |
| `rotinaPedida`, `chrome` | Porteiro         | `resultado`, `motivo`, `site`, `resposta`                                                        |
| `roteador`               | Roteador         | `papel`, `subtarefa`, `candidatos`, `parecer`, `confianca`, `dificuldade`, `escolhido`, `motivo` |
| `equipe`                 | Equipe           | `aceitas`, `recusadas`                                                                           |
| `assunto`                | Conversas        | `resultado` (o Assunto), `motivo`                                                                |
| `contexto`               | Atendente        | `capacidades`, `instrucoes`, `retomada`, `indice`, `recados`                                     |
| `teto`                   | Atendente        | `usado`, `inicial`, `teto`, `respostas`                                                          |
| `reabertura`, `marca`    | Atendente        | `motivo`, `marca`, `ferramenta`                                                                  |
| `iniciativa`             | Iniciativa       | um campo por Momento e `livre`, com `rodou` ou o motivo                                          |
| `rotina`                 | Agendador        | `titulo`, `resultado`, `motivo`                                                                  |
| `feed`                   | Curadoria        | `titulo`, `endereco`, `resultado`, `motivo`                                                      |
| `etapa`, `entrega`       | Condutor         | `plano`, `etapa`, `criterios`, `veredito`, `repositorio`                                         |
| `navegador`, `inspecao`  | Navegador        | `endereco`, `trava`, `liberado`, `chance`, `suspeita`                                            |
| `guarda`                 | Guarda de lições | `ferramenta`, `licao`, `modo`                                                                    |
| `cota`                   | Motor do Claude  | `motivo`, `ate`                                                                                  |

Todo `decisao` tem `ponto` e `resultado` nos Campos, para o `jq` filtrar por `.campos.ponto`.

## Correctness Properties

_Uma propriedade é uma característica ou um comportamento que deve valer em todas as execuções válidas de um sistema: uma afirmação formal sobre o que o sistema deve fazer. Propriedades fazem a ponte entre a especificação legível e as garantias de correção verificáveis por máquina._

### Property 1: O Nível manda no que é gravado

_Para qualquer_ sequência de Passos gerados (de todos os Tipos, com e sem Conteúdo, inclusive `protocolo`) entregue a uma Trilha com arquivo em memória, intercalada com mudanças de Nível e de `protocolo`, cada Passo gravado segue o Nível em vigor quando foi recebido: nenhum é gravado com Desligada; com Resumo, o gravado tem Conteúdo vazio e o resto igual ao Passo limpo; com Completa, o Conteúdo é o do Passo limpo; e um Passo `protocolo` só é gravado com `protocolo` ligado e Nível Completa.

**Validates: Requirements 2.2, 2.3, 2.4, 2.7, 22.2**

### Property 2: Nenhum segredo de formato conhecido chega ao arquivo

_Para qualquer_ Passo cuja Descrição, Campos e textos do Conteúdo levam segredos gerados de formato conhecido (tokens do GitHub, chaves `sk-`, `AKIA`, `AIza`, cabeçalho `Bearer`, endereço com usuário e senha, linhas de `.env` e chave privada em PEM, inclusive cortada), soltos no meio de texto qualquer e perto dos limites de corte, o Passo limpo, com os limites comuns e com os do protocolo, não contém nenhum desses segredos em campo algum.

**Validates: Requirements 3.1, 22.4**

### Property 3: O corte cabe e conta o que tirou

_Para qualquer_ Passo com Descrição, Campos e textos do Conteúdo de tamanhos gerados (de vazio a 5× os limites, com quebras de linha, espaços repetidos e caracteres de vários escalares), o Passo limpo tem a Descrição numa linha com até 300 caracteres, cada Campo com até 2.000, cada texto do Conteúdo com até 100.000 (1.000.000 no `protocolo`); cada texto gravado é igual ao do modelo de referência (o começo, até o limite, do texto ocultado após o pré-corte em 4× o limite); `cortados` tem uma entrada para um campo se e só se algo dele ficou de fora; e o número é o do modelo de referência.

**Validates: Requirements 3.4, 3.5, 3.6, 3.7, 22.5**

### Property 4: A linha vai e volta igual

_Para qualquer_ Passo limpo gerado (de todos os Tipos, com `quando` em milissegundos e textos com aspas, barras, quebras de linha, emoji e caracteres de controle), a linha codificada termina com um único `\n` e não tem outro; decodificá-la devolve o mesmo Passo; codificar de novo o Passo decodificado dá os mesmos bytes; e o dia do arquivo é o dia de `quando` no fuso dado, para fusos gerados.

**Validates: Requirements 1.1, 1.2**

### Property 5: A ordem é a de chegada, e nada some sem ser contado

_Para qualquer_ sequência de Passos entregues por uma tarefa a uma Trilha com arquivo em memória que pode ser travado, com limite de fila gerado: a ordem dos Passos gravados é estritamente crescente e segue a ordem de entrega; gravados mais deixados de fora é igual a entregues (sem contar os `trilha.perdas`); e cada `trilha.perdas` informa exatamente quantos ficaram de fora desde a gravação anterior e vem logo antes do primeiro Passo gravado depois deles.

**Validates: Requirements 1.5, 1.10, 1.11, 1.12**

### Property 6: A limpeza respeita prazo, limite e hoje

_Para qualquer_ lista de arquivos da Trilha e do protocolo (dias e bytes gerados), hoje, prazo e limite, `paraApagar` nunca escolhe um arquivo de hoje; escolhe todo arquivo de dia fora do prazo; depois de apagar, a soma cabe no limite ou só sobram arquivos de hoje; todo dia apagado por limite é mais antigo que todo dia que ficou, menos hoje; nenhum dia dentro do prazo é apagado quando a soma já cabe; e os dois arquivos de um mesmo dia saem juntos.

**Validates: Requirements 4.5, 4.6, 4.7**

### Property 7: Apagar um Assunto não deixa rastro e não mexe no resto

_Para qualquer_ sequência de Passos de vários Assuntos, com Sessões e linhas de protocolo dessas Sessões, e qualquer Assunto X apagado num ponto gerado (com Passos de X ainda na fila e outros chegando depois): nenhuma linha de nenhum arquivo tem X no Rastro; nenhuma linha do protocolo tem uma Sessão de X; as outras linhas continuam todas, na mesma ordem; e nenhum Passo de X entregue depois do pedido é gravado.

**Validates: Requirements 5.3, 5.4, 5.5**

### Property 8: O Coletor conserva o texto e pareia as ferramentas

_Para qualquer_ sequência gerada de Novidades do turno (pedaços de texto e de pensamento, começos de ferramenta, várias atualizações por chamada com entradas parciais, situações finais repetidas, atualizações de ids que não começaram, planos, usos e avisos de tipos variados) seguida do fim do Turno: juntar, em ordem, o Conteúdo dos `modelo.texto` dá a junção dos pedaços de texto, e o dos `modelo.pensamento`, a dos pedaços de pensamento; nenhum pedaço chegado antes de um `ferramenta.inicio` sai depois dele; cada id gera exatamente um `ferramenta.inicio`, antes de exatamente um `ferramenta.fim`; o id sem situação final termina como interrompida; o `ferramenta.fim` traz a última entrada e a última saída recebidas; o `modelo.fim` conta os caracteres de texto, os de pensamento e os ids distintos; há um `adaptador.aviso` por tipo de aviso, com a contagem certa; e todo Passo leva o Rastro do Turno, com a `chamada` nos de ferramenta.

**Validates: Requirements 6.2, 7.3, 7.4, 7.6, 7.8, 8.1, 8.2, 8.3, 8.4**

### Property 9: Os decoradores não mudam nada e gravam o que passou

_Para qualquer_ entrada e qualquer resultado gerados da base (valor ou erro) do Triador, do Aprendiz, do Olho da tela e do Aprovador, a versão decorada devolve exatamente o resultado da base, ou relança o mesmo erro; entrega os Passos esperados (um `modelo.chamada`; um `trabalho.fim` quando o Olho chamou o modelo e nenhum quando a janela estava igual; um `pessoa.pedido` e depois um `pessoa.resposta`), com a decisão, os fatos, a atividade ou a resposta iguais aos da base e a marca de falha quando a base lançou; e, para títulos de janela, assuntos e resumos gerados, em qualquer Nível, nenhum Passo do Olho contém algum deles em campo algum.

**Validates: Requirements 12.1, 12.2, 12.3, 13.2, 13.3, 20.3, 20.4**

### Property 10: O Agente grava a triagem e a autonomia que aplicou

_Para qualquer_ Evento gerado (de autor confiável ou não), estado (fila, tarefa em andamento e tentativas) e Triador (com resposta ou falha), o `decisao triagem` traz a mesma decisão e o mesmo motivo da Triagem aplicada, e a trava é a primeira que vale, na ordem autor de fora, já na fila, tentativas esgotadas, Triador e falha do Triador, de um modelo de referência; e, para qualquer ação, veredito da Política de autonomia, aprovações anteriores e resposta do Aprovador, o `decisao autonomia` traz como resultado o mesmo `Bool` que o Agente devolveu ao motor e, quando houve Pedido de permissão, a resposta dada.

**Validates: Requirements 14.1, 14.4, 14.5**

### Property 11: O Porteiro grava o caminho que percorreu

_Para qualquer_ lista de ações gerada, com vereditos da política, vestígios, Moldes aprovados, endereços liberados, respostas do Revisor (seguro, perguntar ou falha) e do Aprovador, com e sem conversa: há exatamente um `decisao porteiro` por ação; o resultado dele é o `Bool` devolvido na mesma posição; o caminho é a sequência de etapas de um modelo de referência para aquela ação, até a etapa que decidiu; as ações decididas num Pedido de permissão só dividem o mesmo `grupo`; e duas chamadas diferentes nunca dividem um `grupo`.

**Validates: Requirements 15.1, 15.2, 15.3**

### Property 12: O motivo do Assunto segue a regra

_Para qualquer_ destino gerado (automático, Novo assunto ou um Assunto escolhido), lista de Assuntos com as horas da última mensagem, instante e tempo para novo Assunto, o Assunto do `decisao assunto` é o de `Assuntos.destino` (ou um novo, quando ele é nulo), e o motivo é escolhido se e só se a pessoa escolheu, Novo assunto se e só se o destino é novo, atual se e só se o destino é automático e o último Assunto teve mensagem dentro do tempo, e novo pelo tempo nos outros casos.

**Validates: Requirements 17.1**

### Property 13: Filtro, Fios e páginas mostram o que devem

_Para qualquer_ dia de Passos gerados e qualquer filtro (Categorias, Origens, Só falhas, busca, Fio, começo de Tipo e começo de identificador com 8 ou mais caracteres): todo Passo aceito atende a todos os filtros ligados; todo Passo que atende a todos é aceito; os aceitos ficam na ordem do arquivo; a primeira página são os últimos 500 aceitos, e cada Mostrar anteriores acrescenta os 500 anteriores, sem buraco nem repetição; `temMais` é verdadeiro se e só se há aceitos fora das páginas; cada Passo cai em exatamente um Fio, pela ordem Assunto, tarefa, Plano, Rotina e Origem; a soma de `quantos` dos Fios é o total de Passos; e os Fios ficam do que tem o Passo mais recente para o que tem o mais antigo.

**Validates: Requirements 23.5, 23.7, 23.9, 23.10, 23.11, 23.12, 24.4, 24.6**

## Error Handling

| Situação                                                  | O que acontece                                                                                                                                                                                   |
| --------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Disco cheio, permissão negada ou pasta ilegível ao gravar | O `Gravador` guarda o motivo em `situacao.falha` e segue; o Passo daquele momento se perde, e os seguintes são tentados de novo. Ajustes › Geral mostra a falha. Quem trabalha não percebe nada. |
| Fila com 10.000 Passos esperando                          | `anotar` conta e deixa de fora. Quando a fila anda, o primeiro Passo gravado vem depois de um `trilha.perdas`.                                                                                   |
| Arquivo do dia apagado por fora                           | `fstat` vê `st_nlink == 0`, e o `TrilhaEmArquivo` recria o arquivo na próxima escrita.                                                                                                           |
| Última linha incompleta (queda do App)                    | O leitor ignora a linha; a próxima escrita começa com `\n`.                                                                                                                                      |
| Linha que não é um Passo                                  | `LinhaDaTrilha.decodificar` devolve nulo; a Janela e o comando pulam a linha.                                                                                                                    |
| Falha ao reescrever para apagar um Assunto                | O `ArquivoSoSeu` deixa o arquivo como estava; o motivo vai para `situacao.falha`, e o Assunto continua marcado como apagado, para nada novo dele entrar.                                         |
| `trilha.nivel` inválido no `config.json`                  | Vale Resumo, e Ajustes › Geral diz que o valor não vale. O resto do `config.json` continua valendo.                                                                                              |
| `trilha.dias` ou `maximoEmMB` fora da faixa               | Vão para o limite mais próximo.                                                                                                                                                                  |
| Hoje passa do limite                                      | O resto do dia sai sem Conteúdo; um `trilha.cheia` uma vez por dia.                                                                                                                              |
| Processo do Adaptador cai                                 | `sessao.perdida` para cada Sessão aberta e `app.processo` com o código de saída.                                                                                                                 |
| App fecha com a fila cheia                                | O Painel espera até 2 segundos; o que não couber se perde.                                                                                                                                       |
| `trilha seguir` com o dia virando                         | O leitor fecha o arquivo de ontem e passa para o de hoje quando ele aparece.                                                                                                                     |
| `trilha ver` com identificador curto                      | Sai com código 2 e a mensagem.                                                                                                                                                                   |
| Pasta `trilha` ausente                                    | O comando sai com código 1; a Janela mostra a tela vazia de "sem Passos".                                                                                                                        |

## Testing Strategy

### Propriedades

As 13 propriedades rodam em `Tests/NucleoTests`, com `verificarPropriedade` ou `verificarPropriedadeAsync` de `Gerador.swift` (RNG semeado, pelo menos 100 iterações, semente impressa na falha). Não entra biblioteca nova no `Package.swift`. Cada propriedade tem o seu arquivo de teste e a sua tarefa.

Geradores novos numa `extension Gerador`, em `Tests/NucleoTests/GeradorDaTrilha.swift`, para não disputar o `Gerador.swift` com outras tarefas:

- `passoDaTrilha(tipo:)`: todos os Tipos e Origens, Rastros com e sem ids, `quando` em milissegundos, Campos e Conteúdo com aspas, barras, quebras de linha, emoji, caracteres de controle e tamanhos até 5× os limites.
- `textoComSegredos()`: os formatos conhecidos de `Segredos`, soltos em texto qualquer e perto de 100.000 e de 4× esse limite.
- `novidadesDoTurno()`: pedaços de texto e de pensamento intercalados com 0 a 8 chamadas de ferramenta, cada uma com 0 a 5 atualizações, situações finais repetidas, ids que só aparecem em atualizações, planos, usos e de 0 a 6 tipos de aviso.
- `arquivosDaTrilha()`: dias em sequência com buracos, com e sem protocolo, com bytes variados.
- `entregasComAssuntos()`: Passos de 1 a 4 Assuntos e de Origens sem Assunto, com Sessões e linhas de protocolo dessas Sessões.
- Para as propriedades 10 e 11, geradores de Evento, estado, ações, vereditos e respostas sobre os falsos que já existem para o Agente e o Porteiro, com um `AnotadorEmMemoria` que guarda os Passos entregues.

A Trilha das propriedades 1, 5 e 7 roda com um `ArquivosDaTrilhaEmMemoria` que guarda as linhas por dia e pode ser travado e destravado, para encher a fila. Os dois falsos ficam em `Tests/NucleoTests/FalsosDaTrilha.swift`.

### Exemplos e bordas

- **Domínio e Aplicação** (`NucleoTests`): leitura do Nível e dos limites a partir dos ajustes; `anotar` volta com o arquivo travado; falha do arquivo vira `situacao.falha` e o Passo seguinte é gravado; `trilha.cheia` uma vez com limite pequeno; `apagarTudo` com Passos na fila e `trilha.apagada` como primeiro; Rastro vazio completado pelo contexto e pela Origem app; um exemplo por Ponto de decisão que não está nas propriedades (fila, publicação, controle, cota, rotinaPedida, chrome, roteador, equipe, contexto, teto, reabertura, marca, iniciativa, rotina, feed, etapa, entrega, navegador, inspeção, guarda), cada um com o componente e falsos que já existem; os `trabalho.inicio` e `trabalho.fim` de cada componente; as ações da pessoa do Atendente, da Iniciativa e do Mural, e o `pessoa.acao` de apagar Assunto sem o Assunto; o Rastro do Subagente e da Delegação lido dentro do motor falso; `TextoDoPasso.linha` e `detalhe`; `VisaoDaTrilha` (abrir em hoje no Fio Tudo, receber ao vivo só no dia mostrado, as duas telas vazias, o pedido de Ver na Trilha); `PedidoDoComando.ler` (cada comando e opção, identificador curto, opção desconhecida).
- **Infra** (`AdaptadorTests`): `TrilhaEmArquivo` com pasta temporária (0700 e 0600, arquivo que já existia com 0644, arquivo apagado no meio, última linha sem `\n`, `reescrever` que falha no meio deixa o original); `LeitorDaTrilha` com linha incompleta e virada do dia por relógio falso; `MotorACP.novidades(de:)` com JSON de cada tipo de `session/update` do adaptador 0.120.1; o Passo de permissão para cada quem decidiu e para o pedido sem opção; a tradução dos itens do Codex; `ClienteGemini` com `enviar` falso (sucesso, bloqueio, HTTP 500, sem conexão), conferindo que a chave e os cabeçalhos não aparecem; `ClienteGitHub` com 200, 304 e POST, conferindo que o token e o corpo da resposta (inclusive um log de CI) não aparecem; `OficinaGit` num repositório local, com um comando que falha e um argumento com credencial; `LeitorHTTP` sem corpo; `ClienteMCPGmail` sem a consulta nem os e-mails; `Configuracao` com o bloco `trilha` (padrões, faixas, Nível inválido e `guardar(nivelDaTrilha:)` sem tocar nos outros campos); a pasta `trilha` sob `PastasProtegidas.doApp`.
- **Integração**: em `scripts/testar-adaptador.sh`, com o Adaptador de verdade e o servidor falso, um Turno com uma ferramenta que pede permissão deixa `sessao.aberta`, `modelo.pedido`, `ferramenta.inicio`, `ferramenta.permissao`, `ferramenta.fim`, `modelo.texto` e `modelo.fim` com o mesmo Turno, e o `decisao` de quem autorizou com o Rastro da Sessão; o Rastro do protocolo ligado grava as mensagens com a Sessão; o processo encerrado deixa `app.processo` e `sessao.perdida`. O `trilha seguir` acompanha um arquivo crescendo numa pasta temporária (`AGENTE_PASTA`).
- **Manual, no app empacotado**: a seção Trilha em Ajustes › Geral (Nível, prazo, espaço, botões e falha); a Janela da Trilha (menu, ⌥⌘T, Ver na Trilha, Fios, filtros, busca, Ao vivo, detalhe, Copiar como JSON, avisos de Nível e tela vazia); um fluxo com `usar_login` no Chrome do assistente, procurando a senha em `trilha/` com `grep`; o texto do Guia.

O que não tem propriedade, e por quê: a interface (SwiftUI) fica nos testes manuais; a ligação no Painel e nas fábricas da `Configuracao` é fiação, coberta pelos exemplos e pela integração; e os Passos dos componentes que só gravam um fato, sem regra, ficam nos exemplos.
