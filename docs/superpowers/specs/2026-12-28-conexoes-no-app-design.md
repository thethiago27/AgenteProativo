# Conexões no app, sem scripts de instalação

## Por quê

Para o assistente alcançar a internet, era preciso rodar `instalar.sh`, `instalar-assistente.sh` e `instalar-subagentes.sh` no Terminal. Sem isso, o chat só dizia que não tinha acesso à internet, sem explicar como ligar. O app deve abrir funcionando e pedir na própria tela só o que depende da pessoa.

## O que muda

- **Ajustes de fábrica no código.** O `config.json` deixa de ser obrigatório e guarda só o que foi mudado. O que já existe continua valendo.
- **O assistente vem ligado.** Sem o bloco `assistente`, vale o de fábrica. `"assistente": { "ligado": false }` desliga, e há um botão para isso.
- **O app prepara o que falta ao abrir**: acha o Node 22 ou mais novo e instala o adaptador do Claude, na versão testada, na pasta dele.
- **Ajustes › Conexões** toma o lugar de Fontes e junta tudo. Abre sozinha na primeira vez.

| Conexão  | O que a pessoa faz                                  | Sem ela                                                              |
| -------- | --------------------------------------------------- | -------------------------------------------------------------------- |
| Claude   | nada, se o Claude Code já entrou na conta           | nada funciona                                                        |
| ChatGPT  | Entrar, no navegador                                | não pesquisa na internet, mas abre páginas                           |
| Gemini   | cola a chave                                        | toda mudança nova e toda página perguntam                            |
| GitHub   | cola o token e marca os repositórios numa lista     | o agente de repositórios fica parado                                 |
| Gmail    | segue os passos na tela e escolhe o JSON            | o assistente não lê e-mails                                          |
| Agenda   | permite                                             | o assistente não vê compromissos                                     |

## Decisões

- Chaves só no Keychain, conferidas com uma chamada que não gasta nada antes de gravar.
- Entrar no ChatGPT liga só a pesquisa. Os subagentes têm um botão à parte, desligado de fábrica.
- Uma mudança vale na hora, sem reabrir o app, mas espera a tarefa ou a resposta em andamento acabar.
- Um `config.json` com erro nunca é sobrescrito.

## Caminhos considerados

1. **Preparar na primeira abertura (escolhido).** Baixa uma vez e troca a versão sozinho quando o app muda a dele.
2. **Embutir tudo no app.** Só o adaptador tem 406 MB, e ainda faltaria o Node.
3. **Manter os scripts e chamá-los pelo app.** Dependem de um Terminal para pedir as chaves.

## Fora do escopo

- `instalar-modelo.sh`: converter o modelo de busca precisa do Xcode e do PyTorch.
- `instalar-mcp.sh`: serve ao Claude Code, não ao app.
- Um cliente do Google embutido, que dispensaria o JSON: ler e-mails exige que o Google verifique o app.

## Como saber que está pronto

- Sem `config.json`, `Configuracao` tem os valores de fábrica, com o assistente ligado.
- Um `config.json` antigo, sem o bloco `assistente`, liga o assistente e mantém repositórios, modelo e adaptador.
- Guardar um ajuste mantém os campos que o app não conhece. Um arquivo inválido fica como está, e a tela mostra o erro.
- O Node abaixo do 22 é recusado, com o motivo. O adaptador é instalado quando falta ou quando a versão é outra.
- Uma chave errada não é gravada. Uma boa é, e dá para apagar.
- A lista do GitHub junta as páginas e deixa de fora os arquivados e aqueles em que a pessoa não grava.
- O login do ChatGPT devolve um endereço `https`, e cancelar libera a tela.
- O agente termina a tarefa em andamento antes de ser religado, e a fila continua.
- No app empacotado, com uma pasta de dados vazia: ele instala o adaptador, abre em Conexões e mostra o Claude conectado.
