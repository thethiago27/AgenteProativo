# Mudanças

## Não lançado

### Novo

- O app funciona sem scripts de instalação: ao abrir, acha o Node e instala o conector do Claude. O `config.json` é opcional.
- Ajustes › Conexões junta o Claude, o ChatGPT, o Gemini, o GitHub, o Gmail e o Calendário. Dá para entrar no ChatGPT, colar a chave do Gemini e o token do GitHub e marcar os repositórios numa lista. O app confere cada chave antes de guardar no Keychain.
- Uma conexão nova vale sem reabrir o app, assim que a tarefa ou a resposta em andamento acabar.
- O assistente pesquisa na internet com a sua assinatura do ChatGPT, por uma sessão do Codex que só busca. Precisa do login do ChatGPT, em Ajustes › Conexões.
- O assistente abre páginas, PDFs e textos pelo app, sem cookies nem login. A rede local e este Mac ficam barrados em código, e o revisor confere cada endereço. Na dúvida, aparece um cartão.
- Antes de o Claude ler uma página ou o resultado de uma busca, o revisor diz se o texto dá ordens a um assistente de IA. Se der, a conversa fica trancada: toda mudança e toda página perguntam a você, e os links somem.
- Um endereço que leve um trecho dos seus e-mails, da agenda ou da parte pessoal do perfil pergunta sempre.
- O assistente marca lembretes. O que você pediu nasce valendo, com Desfazer; o que foi ideia dele vira um cartão. A aba Rotinas mostra, pausa, edita, renova e apaga.
- O assistente agenda alertas e pesquisas. Na hora, uma sessão do Claude que só lê confere o que você pediu e só avisa se há algo novo. O aviso entra numa conversa da rotina, e o botão Abrir da notificação leva até ela.
- Os alertas e as pesquisas rodam até 24 vezes por dia, somados (`execucoesPorDia`), e esperam quando o plano do Claude ou o do ChatGPT passa de `usoMaximoDoPlano`.
- O assistente toma a iniciativa, se você ligar em Ajustes › Iniciativa. A cada 30 minutos, das 8h às 20h, olha a agenda, os e-mails novos, o que o agente fez e os arquivos que chegaram, e só te chama quando preparou algo, até 3 vezes por dia. "Agora não" faz a sugestão não voltar.
- O endereço `agenteproativo://conversa/ID` abre uma conversa no app. Ele só escolhe o que aparece na tela.
- O Claude do chat sabe a hora, e não só o dia.
- `swift run diagnostico revisor` tem casos de páginas, de textos da internet e de rotinas.

### Mudou

- **O assistente vem ligado**, também para quem já usava o app sem o bloco `assistente` no `config.json`. Ele lê arquivos do Mac sem perguntar, menos as pastas protegidas. Para desligar, use o botão em Ajustes › Conexões.
- Saíram `scripts/instalar.sh`, `scripts/instalar-assistente.sh` e `scripts/instalar-subagentes.sh`. O que eles gravaram continua valendo.
- Os subagentes do GPT têm um botão próprio. Entrar no ChatGPT para pesquisar não manda código para a OpenAI.
- Quando falta a internet ou o Mac, o assistente diz onde ligar.
- A conversa é a janela principal: abre com o app e pelo Dock. Com uma janela aberta, o app aparece no Dock e tem menus. No login, abre só na barra de menu.
- As janelas Assistente e Fontes viraram uma só, Ajustes (⌘,), com as abas Geral, Conexões, Perfil, Memória, Iniciativa, Rotinas e Permissões.
- A aba Memória mostra o que está indexado, por tipo, sem o texto.
- A janela Perguntar saiu: quem consulta a memória é o Claude, quando você conversa.
- Os menus e os textos do sistema aparecem em português.
- O assistente procura arquivos com `grep`, `find` e `mdfind`, e não mais com as buscas do Claude Code.
- `scripts/diagnostico.sh` confere também a Apple Intelligence, a chave do Gemini, o login do ChatGPT e as permissões de avisos, de agenda e de pastas. Com `--gemini`, faz uma ou duas perguntas ao Gemini.

### Corrigido

- Trocar ou apagar uma chave, e desconectar o Gmail, falhava quando ela tinha sido gravada pelo Terminal ou por outra compilação do app.
- As buscas do Claude Code liam pastas protegidas quando o assistente procurava na pasta pessoal inteira, como as conversas com assistentes. Elas saíram, e as do Terminal são barradas pelo sandbox.
- Um programa rodado pelo assistente podia ler o `config.json` e os logs do app. Agora a pasta do app inteira fica fechada, também para as tarefas, e ele não escreve no próprio app.
- As conversas, o estado do agente e os logs novos do app só podem ser lidos pela sua conta do Mac.
- O projeto volta a compilar com o SDK atual: um nome repetido em `ConversaInicial.swift` e um parâmetro de `GenerationOptions` em `AprendizApple.swift`.
