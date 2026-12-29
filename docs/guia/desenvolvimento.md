[Início](../../README.md) · [Guia](README.md)

# Desenvolvimento

## Estrutura

```
Dominio       regras puras: política, eventos, estado
Aplicacao     o ciclo do agente e as portas (protocolos)
Infra         ACP, Codex, Gemini, GitHub, git, Gmail, calendário, páginas da internet, Keychain, disco
TriagemApple  Foundation Models no aparelho
App           janelas e barra de menu em SwiftUI
Memoria       `memoria`: índice, busca, perfil e servidor MCP
```

Para vigiar outra coisa, escreva outro `FonteDeEventos`. Para trocar a assinatura por API, escreva outro `MotorDeAgente`. Para outro modelo nos subagentes, um `MotorDeSubagentes`. Para outro buscador no chat, um `BuscaNaWeb`.

## Testes

```sh
source scripts/_xcode.sh && swift test    # a suíte; pula o que depende do que não está instalado
scripts/testar-adaptador.sh               # o conector do Claude e o Codex de verdade, contra modelos falsos
```

Nenhum dos dois gasta o seu plano. O `_xcode.sh` aponta para o Xcode, porque as macros do Foundation Models não vêm nas Command Line Tools.

## Trocar a versão do adaptador ou do Codex

Mude a versão em `PacoteNpm`, no `Programas.swift`, compile e abra o app, que instala a nova. Depois rode `scripts/testar-adaptador.sh`. O adaptador abre sessões no modo `auto`, em que o Claude aprova as próprias permissões. O app troca para o manual, e esse teste é o que garante que a troca continua funcionando.

Depois de atualizar o Codex, rode o mesmo teste. Se a versão nova não conhecer uma das travas, ele se recusa a abrir e só os modelos do Claude concorrem.
