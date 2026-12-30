[Início](../../README.md) · [Guia](README.md)

# Espaço

O **Espaço** é um mundo em 3D, na janela principal, que é a casa do assistente. Ele imagina e constrói ali, e os seus projetos e o seu dia também aparecem. É um mundo só: o que ele põe fica, e você entra para ver o que mudou.

## Passear

| Para | Faça |
| --- | --- |
| Girar | arraste |
| Aproximar e afastar | pinça, dois dedos ou a roda do mouse |
| Ver uma criação | toque nela. O cartão mostra o nome, a frase dele e quando foi feita |
| Ver as novidades | **Ver o que mudou**, quando houver alguma. Elas têm um losango amarelo em cima |
| Ir direto a um lugar | o menu **Lugares**, na barra |

Com **Reduzir movimento** ligado no macOS, tudo fica parado e a câmera não viaja. Com a janela fechada, minimizada ou coberta, o app não desenha nada.

## Os seus projetos e o seu dia

Cada projeto que o app conhece ganha uma **casa**, num lugar que não muda. O assistente pode redesenhá-la, mas não tirá-la.

| A casa | Quer dizer |
| --- | --- |
| sem nada em cima | tudo calmo |
| com fumaça | o agente está trabalhando nele, ou há um PR aberto dele |
| com um alerta | a última tarefa de CI falhou, uma tarefa espera por você ou um PR acompanhado tem bloqueio. O cartão diz o motivo |

As **lanternas** da praça são as suas pendências abertas, até 12, com as atrasadas em vermelho. Se houver mais, a tela diz quantas ficaram de fora.

As casas e as lanternas mudam sozinhas, com o que já está neste Mac e sem usar o Claude. As pendências não vão para o arquivo do mundo nem para as visitas.

## As visitas

Ele pode entrar no Espaço sozinho. Nasce desligado: ligue em **Ajustes** › **Espaço** › **Deixar o assistente visitar o Espaço sozinho**. Precisa do assistente ligado.

Uma vez por dia, às 18h, uma sessão do Claude vê como o mundo está e imagina algo. Se o Mac estava dormindo ou o app fechado, ela acontece ao voltar, até 3 horas depois. **Visitar agora** faz outra visita sem tirar a próxima. Cada uma usa o seu plano do Claude: acima de `usoMaximoDoPlano`, ela espera, dentro das mesmas 3 horas.

**O que essa sessão pode.** Criar até 3 coisas, mudar até 5 e tirar até 2, mudar o céu e o chão e procurar nas suas notas de trabalho. Ela não tem internet, arquivos, Terminal, e-mail, agenda, pendências nem diário. O mundo só muda no fim, de uma vez: se o app fechar no meio, ele fica como estava.

## Pedir algo

Numa conversa, peça: "ponha um farol perto da praça". Funciona com as visitas ligadas ou não, e a mudança aparece na hora. No Espaço, **Pedir algo** e **Conversar sobre isto** já começam o assunto.

## O que ele pode construir

Só formas simples (caixa, esfera, cilindro, cone, pirâmide e anel), com cor, material e um movimento. Ele descreve, e o app confere e desenha: nada do que ele escreve é executado.

- São até 60 criações, sem contar as casas, com até 40 peças cada uma.
- Nada é construído na praça nem em cima de outra coisa. Se o lugar pedido está ocupado, vale a vaga mais próxima.
- Dos textos saem os links completos e os segredos de formato conhecido.

## Desfazer e guardar

**Tirar**, no cartão, remove uma criação. O que você ou ele tirar fica guardado por 30 dias e volta por **Lugares** › **Trazer de volta**.

Tudo está em `conhecimento/mundo.json`, que só você lê e o assistente não alcança pelos arquivos. Se ele não puder ser lido, o Espaço mostra o erro e não grava por cima.

O horário é um cron de 5 campos, no `config.json`:

```json
"assistente": { "espaco": { "horario": "0 18 * * *" } }
```

Um cron errado aparece como erro na aba Espaço e deixa as visitas paradas, sem afetar o resto. O que vai para o Claude está em [O que vai para fora](privacidade.md).
