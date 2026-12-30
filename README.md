<p align="center">
  <img src="docs/imagens/banner.svg" alt="Agente Proativo: cuida dos seus repositórios sem você pedir. O CI falha, ele corrige no sandbox e abre um PR em rascunho." width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-5856D6?logo=apple&logoColor=white" alt="macOS 26 ou mais novo">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/Claude-na%20sua%20assinatura-D97757?logo=claude&logoColor=white" alt="Claude, na sua assinatura">
  <img src="https://img.shields.io/badge/PRs-sempre%20em%20rascunho-2EA043?logo=github&logoColor=white" alt="PRs sempre em rascunho">
</p>

<p align="center">
  <a href="#comece-aqui">Comece aqui</a> ·
  <a href="#o-que-ele-faz">O que ele faz</a> ·
  <a href="#segurança-e-privacidade">Segurança e privacidade</a> ·
  <a href="docs/guia/README.md">Guia completo</a> ·
  <a href="CHANGELOG.md">Mudanças</a>
</p>

O **Agente Proativo** observa os seus repositórios no GitHub, decide o que merece ação, usa o Claude da sua assinatura para corrigir e abre um PR em rascunho. Também é um assistente com quem você conversa: ele lembra do que você já resolveu, acompanha o que você pedir e, se você quiser, toma a iniciativa.

## Como funciona

1. **Algo acontece no GitHub:** o CI falha, uma dependência ganha uma falha grave ou alguém do time abre uma issue.
2. **Travas em código decidem se é caso de agir.** Pedido de gente de fora, repetido ou com as tentativas esgotadas não passa.
3. **O Claude corrige** num sandbox, na pasta da tarefa, e pede a sua aprovação quando um comando foge do combinado.
4. **O app abre um PR em rascunho.** Você revisa e faz o merge.

## O que ele faz

| | Parte | O que você ganha |
| :-: | --- | --- |
| 🔧 | **[Repositórios](docs/guia/agente.md)** | Corrige o CI que quebrou e atualiza dependência com falha grave. Issue de quem é de fora nunca vira ação. |
| 💬 | **[Conversa](docs/guia/conversa.md)** | Uma conversa só, dividida em assuntos. Você pede, ele monta a tarefa, e nada começa sem o seu clique. |
| 🖥️ | **[Assistente](docs/guia/assistente.md)** | Lê arquivos, roda comandos, pesquisa na internet, usa um Chrome só dele e cuida da agenda. |
| ⏰ | **[Rotinas](docs/guia/rotinas.md#rotinas)** | Lembretes, alertas e acompanhamentos: "me avise quando o PR #42 estiver pronto para revisão". |
| 🗺️ | **[Planos e especialistas](docs/guia/rotinas.md#planos-e-especialistas)** | Metas em etapas, aprovadas por provas do GitHub, e pesquisas que uma segunda sessão confere. |
| 📋 | **[Quadro e pendências](docs/guia/rotinas.md#quadro)** | Projetos, PRs, objetivos e o que você ficou de fazer, num lugar só. |
| ✨ | **[Iniciativa](docs/guia/iniciativa.md#iniciativa)** | Resumo da manhã, preparação de reunião e fechamento do dia. Nasce desligada. |
| 👁️ | **[Tela](docs/guia/iniciativa.md#tela)** | Aprende a sua rotina olhando a janela em uso, com a imagem lida e descartada no próprio Mac. Nasce desligada e pede o macOS 27. |
| 📰 | **[Feed](docs/guia/iniciativa.md#feed)** | Notícias, achados e promoções com a sua cara. Aprende com as suas reações e nasce desligado. |
| 🌍 | **[Espaço](docs/guia/espaco.md)** | Um mundo em 3D que é dele: ele imagina e constrói, e os seus projetos e pendências viram casas e lanternas. As visitas nascem desligadas. |
| 🧠 | **[Memória](docs/guia/memoria.md)** | Um índice no seu Mac, com lições por projeto e uma personalidade que você pode editar. |

## Comece aqui

Você precisa de:

- macOS 26 e Xcode 26 (só as Command Line Tools não bastam);
- Node 22 ou mais novo;
- Claude Code já logado na sua conta, com assinatura.

```sh
git clone https://github.com/thethiago27/AgenteProativo.git
cd AgenteProativo
scripts/empacotar.sh && open dist/AgenteProativo.app
```

Na primeira vez, o app instala o conector do Claude, o que leva alguns minutos, e abre **Ajustes** › **Conexões**. Você já pode conversar. O resto é opcional:

| Conecte | Para |
| --- | --- |
| **GitHub** | o agente cuidar dos repositórios que você marcar |
| **ChatGPT** | pesquisar na internet |
| **Gemini** | um [revisor](docs/guia/assistente.md#revisor) conferir as mudanças, para ele perguntar menos a você |
| **Gmail e Calendário** | perguntar sobre e-mails e compromissos |

> [!TIP]
> `scripts/diagnostico.sh` confere os logins, o uso do plano, o GitHub e as permissões do macOS, sem gastar nada. O passo a passo está em [Instalação e conexões](docs/guia/instalacao.md).

## Segurança e privacidade

- **Nada entra no branch principal sem o seu merge.** Os PRs saem em rascunho, e só o app tem o token do GitHub.
- **O Claude trabalha num sandbox.** Nas tarefas, ele só escreve na pasta da tarefa e só alcança os domínios do `config.json`.
- **O que é arriscado pergunta sempre.** Apagar sem a Lixeira ou enviar algo para fora depende de você. `sudo` e as pastas protegidas, nunca.
- **As chaves ficam no Keychain.** Memória, conversas e índice ficam no seu Mac.
- **Tudo o que o app decide fica auditável na [Trilha](docs/guia/trilha.md).** Guardada só neste Mac (`0600`, fora do Índice), com segredos ocultados, retenção automática e leitura pela Janela da Trilha (⌥⌘T) ou por `scripts/trilha.sh`.

> [!IMPORTANT]
> Os modelos recebem o que leem para responder. A lista do que vai para a Anthropic, o Google, a OpenAI e o GitHub, e quando, está em [O que vai para fora](docs/guia/privacidade.md).

## Por dentro

O código é Swift, separado em camadas, com regras puras no centro:

```
Dominio       regras puras: política, eventos, estado
Aplicacao     o ciclo do agente e as portas (protocolos)
Infra         ACP, Codex, Gemini, GitHub, git, Gmail, Keychain, disco
TriagemApple  Foundation Models no aparelho
App           janelas e barra de menu em SwiftUI
Memoria       índice, busca e servidor MCP
```

```sh
source scripts/_xcode.sh && swift test
```

Para vigiar outra coisa ou trocar o motor, veja [Desenvolvimento](docs/guia/desenvolvimento.md).
