# Design Document

## Overview

O assistente ganha um Chrome só dele. O `Piloto`, um `actor` novo em Aplicação, abre o Google Chrome instalado no Mac com um perfil próprio na pasta do App e o controla pelo Chrome DevTools Protocol (CDP), por um par de pipes que só o App tem. Cinco ferramentas novas chegam ao Claude pelo `ServidorDoChat`: `navegar`, `ver_pagina`, `agir_na_pagina`, `usar_login` e `pedir_controle`. Cada ação passa pelo `Porteiro`, que ganha casos novos na `PoliticaDoAssistente` e decide como hoje: regra em código, molde, revisor e, por fim, a pessoa.

Os logins ficam no Keychain, num `CofreDeLogins` que segue o padrão do `CofreDeToken`. A pessoa os cadastra na aba Logins, em Ajustes. O Claude vê o nome, o site e o e-mail. A senha sai do Keychain, vai pelo pipe direto para o campo da página e não volta: nenhuma resposta, registro, Leitura ou texto entregue a carrega.

O `Navegador` que já existe continua igual, com `pesquisar` e `abrir_pagina`. O `Piloto` reaproveita dele a memória de onde veio cada endereço.

### Decisões principais

1. **Conexão direta pelo pipe, sem o agent-browser.** O Chrome aceita `--remote-debugging-pipe`: os comandos vão pelos descritores 3 e 4 do processo, e nada fica escutando no Mac. Conferido neste Mac (Chrome 159.0.8154.113, macOS 27.2.1): com `--user-data-dir` próprio e o pipe, o Chrome respondeu `Browser.getVersion`, não abriu porta TCP e não gravou `DevToolsActivePort`. Desde o Chrome 136, as duas opções de depuração remota exigem uma pasta de dados que não seja a padrão ([Chrome for Developers](https://developer.chrome.com/blog/remote-debugging-port)), por isso o perfil separado é obrigatório.

   O agent-browser 0.27.0 instalado aqui faz o contrário. Ele abre o Chrome com `--remote-debugging-port=0`, e `agent-browser get cdp-url` devolveu `ws://127.0.0.1:<porta>/devtools/browser/…`. Além disso, mantém um daemon num socket em `~/.agent-browser/<sessão>.sock` e uma porta de streaming em `127.0.0.1`. Qualquer programa da sua conta no Mac que achar essa porta controla o navegador logado, lê cookies e roda JavaScript nos sites. Para preencher uma senha, ele a recebe na linha de comando (`fill @e2 "…"`, visível no `ps`) ou num cofre próprio cifrado em arquivo, fora do Keychain. Também seria a primeira dependência externa nova do pacote, com um Chrome for Testing baixado à parte.

   O custo da conexão direta é escrever o cliente do CDP e o retrato da página. O CDP é JSON, como o ACP que o `ConexaoJSONRPC` já fala, e o que se usa é pouco: `Target`, `Page`, `DOM`, `DOMSnapshot`, `Accessibility`, `Input`, `Runtime`, `Fetch` e `Browser`.

2. **Nomes.** `Piloto` (Aplicação) é quem conduz o Chrome do assistente. `ControleDoChrome` é a porta (protocolo) que ele usa, e `ChromePorPipe` (Infra) é o adaptador que abre o processo e fala CDP. `CofreDeLogins` (Infra) guarda os logins, atrás da porta `ArquivoDeLogins`.

3. **O Porteiro decide tudo, com dois vereditos novos.** A `Acao` ganha `navegar`, `clicar`, `preencher` e `usarLogin`. O `PoliticaDoAssistente.Veredito` ganha:
   - `livreSemDesconfianca(motivo)`: livre, a menos que a conversa traga uma desconfiança. Aí vira Cartão, sem Revisor e sem molde. Serve aos campos e às páginas do mesmo site.
   - `perguntarUmaVez(motivo)`: Cartão sem Revisor, que vira molde quando a pessoa aprova. Serve ao primeiro uso de cada login.

   O molde de um login é `entrar em <site> como <e-mail>`. Ele aparece na aba Permissões, com Esquecer, como os outros. Mudar o site ou o e-mail do login muda o molde, e o próximo uso pergunta de novo.

4. **Decisões da pessoa, em código.** A desconfiança passa a depender da ação (veja a tabela em [Porteiro](#porteiro)). Numa Conversa pessoal, Site novo, campo, botão e login perguntam. Numa Conversa trancada, tudo menos olhar e rolar pergunta. Vestígios num endereço ou num texto a preencher perguntam em qualquer conversa.

5. **Página de site logado é página da internet.** Por escolha da pessoa, o texto de `ver_pagina` vai ao revisor como o de `abrir_pagina`, inclusive o de sites logados, como o Gmail na web. O README passa a dizer isso em "O que vai para fora".

6. **Só texto, sem capturas de tela.** O revisor confere texto. Uma imagem da página poderia trazer ordens escondidas que ele não vê, e uma senha mostrada por um "mostrar senha".

7. **Rede local barrada em três camadas.**
   - Antes de `navegar`, as Travas de endereço e os IPs do nome, como o `LeitorHTTP` faz.
   - Cada documento da aba (página principal e quadros, inclusive depois de redirecionamento) para no `Fetch` e passa pela mesma conferência antes de seguir. O `http` na página principal é barrado.
   - O Chrome nega a todos os sites as permissões `local-network-access`, `local-network` e `loopback-network`, aceitas por `Browser.setPermission` no Chrome 159. Com elas, o próprio Chrome barra o que a página carrega por baixo (`fetch`, imagens, WebSocket), conferindo o IP de verdade da conexão.

   Sobra o mesmo risco que o `LeitorHTTP` aceita: um nome trocar de IP entre a conferência e o pedido da página principal.

8. **Uma aba por conversa.** Uma conversa não lê a página de outra. Assim, uma conversa comum não herda o que uma Conversa pessoal digitou ou viu, e os Sites liberados e os Códigos valem só onde nasceram.

9. **O que é o mesmo site.** O nome exato, com `www.` opcional dos dois lados. `exemplo.com` e `www.exemplo.com` são o mesmo Site. `login.exemplo.com` é outro, e um login cadastrado para `exemplo.com` não entra nele. Sem a lista pública de sufixos, que o Foundation não traz, agrupar por domínio arriscaria juntar `a.com.br` e `b.com.br`.

10. **Cookies de sessão.** O Chrome apaga os cookies sem validade quando fecha, a menos que restaure as abas ao abrir. Restaurar traria de volta as páginas de conversas antigas, carregadas antes de o Piloto conectar as travas. Por isso, só o login com "lembrar de mim" sobrevive a fechar o App. Nos outros sites, o `usar_login` entra de novo.

11. **Pedir o controle espera a pessoa.** `pedir_controle` só volta quando ela toca em Devolver ou Desistir, ou depois de 10 minutos. A resposta de uma conversa com o assistente ligado tem prazo de 20 minutos (`Painel`), e cabe.

12. **Keychain sem certificado.** O macOS liga cada item ao código que o criou. Sem um certificado Apple Development, cada compilação é outro app: o primeiro `usar_login` depois dela mostra o aviso do Keychain, e editar um item criado por outra compilação exige apagar e criar de novo, com o mesmo `security delete-generic-password` que o `CofreDeToken` já usa.

## Architecture

```mermaid
flowchart LR
    CL[Claude Code, por ACP] -- MCP --> SC[ServidorDoChat\n5 ferramentas novas]
    subgraph App
        SC --> AT[Atendente\nBalcão, contexto, trancar, Leituras]
        AT --> PI[Piloto\naba por conversa, Códigos, Sites liberados, Tarja]
        PI -- Juiz --> PO[Porteiro]
        PO --> PD[PoliticaDoAssistente\nAcao e vereditos novos]
        PO --> RV[RevisorGemini\nsite, botão e texto]
        PO --> FA[FilaDeAprovacoes\nCartões e controle]
        PI --> NV[Navegador\norigem dos endereços]
        PI --> AL[ArquivoDeLogins]
        PI --> CC[ControleDoChrome]
        AL -.-> CO[CofreDeLogins\nKeychain]
        CC -.-> CP[ChromePorPipe\nCDP, Fetch, retrato]
        LV[Aba Logins] --> CO
    end
    CP -- "pipe, fd 3 e 4" --> GC[Google Chrome\nPerfil do assistente]
```

### Clicar num botão

```mermaid
sequenceDiagram
    participant C as Claude
    participant A as Atendente
    participant P as Piloto
    participant G as Porteiro
    participant R as Revisor
    participant X as ChromePorPipe
    C->>A: agir_na_pagina([preencher e2, clicar e5])
    A->>P: agir(lote, juiz)
    P->>P: valida o lote e os Códigos
    P->>G: autorizar([preencher, clicar(botão)])
    G->>G: preencher: livre sem desconfiança
    G->>R: botão: rótulo, site, título, rótulos do formulário
    R-->>G: "compra" acima do limiar
    G-->>A: Cartão na conversa
    A-->>G: a pessoa permitiu
    G-->>P: [sim, sim]
    P->>X: escrever(e2), clicar(e5, confirmar: sim)
    X-->>P: página mudou, endereço novo
    P-->>C: "Preenchi e2. Cliquei em e5. A página está em loja.com/pedido."
```

### Entrar com um login

```mermaid
sequenceDiagram
    participant C as Claude
    participant P as Piloto
    participant G as Porteiro
    participant K as CofreDeLogins
    participant X as ChromePorPipe
    C->>P: usar_login("Banco")
    P->>X: camposDeLogin(aba)
    X-->>P: senha num quadro https de banco.com
    P->>G: autorizar(usarLogin(banco.com, fulano@x.com))
    G-->>P: molde já aprovado: sim
    P->>K: senha(do login)
    K-->>P: Senha (o macOS pode perguntar)
    P->>X: escrever e-mail, escreverSenha(campo, senha, site: banco.com)
    P->>X: enviarLogin(campos)
    P-->>C: "Entrei com o login Banco. A página está em banco.com/inicio."
```
