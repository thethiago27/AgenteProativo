# Design Document

## Overview

O Espaço segue o molde do Feed: um domínio puro, um ator que guarda o arquivo, um ator que decide a hora e uma sessão do Claude com poucas ferramentas. O que é novo é o desenho em 3D, com RealityKit, e ele fica só na camada App.

| Feed | Espaço | Papel |
| --- | --- | --- |
| `Mural` | `Zelador` | guarda o Mundo, um pedido de cada vez |
| `Curador` | `Visitante` | horário, tolerância, tentativas e teto do plano |
| `Curadoria` | `Visita` | as ferramentas e os limites da sessão |
| `FeedEmArquivo` | `MundoEmArquivo` | `conhecimento/mundo.json`, 0600, gravação atômica |

## Architecture

```
ConversarView ── EspacoView ── CenaDoEspaco (RealityKit)
                    │
                 Painel ── Visitante ── Preparador.visitar ── Visita (cópia do Mundo)
                    │          │
Atendente ───────── Zelador ───┘
                    │
               MundoEmArquivo ── conhecimento/mundo.json
```

- **Domínio** (`Criacao`, `Mundo`, `ObraNoMundo`, `SinaisDoMundo`): tipos `Codable`, limites, vagas livres, limpeza dos textos, Casa padrão, Sinal da casa e Lanternas. Sem relógio nem arquivo: a hora entra por parâmetro.
- **Aplicação**: `Zelador`, `Visita`, `Visitante` e `PedidoNoEspaco`, que serve à conversa e à Visita.
- **Infra**: `ArgumentosDoEspaco` lê os argumentos das ferramentas e diz em qual Peça está o erro.
- **App**: `CenaDoEspaco` transforma o Mundo em entidades. `EspacoView` cuida dos gestos, dos cartões e do menu.

## Decisões

1. **Peças como dados.** O Claude descreve formas, e o App desenha. Nada do que ele escreve roda, e os limites são conferidos em código (Requirement 3).
2. **A Visita trabalha numa cópia.** O Zelador aplica as Obras de uma vez no fim. Se o App fecha no meio, nada mudou. Uma Obra que não cabe mais, porque a pessoa mexeu no Mundo enquanto isso, fica de fora (4.6, 4.7).
3. **Sinais e Lanternas não são gravados.** Eles são calculados na hora, com o que já está neste Mac. Por isso as Pendências não chegam ao arquivo nem à Visita (2.2, 2.6).
4. **Sem porteiro.** Criar no Mundo não pergunta: ele é do Assistente, fica neste Mac, e o que sai volta por 30 dias.
5. **Ferramentas por demanda.** Nas conversas, as cinco ferramentas do Espaço só são carregadas quando ele precisa. Na Visita, aparecem desde o começo.
6. **Uma cena por aparição.** O RealityKit continua desenhando com a janela escondida e não mostra de novo uma raiz que já esteve em outra `RealityView`. Então `EspacoView` observa a oclusão da janela, solta a cena quando ninguém a vê e monta outra ao voltar, com a câmera onde estava (1.7).
7. **Cartões por cima do desenho.** Ao lado dele, a altura do texto numa coluna estreita virava a altura mínima da janela.

## Medidas

Na janela de exemplo, com 6 criações e 5 casas, num build sem otimização, em 30/12/2026:

| O quê | Valor |
| --- | --- |
| Processador com a janela à vista | cerca de 32% de um núcleo |
| Processador com a janela escondida | 0% |
| Montar a cena | 0,07 a 0,14 s |
| Pintar o céu com aurora | 0,14 a 0,16 s |

## Correctness Properties

As propriedades e os casos estão em `MundoTests`, `VisitanteTests` e `EspacoInfraTests`: limites e recusas, vagas sem sobreposição, limpeza dos textos, ida e volta em JSON, limites da Visita, cópia descartada na interrupção, horário e tolerância, arquivo estragado e permissões.

## Error Handling

- `mundo.json` ilegível: o Zelador recusa gravar, a tela mostra o erro com **Tentar de novo**, e nenhuma Visita roda.
- Cron errado: a aba Espaço mostra o erro, e as Visitas ficam paradas.
- Plano no teto: a Visita é adiada dentro da tolerância, sem gastar a vez.
- Sessão que cai no meio: valem as Obras aceitas antes, e a falha aparece na aba.
