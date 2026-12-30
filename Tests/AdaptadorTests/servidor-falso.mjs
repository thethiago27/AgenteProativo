// Imita a API do modelo e pede, uma a uma, as ferramentas do roteiro. Não usa rede nem limite do plano.
// uso: node servidor-falso.mjs PORTA 'JSON do roteiro'
// Cada passo é ["Ferramenta", {entrada}], "um texto" ou {"texto": "um texto", "pausa": ms entre as palavras}.
import http from 'node:http'

// Com um arquivo no terceiro argumento, grava nele o que cada pedido ofereceu e recebeu de volta.
import fs from 'node:fs'

const [porta, roteiro, diario] = [Number(process.argv[2]), JSON.parse(process.argv[3]), process.argv[4]]
let volta = 0

http.createServer((pedido, resposta) => {
  let corpo = ''
  pedido.on('data', (parte) => (corpo += parte))
  pedido.on('end', () => {
    if (!pedido.url.startsWith('/v1/messages') || pedido.url.includes('count_tokens')) {
      resposta.writeHead(200, { 'content-type': 'application/json' })
      return resposta.end('{"input_tokens":1}')
    }
    const dados = JSON.parse(corpo)
    const principal = (dados.tools ?? []).some((ferramenta) => ferramenta.name === 'Read' || ferramenta.name.startsWith('mcp__chat__'))
    if (diario) {
      const devolvidos = dados.messages.flatMap((m) => (Array.isArray(m.content) ? m.content : [])).filter((b) => b.type === 'tool_result')
      const linha = { modelo: dados.model, esforco: dados.output_config?.effort, ferramentas: dados.tools?.map((f) => f.name), adiadas: dados.tools?.filter((f) => f.defer_loading).map((f) => f.name), devolvidos: JSON.stringify(devolvidos), sistema: JSON.stringify(dados.system ?? ''), mensagens: JSON.stringify(dados.messages) }
      fs.appendFileSync(diario, JSON.stringify(linha) + '\n')
    }
    const daVez = principal ? roteiro[volta++] : undefined
    const passo = Array.isArray(daVez) ? daVez : undefined
    const fala = typeof daVez === 'string' ? { texto: daVez } : (passo ? undefined : daVez)
    const bloco = passo
      ? { type: 'tool_use', id: `toolu_${volta}`, name: passo[0], input: passo[1] }
      : { type: 'text', text: fala?.texto ?? 'Resumo final.' }
    const mensagem = {
      id: `msg_${volta}`, type: 'message', role: 'assistant', model: dados.model, content: [],
      stop_reason: null, stop_sequence: null, usage: { input_tokens: fala?.uso ?? 1, output_tokens: 1 },
    }
    const fim = passo ? 'tool_use' : 'end_turn'
    if (!dados.stream) {
      resposta.writeHead(200, { 'content-type': 'application/json' })
      return resposta.end(JSON.stringify({ ...mensagem, content: [bloco], stop_reason: fim }))
    }
    resposta.writeHead(200, { 'content-type': 'text/event-stream' })
    const evento = (type, campos) => resposta.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...campos })}\n\n`)
    evento('message_start', { message: mensagem })
    evento('content_block_start', { index: 0, content_block: passo ? { ...bloco, input: {} } : { type: 'text', text: '' } })
    const pedacos = passo
      ? [{ type: 'input_json_delta', partial_json: JSON.stringify(passo[1]) }]
      : bloco.text.split(/(?<= )/).map((text) => ({ type: 'text_delta', text }))
    const terminar = () => {
      evento('content_block_stop', { index: 0 })
      evento('message_delta', { delta: { stop_reason: fim, stop_sequence: null }, usage: { output_tokens: 1 } })
      evento('message_stop', {})
      resposta.end()
    }
    const falar = () => {
      if (resposta.destroyed) return
      const delta = pedacos.shift()
      if (!delta) return terminar()
      evento('content_block_delta', { index: 0, delta })
      if (fala?.pausa) setTimeout(falar, fala.pausa)
      else falar()
    }
    falar()
  })
}).listen(porta, '127.0.0.1')
