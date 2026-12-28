# Mudanças

## Não lançado

### Novo

- O assistente pesquisa na internet com a sua assinatura do ChatGPT, por uma sessão do Codex que só busca. Precisa do login feito em `scripts/instalar-subagentes.sh`.
- O assistente abre páginas, PDFs e textos pelo app, sem cookies nem login. A rede local e este Mac ficam barrados em código, e o revisor confere cada endereço. Na dúvida, aparece um cartão.
- `swift run diagnostico revisor` tem 8 casos de páginas.

### Corrigido

- O projeto volta a compilar com o SDK atual: um nome repetido em `ConversaInicial.swift` e um parâmetro de `GenerationOptions` em `AprendizApple.swift`.

### Problemas conhecidos

- Quando um subagente GPT pede dois comandos ao mesmo tempo, às vezes um deles é recusado sem motivo. O teste `politicaDecideCadaComandoECadaEdicao` falha de vez em quando por isso.
